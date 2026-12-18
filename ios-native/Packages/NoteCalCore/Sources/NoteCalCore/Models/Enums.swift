public typealias DayKey = String

public enum Sex: String, Codable, Sendable, CaseIterable { case male, female, other }
public enum ActivityLevel: String, Codable, Sendable, CaseIterable { case sedentary, light, moderate, active, extra_active }
public enum GoalType: String, Codable, Sendable, CaseIterable { case lose, maintain, gain }
/// Shared by protein and carb preference.
public enum MacroPreference: String, Codable, Sendable, CaseIterable { case low, standard, high }
public enum UnitSystem: String, Codable, Sendable { case metric, imperial }
public enum EntryMode: String, Codable, Sendable { case dash, freeform }
public enum EntryStatus: String, Codable, Sendable { case pending, ok, error }
