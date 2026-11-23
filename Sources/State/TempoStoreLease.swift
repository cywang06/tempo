import Foundation
import Darwin

/// Lifetime ownership across current-version host processes. Never used by the widget extension.
final class TempoStoreLease {
    private let descriptor: Int32
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let candidate = open(directory.appendingPathComponent(".app-owner.lock").path, O_CREAT | O_RDWR, 0o600)
        guard candidate >= 0 else { throw StorageErrorForWidgetCommand.unavailable }
        guard flock(candidate, LOCK_EX | LOCK_NB) == 0 else {
            close(candidate); throw StorageErrorForWidgetCommand.anotherOwner
        }
        descriptor = candidate
    }
    deinit { close(descriptor) }
}
