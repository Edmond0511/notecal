/// Where a calculation page puts its number, words and picture, in points from the top of the dot area.
public struct DotStage: Equatable, Sendable {
    public let width: Double, height: Double
    public let wordsTop: Double
    let numberMiddle: Double, numberScale: Double
    let pictureTop: Double, pictureScale: Double

    /// The empty bar above the page has room for dots.
    static let top = -44.0
    static let numberHeight = 120.0
    private static let smallestPicture = 150.0

    public init(width: Double = 402, height: Double = 772, wordsHeight: Double = 71, isReading: Bool = false) {
        (self.width, self.height) = (width, height)
        let scale = max(min(width / 402, (height - Self.top) / 816, 1.6), 0.1)
        pictureScale = scale
        if isReading {
            wordsTop = Self.top + 30 * scale
            pictureTop = wordsTop + wordsHeight + 90 * scale
            (numberMiddle, numberScale) = (0, scale)
        } else {
            let gaps = 66 * scale, room = height - Self.top - gaps - wordsHeight
            // The picture shrinks first, then the number.
            numberScale = max(min(scale, (room - Self.smallestPicture) / Self.numberHeight), scale / 2)
            numberMiddle = Self.top + 26 * scale + Self.numberHeight * numberScale / 2
            wordsTop = numberMiddle + Self.numberHeight * numberScale / 2 + 16 * scale
            pictureTop = wordsTop + wordsHeight + 24 * scale
        }
    }

    /// Points for one unit of `DotLayout`, the same as other shapes get in this area.
    public var unit: Double { min(width / 402, height / 420) }
}
