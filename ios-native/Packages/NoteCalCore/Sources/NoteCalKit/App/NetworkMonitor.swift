import Foundation
import Network

public protocol NetworkMonitoring: Sendable {
    /// Yields the current state first, then every change.
    var isOnline: AsyncStream<Bool> { get }
}

public struct SystemNetworkMonitor: NetworkMonitoring {
    public init() {}

    public var isOnline: AsyncStream<Bool> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "notecal.network"))
        }
    }
}
