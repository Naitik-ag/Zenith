import AppKit
import ServiceManagement
import SwiftUI

/// First-run window: "Move Zenith to Applications" when Zenith was opened from its disk image
/// (or Downloads), then a short welcome: how to open the island, Open at Login, and the optional
/// Accessibility grant. On Done the window flies up into the notch as the island says hello.
@MainActor
final class WelcomeController: NSObject, NSWindowDelegate {
    enum Step { case move, welcome }

    private var window: NSWindow?
    private var model: WelcomeModel?
    var accessibilityGranted: () -> Bool = { false }
    var requestAccessibility: () -> Void = {}
    /// Accessibility was granted from this window: turn the volume/brightness HUD on.
    var onAccessibilityGranted: () -> Void = {}
    /// Done: the island says hello at the notch.
    var onFinish: () -> Void = {}

    static let shownKey = "welcomeShown"

    /// Shows the right step for how Zenith was launched, or nothing.
    func showIfNeeded() {
        let d = UserDefaults.standard
        if Installer.shouldOfferMove { show(.move); return }
        if d.bool(forKey: "ZenithShowWelcome") || (!d.bool(forKey: Self.shownKey) && Installer.isInApplications) { show(.welcome) }
    }

    func show(_ step: Step) {
        let model = WelcomeModel(step: step)
        model.accessibilityGranted = accessibilityGranted
        model.requestAccessibility = requestAccessibility
        model.onAccessibilityGranted = onAccessibilityGranted
        model.finish = { [weak self] in self?.finish() }
        model.resize = { [weak self] in self?.fitToContent() }
        self.model = model
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 480),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.title = "Welcome to Zenith"
        w.delegate = self
        w.contentView = NSHostingView(rootView: WelcomeView(model: model))
        window = w
        fitToContent()
        w.center()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    /// The window follows its content (the two steps differ in height), keeping its top edge.
    private func fitToContent() {
        guard let w = window, let host = w.contentView else { return }
        let size = host.fittingSize
        var frame = w.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: w.frame.minX, y: w.frame.maxY - frame.height)
        w.setFrame(frame, display: true, animate: w.isVisible)
    }

    /// The red close button counts as Done on the welcome step (Open at Login still applies),
    /// and as Not Now on the move step.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let model else { return true }
        if model.step == .welcome { model.done() } else { model.notNow() }
        return false
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.shownKey)
        guard let w = window else { return }
        window = nil
        model = nil
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // The window becomes the island: it shrinks up into the notch as the island peeks.
        let screen = w.screen ?? NSScreen.main
        let top = screen.map { NSPoint(x: $0.frame.midX, y: $0.frame.maxY) } ?? NSPoint(x: w.frame.midX, y: w.frame.maxY)
        let target = NSRect(x: top.x - w.frame.width * 0.1, y: top.y - w.frame.height * 0.2, width: w.frame.width * 0.2, height: w.frame.height * 0.2)
        onFinish()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduce ? 0.2 : 0.45
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.18, 1)
            if !reduce { w.animator().setFrame(target, display: true) }
            w.animator().alphaValue = 0
        }, completionHandler: {
            w.orderOut(nil)
        })
    }
}

@MainActor @Observable
final class WelcomeModel {
    var step: WelcomeController.Step
    var openAtLogin = true
    var moving = false
    var error: String?
    var hasAccessibility = false
    var accessibilityRequested = false
    var loginNeedsApproval = false
    var accessibilityGranted: () -> Bool = { false }
    var requestAccessibility: () -> Void = {}
    var onAccessibilityGranted: () -> Void = {}
    var finish: () -> Void = {}
    var resize: () -> Void = {}

    /// The screen has a camera housing (else the island floats at the top centre).
    let hasNotch = (NSScreen.main?.safeAreaInsets.top ?? 0) > 0

    init(step: WelcomeController.Step) { self.step = step }

    func move() {
        guard !moving else { return }
        moving = true
        error = nil
        let source = Installer.originalURL
        let destination = Installer.destination
        Task {
            let started = ContinuousClock.now
            await Installer.quitOtherInstances()
            let result = await Task.detached { Result { try Installer.install(from: source, to: destination) } }.value
            // Long enough to read "Moving…", never a flash.
            try? await Task.sleep(until: started + .milliseconds(450))
            switch result {
            case .success: Installer.relaunch(destination)
            case .failure(let e):
                moving = false
                error = e.localizedDescription
                resize()
            }
        }
    }

    /// Running from the disk image is still a first run: carry on to the welcome.
    func notNow() {
        step = .welcome
        DispatchQueue.main.async { self.resize() }
    }

