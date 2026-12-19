public enum BmiScale {
    public struct Zone: Sendable {
        public let range: ClosedRange<Double>
        public let label: String
    }

    public static let zones = [
        Zone(range: 10...18.5, label: "<18.5"), Zone(range: 18.5...25, label: "18.5–25"),
        Zone(range: 25...30, label: "25–30"), Zone(range: 30...45, label: "30+"),
    ]

    /// 0 to 1 along a bar on which every zone is equally wide.
    public static func position(_ bmi: Double) -> Double {
        let index = zones.firstIndex { bmi <= $0.range.upperBound } ?? zones.count - 1, range = zones[index].range
        let fraction = (bmi - range.lowerBound) / (range.upperBound - range.lowerBound)
        return (Double(index) + min(max(fraction, 0), 1)) / Double(zones.count)
    }
}
