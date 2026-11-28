import AppKit
import IslandCore
import Observation
import SwiftUI

/// Engine (b): a SwiftUI `Shape` whose four spec numbers are `animatableData`. SwiftUI drives the
/// spring itself and calls `path(in:)` every frame, in our process. Velocity is preserved on
/// retarget for free, which is the main thing this engine buys us.
@MainActor
final class SwiftUIMorphEngine: MorphEngine {
    let kind = MorphEngineKind.swiftUI
    let view: NSView
    private let model = MorphModel()
    private var hasAppliedOnce = false

    init(size: CGSize) {
        let hosting = PassiveHostingView(rootView: IslandMorphView(model: model, size: size))
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.sizingOptions = [] // fixed size: never feed layout back into the window
        view = hosting
    }

    var showsOutline: Bool {
        get { model.outline }
        set { model.outline = newValue }
    }

    func morph(to spec: IslandShapeSpec, motion: MorphMotion) {
        guard hasAppliedOnce else {
            hasAppliedOnce = true
            model.spec = spec
            return
        }
        switch motion {
        case .none:
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { model.spec = spec }
        case .spring(let token):
            withAnimation(.spring(response: token.response, dampingFraction: token.dampingRatio)) { model.spec = spec }
        case .reduced:
            withAnimation(.easeOut(duration: 0.15)) { model.spec = spec }
        }
    }
}

@MainActor
@Observable
final class MorphModel {
    var spec = IslandShapeSpec(bodyWidth: 0, height: 0, cornerRadius: 0, shoulderRadius: 0)
    var outline = false
}

struct IslandMorphView: View {
    let model: MorphModel
    let size: CGSize

    var body: some View {
        let shape = IslandSwiftUIShape(spec: model.spec)
        ZStack {
            shape.fill(Color.black)
            if model.outline {
                shape.stroke(Color.red, lineWidth: 1)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// The island silhouette as an animatable SwiftUI shape. Same path builder as the CA engine.
struct IslandSwiftUIShape: Shape {
    var spec: IslandShapeSpec

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(spec.bodyWidth, spec.height),
                AnimatablePair(spec.cornerRadius, spec.shoulderRadius)
            )
        }
        set {
            spec = IslandShapeSpec(
                bodyWidth: newValue.first.first,
                height: newValue.first.second,
                cornerRadius: newValue.second.first,
                shoulderRadius: newValue.second.second
            )
        }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        Path(IslandPathBuilder.path(for: spec, centerX: rect.midX))
    }
}

/// Hosting view that never takes part in hit-testing; the stage view owns input.
private final class PassiveHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
