#if DEBUG
import AppKit
import Carbon.HIToolbox
import Darwin
import IslandRender
import IslandUI
import QuartzCore
import SwiftUI

/// ⌃⌥⌘P (debug builds only): FPS, CPU, footprint and wakeups for this process.
/// Samples once a second and runs a display link only while visible.
@MainActor
final class DebugOverlay {
    private let coordinator: IslandCoordinator
    private let metrics = DebugMetrics()
    private var panel: NSPanel?
    private var timer: Timer?
    private var link: CADisplayLink?
    private var frames = 0
    private var lastCPU: Double = 0
    private var lastWakeups: UInt64 = 0
    private var lastSample = ProcessInfo.processInfo.systemUptime

    init(coordinator: IslandCoordinator) {
        self.coordinator = coordinator
        HotKeyCenter.shared.register(keyCode: kVK_ANSI_P, modifiers: controlKey | optionKey | cmdKey) { [weak self] in self?.toggle() }
    }

    func toggle() {
        if let panel {
            panel.orderOut(nil)
            self.panel = nil
            timer?.invalidate()
            link?.invalidate()
            return
        }
        let host = NSHostingView(rootView: DebugOverlayView(metrics: metrics))
        host.frame.size = host.fittingSize
        let p = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 190, height: 120), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary]
        p.contentView = host
        if let s = NSScreen.screens.first {
            p.setFrameOrigin(CGPoint(x: s.visibleFrame.minX + 16, y: s.visibleFrame.minY + 16))
        }
        p.orderFrontRegardless()
        panel = p
        (lastCPU, lastWakeups) = (Self.cpuSeconds(), Self.wakeups())
        lastSample = ProcessInfo.processInfo.systemUptime
        let l = host.displayLink(target: self, selector: #selector(frame))
        l.add(to: .main, forMode: .common)
        link = l
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
    }

    @objc private func frame() { frames += 1 }

    private func sample() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastSample
        let cpu = Self.cpuSeconds(), wake = Self.wakeups()
        metrics.fps = Double(frames) / dt
        metrics.cpuPercent = (cpu - lastCPU) / dt * 100
        metrics.wakeupsPerSecond = Double(wake &- lastWakeups) / dt
        metrics.footprintMB = Self.footprintMB()
        metrics.state = coordinator.anyState.rawValue
        metrics.providers = []
        frames = 0
        (lastCPU, lastWakeups, lastSample) = (cpu, wake, now)
        panel?.setContentSize((panel?.contentView?.fittingSize) ?? .zero)
    }

    static func cpuSeconds() -> Double {
        var info = task_thread_times_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_thread_times_info_data_t>.size / MemoryLayout<natural_t>.size)
        let live = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_THREAD_TIMES_INFO), $0, &count) }
        }
        var basic = mach_task_basic_info()
        var bcount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let dead = withUnsafeMutablePointer(to: &basic) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(bcount)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &bcount) }
        }
        func s(_ t: time_value_t) -> Double { Double(t.seconds) + Double(t.microseconds) / 1e6 }
        let a = live == KERN_SUCCESS ? s(info.user_time) + s(info.system_time) : 0
        let b = dead == KERN_SUCCESS ? s(basic.user_time) + s(basic.system_time) : 0
        return a + b
    }

    static func wakeups() -> UInt64 {
        var info = task_power_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO), $0, &count) }
        }
        return r == KERN_SUCCESS ? info.task_interrupt_wakeups + info.task_platform_idle_wakeups : 0
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
#endif
