import Foundation
import Testing
@testable import NoteCalKit

struct SubscriptionProRulesTests {
    private static let now = Date(timeIntervalSince1970: 1_000_000)
    private static let week: TimeInterval = 7 * 24 * 60 * 60

    @Test(arguments: [
        (nil, false),
        (ProEntitlement(), true),
        (ProEntitlement(expirationDate: now + 1), true),
        (ProEntitlement(expirationDate: now), false),
        (ProEntitlement(expirationDate: now - 1), false),
        (ProEntitlement(isFamilyShared: true), false),
        (ProEntitlement(expirationDate: now + 1, isFamilyShared: true), false),
    ] as [(ProEntitlement?, Bool)])
    func isPro(entitlement: ProEntitlement?, expected: Bool) {
        #expect(ProRules.isPro(entitlement: entitlement, now: Self.now) == expected)
    }

    @Test(arguments: [
        (nil, .skip), (-6, .now), (-5, .now), (-4, .later(delay: 1)), (60, .later(delay: 65)),
        (week - 5, .later(delay: week)), (week - 4, .skip),
    ] as [(TimeInterval?, ProRules.RefreshSchedule)])
    func refreshSchedule(offset: TimeInterval?, expected: ProRules.RefreshSchedule) {
        #expect(ProRules.refreshSchedule(expiration: offset.map { Self.now + $0 }, now: Self.now) == expected)
    }
}
