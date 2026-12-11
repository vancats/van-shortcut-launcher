import AppKit
import Carbon
import SwiftUI
import UniformTypeIdentifiers

struct PreferencesView: View {
    @ObservedObject var store: ShortcutStore
    @ObservedObject var settingsStore: AppSettingsStore
    let onCheckForUpdates: () -> Void
    @State private var showMoreSettings = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if let message = store.statusMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text(message)
                        .font(.callout)
                        .lineLimit(2)
                    Spacer()
                    Button("关闭") {
                        store.statusMessage = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
                Divider()
            }

            if store.entries.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(store.entries) { entry in
                        ShortcutRowView(entry: entry, store: store)
                            .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            settingsToggleBar

            if showMoreSettings {
                Divider()
                settingsSection
                Divider()
                footer
            }
        }
        .frame(minWidth: 560, minHeight: 420)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("应用快捷键")
                    .font(.headline)
                Text("按下快捷键即可一键启动、切换或隐藏对应应用（无需辅助功能权限）")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: pickApplications) {
                Label("添加应用", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "command.square")
                .font(.system(size: 36))
                .foregroundColor(.secondary)
            Text("还没有配置任何应用快捷键")
                .font(.headline)
            Text("点击右上角「添加应用」，然后为每个应用录制专属全局快捷键。")
                .font(.callout)
                .foregroundColor(.secondary)
            Button("选择应用…", action: pickApplications)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }

    private var settingsToggleBar: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                showMoreSettings.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: showMoreSettings ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 12)
                Text("更多设置")
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text("显示、启动与自动更新")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("共 \(store.entries.count) 项")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
        .buttonStyle(.plain)
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("显示与启动")
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Toggle("在顶部菜单栏显示图标", isOn: $settingsStore.settings.showMenuBarIcon)
                Text("应用不会显示在底部 Dock 栏；若隐藏顶部菜单栏图标，再次打开 Shortcut Launcher 应用即可重新唤出本窗口。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("开机自动启动 Shortcut Launcher", isOn: $settingsStore.launchAtLogin)
                    .padding(.top, 2)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("自动更新")
                    .font(.subheadline)
                    .fontWeight(.semibold)

                HStack {
                    Toggle("每小时自动检查一次更新", isOn: $settingsStore.settings.autoCheckUpdates)
                    Spacer()
                    Text("当前版本 v\(UpdateManager.currentVersion)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("立即检查更新", action: onCheckForUpdates)
                        .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var footer: some View {
        HStack {
            Button("打开配置文件") {
                NSWorkspace.shared.activateFileViewerSelecting([ShortcutStore.defaultStorageURL()])
            }
            .controlSize(.small)

            Spacer()

            Text("录制快捷键时按 Esc 取消，按 Delete 清除")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func pickApplications() {
        let panel = NSOpenPanel()
        panel.title = "选择要绑定快捷键的应用"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let info = AppLauncher.inspectApp(at: url)
            store.addApp(name: info.name, bundleIdentifier: info.bundleID, appPath: info.path)
        }
    }
}

private struct ShortcutRowView: View {
    let entry: ShortcutEntry
    @ObservedObject var store: ShortcutStore

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: AppLauncher.icon(for: entry.appPath))
                .resizable()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.appName)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(entry.appPath)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Toggle(
                "",
                isOn: Binding(
                    get: { entry.isEnabled },
                    set: { store.setEnabled(id: entry.id, isEnabled: $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            ShortcutRecorderRepresentable(
                combo: entry.keyCombo,
                onBeginRecording: { store.beginRecording() },
                onEndRecording: { store.endRecording() },
                onCommit: { newCombo in
                    _ = store.updateKeyCombo(for: entry.id, combo: newCombo)
                }
            )
            .frame(width: 132, height: 26)

            Button(role: .destructive) {
                store.remove(id: entry.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("移除此应用")
        }
        .opacity(entry.isEnabled ? 1.0 : 0.55)
    }
}

private struct ShortcutRecorderRepresentable: NSViewRepresentable {
    let combo: KeyCombo?
    let onBeginRecording: () -> Void
    let onEndRecording: () -> Void
    let onCommit: (KeyCombo?) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.onBeginRecording = onBeginRecording
        button.onEndRecording = onEndRecording
        button.onCommit = onCommit
        button.combo = combo
        return button
    }

    func updateNSView(_ nsView: ShortcutRecorderButton, context: Context) {
        nsView.onBeginRecording = onBeginRecording
        nsView.onEndRecording = onEndRecording
        nsView.onCommit = onCommit
        nsView.combo = combo
    }
}

final class ShortcutRecorderButton: NSButton {
    var combo: KeyCombo? {
        didSet { updateAppearance() }
    }
    var onBeginRecording: (() -> Void)?
    var onEndRecording: (() -> Void)?
    var onCommit: ((KeyCombo?) -> Void)?

    private var isRecording = false
    private var eventMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        target = self
        action = #selector(toggleRecording)
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopMonitoring()
    }

    @objc private func toggleRecording() {
        if isRecording {
            cancelRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        onBeginRecording?()
        updateAppearance()

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            guard let self, self.isRecording else { return event }

            if event.type == .leftMouseDown {
                let point = self.convert(event.locationInWindow, from: nil)
                if !self.bounds.contains(point) {
                    self.cancelRecording()
                }
                return event
            }

            if event.type == .keyDown {
                self.handleKeyDown(event)
                return nil
            }
            return event
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        let keyCode = UInt32(event.keyCode)
        let mods = KeyCombo.carbonModifiers(from: event.modifierFlags.rawValue)

        if keyCode == UInt32(kVK_Escape) && mods == 0 {
            cancelRecording()
            return
        }

        if (keyCode == UInt32(kVK_Delete) || keyCode == UInt32(kVK_ForwardDelete)) && mods == 0 {
            finishRecording(commit: nil)
            return
        }

        let candidate = KeyCombo(keyCode: keyCode, carbonModifiers: mods)
        finishRecording(commit: candidate)
    }

    private func finishRecording(commit newCombo: KeyCombo?) {
        isRecording = false
        stopMonitoring()
        onCommit?(newCombo)
        onEndRecording?()
        updateAppearance()
    }

    private func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        stopMonitoring()
        onEndRecording?()
        updateAppearance()
    }

    private func stopMonitoring() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    private func updateAppearance() {
        if isRecording {
            title = "按下快捷键…"
            contentTintColor = .controlAccentColor
        } else if let combo {
            title = combo.displayString
            contentTintColor = nil
        } else {
            title = "点击录制"
            contentTintColor = .secondaryLabelColor
        }
    }
}
