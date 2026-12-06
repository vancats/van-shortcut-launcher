import AppKit
import Combine
import SwiftUI

@main
enum Entry {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let openPrefsNotification = Notification.Name("com.vancats.van-shortcut-launcher.openPreferences")

    private var statusItem: NSStatusItem?
    private var store: ShortcutStore!
    private var settingsStore: AppSettingsStore!
    private let updateManager = UpdateManager()
    private var preferencesWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if terminateIfAlreadyRunning() {
            return
        }

        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()

        store = ShortcutStore()
        settingsStore = AppSettingsStore()
        syncMenuBarVisibility()

        store.$entries
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.rebuildStatusMenu()
            }
            .store(in: &cancellables)

        settingsStore.$settings
            .map(\.showMenuBarIcon)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncMenuBarVisibility()
            }
            .store(in: &cancellables)

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalOpenPreferences),
            name: Self.openPrefsNotification,
            object: nil
        )

        updateManager.startDailySchedule(
            settingsProvider: { [weak self] in
                MainActor.assumeIsolated { self?.settingsStore.settings ?? .defaultSettings }
            },
            onUpdateFound: { [weak self] release in
                Task { @MainActor [weak self] in
                    self?.presentUpdateAvailableAlert(release: release)
                }
            }
        )

        if store.entries.isEmpty {
            openPreferences()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferences()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func terminateIfAlreadyRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != currentPID }
        guard !others.isEmpty else { return false }

        // Re-launching the app acts as the fail-safe entry to open preferences when menu bar icon is hidden.
        DistributedNotificationCenter.default().post(
            name: Self.openPrefsNotification,
            object: nil
        )
        NSApp.terminate(nil)
        return true
    }

    @objc private func handleExternalOpenPreferences() {
        openPreferences()
    }

    private func syncMenuBarVisibility() {
        if settingsStore.settings.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    if let image = NSImage(
                        systemSymbolName: "command.square.fill",
                        accessibilityDescription: "Van Shortcut Launcher"
                    ) {
                        image.isTemplate = true
                        button.image = image
                    } else {
                        button.title = "⌘"
                    }
                    button.toolTip = "Van Shortcut Launcher"
                }
                statusItem = item
            }
            rebuildStatusMenu()
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func rebuildStatusMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()

        if store.entries.isEmpty {
            let emptyItem = NSMenuItem(title: "尚未配置应用快捷键", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for entry in store.entries {
                let suffix = entry.keyCombo.map { "  [\($0.displayString)]" } ?? "  [未绑定]"
                let item = NSMenuItem(
                    title: "\(entry.appName)\(suffix)",
                    action: #selector(triggerFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = entry.id
                item.isEnabled = entry.isEnabled
                let icon = AppLauncher.icon(for: entry.appPath)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let prefsItem = NSMenuItem(
            title: "配置快捷键…",
            action: #selector(openPreferences),
            keyEquivalent: ","
        )
        prefsItem.target = self
        menu.addItem(prefsItem)

        let updateItem = NSMenuItem(
            title: "检查更新…",
            action: #selector(checkForUpdatesManually),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)

        let quitItem = NSMenuItem(
            title: "退出 Van Shortcut Launcher",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func triggerFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        store.trigger(id: id)
    }

    @objc func openPreferences() {
        if preferencesWindow == nil {
            let rootView = PreferencesView(
                store: store,
                settingsStore: settingsStore,
                onCheckForUpdates: { [weak self] in
                    self?.checkForUpdatesManually()
                }
            )
            let hosting = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: hosting)
            window.title = "Van Shortcut Launcher"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 580, height: 540))
            window.center()
            window.isReleasedWhenClosed = false
            preferencesWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func checkForUpdatesManually() {
        updateManager.checkForUpdates(settings: settingsStore.settings, recordTimestamp: true) { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch outcome {
                case .updateAvailable(let release):
                    self.presentUpdateAvailableAlert(release: release)
                case .upToDate(let current, _):
                    self.presentInfoAlert(
                        title: "已是最新版本",
                        message: "当前版本 v\(current) 已是最新，无需更新。"
                    )
                case .error(let msg):
                    self.presentInfoAlert(title: "检查更新失败", message: msg)
                }
            }
        }
    }

    private func presentUpdateAvailableAlert(release: ReleaseInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "发现新版本 v\(release.version)"
        let notesText = release.notes.isEmpty ? "是否立即下载并安装更新？" : release.notes
        alert.informativeText = "当前版本 v\(UpdateManager.currentVersion)\n\n\(notesText)"
        alert.addButton(withTitle: "立即更新")
        alert.addButton(withTitle: "稍后")

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        updateManager.installUpdate(release: release) { [weak self] errMsg in
            Task { @MainActor [weak self] in
                self?.presentInfoAlert(title: "安装更新失败", message: errMsg)
            }
        }
    }

    private func presentInfoAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    /// Pure-code `.accessory` apps without a nib must populate `mainMenu` for ⌘W and Edit shortcuts.
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "配置快捷键…", action: #selector(openPreferences), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
