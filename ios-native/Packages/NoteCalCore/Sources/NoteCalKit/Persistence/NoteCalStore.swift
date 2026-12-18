import Foundation
import SwiftData

public enum NoteCalStore {
    /// Core Data can crash when several containers for the same models open at once, as parallel tests do.
    private static let lock = NSLock()

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        try makeContainer(ModelConfiguration(isStoredInMemoryOnly: inMemory))
    }

    static func makeContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try lock.withLock {
            try ModelContainer(for: FoodEntryRecord.self, DocumentRecord.self, SavedEntryRecord.self, CustomMealRecord.self,
                               WeightEntryRecord.self, GoalsRecord.self, configurations: configuration)
        }
    }
}
