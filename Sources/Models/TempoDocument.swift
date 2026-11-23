import Foundation

/// Portable records only. Selection, editor drafts and calculated totals stay outside storage.
struct TempoDocument: Codable, Equatable {
    var schemaVersion = 3
    var todos: [TodoItem] = []
    var blocks: [TimeBlock] = []
    var entries: [TimeEntry] = []
    var activeSession: PersistentSession? = nil
    var widgetTimerToken: String? = nil

    var importReceipts: [ImportReceipt] = []
    init() {}
    private enum CodingKeys: String, CodingKey { case schemaVersion, todos, blocks, entries, activeSession, importReceipts, widgetTimerToken }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .schemaVersion)
        guard version == 1 || version == 2 || version == 3 else { throw StorageError.unsupportedVersion }
        todos = try values.decode([TodoItem].self, forKey: .todos)
        blocks = try values.decode([TimeBlock].self, forKey: .blocks)
        entries = try values.decode([TimeEntry].self, forKey: .entries)
        activeSession = try values.decodeIfPresent(PersistentSession.self, forKey: .activeSession)
        widgetTimerToken = try values.decodeIfPresent(String.self, forKey: .widgetTimerToken)
        importReceipts = version == 1 ? [] : try values.decode([ImportReceipt].self, forKey: .importReceipts)
        // Versions 1 and 2 migrate in memory; the original file stays untouched until a successful save.
        schemaVersion = 3
    }
    func validate() throws {
        guard schemaVersion == 3 else { throw StorageError.unsupportedVersion }
        guard Set(todos.map(\.id)).count == todos.count,
              Set(blocks.map(\.id)).count == blocks.count,
              Set(entries.map(\.id)).count == entries.count,
              todos.allSatisfy({ !$0.id.isEmpty && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ($0.plannedMinutes.map { $0.isFinite && $0 >= 0 } ?? true) && $0.urgency.isFinite && $0.importance.isFinite }),
              blocks.allSatisfy({ !$0.id.isEmpty && $0.isValid(calendar: .current) && ($0.todoID.map { id in todos.contains { $0.id == id } } ?? true) }),
              entries.allSatisfy({ !$0.id.isEmpty && $0.start.timeIntervalSinceReferenceDate.isFinite && $0.end.timeIntervalSinceReferenceDate.isFinite && $0.end > $0.start })
        else { throw StorageError.invalidRecords }
        let sessions = entries.compactMap(\.sessionID)
        guard Set(sessions).count == sessions.count else { throw StorageError.invalidRecords }
        func validSegments(_ segments: [DateInterval]) -> Bool {
            var end = Date.distantPast
            for segment in segments {
                guard segment.start.timeIntervalSinceReferenceDate.isFinite,
                      segment.end.timeIntervalSinceReferenceDate.isFinite,
                      segment.duration > 0, segment.start >= end else { return false }
                end = segment.end
            }
            return true
        }
        for entry in entries {
            if let segments = entry.activeSegments {
                guard !segments.isEmpty, validSegments(segments), segments.first!.start == entry.start,
                      segments.last!.end == entry.end else { throw StorageError.invalidRecords }
            }
        }
        if let active = activeSession {
            guard (active.block != nil) != (active.standalone != nil),
                  active.standalone.map({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? true,
                  !active.id.isEmpty, validSegments(active.segments),
                  active.checkpoint.timeIntervalSinceReferenceDate.isFinite,
                  active.runningSince.map({ $0.timeIntervalSinceReferenceDate.isFinite && $0 >= (active.segments.last?.end ?? .distantPast) }) ?? true
            else { throw StorageError.invalidRecords }
        }
        guard Set(importReceipts.map { $0.provenance.key }).count == importReceipts.count,
              Set(importReceipts.map(\.blockID)).count == importReceipts.count,
              importReceipts.allSatisfy({ $0.provenance.isValid && !$0.blockID.isEmpty }) else { throw StorageError.invalidRecords }
        let receiptsByBlock = Dictionary(uniqueKeysWithValues: importReceipts.map { ($0.blockID, $0.provenance) })
        for block in blocks {
            if let provenance = block.importProvenance {
                guard provenance.isValid, receiptsByBlock[block.id] == provenance else { throw StorageError.invalidRecords }
            }
        }
        let blocksByID = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
        for receipt in importReceipts {
            if let block = blocksByID[receipt.blockID] {
                guard block.importProvenance == receipt.provenance else { throw StorageError.invalidRecords }
            }
        }
        // Receipts whose blocks are absent are durable deletion tombstones.
        // Actual records retain historical snapshots and may refer to deleted sources.
    }
}

enum StorageError: LocalizedError {
    case unsupportedVersion, invalidRecords
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "This data uses an unsupported Tempo version. The original file has been preserved."
        case .invalidRecords: return "The data contains invalid records or duplicate identities. The original file has been preserved."
        }
    }
}

