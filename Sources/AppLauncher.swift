import AppKit
import Foundation

enum AppLauncher {
    static func toggle(entry: ShortcutEntry) {
        let appURL = URL(fileURLWithPath: entry.appPath)
        let runningApp = findRunningApp(for: entry, appURL: appURL)
        let decision = ShortcutLogic.decideToggleAction(
            isRunning: runningApp != nil,
            isActive: runningApp?.isActive ?? false
        )

        switch decision {
        case .launch:
            openApplication(at: appURL)
        case .activate:
            runningApp?.unhide()
            if FileManager.default.fileExists(atPath: appURL.path) {
                // openApplication also restores minimized windows, matching Thor's behavior.
                openApplication(at: appURL)
            } else {
                runningApp?.activate()
            }
        case .hide:
            runningApp?.hide()
        }
    }

    static func icon(for appPath: String) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: appPath)
        image.size = NSSize(width: 28, height: 28)
        return image
    }

    static func inspectApp(at url: URL) -> (name: String, bundleID: String?, path: String) {
        let bundle = Bundle(url: url)
        let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return (displayName, bundle?.bundleIdentifier, url.path)
    }

    private static func findRunningApp(for entry: ShortcutEntry, appURL: URL) -> NSRunningApplication? {
        if let bundleID = entry.bundleIdentifier, !bundleID.isEmpty,
           let matched = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            return matched
        }
        let standardized = appURL.standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.first { app in
            app.bundleURL?.standardizedFileURL.path == standardized
        }
    }

    private static func openApplication(at url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
    }
}
