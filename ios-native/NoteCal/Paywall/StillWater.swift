import SwiftUI

/// One frame of the goal setup's endless dot sea: rings rolling in from the left edge, fading toward the horizon.
struct StillWater: View {
    private static let phase = 2.04, amplitude = 28.0, strength = 0.56
    private static let turn = (cos: cos(0.12), sin: sin(0.12))
    private static let pitch = (cos: cos(0.72), sin: sin(0.72))

    private struct Dot {
        let frame: CGRect
        let depth: Double
        let opacity: Double
    }

    var body: some View {
        Canvas { context, size in
            for dot in dots(in: size) {
                context.opacity = dot.opacity
                context.fill(Path(ellipseIn: dot.frame), with: .color(Color(.systemGray2).mix(with: .primary, by: dot.depth, in: .device)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func dots(in size: CGSize) -> [Dot] {
        var dots: [Dot] = []
        let scale: Double = min(max(size.width / 402, 1), 2), halfWidth: Double = size.width / scale / 2
        var z = -470.0
        while z < 1500 {
            let spread: Double = 1 + (z < 0 ? 0.7 : 1) * z / 640
            let reach: Double = halfWidth * spread + abs(z) * 0.24 + 95
            let columns = Int(reach / 21) + 1
            for column in -columns...columns {
                let thinning = Self.thinning(column: column, z: z)
                guard thinning > 0.02 else { continue }
                if let dot = Self.dot(x: Double(column) * 21, z: z, thinning: thinning, scale: scale, in: size) { dots.append(dot) }
            }
            z += 17 * (1 + max(z, 0) / 380)
        }
        return dots
    }

    /// Far away, most columns melt out so the horizon never gets crowded.
    private static func thinning(column: Int, z: Double) -> Double {
        if !column.isMultiple(of: 2) { return 1 - ease(z, from: 200, to: 460) }
        return column.isMultiple(of: 4) ? 1 : 1 - ease(z, from: 760, to: 1100)
    }

    private static func dot(x: Double, z: Double, thinning: Double, scale: Double, in size: CGSize) -> Dot? {
        let distance = hypot(x + 330, z * 1.15)
        let wave = sin(distance * 0.036 - phase * 1.25) * min(max(1.15 - distance / 1300, 0.5), 1)
        let crest = ease(wave, from: -0.55, to: 0.95)
        let sweep = (x + z * 0.35 - 3.8) / 150, light = 0.8 * exp(-sweep * sweep)

        let across = x * turn.cos + z * turn.sin, away = z * turn.cos - x * turn.sin, height = wave * amplitude
        let depth: Double = away * pitch.cos - height * pitch.sin, rise: Double = height * pitch.cos + away * pitch.sin
        guard depth > -600 else { return nil }
        let near: Double = 640 / (640 + depth), above: Double = 120 + rise * near
        let spot = CGPoint(x: size.width / 2 + across * near * scale, y: size.height - above * scale)
        guard CGRect(origin: .zero, size: size).insetBy(dx: -6, dy: -6).contains(spot) else { return nil }

        let fade: Double = (1 - 0.38 * ease(above, from: 180, to: 440)) * ease(above, from: 0, to: 150)
        let far: Double = exp(-pow(max(z, 0) / 1700, 1.6))
        let glow: Double = 0.1 + (0.6 + light * 0.34) * crest
        let opacity: Double = glow * far * thinning * fade * strength
        guard opacity > 0.015 else { return nil }

        let closeness = min(max((260 - depth) / 420, 0), 1)
        let nearness: Double = min(max(640 / (640 + z * 0.85), 0.3), 1.55)
        let growth: Double = pow(nearness, 0.8) * (1 + light * 0.2)
        let radius: Double = 2.5 * (0.58 + 0.46 * closeness) * growth * scale
        return Dot(frame: CGRect(origin: spot, size: .zero).insetBy(dx: -radius, dy: -radius), depth: closeness, opacity: opacity)
    }

    private static func ease(_ value: Double, from start: Double, to end: Double) -> Double {
        let progress = min(max((value - start) / (end - start), 0), 1)
        return progress * progress * (3 - 2 * progress)
    }
}

#Preview {
    StillWater().frame(height: 420)
}
