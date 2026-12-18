import Foundation

public enum ProProductID {
    public static let yearly = "notecal_pro_yearly_3999"
    public static let monthly = "notecal_pro_monthly_999"
    public static let lifetime = "notecal_pro_lifetime_7999"
}

/// The active `pro` entitlement. An inactive one is represented as nil.
public struct ProEntitlement: Equatable, Sendable {
    public var expirationDate: Date?
    public var isFamilyShared = false
}

public enum ProRules {
    public static let entitlementID = "pro"

    public enum RefreshSchedule: Equatable, Sendable {
        case skip, now, later(delay: TimeInterval)
    }

    public static func isPro(entitlement: ProEntitlement?, now: Date) -> Bool {
        // Family sharing sends no RevenueCat webhook, so the server would reject these users anyway.
        guard let entitlement, !entitlement.isFamilyShared else { return false }
        // RevenueCat can keep an expired entitlement active until its cache refreshes.
        return entitlement.expirationDate.map { $0 > now } ?? true
    }

    public static func refreshSchedule(expiration: Date?, now: Date) -> RefreshSchedule {
        guard let expiration else { return .skip }
        // The buffer avoids racing the server at the moment of expiry.
        let delay = expiration.timeIntervalSince(now) + 5
        if delay <= 0 { return .now }
        return delay > 7 * 24 * 60 * 60 ? .skip : .later(delay: delay)
    }
}
