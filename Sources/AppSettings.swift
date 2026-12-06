import Foundation

struct AppSettings: Codable, Equatable, Sendable {
    var showMenuBarIcon: Bool
    var autoCheckUpdates: Bool
    var updateRepo: String

    static let defaultSettings = AppSettings(
        showMenuBarIcon: true,
        autoCheckUpdates: true,
        updateRepo: "vancats/van-shortcut-launcher"
    )

    init(
        showMenuBarIcon: Bool = true,
        autoCheckUpdates: Bool = true,
        updateRepo: String = "vancats/van-shortcut-launcher"
    ) {
        self.showMenuBarIcon = showMenuBarIcon
        self.autoCheckUpdates = autoCheckUpdates
        self.updateRepo = updateRepo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppSettings.defaultSettings
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? def.showMenuBarIcon
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? def.autoCheckUpdates
        updateRepo = try c.decodeIfPresent(String.self, forKey: .updateRepo) ?? def.updateRepo
    }
}

enum LaunchAtLoginStore {
    static let label = "com.vancats.van-shortcut-launcher"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    // shortcut: manages a user LaunchAgent plist so ad-hoc signed builds work without Developer ID notarization
    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let dir = plistURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let execPath = Bundle.main.executablePath
                ?? "/Applications/VanShortcutLauncher.app/Contents/MacOS/VanShortcutLauncher"
            let home = NSHomeDirectory()
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": ["SuccessfulExit": false],
                "StandardOutPath": "\(home)/Library/Logs/van-shortcut-launcher.log",
                "StandardErrorPath": "\(home)/Library/Logs/van-shortcut-launcher.err.log",
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
        } else {
            try? fm.removeItem(at: plistURL)
        }
    }
}

@MainActor
final class AppSettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { save() }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != LaunchAtLoginStore.isEnabled else { return }
            LaunchAtLoginStore.setEnabled(launchAtLogin)
        }
    }

    private let storageURL: URL

    init(storageURL: URL = AppSettingsStore.defaultStorageURL()) {
        self.storageURL = storageURL
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = .defaultSettings
        }
        self.launchAtLogin = LaunchAtLoginStore.isEnabled
    }

    nonisolated static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("VanShortcutLauncher", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    private func save() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(settings) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
