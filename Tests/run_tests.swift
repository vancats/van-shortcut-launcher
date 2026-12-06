import Carbon
import Foundation

final class MockHotKeyManager: HotKeyRegistering {
    var onTrigger: ((UUID) -> Void)?
    var failingCombos: Set<KeyCombo> = []
    private(set) var registered: [UUID: KeyCombo] = [:]
    private(set) var isSuspended = false

    func registerAll(_ entries: [ShortcutEntry]) -> [UUID: OSStatus] {
        registered.removeAll()
        isSuspended = false
        var failures: [UUID: OSStatus] = [:]
        for entry in entries where entry.isEnabled {
            guard let combo = entry.keyCombo else { continue }
            if failingCombos.contains(combo) {
                failures[entry.id] = -9876
            } else {
                registered[entry.id] = combo
            }
        }
        return failures
    }

    func suspendAll() {
        isSuspended = true
        registered.removeAll()
    }

    func resumeAll(with entries: [ShortcutEntry]) {
        _ = registerAll(entries)
    }

    func canRegister(_ combo: KeyCombo) -> Bool {
        combo.isValidGlobalShortcut && !failingCombos.contains(combo)
    }
}

@MainActor
@main
enum TestRunner {
    static func main() {
        testKeyComboFormattingAndValidation()
        testToggleDecision()
        testStoreLifecycleAndRollback()
        testSettingsAndUpdateLogic()
        print("ALL TESTS PASSED")
    }

    private static func testKeyComboFormattingAndValidation() {
        let optCmdA = KeyCombo(
            keyCode: UInt32(kVK_ANSI_A),
            carbonModifiers: UInt32(optionKey | cmdKey)
        )
        assert(optCmdA.displayString == "⌥⌘A", "Expected ⌥⌘A, got \(optCmdA.displayString)")
        assert(optCmdA.isValidGlobalShortcut)

        let plainA = KeyCombo(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: 0)
        assert(!plainA.isValidGlobalShortcut, "Plain letter without modifiers must be rejected")

        let f5 = KeyCombo(keyCode: UInt32(kVK_F5), carbonModifiers: 0)
        assert(f5.displayString == "F5")
        assert(f5.isValidGlobalShortcut, "Function keys without modifiers should be allowed")

        let converted = KeyCombo.carbonModifiers(from: (1 << 20) | (1 << 17))
        assert(converted == UInt32(cmdKey | shiftKey))
    }

    private static func testToggleDecision() {
        assert(ShortcutLogic.decideToggleAction(isRunning: false, isActive: false) == .launch)
        assert(ShortcutLogic.decideToggleAction(isRunning: true, isActive: false) == .activate)
        assert(ShortcutLogic.decideToggleAction(isRunning: true, isActive: true) == .hide)
    }

    private static func testStoreLifecycleAndRollback() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("shortcut-launcher-tests-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("shortcuts.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mock = MockHotKeyManager()
        var triggeredIDs: [UUID] = []
        let store = ShortcutStore(
            storageURL: storageURL,
            hotKeyManager: mock,
            triggerHandler: { triggeredIDs.append($0.id) }
        )

        store.addApp(name: "Safari", bundleIdentifier: "com.apple.Safari", appPath: "/Applications/Safari.app")
        store.addApp(name: "Safari", bundleIdentifier: "com.apple.Safari", appPath: "/Applications/Safari.app")
        assert(store.entries.count == 1, "Duplicate app path should be ignored")

        store.addApp(name: "Notes", bundleIdentifier: "com.apple.Notes", appPath: "/System/Applications/Notes.app")
        assert(store.entries.count == 2)

        let safariID = store.entries[0].id
        let notesID = store.entries[1].id
        let combo1 = KeyCombo(keyCode: UInt32(kVK_ANSI_1), carbonModifiers: UInt32(optionKey))
        let combo2 = KeyCombo(keyCode: UInt32(kVK_ANSI_2), carbonModifiers: UInt32(optionKey))

        assert(store.updateKeyCombo(for: safariID, combo: combo1))
        assert(mock.registered[safariID] == combo1)

        assert(!store.updateKeyCombo(for: notesID, combo: combo1))
        assert(store.entries[1].keyCombo == nil)
        assert(store.statusMessage != nil)

        mock.failingCombos.insert(combo2)
        assert(!store.updateKeyCombo(for: safariID, combo: combo2))
        assert(store.entries[0].keyCombo == combo1, "Should roll back to combo1 on registration failure")
        assert(mock.registered[safariID] == combo1)

        store.beginRecording()
        assert(mock.isSuspended && mock.registered.isEmpty)
        store.endRecording()
        assert(!mock.isSuspended && mock.registered[safariID] == combo1)

        store.trigger(id: safariID)
        assert(triggeredIDs == [safariID])

        let mock2 = MockHotKeyManager()
        let reloaded = ShortcutStore(storageURL: storageURL, hotKeyManager: mock2, triggerHandler: { _ in })
        assert(reloaded.entries.count == 2)
        assert(reloaded.entries[0].keyCombo == combo1)
        assert(mock2.registered[safariID] == combo1)
    }

    private static func testSettingsAndUpdateLogic() {
        let partialJSON = #"{"showMenuBarIcon": false}"#.data(using: .utf8)!
        let decoded = try! JSONDecoder().decode(AppSettings.self, from: partialJSON)
        assert(decoded.showMenuBarIcon == false)
        assert(decoded.autoCheckUpdates == true)
        assert(decoded.updateRepo == "vancats/van-shortcut-launcher")

        assert(UpdateManager.manifestURL(for: "vancats/van-shortcut-launcher")?.absoluteString
               == "https://github.com/vancats/van-shortcut-launcher/releases/latest/download/latest.json")
        assert(UpdateManager.manifestURL(for: "invalid") == nil)

        assert(UpdateManager.compareVersions("0.1.0", "0.2.0") == .orderedAscending)
        assert(UpdateManager.compareVersions("v1.0.3", "1.0.3") == .orderedSame)
        assert(UpdateManager.compareVersions("1.2.0", "1.1.9") == .orderedDescending)

        let manifestJSON = """
        {
          "version": "v1.0.0",
          "tag": "v1.0.0",
          "notes": "Initial release",
          "zipUrl": "https://github.com/vancats/van-shortcut-launcher/releases/download/v1.0.0/ShortcutLauncher.zip",
          "sha256": "ABCDEF1234"
        }
        """.data(using: .utf8)!
        let parsed = UpdateManager.parseManifest(data: manifestJSON)
        assert(parsed?.version == "1.0.0")
        assert(parsed?.tagName == "v1.0.0")
        assert(parsed?.sha256 == "abcdef1234")
    }
}
