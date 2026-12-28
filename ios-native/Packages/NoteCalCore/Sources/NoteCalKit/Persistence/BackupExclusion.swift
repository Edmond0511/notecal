import Foundation
import os

private let logger = Logger(subsystem: "NoteCal", category: "storage")

extension FileManager {
    /// Covers everything inside, including files added later.
    func createDirectoryExcludedFromBackup(at url: URL) throws {
        try createDirectory(at: url, withIntermediateDirectories: true)
        excludeFromBackup(url)
    }

    /// Only logs a failure, because it must not keep people from their data. The next launch tries again.
    func excludeFromBackup(_ url: URL) {
        var url = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        do { try url.setResourceValues(values) } catch {
            logger.error("Could not exclude a folder from backups: \(error.localizedDescription)")
        }
    }
}
