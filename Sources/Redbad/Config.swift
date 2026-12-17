import Foundation

/// The file with settings and layouts, which people write by hand. A mistake in it is always an error, never ignored.
struct Config: Codable {
    /// Where the schema is. Editors and agents use it to know what the file may contain.
    var schema: String?
    var layouts: [String: Layout] = [:]

    /// In the installed app. Not there with `swift run`.
    static let schemaFile = Bundle.main.url(forResource: "redbad-config.schema", withExtension: "json")

    static let defaultFolder = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/redbad")

    /// The folder people chose for the file. It can't be in the file itself, so macOS keeps it for Redbad.
    static var folder: URL {
        get { UserDefaults.standard.string(forKey: "configFolder").map { URL(filePath: $0) } ?? defaultFolder }
        set {
            let isDefault = newValue.standardizedFileURL == defaultFolder.standardizedFileURL
            UserDefaults.standard.set(isDefault ? nil : newValue.path, forKey: "configFolder")
        }
    }

    static var file: URL { folder.appending(path: "redbad-config.json") }

    /// A chosen folder can be gone, for example on a disk that is not connected.
    static var isFolderMissing: Bool { !FileManager.default.fileExists(atPath: folder.path) && folder != defaultFolder }

    /// What a new file looks like.
    static var example: String {
        let schema = schemaFile.map { "\n  \"$schema\": \"\($0.absoluteString)\"," } ?? ""
        return """
        {\(schema)
          "layouts": {
            "example": {
              "openAtStart": false,
              "tabs": [
                { "dir": "~", "run": "echo Hello" },
                { "row": [{ "dir": "~", "size": 2 }, { "dir": "~" }] }
              ]
            }
          }
        }

        """
    }

    /// Without a file there are no layouts.
    static func load() throws -> Config {
        if isFolderMissing { throw FolderMissing() }
        do {
            return try JSONDecoder().decode(Config.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return Config()
        }
    }

    /// Replaces the whole file. Follows a symlink, so a file kept elsewhere stays there.
    func save() throws {
        let target = Self.file.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var config = self
        config.schema = schema ?? Self.schemaFile?.absoluteString
        let data = try encoder.encode(config)
        // Tells apps that have the file open, such as TextEdit, so they show the new version.
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schema = "$schema"
        case layouts
    }

    init() {}

    init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schema = try values.decodeIfPresent(String.self, forKey: .schema)
        layouts = try values.decodeIfPresent([String: Layout].self, forKey: .layouts) ?? [:]
    }
}

/// One window: its tabs, and how Redbad uses it.
struct Layout: Codable, Equatable {
    var openAtStart = false
    var tabs: [LayoutPart]

    private enum CodingKeys: String, CodingKey, CaseIterable { case openAtStart, tabs }

    init(openAtStart: Bool, tabs: [LayoutPart]) {
        self.openAtStart = openAtStart
        self.tabs = tabs
    }

    init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        openAtStart = try values.decodeIfPresent(Bool.self, forKey: .openAtStart) ?? false
        tabs = try values.decodeIfPresent([LayoutPart].self, forKey: .tabs) ?? []
        if tabs.isEmpty { throw mistake("A layout needs \"tabs\" with at least one tab.", at: decoder.codingPath) }
    }
}

/// A pane, or a row or column of parts. Every tab in a layout is one part.
struct LayoutPart: Codable, Equatable {
    var dir: String?
    var run: String?
    var row: [LayoutPart]?
    var column: [LayoutPart]?
    var size: Double?

    /// For the sizes of the parts in a row or column, as they are on screen.
    /// Returns nil for parts that have the default size, and when all parts are about the same.
    static func sizes(_ lengths: [Double]) -> [Double?] {
        guard let smallest = lengths.min(), smallest > 0 else { return lengths.map { _ in nil } }
        let sizes = lengths.map { ($0 / smallest * 10).rounded() / 10 }
        // Dragging a divider by hand is never exact.
        if sizes.allSatisfy({ $0 <= 1.1 }) { return lengths.map { _ in nil } }
        return sizes.map { $0 == 1 ? nil : $0 }
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case dir, run, row, column, size }
}

extension LayoutPart {
    init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        dir = try values.decodeIfPresent(String.self, forKey: .dir)
        run = try values.decodeIfPresent(String.self, forKey: .run)
        row = try values.decodeIfPresent([LayoutPart].self, forKey: .row)
        column = try values.decodeIfPresent([LayoutPart].self, forKey: .column)
        size = try values.decodeIfPresent(Double.self, forKey: .size)

        let path = decoder.codingPath
        if row != nil && column != nil { throw mistake("Use \"row\" or \"column\", not both.", at: path) }
        if let parts = row ?? column {
            if parts.isEmpty { throw mistake("A row or column can't be empty.", at: path) }
            if dir != nil || run != nil {
                throw mistake("\"dir\" and \"run\" belong in a pane, not next to \"row\" or \"column\".", at: path)
            }
        }
        if let dir, dir != "~", !dir.hasPrefix("~/"), !dir.hasPrefix("/") {
            throw mistake("\"dir\" must start with / or ~/, but it is \"\(dir)\".", at: path)
        }
        if let size, size <= 0 { throw mistake("\"size\" must be more than 0.", at: path) }
    }
}

struct FolderMissing: LocalizedError {
    var errorDescription: String? {
        "The folder for your config doesn't exist: \((Config.folder.path as NSString).abbreviatingWithTildeInPath)"
    }
}

/// Explains an error from `Config.load()` to the person who wrote the file.
func explain(_ error: Error) -> String {
    let context: DecodingError.Context
    switch error as? DecodingError {
    case .dataCorrupted(let found), .keyNotFound(_, let found), .typeMismatch(_, let found), .valueNotFound(_, let found):
        context = found
    default: return error.localizedDescription
    }
    // For a syntax error, the line number is only in the underlying error.
    let syntaxError = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
    let place = context.codingPath.map { $0.intValue.map { "item \($0 + 1)" } ?? $0.stringValue }.joined(separator: " > ")
    return (place.isEmpty ? "" : "In \(place):\n") + (syntaxError ?? context.debugDescription)
}

private func mistake(_ text: String, at path: [CodingKey]) -> DecodingError {
    .dataCorrupted(.init(codingPath: path, debugDescription: text))
}

private struct AnyKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

private extension Decoder {
    /// Swift ignores unknown keys, so a command after "rnu" would silently not run.
    func rejectUnknownKeys<Key: CodingKey & CaseIterable>(_ keys: Key.Type) throws {
        let known = keys.allCases.map(\.stringValue)
        if let unknown = try container(keyedBy: AnyKey.self).allKeys.map(\.stringValue).first(where: { !known.contains($0) }) {
            throw mistake("Unknown name \"\(unknown)\". Use one of: \(known.joined(separator: ", ")).", at: codingPath)
        }
    }
}
