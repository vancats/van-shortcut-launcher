import Foundation

@MainActor
final class ShortcutStore: ObservableObject {
    @Published private(set) var entries: [ShortcutEntry] = []
    @Published var statusMessage: String?

    private let storageURL: URL
    private let hotKeyManager: HotKeyRegistering
    private let triggerHandler: (ShortcutEntry) -> Void

    init(
        storageURL: URL = ShortcutStore.defaultStorageURL(),
        hotKeyManager: HotKeyRegistering = HotKeyManager(),
        triggerHandler: @escaping (ShortcutEntry) -> Void = { AppLauncher.toggle(entry: $0) }
    ) {
        self.storageURL = storageURL
        self.hotKeyManager = hotKeyManager
        self.triggerHandler = triggerHandler

        self.hotKeyManager.onTrigger = { [weak self] entryID in
            Task { @MainActor [weak self] in
                guard let self,
                      let entry = self.entries.first(where: { $0.id == entryID && $0.isEnabled })
                else { return }
                self.triggerHandler(entry)
            }
        }

        load()
        syncHotKeys()
    }

    nonisolated static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("VanShortcutLauncher", isDirectory: true)
            .appendingPathComponent("shortcuts.json")
    }

    func addApp(name: String, bundleIdentifier: String?, appPath: String) {
        if entries.contains(where: { $0.appPath == appPath }) {
            statusMessage = "「\(name)」已在列表中。"
            return
        }
        let entry = ShortcutEntry(
            appName: name,
            bundleIdentifier: bundleIdentifier,
            appPath: appPath
        )
        entries.append(entry)
        statusMessage = nil
        save()
    }

    func remove(id: UUID) {
        entries.removeAll { $0.id == id }
        statusMessage = nil
        save()
        syncHotKeys()
    }

    func setEnabled(id: UUID, isEnabled: Bool) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        if isEnabled, let combo = entries[idx].keyCombo,
           let conflict = ShortcutLogic.conflictingEntry(for: combo, excluding: id, in: entries) {
            statusMessage = "快捷键 \(combo.displayString) 已被「\(conflict.appName)」占用，无法启用。"
            return
        }

        let previous = entries[idx].isEnabled
        entries[idx].isEnabled = isEnabled
        let failures = hotKeyManager.registerAll(entries)
        if failures[id] != nil {
            entries[idx].isEnabled = previous
            _ = hotKeyManager.registerAll(entries)
            statusMessage = "系统拒绝注册快捷键，可能与其他应用冲突，已回滚。"
            return
        }

        statusMessage = nil
        save()
    }

    func updateKeyCombo(for id: UUID, combo: KeyCombo?) -> Bool {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return false }

        if let combo {
            guard combo.isValidGlobalShortcut else {
                statusMessage = "请至少搭配一个修饰键（⌘/⌥/⌃/⇧）或使用功能键 F1–F20。"
                return false
            }
            if let conflict = ShortcutLogic.conflictingEntry(for: combo, excluding: id, in: entries) {
                statusMessage = "快捷键 \(combo.displayString) 已被「\(conflict.appName)」占用，已保留原快捷键。"
                return false
            }
        }

        let previousCombo = entries[idx].keyCombo
        entries[idx].keyCombo = combo

        let failures = hotKeyManager.registerAll(entries)
        if failures[id] != nil {
            entries[idx].keyCombo = previousCombo
            _ = hotKeyManager.registerAll(entries)
            statusMessage = "快捷键 \(combo?.displayString ?? "") 注册失败（可能被系统占用），已回滚。"
            return false
        }

        statusMessage = nil
        save()
        return true
    }

    func beginRecording() {
        statusMessage = nil
        hotKeyManager.suspendAll()
    }

    func endRecording() {
        hotKeyManager.resumeAll(with: entries)
    }

    func trigger(id: UUID) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        triggerHandler(entry)
    }

    private func syncHotKeys() {
        let failures = hotKeyManager.registerAll(entries)
        if !failures.isEmpty {
            let names = entries
                .filter { failures[$0.id] != nil }
                .map(\.appName)
                .joined(separator: "、")
            statusMessage = "部分快捷键注册失败（\(names)），可能与其他应用冲突。"
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL) else { return }
        if let decoded = try? JSONDecoder().decode([ShortcutEntry].self, from: data) {
            entries = decoded
        }
    }

    private func save() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(entries) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