    func refreshAccessibility() {
        let granted = accessibilityGranted()
        if granted, !hasAccessibility, accessibilityRequested { onAccessibilityGranted() }
        hasAccessibility = granted
    }

    func done() {
        let service = SMAppService.mainApp
        if openAtLogin, service.status != .enabled, !loginNeedsApproval {
            try? service.register()
            if service.status == .requiresApproval {
                loginNeedsApproval = true
                DispatchQueue.main.async { self.resize() }
                return
            }
        }
        if !openAtLogin, service.status == .enabled { try? service.unregister() }
        finish()
    }
}

/// One spacing rhythm for both steps.
private enum Space {
    static let text: CGFloat = 40      // side inset for text and buttons
    static let card: CGFloat = 28      // side inset for the card
    static let titleGap: CGFloat = 8
    static let section: CGFloat = 24
    static let bottom: CGFloat = 28
}

struct WelcomeView: View {
    @Bindable var model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
                .opacity(appeared ? 1 : 0)
                .padding(.top, 44)
                .accessibilityHidden(true)

            Group {
                switch model.step {
                case .move: moveStep
                case .welcome: welcomeStep
                }
            }
            .transition(.opacity)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .background(VisualEffect().ignoresSafeArea())
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: model.step)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.25)) { appeared = true }
            model.refreshAccessibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccessibility()
        }
    }

    private func title(_ s: String) -> some View {
        Text(s).font(.title2.weight(.semibold)).padding(.top, 20)
    }

    private func body(_ s: String) -> some View {
        Text(s)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.text)
            .padding(.top, Space.titleGap)
    }

    // MARK: Move

    private var moveStep: some View {
        VStack(spacing: 0) {
            title("Move Zenith to Applications")
            body("Zenith is running from \(Installer.sourceDescription). Move it to Applications so it opens at login and stays after you eject.")

            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.text)
                    .padding(.top, 14)
            }

            VStack(spacing: 10) {
                Button {
                    model.move()
                } label: {
                    HStack(spacing: 8) {
                        if model.moving { ProgressView().controlSize(.small) }
                        Text(model.moving ? "Moving…" : "Move to Applications")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.moving)

                Button("Not Now") { model.notNow() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.moving)
                    .padding(.vertical, 4)
            }
            .padding(.horizontal, Space.text)
            .padding(.top, Space.section)
            .padding(.bottom, Space.bottom - 4)
        }
    }

    // MARK: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 0) {
            title(model.hasNotch ? "Zenith is in your notch" : "Zenith is at the top of your screen")
            body("It shows what's happening beside the camera and opens when you need it.")

            VStack(spacing: 0) {
                WelcomeRow(symbol: "cursorarrow.motionlines", color: .blue,
                           title: model.hasNotch ? "Rest the pointer on the notch" : "Rest the pointer at the top centre",
                           subtitle: "The island opens. Swipe sideways to switch pages; right-click for timers.") { EmptyView() }
                Divider().padding(.leading, 52)
                WelcomeRow(symbol: "power", color: .green, title: "Open at login", subtitle: "Zenith starts with your Mac.",
                           accessoryCarriesLabel: true) {
                    Toggle("Open at login", isOn: $model.openAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("Open at login")
                        .accessibilityHint("Zenith starts with your Mac.")
                }
                Divider().padding(.leading, 52)
                WelcomeRow(symbol: "speaker.wave.2.fill", color: .purple, title: "Volume and brightness in the island",
                           subtitle: "Optional. Needs Accessibility to replace the system pop-ups.") {
                    Group {
                        if model.hasAccessibility {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.title3)
                                .accessibilityLabel("Accessibility allowed")
                        } else {
                            Button("Allow…") {
                                model.accessibilityRequested = true
                                model.requestAccessibility()
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.8)))
                }
                .animation(reduceMotion ? .linear(duration: 0.15) : .spring(duration: 0.3, bounce: 0.3), value: model.hasAccessibility)
            }
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, Space.card)
            .padding(.top, Space.section)

            if model.loginNeedsApproval {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    Text("Allow Zenith in Login Items to open it at login.").font(.callout)
                    Spacer(minLength: 4)
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        .controlSize(.small)
                }
                .padding(.horizontal, Space.card + 4)
                .padding(.top, 12)
            }

            Button {
                model.done()
            } label: {
                Text("Done").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.horizontal, Space.text)
            .padding(.top, Space.section)
            .padding(.bottom, Space.bottom)
        }
        .onExitCommand { model.done() }
    }
}

private struct WelcomeRow<Accessory: View>: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String
    /// The accessory (a switch) already reads the title and subtitle to VoiceOver.
    var accessoryCarriesLabel = false
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityHidden(accessoryCarriesLabel)
            Spacer(minLength: 8)
            accessory()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
