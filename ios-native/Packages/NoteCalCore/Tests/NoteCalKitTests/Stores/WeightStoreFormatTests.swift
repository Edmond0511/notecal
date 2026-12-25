import NoteCalCore
import Testing
@testable import NoteCalKit

struct WeightStoreFormatTests {
    @Test func showsOneDecimalInTheUsersUnits() {
        #expect(WeightFormat.text(80.04, .metric) == "80" && WeightFormat.text(80.25, .metric) == "80.3")
        #expect(WeightFormat.text(80, .imperial) == "176.4")
        #expect(WeightFormat.unit(.metric) == "kg" && WeightFormat.unit(.imperial) == "lbs")
    }

    @Test func deltaComparesTheShownValues() {
        #expect(WeightFormat.delta(80.3, previous: 80, .metric) == "+0.3")
        #expect(WeightFormat.delta(79, previous: 80, .imperial) == "-2.2")
        #expect(WeightFormat.delta(80.01, previous: 80, .metric) == nil && WeightFormat.delta(80, previous: nil, .metric) == nil)
    }

    @Test(arguments: [
        (79.6, "20260105", "0.4 kg less than Jan 5"), (80.5, "20260114", "0.5 kg more than yesterday"),
        (80.01, "20260115", "Same as earlier today"),
    ])
    func comparesWithTheLastWeight(kg: Double, date: DayKey, expected: String) {
        let previous = WeightEntry(id: "1", date: date, weightKg: 80, createdAt: .distantPast)
        #expect(WeightFormat.comparison(kg, to: previous, .metric, today: "20260115") == expected)
        #expect(WeightFormat.comparison(kg, to: nil, .metric, today: "20260115") == "Your first weight")
    }

    @Test(arguments: [("80.5", "80.5"), ("80,5", "80.5"), ("8a0.5.1", "80.51"), (".", "."), ("٣", "")])
    func cleansTheInput(text: String, expected: String) {
        #expect(WeightFormat.cleanInput(text) == expected)
    }

    @Test func readsPositiveNumbersOnly() throws {
        #expect(WeightFormat.kg(from: "80.5", .metric) == 80.5)
        #expect(abs(try #require(WeightFormat.kg(from: "100", .imperial)) - 45.359237) < 1e-9)
        #expect(["", ".", "0", "0.0"].allSatisfy { WeightFormat.kg(from: $0, .metric) == nil })
    }

    @Test(arguments: [("20260115", "Today"), ("20260114", "Yesterday"), ("20260105", "Jan 5"), ("20240105", "Jan 5, 2024")])
    func labelsDates(date: DayKey, expected: String) {
        #expect(WeightFormat.dateLabel(date, today: "20260115") == expected)
    }
}
