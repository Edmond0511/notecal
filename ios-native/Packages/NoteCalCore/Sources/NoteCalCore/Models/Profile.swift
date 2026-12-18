public struct UserProfile: Codable, Equatable, Sendable {
    public var firstName: String
    public var lastName: String

    public init(firstName: String, lastName: String) { (self.firstName, self.lastName) = (firstName, lastName) }
}
