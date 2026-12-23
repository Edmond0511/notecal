extension DayKeys {
    private static let todayPlaceholders = [
        "What did you eat today?", "What's on your plate?", "What have you had today?", "What's on the menu today?",
    ]
    private static let pastPlaceholders = [
        "What did you eat this day?", "What was on your plate?", "What did you have this day?", "Remember what you ate?",
    ]
    private static let futurePlaceholders = [
        "What will you eat this day?", "What's on the menu?", "What are you planning to eat?", "Any meals planned?",
    ]

    /// Picked by date, so a day keeps its line when you swipe away and back.
    public static func placeholder(for key: DayKey, today: DayKey) -> String {
        let options = key == today ? todayPlaceholders : key < today ? pastPlaceholders : futurePlaceholders
        return options[abs(days(from: "20000101", to: key) ?? 0) % options.count]
    }
}
