import Accelerate
import CoreAudio
import Foundation
import os

/// Live waveform (the "Use live waveform" setting): taps the system output mix with a Core Audio
/// process tap (macOS 14.2+), splits ~33 ms windows into four frequency bands with a small FFT,
/// and reports levels ~30×/s. Opt-in: macOS asks for audio-capture permission the first time.
/// Runs only while media plays and the setting is on; the audio callback does no allocation.
public final class AudioWaveform: @unchecked Sendable {
    public typealias Handler = @MainActor ([Float]) -> Void

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "dev.debz.zenith.waveform", qos: .userInteractive)
    private let log = Logger(subsystem: "dev.debz.zenith", category: "waveform")
    private let onLevels: Handler

    // Analysis state, touched only on `queue` (the IO proc's queue).
    private static let fftSize = 1024
    private let fft = vDSP.FFT(log2n: vDSP_Length(10), radix: .radix2, ofType: DSPSplitComplex.self)
    private var ring = [Float](repeating: 0, count: AudioWaveform.fftSize)
    private var ringFill = 0
    private var framesSinceEmit = 0
    private var emitEvery = 1600 // frames; set from the sample rate
    private var window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: AudioWaveform.fftSize, isHalfWindow: false)
    private var real = [Float](repeating: 0, count: AudioWaveform.fftSize / 2)
    private var imag = [Float](repeating: 0, count: AudioWaveform.fftSize / 2)
    private var smoothed: [Float] = [0, 0, 0, 0]
    private var sampleRate: Double = 48_000

    public init(onLevels: @escaping Handler) { self.onLevels = onLevels }

    public var isRunning: Bool { procID != nil }

    /// Starts the tap. Returns false if Core Audio refused (permission denied, old macOS).
    @discardableResult
    public func start() -> Bool {
        guard procID == nil else { return true }
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.uuid = UUID()
        desc.name = "Zenith waveform"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(desc, &tap) == noErr, tap != kAudioObjectUnknown else {
            log.error("Process tap refused (audio capture permission?)")
            return false
        }
        tapID = tap

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var fa = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tap, &fa, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 {
            sampleRate = format.mSampleRate
        }
        emitEvery = Int(sampleRate / 30)

        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Zenith Waveform",
            kAudioAggregateDeviceUIDKey: "dev.debz.zenith.waveform.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        var aggID = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID) == noErr else {
            log.error("Aggregate device for the tap failed")
            stop()
            return false
        }
        aggregateID = aggID

        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggID, queue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }
        guard status == noErr, let proc else { stop(); return false }
        procID = proc
        guard AudioDeviceStart(aggID, proc) == noErr else { stop(); return false }
        return true
    }

    public func stop() {
        if let procID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = kAudioObjectUnknown
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = kAudioObjectUnknown
        queue.async { [weak self] in
            self?.smoothed = [0, 0, 0, 0]
            self?.ringFill = 0
        }
    }

    deinit { stop() }

    // MARK: - Analysis (IO queue)

    private func process(_ list: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let first = abl.first, let data = first.mData else { return }
        let channels = Int(max(1, first.mNumberChannels))
        let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * channels)
        let samples = data.assumingMemoryBound(to: Float.self)
        let n = Self.fftSize
        for f in 0..<frames {
            var m: Float = 0
            for c in 0..<channels { m += samples[f * channels + c] }
            ring[ringFill % n] = m / Float(channels)
            ringFill += 1
        }
        framesSinceEmit += frames
        guard framesSinceEmit >= emitEvery, ringFill >= n else { return }
        framesSinceEmit = 0
        emit(analyse())
    }

    /// Four bands (low, low-mid, high-mid, high), compressed to 0…1 and smoothed (fast attack, slow release).
    private func analyse() -> [Float] {
        let n = Self.fftSize
        let start = ringFill % n
        var frame = [Float](unsafeUninitializedCapacity: n) { buf, count in
            for i in 0..<n { buf[i] = ring[(start + i) % n] }
            count = n
        }
        vDSP.multiply(frame, window, result: &frame)
        var levels: [Float] = [0, 0, 0, 0]
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                frame.withUnsafeBufferPointer { fp in
                    fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
                }
                fft?.forward(input: split, output: &split)
                var mags = [Float](repeating: 0, count: n / 2)
                vDSP.squareMagnitudes(split, result: &mags)
                let binHz = Float(sampleRate) / Float(n)
                let edges: [Float] = [40, 160, 640, 2_500, 10_000]
                for b in 0..<4 {
                    let lo = Int(edges[b] / binHz), hi = max(lo + 1, min(n / 2, Int(edges[b + 1] / binHz)))
                    let energy = mags[lo..<hi].reduce(0, +) / Float(hi - lo)
                    // dB-ish compression into 0…1.
                    let db = 10 * log10f(max(energy, 1e-9))
                    levels[b] = min(1, max(0, (db + 20) / 55))
                }
            }
        }
        for i in 0..<4 {
            let target = levels[i]
            smoothed[i] = target > smoothed[i] ? smoothed[i] + (target - smoothed[i]) * 0.6 : smoothed[i] + (target - smoothed[i]) * 0.25
        }
        return smoothed
    }

    private func emit(_ levels: [Float]) {
        let handler = onLevels
        DispatchQueue.main.async { MainActor.assumeIsolated { handler(levels) } }
    }
}
