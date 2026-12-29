import Foundation

/// Finds words around a food that say only that it was eaten, such as "for lunch i had like".
enum FillerWords {
    private static let meal = #"(?:breakfast|brunch|lunch|dinner|supper|dessert|(?:an? |my )?snack)"#
    private static let forMeal = #"(?:for|as) \#(meal)"#
    private static let time = #"(?:today|yesterday|tonight|earlier|this (?:morning|afternoon|evening)|last night)"#
    private static let lead = #"(?:(?:so|ok|okay|well|yeah|um+|uh+|and|then|i think|\#(time)|\#(forMeal))[,:]? )*"#
    private static let adverbs = "(?:(?:just|also|only|already|then|probably) )*"
    private static let verb = "(?:(?:have |had )?(?:had|eaten|drunk)|have|ate|drank|having|eating|drinking|got|grabbed)"
    /// Without "i" only clear verbs count, because "drinking yogurt" is a food.
    private static let eating = "(?:(?:i|we|i['’]?ve|we['’]?ve|i['’]?m|we['’]?re) \(adverbs)\(verb)|\(adverbs)(?:had|ate|drank))[,:]? "
    /// A meal alone needs "for", "was" or a colon, because "breakfast burrito" is a food.
    private static let mealOnly = #"(?:\#(forMeal)[,:]? |(?:my )?\#(meal)(?: was |: ?))"#
    private static let hedges = #"(?:(?:like|um+|uh+|\#(forMeal))[,:]? )*"#
    /// "a few" and "a half" are amounts, so they stay.
    private static let article = "(?:an? (?!few|couple|bit|little|lot|half|quarter|third|dozen)|some |the |my )?"
    private static let pattern = "\(lead)(?:\(eating)|\(mealOnly))\(hedges)\(article)".replacingOccurrences(of: " ", with: #"\s+"#)
    /// "i had no lunch" and "i had to skip" would lose their meaning.
    private static let negation = #"(?:no|not|nothing|none|never|to)\b"#

    /// The food and its amount as typed, or nil when the text does not start with filler.
    static func removed(from text: String) -> String? {
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive, .anchored]
        guard let filler = text.range(of: pattern, options: options) else { return nil }
        let food = text[filler.upperBound...]
        guard let first = food.first, food.range(of: negation, options: options) == nil else { return nil }
        return first.uppercased() + food.dropFirst()
    }
}
