import Foundation

public enum DailyTotals {
    /// Sums `ok` entries for the day. kcal comes from `inlineKcal`, not item macros, matching RN.
    public static func compute(for date: DayKey, entries: [Entry]) -> Macros {
        var totals = Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, fiber: 0, sugar: 0, sodium: 0, potassium: 0, water: 0)
        for entry in entries where entry.date == date && entry.status == .ok {
            totals.kcal += entry.inlineKcal ?? 0
            for item in entry.items.map(\.macros) {
                totals.protein += item.protein
                totals.fat += item.fat
                totals.carbs += item.carbs
                totals.fiber! += item.fiber ?? 0
                totals.sugar! += item.sugar ?? 0
                totals.sodium! += item.sodium ?? 0
                totals.potassium! += item.potassium ?? 0
                totals.water! += item.water ?? 0
            }
        }
        return totals
    }
}
