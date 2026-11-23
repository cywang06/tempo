import Foundation

/// Commands contain identities and preconditions, never a writable copy of the snapshot.
struct WidgetCommand: Codable, Equatable {
    enum Action: String, Codable { case complete, reopen, start, pause, resume, finish }
    let action: Action
    let target: String
    let expectedToken: String?
}

struct WidgetCommandStatus: Codable, Equatable {
    enum Phase: String, Codable { case pending, failed, refreshPending, rejected }
    var version = 1
    let command: WidgetCommand
    var phase: Phase
    let date: Date
    var message: String {
        switch phase {
        case .pending: return "Waiting for Tempo to confirm this change."
        case .failed: return "This change isn’t saved. Retry, or open Tempo to resolve it."
        case .rejected: return "Tempo couldn’t apply this action. Refresh to see the current state."
        case .refreshPending: return "Saved in Tempo. The widget still needs to refresh."
        }
    }
}

/// A nonauthoritative acknowledgement, not a queue or an independent Todo/timer store.
struct WidgetCommandJournal {
    static let filename = "tempo-widget-command.json"
    let directory: URL
    var file: URL { directory.appendingPathComponent(Self.filename) }
    func read() throws -> WidgetCommandStatus? {
        let bytes: Data
        do { bytes = try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
        let status = try JSONDecoder().decode(WidgetCommandStatus.self, from: bytes)
        guard status.version == 1 else { throw StorageErrorForWidgetCommand.unsupported }
        return status
    }
    func write(_ status: WidgetCommandStatus) throws {
        try JSONEncoder().encode(status).write(to: file, options: .atomic)
    }
    func clear() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { }
    }
}

enum StorageErrorForWidgetCommand: LocalizedError, Equatable {
    case unsupported, unavailable, stale, missing, busy, anotherOwner, executionTarget, emptySession
    var errorDescription: String? {
        switch self {
        case .unsupported: return "The widget acknowledgement needs a compatible Tempo version."
        case .unavailable: return "Tempo couldn’t save this change. Retry or open Tempo."
        case .stale: return "This control is out of date. Refresh the widget before trying again."
        case .missing: return "This item is no longer available in Tempo."
        case .busy: return "Resolve the pending widget change before starting another."
        case .anotherOwner: return "Another Tempo process is using this data. Quit that copy, then relaunch."
        case .emptySession: return "Focus needs some active time before it can be finished."
        case .executionTarget: return "macOS did not route this action to Tempo. Open Tempo and retry. No records were changed."
        }
    }
}