/// Synchronous serialized access: callers must retain this owner on the main actor.
/// A failed load never becomes an empty first launch; a failed write leaves the old file intact.
@MainActor final class TempoDocumentStorage {
    let directory: URL
    var documentURL: URL { directory.appendingPathComponent("records.json") }
    var backupURL: URL { directory.appendingPathComponent("records.previous.json") }
    private let manager: FileManager
    init(directory: URL, manager: FileManager = .default) {
        self.directory = directory; self.manager = manager
    }
    static func personalDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true).appendingPathComponent("Tempo", isDirectory: true)
    }
    func decode(_ data: Data) throws -> TempoDocument {
        let document = try JSONDecoder().decode(TempoDocument.self, from: data)
        try document.validate()
        return document
    }
    func load() throws -> TempoDocument {
        do { return try decode(Data(contentsOf: documentURL)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Only an absent file is a first launch; denied reads and malformed data propagate.
            return TempoDocument()
        }
    }
    func encoded(_ document: TempoDocument) throws -> Data {
        try document.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    }
    func save(_ document: TempoDocument) throws {
        let data = try encoded(document)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        if manager.fileExists(atPath: documentURL.path) {
            let previous = try Data(contentsOf: documentURL)
            _ = try decode(previous) // Never rotate corrupt data over a known-good backup.
            try previous.write(to: backupURL, options: .atomic)
        }
        try data.write(to: documentURL, options: .atomic)
    }
    func recoverBackup() throws -> TempoDocument {
        let data = try Data(contentsOf: backupURL)
        let document = try decode(data)
        if manager.fileExists(atPath: documentURL.path) {
            let preserved = directory.appendingPathComponent("records-unreadable-\(UUID().uuidString).json")
            try manager.copyItem(at: documentURL, to: preserved)
        }
        try data.write(to: documentURL, options: .atomic)
        return document
    }
}


struct StandaloneSession: Codable, Equatable {
    var title: String
    var category: Category
    var todoID: String?
}

struct PersistentSession: Codable, Equatable {
    var id = UUID().uuidString
    var block: TimeBlock?
    var standalone: StandaloneSession? = nil
    var displayID: String { block?.id ?? id }
    var segments: [DateInterval] = []
    var runningSince: Date?
    var widgetStartToken: String? = nil
    var checkpoint: Date
    mutating func pause(at now: Date) {
        if let start = runningSince, now > start { segments.append(DateInterval(start: start, end: now)) }
        runningSince = nil; checkpoint = now
    }
    var duration: TimeInterval { segments.reduce(0) { $0 + $1.duration } }
}


enum BackupError: LocalizedError {
    case unavailable, activeSession, confirmationRequired
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Save pending changes and resolve storage errors before using backups."
        case .activeSession: return "Finish the active timer before exporting or replacing records."
        case .confirmationRequired: return "Replacing records requires confirmation."
        }
    }
}
