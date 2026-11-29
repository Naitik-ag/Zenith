#if DEBUG
import AppKit
import Intents

/// Research aid (`-ZenithFocusProbe YES`): asks for Focus status access, then logs every
/// distributed notification and the Focus status to /tmp/zenith-focus-probe.log, so we can find a
/// change signal that doesn't need polling.
@MainActor
final class FocusProbe {
    static let shared = FocusProbe()
    private let url = URL(fileURLWithPath: "/tmp/zenith-focus-probe.log")
    private var observers: [NSObjectProtocol] = []

    func start() {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        write("start auth=\(INFocusStatusCenter.default.authorizationStatus.rawValue)")
        INFocusStatusCenter.default.requestAuthorization { status in
            Task { @MainActor in self.write("auth result=\(status.rawValue) focused=\(String(describing: INFocusStatusCenter.default.focusStatus.isFocused))") }
        }
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: nil, object: nil, queue: .main) { n in
            let line = "DN \(n.name.rawValue) object=\(n.object.map { "\($0)" } ?? "-")"
            MainActor.assumeIsolated {
                self.write("\(line) focused=\(String(describing: INFocusStatusCenter.default.focusStatus.isFocused))")
            }
        })
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { n in
                let line = "WS \(n.name.rawValue)"
                MainActor.assumeIsolated { self.write("\(line) focused=\(String(describing: INFocusStatusCenter.default.focusStatus.isFocused))") }
            })
        }
    }

    private func write(_ line: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        h.seekToEndOfFile()
        h.write(Data("\(stamp) \(line)\n".utf8))
        try? h.close()
    }
}
#endif
