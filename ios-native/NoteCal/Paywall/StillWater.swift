import SwiftUI

/// The water of the goal setup's "Reading your answers", held still. Flat when `isRippling` is false.
struct StillWater: View {
    let isRippling: Bool
    /// How far the canvas reaches above the gap it fills, where only a trace of the rings shows.
    let overhang: Double

    private static let shades = 12, fades = 8
    private static let pitch = (cos: cos(1.02), sin: sin(1.02))
    private static let turn = (cos: cos(0.42), sin: sin(0.42))
    private static let center = SIMD2(30.0, -10.0)
    /// Rings from one spot, oldest and widest last. Older ones are made stronger so they still show.
    private static let rings: [(age: Double, strength: Double)] = [(0.8, 0.8), (1.8, 1.7), (2.8, 3), (3.8, 5), (4.8, 8)]
    private static let far = Color(light: Color(.systemGray2), dark: Color(.systemGray4))

    var body: some View {
        Canvas { context, size in
            for (index, path) in paths(in: size).enumerated() where !path.isEmpty {
                let depth = Double(index / Self.fades) / Double(Self.shades - 1)
                context.opacity = Double(index % Self.fades + 1) / Double(Self.fades)
                context.fill(path, with: .color(Self.far.mix(with: .primary, by: depth, in: .device)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func paths(in size: CGSize) -> [Path] {
        var paths = Array(repeating: Path(), count: Self.shades * Self.fades)
        let scale = min(max(size.width / 402, 1), 2), spacing = 17.0, reach = Int(1300 / spacing)
        let middle = SIMD2(size.width / 2, overhang + (size.height - overhang) * 0.42)
        for column in -reach...reach {
            for row in -reach...reach {
                let a = Double(column) * spacing, b = Double(row) * spacing
                let spot = SIMD2(a * Self.turn.cos - b * Self.turn.sin, a * Self.turn.sin + b * Self.turn.cos)
                // Nearer than this, the dots would pass behind the eye.
                guard spot.y > -560 else { continue }
                let height = isRippling ? Self.height(at: spot) : 0
                let z = spot.y * Self.pitch.cos - height * Self.pitch.sin, near = 640 / (640 + z)
                let x = middle.x + spot.x * near * scale
                let y = middle.y - (height * Self.pitch.cos + spot.y * Self.pitch.sin) * near * scale
                guard x > -6, x < size.width + 6, y > -6, y < size.height + 6 else { continue }
                let fade = fade(at: y, bottom: size.height)
                guard fade > 0.04 else { continue }
                // Crests are dark and large, hollows pale and small.
                let depth = min(max(0.36 - z / 900 + height / 23 * 0.62, 0), 1)
                let diameter = 7.2 * (0.58 + 0.46 * depth) * scale * (0.55 + 0.45 * fade) * min(max(near, 0.6), 1.15)
                let shade = Int((depth * Double(Self.shades - 1)).rounded()), step = max(Int((fade * Double(Self.fades)).rounded()), 1) - 1
                paths[shade * Self.fades + step].addEllipse(in: CGRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter))
            }
        }
        return paths
    }

    private func fade(at y: Double, bottom: Double) -> Double {
        (0.1 + 0.9 * Self.ease(y, from: overhang, to: overhang + 40)) * (1 - Self.ease(y, from: bottom - 68, to: bottom))
    }

    private static func ease(_ value: Double, from start: Double, to end: Double) -> Double {
        let progress = min(max((value - start) / (end - start), 0), 1)
        return progress * progress * (3 - 2 * progress)
    }

    /// The same wave as `DotScene.height`, with ages that never change.
    private static func height(at spot: SIMD2<Double>) -> Double {
        let distance = hypot(spot.x - center.x, spot.y - center.y)
        var height = 0.0
        for drop in rings {
            let behind = 125 * drop.age - distance, ring = (behind - 61.6) / 106.4
            let wave = cos((behind / 112 - 0.55) * 2 * .pi)
            let decay = exp(-ring * ring - drop.age * 0.85)
            height += drop.strength * 52 * wave * decay
        }
        return height
    }
}

#Preview {
    StillWater(isRippling: true, overhang: 200).frame(height: 450)
}
