# Shortcut Launcher

轻量、零第三方依赖的原生 macOS 应用全局快捷键启动器（类 Thor Launcher）。

## 功能特点

- **全局快捷键一键切换**：未运行则启动、后台运行则呼出并还原窗口、当前前台则隐藏（基于 Carbon `RegisterEventHotKey`，无需辅助功能权限）。
- **顶部菜单栏隐藏**：默认不显示 Dock 图标，支持隐藏顶部菜单栏图标；隐藏后再次打开 `ShortcutLauncher.app` 即可唤出设置窗口。
- **开机自动启动**：通过用户级 LaunchAgent 管理开机自启。
- **自动更新**：支持每天自动检查与手动检查更新，基于 GitHub Releases `latest.json` 校验后原子替换重启。

## 让 AI 一键安装（新电脑）

直接把下面这句话发给新电脑上的 AI 即可：

> 帮我安装 macOS 应用 ShortcutLauncher：从 https://github.com/vancats/van-shortcut-launcher/releases/latest/download/latest.json 获取最新版本的 `zipUrl` 和 `sha256`，下载并校验 SHA256 后解压出 `ShortcutLauncher.app` 安装到 `/Applications/ShortcutLauncher.app`，执行 `xattr -cr /Applications/ShortcutLauncher.app` 清除隔离属性后打开运行。

## 本地构建与发版

```bash
# 运行测试并打包 .app 与 .zip
./scripts/build.sh --self-test --zip

# 发布新版本到 GitHub Releases
./scripts/release.sh 0.1.1 "更新说明"
```

配置文件位置：`~/Library/Application Support/ShortcutLauncher/`
