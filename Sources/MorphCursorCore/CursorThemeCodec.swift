import Foundation

public enum CursorThemeError: Error, LocalizedError, Equatable {
    case empty
    case missingSettings
    case unsupportedSchemaVersion(Int)
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "The theme file is empty."
        case .missingSettings:
            return "The theme file does not contain cursor settings."
        case .unsupportedSchemaVersion(let version):
            return "Unsupported theme schema version: \(version)."
        case .invalidJSON(let message):
            return message
        }
    }
}

public struct CursorThemeDocument: Equatable, Codable, Sendable {
    public var schemaVersion: Int
    public var name: String
    public var settings: CursorSettings

    public init(
        schemaVersion: Int = 1,
        name: String = "MorphCursor Theme",
        settings: CursorSettings = PresetCatalog.create(.vibeMinimal)
    ) {
        self.schemaVersion = schemaVersion
        self.name = name
        self.settings = settings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        schemaVersion = try decodeValue(Int.self, from: container, key: "schemaVersion", fallback: 1)
        if let key = findCodingKey("name", in: container.allKeys) {
            if try container.decodeNil(forKey: key) {
                name = ""
            } else {
                name = try container.decode(String.self, forKey: key)
            }
        } else {
            name = "MorphCursor Theme"
        }
        guard let settingsKey = findCodingKey("settings", in: container.allKeys) else {
            settings = PresetCatalog.create(.vibeMinimal)
            return
        }
        guard try !container.decodeNil(forKey: settingsKey) else {
            throw CursorThemeError.missingSettings
        }
        settings = try container.decode(CursorSettings.self, forKey: settingsKey)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(schemaVersion, forKey: DynamicCodingKey("schemaVersion"))
        try container.encode(name, forKey: DynamicCodingKey("name"))
        try container.encode(settings, forKey: DynamicCodingKey("settings"))
    }
}

public enum CursorThemeCodec {
    public static func serialize(
        _ settings: CursorSettings,
        name: String = "MorphCursor Theme"
    ) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let document = CursorThemeDocument(
            name: trimmed.isEmpty ? "MorphCursor Theme" : trimmed,
            settings: settings.normalize()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try! encoder.encode(document)
        return String(decoding: data, as: UTF8.self)
    }

    public static func deserialize(_ json: String) throws -> CursorThemeDocument {
        guard !json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CursorThemeError.empty
        }
        let data = Data(json.utf8)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let settingsKey = object.keys.first(where: {
               $0.caseInsensitiveCompare("settings") == .orderedSame
           }),
           object[settingsKey] is NSNull {
            throw CursorThemeError.missingSettings
        }
        let document: CursorThemeDocument
        do {
            document = try JSONDecoder().decode(CursorThemeDocument.self, from: data)
        } catch let error as CursorThemeError {
            throw error
        } catch {
            throw CursorThemeError.invalidJSON(error.localizedDescription)
        }
        guard document.schemaVersion == 1 else {
            throw CursorThemeError.unsupportedSchemaVersion(document.schemaVersion)
        }
        let trimmedName = document.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return CursorThemeDocument(
            schemaVersion: document.schemaVersion,
            name: trimmedName.isEmpty ? "Imported Theme" : trimmedName,
            settings: document.settings.normalize()
        )
    }
}
