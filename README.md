# van-shortcut-launcher (Shortcut Launcher)

轻量、零第三方依赖的 **macOS 原生 Swift 应用快捷键启动器**，专为替代 Thor Launcher 而设计：为任意 macOS 应用绑定全局快捷键，一键启动、呼出或隐藏。

全部代码仅 8 个 Swift 文件，直接调用系统 AppKit / SwiftUI / Carbon / CryptoKit 原生接口，**无需辅助功能权限**，在任意装有 Xcode Command Line Tools 的 Mac 上运行 `./scripts/build.sh` 即可原生编译生成完整的 `ShortcutLauncher.app`。

---

## 核心特性

### 1. Thor 风格全局快捷键切换
- **一键启动 / 切换 / 隐藏**：
  - 应用未运行 → 自动启动
  - 应用在后台或窗口已最小化 → 呼出到前台并还原窗口
  - 应用当前已在前台 → 自动隐藏
- **免辅助功能权限**：基于 Carbon `RegisterEventHotKey` 注册系统级热键，不依赖辅助功能授权。
- **可视化快捷键录制**：点击即录组合键，录制期间自动挂起现有热键防误触；点击按钮外部或按 `Esc` 立即取消并恢复旧热键，按 `Delete` 清除绑定；若与已有绑定或系统热键冲突，自动提示并回滚。

### 2. 原生隐身体验与开机自启
- **不占 Dock 栏**：纯后台常驻（`LSUIElement = true` + `.accessory`），打开设置窗口也不会出现在底部程序坞。
- **顶部菜单栏图标可控**：默认在顶部菜单栏显示 `⌘` 图标并列出已绑定的应用；支持在设置中一键**隐藏顶部菜单栏图标**。
- **隐藏后的防锁死入口**：即使隐藏了顶部菜单栏图标，随时通过 QuickBar / Spotlight / Finder **再次打开 `ShortcutLauncher.app`**，单实例保护会直接唤出设置窗口。
- **开机自动启动**：通过用户级 LaunchAgent（`~/Library/LaunchAgents/me.vancats.shortcut-launcher.plist`）管理开机自启，采用 `KeepAlive: { SuccessfulExit: false }` 策略，崩溃自动拉起、主动退出不重拉。

### 3. 免限流自动更新（GitHub Releases）
- 支持「每天自动检查一次更新」与手动「立即检查更新」。
- 直接读取 GitHub Releases 静态直链 `latest.json`，**无需 Token、完全避开 `api.github.com` 60 次/小时限流**。
- 更新时自动完成 `SHA256` 校验、`codesign --verify --deep --strict` 校验与 `CFBundleIdentifier` 校验，并通过独立后台脚本备份旧包、原子替换（失败自动回滚）、清除隔离属性并重启。

---

## 快速开始

### 让 AI 一句话自动安装（新电脑推荐）
直接把下面这句话发给新电脑上的 AI 即可完成安装：

> 帮我安装 macOS 应用 ShortcutLauncher：从 https://github.com/vancats/van-shortcut-launcher/releases/latest/download/latest.json 获取最新版本的 `zipUrl` 和 `sha256`，下载并校验 SHA256 后解压出 `ShortcutLauncher.app` 安装到 `/Applications/ShortcutLauncher.app`，执行 `xattr -cr /Applications/ShortcutLauncher.app` 清除隔离属性后打开运行。

### 环境要求（本地编译）
- macOS 13.0+（Apple Silicon / Intel 均可原生编译）
- 已安装 Xcode Command Line Tools：
  ```bash
  xcode-select --install
  ```

### 本地构建、测试与发版
```bash
git clone https://github.com/vancats/van-shortcut-launcher.git
cd van-shortcut-launcher

# 运行单元测试并打包 dist/ShortcutLauncher.app 与 dist/ShortcutLauncher.zip
./scripts/build.sh --self-test --zip

# 安装到 /Applications 并启动
rm -rf /Applications/ShortcutLauncher.app
cp -R dist/ShortcutLauncher.app /Applications/ShortcutLauncher.app
open /Applications/ShortcutLauncher.app

# 发布新版本到 GitHub Releases（自动测试、打包 zip+sha256、生成 latest.json、打 tag 并上传）
./scripts/release.sh 0.1.2 "本次更新说明"
```

> **跨机安装提示**：由于使用本地 ad-hoc 签名（无 Apple Developer ID 公证），新 Mac 下载解压后首次运行前请执行一次：
> ```bash
> xattr -cr /Applications/ShortcutLauncher.app
> ```

---

## 配置与数据路径

本机配置全部以明文 JSON 保存，可在设置窗口左下角点击「**打开配置文件**」直接定位：
- 快捷键配置：`~/Library/Application Support/ShortcutLauncher/shortcuts.json`
- 应用偏好设置：`~/Library/Application Support/ShortcutLauncher/settings.json`
- 开机自启配置：`~/Library/LaunchAgents/me.vancats.shortcut-launcher.plist`
- 运行日志：`~/Library/Logs/shortcut-launcher.log` 与 `~/Library/Logs/shortcut-launcher.err.log`

---

## 项目结构

```text
van-shortcut-launcher/
├── Sources/
│   ├── Models.swift           # KeyCombo、键码映射、冲突检测与启动/切换/隐藏决策逻辑
│   ├── HotKeyManager.swift    # Carbon RegisterEventHotKey 封装（支持录制态挂起与恢复）
│   ├── AppLauncher.swift      # 应用启动、呼出还原窗口与隐藏执行器
│   ├── ShortcutStore.swift    # shortcuts.json 持久化、冲突校验与失败回滚
│   ├── AppSettings.swift      # 偏好设置持久化与 LaunchAgent 开机自启管理
│   ├── UpdateManager.swift    # GitHub Releases latest.json 检查、校验与原子替换重启
│   ├── PreferencesView.swift  # SwiftUI 设置界面与 AppKit 快捷键录制按钮
│   └── AppDelegate.swift      # @main 入口、单实例保护、菜单栏与标准 ⌘W/Edit 主菜单
├── Tests/
│   └── run_tests.swift        # 零依赖核心逻辑单元测试（键码、决策、冲突回滚、更新解析）
├── scripts/
│   ├── build.sh               # 编译、生成原生 AppIcon.icns、签名、自检与 ZIP 打包
│   └── release.sh             # 一键发版脚本：构建、打 tag 并发布到 GitHub Releases
├── VERSION                    # 当前语义化版本号
└── README.md
```

---

## 常见问题

- **隐藏顶部菜单栏图标后如何重新打开设置？**
  通过 Spotlight、QuickBar 或 Finder 再次打开 `/Applications/ShortcutLauncher.app`，运行中的实例会自动弹出设置窗口。
- **某些快捷键录制后提示注册失败？**
  被 macOS 系统（如 `⌘Space`、`⌘Tab`）或其他已运行应用占用的组合键会被 Carbon 拒绝注册，应用会自动回滚到旧快捷键，换用未占用的组合键即可。
- **如何完全退出后台常驻的应用？**
  若顶部菜单栏图标可见，点击图标选择「退出 Shortcut Launcher」；若已隐藏图标，再次打开应用唤出设置窗口后按 `⌘Q` 即可退出（配置了 `SuccessfulExit: false`，主动退出不会被 LaunchAgent 重拉）。
