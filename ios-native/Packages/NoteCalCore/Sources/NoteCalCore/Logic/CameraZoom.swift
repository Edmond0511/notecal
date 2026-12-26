import Foundation

/// Zoom as the person reads it, where 1 is the main lens.
public struct CameraZoom: Equatable, Sendable {
    /// Beyond this, food gets too blurry to recognize.
    private static let limit = 10.0
    /// In seconds.
    public static let glideDuration = 0.4

    public let range: ClosedRange<Double>
    /// The steps to offer as buttons: every lens, plus 2×.
    public let steps: [Double]

    /// `lenses` are the zooms at which the camera switches to another lens.
    public init(range: ClosedRange<Double>, lenses: [Double]) {
        let upper = min(range.upperBound, max(Self.limit, range.lowerBound))
        self.range = range.lowerBound...upper
        let all = Set([range.lowerBound, 1, 2] + lenses).filter { $0 >= range.lowerBound && $0 <= upper }
        steps = all.sorted()
    }

    public func clamped(_ zoom: Double) -> Double { min(max(zoom, range.lowerBound), range.upperBound) }

    /// The button that shows the current zoom.
    public func step(for zoom: Double) -> Double { steps.last { $0 <= zoom + 0.05 } ?? range.lowerBound }

    /// How many times the zoom doubles per second, so that every glide takes the same time.
    public static func glideRate(from start: Double, to end: Double) -> Double { abs(log2(end / start)) / glideDuration }

    /// "0.5×", "1×" or "1.4×".
    public static func text(_ zoom: Double) -> String { NumberFormat.jsString(NumberFormat.jsRound(zoom * 10) / 10) + "×" }
}
