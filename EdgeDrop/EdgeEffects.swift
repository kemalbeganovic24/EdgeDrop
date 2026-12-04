import SwiftUI

/// Usisavanje kartice u rub (Metal shader `edgeSuck`).
/// Animatable je, pa se `progress` glatko mijenja unutar withAnimation.
struct EdgeSuck: ViewModifier, Animatable {
    var progress: Double
    var direction: Double
    var size: CGSize

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.distortionEffect(
            ShaderLibrary.edgeSuck(.float2(size), .float(progress), .float(direction)),
            maxSampleOffset: .zero,
            isEnabled: progress > 0.001
        )
    }
}

/// Svjetleći sjaj na rubu (Metal shader `edgeGlow`).
/// `y` je udio visine (0 = vrh), `strength` 0...1.
struct EdgeGlow: View, Animatable {
    var side: EdgeSide
    var y: Double
    var strength: Double
    var baseline: Double = 0.3

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(y, strength) }
        set {
            y = newValue.first
            strength = newValue.second
        }
    }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: nil, paused: strength < 0.001 && baseline < 0.001)) { context in
                let time = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                Rectangle()
                    .fill(.white)
                    .colorEffect(ShaderLibrary.edgeGlow(
                        .float2(geo.size),
                        .float(y * Double(geo.size.height)),
                        .float(strength),
                        .float(baseline),
                        .float(side == .right ? Float(1) : Float(0)),
                        .float(time)
                    ))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Talas preko cijelog pogleda kad se `trigger` promijeni (Metal shader `ripple`).
struct RippleEffect<Trigger: Equatable>: ViewModifier {
    var origin: CGPoint
    var trigger: Trigger
    var duration: Double = 1.4

    func body(content: Content) -> some View {
        let origin = origin
        let duration = duration
        return content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, elapsed in
            view.modifier(RippleShader(origin: origin, elapsed: elapsed, duration: duration))
        } keyframes: { _ in
            MoveKeyframe(0.0)
            LinearKeyframe(duration, duration: duration)
        }
    }
}

private struct RippleShader: ViewModifier {
    var origin: CGPoint
    var elapsed: Double
    var duration: Double
    var amplitude: Double = 10
    var frequency: Double = 14
    var decay: Double = 4
    var speed: Double = 900

    func body(content: Content) -> some View {
        content.layerEffect(
            ShaderLibrary.ripple(
                .float2(origin),
                .float(elapsed),
                .float(amplitude),
                .float(frequency),
                .float(decay),
                .float(speed)
            ),
            maxSampleOffset: CGSize(width: amplitude, height: amplitude),
            isEnabled: elapsed > 0 && elapsed < duration
        )
    }
}
