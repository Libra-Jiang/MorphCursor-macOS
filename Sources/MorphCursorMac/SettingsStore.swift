import Foundation
import MorphCursorCore

final class SettingsStore {
    let userSettingsURL: URL
    let presetProfilesURL: URL
    let autoUpdateURL: URL

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder = JSONDecoder()

    init(baseDirectory: URL? = nil) {
        let support = baseDirectory
            ?? fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first!
                .appendingPathComponent("MorphCursor", isDirectory: true)
        userSettingsURL = support.appendingPathComponent("settings.json")
        presetProfilesURL = support.appendingPathComponent("preset-profiles.json")
        autoUpdateURL = support.appendingPathComponent("auto-update.enabled")
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    }

    func load() -> CursorSettings {
        if let settings = loadSettings(at: userSettingsURL) {
            return settings
        }
        if let bundled = bundledResourceURL(named: "settings.json"),
           let settings = loadSettings(at: bundled) {
            return settings
        }
        return PresetCatalog.create(.vibeMinimal).normalize()
    }

    func save(_ settings: CursorSettings) {
        do {
            try ensureDirectory()
            let data = try encoder.encode(settings.normalize())
            try data.write(to: userSettingsURL, options: .atomic)
        } catch {
            Diagnostics.log("Unable to save settings: \(error)")
        }
    }

    func loadProfiles() -> [CursorPreset: CursorSettings] {
        guard let data = try? Data(contentsOf: presetProfilesURL),
              let raw = try? decoder.decode([String: CursorSettings].self, from: data) else {
            return [:]
        }
        var profiles: [CursorPreset: CursorSettings] = [:]
        for (key, value) in raw {
            guard let preset = CursorPreset.allCases.first(where: {
                $0.rawValue.caseInsensitiveCompare(key) == .orderedSame
            }) else {
                continue
            }
            var normalized = value.normalize()
            normalized.preset = preset
            profiles[preset] = normalized
        }
        return profiles
    }

    func saveProfiles(_ profiles: [CursorPreset: CursorSettings]) {
        do {
            try ensureDirectory()
            var raw: [String: CursorSettings] = [:]
            for (preset, value) in profiles {
                var normalized = value.normalize()
                normalized.preset = preset
                raw[preset.rawValue] = normalized
            }
            let data = try encoder.encode(raw)
            try data.write(to: presetProfilesURL, options: .atomic)
        } catch {
            Diagnostics.log("Unable to save preset profiles: \(error)")
        }
    }

    var autoUpdateEnabled: Bool {
        get {
            guard let text = try? String(contentsOf: autoUpdateURL, encoding: .utf8) else {
                return false
            }
            return ["true", "1", "yes"].contains(
                text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
        }
        set {
            do {
                try ensureDirectory()
                try Data((newValue ? "true\n" : "false\n").utf8)
                    .write(to: autoUpdateURL, options: .atomic)
            } catch {
                Diagnostics.log("Unable to save auto-update preference: \(error)")
            }
        }
    }

    private func loadSettings(at url: URL) -> CursorSettings? {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let lowerKeys = Set(object.keys.map { $0.lowercased() })
        guard var settings = try? decoder.decode(CursorSettings.self, from: data) else {
            return nil
        }
        if !lowerKeys.contains("strokewidth") {
            settings.refreshRate = 144
            settings.strokeWidth = 2.0
            settings.glowStrength = 0
        }
        if !lowerKeys.contains("animationrevision") {
            settings.animationRevision = 2
            settings.transitionSpeed = min(settings.transitionSpeed, 12)
        }
        return settings.normalize()
    }

    private func ensureDirectory() throws {
        try fileManager.createDirectory(
            at: userSettingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    private func bundledResourceURL(named name: String) -> URL? {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(name),
           fileManager.fileExists(atPath: url.path) {
            return url
        }
        let cwd = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
        for base in [cwd, cwd.deletingLastPathComponent()] {
            let url = base.appendingPathComponent("Resources/\(name)")
            if fileManager.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }
}
