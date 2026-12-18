import Foundation

public struct WeightEntry: Codable, Equatable, Sendable {
    /// Local only: weight sync drops `source` and `healthSampleId`.
    public enum Source: String, Codable, Sendable { case manual, health }

    public var id: String
    public var date: DayKey
    public var weightKg: Double
    public var note: String?
    /// Legacy single photo, migrated to `photoUris`.
    public var photoUri: String?
    public var photoUris: [String]?
    /// An ISO string in RN; NoteCalJSON writes the same wire value.
    public var createdAt: Date
    public var source: Source?
    public var healthSampleId: String?

    public init(id: String, date: DayKey, weightKg: Double, note: String? = nil, photoUri: String? = nil, photoUris: [String]? = nil,
                createdAt: Date, source: Source? = nil, healthSampleId: String? = nil) {
        (self.id, self.date, self.weightKg, self.note, self.photoUri) = (id, date, weightKg, note, photoUri)
        (self.photoUris, self.createdAt, self.source, self.healthSampleId) = (photoUris, createdAt, source, healthSampleId)
    }
}
