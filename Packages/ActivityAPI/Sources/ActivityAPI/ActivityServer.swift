import Darwin
import Foundation
import IslandCore
import os

/// Zenith's local Activity API: a Unix socket that scripts, CLIs and Claude Code hooks write
/// JSON lines to (ActivityMessage). Only this user can connect: the socket lives in a 0700
/// folder in Application Support and is itself 0600. Nothing listens on the network.
///
/// Cost: one listening socket; a dispatch source wakes only when something connects.
@MainActor
public final class ActivityServer {
    public static var socketURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Zenith", isDirectory: true)
            .appendingPathComponent("zenith.sock")
    }

    private weak var sink: ActivitySink?
    public let claude: ClaudeSessions
    /// Gradle builds from Zenith's init script (handled by the app's build provider).
    public var onBuild: ((GradleBuildEvent) -> Void)?
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var expiries: [String: Task<Void, Never>] = [:]
    private let log = Logger(subsystem: "dev.debz.zenith", category: "api")
    public private(set) var isRunning = false

    public init(sink: ActivitySink) {
        self.sink = sink
        claude = ClaudeSessions(sink: sink)
    }

    public func start() {
        guard !isRunning else { return }
        let url = Self.socketURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir.path, 0o700)
        unlink(url.path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { log.error("api: socket failed"); return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = url.path
        guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); log.error("api: path too long"); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: path.utf8)
            buf[path.utf8.count] = 0
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            log.error("api: bind/listen failed \(errno)")
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        listenFD = fd
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.acceptAll() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        acceptSource = src
        isRunning = true
        log.notice("api: listening")
    }

    public func stop() {
        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1
        unlink(Self.socketURL.path)
        expiries.values.forEach { $0.cancel() }
        expiries.removeAll()
        claude.stop()
        isRunning = false
    }

    private func acceptAll() {
        while true {
            let c = accept(listenFD, nil, nil)
            guard c >= 0 else { return }
            // Same user only (the folder is 0700 already; belt and braces).
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); continue }
            read(from: c)
        }
    }

    /// Reads one client off the main thread (a slow writer can't stall the island), then handles
    /// its lines on the main actor. Messages are small; reading stops at 64 KB.
    private func read(from fd: Int32) {
        // Accepted sockets inherit the listener's O_NONBLOCK on macOS: without clearing it, a client
        // that connects and then writes a moment later (a JVM, a slow script) read as empty and
        // got hung up on. Blocking reads, bounded by the 2 s timeout below, wait for it.
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        DispatchQueue.global(qos: .utility).async {
            var data = Data()
            var buf = [UInt8](repeating: 0, count: 8192)
            // A message ends at a newline: close as soon as a write ends in one, so clients like
            // `nc -U` (which wait for the other side to hang up) return at once.
            while data.count < 65_536 {
                let n = Darwin.read(fd, &buf, buf.count)
                if n <= 0 { break }
                data.append(buf, count: n)
                if data.last == UInt8(ascii: "\n") { break }
            }
            close(fd)
            let lines = data.split(separator: UInt8(ascii: "\n")).map { Data($0) }
            Task { @MainActor [weak self] in lines.forEach { self?.handle($0) } }
        }
    }

    public func handle(_ line: Data) {
        let message: ActivityMessage
        do { message = try ActivityMessage.parse(line) } catch {
            log.error("api: bad message (\(String(describing: error), privacy: .public))")
            return
        }
        switch message {
        case .upsert(let a, let ttl):
            sink?.upsert(a)
            expiries[a.id]?.cancel()
            if let ttl {
                expiries[a.id] = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(ttl))
                    guard !Task.isCancelled else { return }
                    self?.sink?.end(a.id)
                    self?.expiries[a.id] = nil
                }
            }
        case .peek(let a, let seconds):
            sink?.peek(a, duration: .milliseconds(Int(seconds * 1000)))
        case .end(let id):
            expiries.removeValue(forKey: id)?.cancel()
            sink?.end(id)
        case .claude(let e):
            claude.handle(e)
        case .build(let e):
            onBuild?(e)
        }
    }
}
