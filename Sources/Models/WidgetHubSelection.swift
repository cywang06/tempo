import Foundation

/// Presentation preferences only. A channel is an explicit configuration choice,
/// not an inferred WidgetKit instance identifier. Two widgets on A share A's mode.
enum HubTabMode: String, Codable, CaseIterable { case now, todo, time }
enum HubTabChannel: String, Codable, CaseIterable { case a, b }

struct WidgetHubSelection {
    enum Failure: Error { case containerUnavailable, unsupportedSchema }
    private struct Selection: Codable { let version: Int; let mode: HubTabMode }
    let directory: URL?
    var readData: (URL) throws -> Data = { try Data(contentsOf: $0) }
    var writeData: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }

    private func file(_ channel: HubTabChannel) throws -> URL {
        guard let directory else { throw Failure.containerUnavailable }
        return directory.appendingPathComponent("tempo-hub-tab-experiment-\(channel.rawValue).json")
    }

    func mode(for channel: HubTabChannel, initial: HubTabMode = .now) throws -> HubTabMode {
        let url = try file(channel)
        let data: Data
        do { data = try readData(url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path,
                                                isDirectory: &isDirectory), isDirectory.boolValue else { throw error }
            return initial
        }
        let selection = try JSONDecoder().decode(Selection.self, from: data)
        guard selection.version == 1 else { throw Failure.unsupportedSchema }
        return selection.mode
    }

    /// Complete the atomic write before reporting success. Different channels
    /// have different files, so one cannot overwrite another channel's selection.
    func select(_ mode: HubTabMode, channel: HubTabChannel) throws {
        let url = try file(channel)
        if try self.mode(for: channel) == mode, FileManager.default.fileExists(atPath: url.path) { return }
        try writeData(JSONEncoder().encode(Selection(version: 1, mode: mode)), url)
    }
}

/// Explicit, stable configuration identities. These are not invented system instance IDs.
struct WidgetSlotID: Equatable {
    let rawValue: String
    let number: Int
    init?(_ rawValue: String) {
        guard rawValue.hasPrefix("slot-"), let value = Int(rawValue.dropFirst(5)),
              (1...10_000).contains(value), rawValue == "slot-\(value)" else { return nil }
        self.rawValue = rawValue; number = value
    }
    static func collides(_ id: String, configuredIDs: [String]) -> Bool {
        configuredIDs.filter { $0 == id }.count > 1
    }
}

struct WidgetSlotSelection {
    enum Failure: Error { case invalidSlot, containerUnavailable, unsupportedSchema }
    private struct Selection: Codable { let version: Int; let mode: HubTabMode }
    let directory: URL?
    private func file(_ id: String) throws -> URL {
        guard let slot = WidgetSlotID(id) else { throw Failure.invalidSlot }
        guard let directory else { throw Failure.containerUnavailable }
        return directory.appendingPathComponent("tempo-hub-\(slot.rawValue).json")
    }
    func mode(for id: String, initial: HubTabMode = .now) throws -> HubTabMode {
        let url = try file(id)
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { throw error }
            return initial
        }
        let selection = try JSONDecoder().decode(Selection.self, from: data)
        guard selection.version == 1 else { throw Failure.unsupportedSchema }
        return selection.mode
    }
    func select(_ mode: HubTabMode, for id: String) throws {
        let url = try file(id)
        if try self.mode(for: id) == mode, FileManager.default.fileExists(atPath: url.path) { return }
        try JSONEncoder().encode(Selection(version: 1, mode: mode)).write(to: url, options: .atomic)
    }
}
