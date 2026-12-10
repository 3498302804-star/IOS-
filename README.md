# 序读

序读是一款简洁的本地小说阅读器。它支持从 iPhone 的“文件”导入 TXT 和未加密 EPUB，书籍、章节和阅读进度都保存在应用沙盒中。

## 当前功能

- 书架列表、最近导入的书籍和删除确认
- 从“文件”多选导入 TXT 或 EPUB
- 使用 iOS 原生文件选择器多选 TXT 或 EPUB，导入完成后显示结果并清理临时副本
- TXT 常见中文编码识别、混合换行处理和章节标题识别
- 支持在“文件”中选择导入，也支持从系统文件菜单直接用序读打开 TXT 和 EPUB
- EPUB 按 OPF spine 顺序读取正文，支持相对路径和 URL 编码路径
- 阅读进度按章节和段落恢复
- 目录、上一章、下一章、字号和白纸/暖黄/夜间主题
- iOS 17 及以上，原生 SwiftUI

## 在 Mac 上打开

1. 将整个 `XuDu` 文件夹复制到 Mac。
2. 用 Xcode 打开 `XuDu.xcodeproj`。
3. 第一次打开时等待 Xcode 解析 ZIPFoundation Swift Package。
4. 在项目的 `Signing & Capabilities` 中选择你自己的 Apple Developer Team，并按需要修改 Bundle Identifier。
5. 连接 iPhone 或选择模拟器，运行 `XuDu` scheme。

## 生成可自行签名的 IPA

### 使用 GitHub Actions

1. 将项目文件放入仓库根目录，保留 `.github/workflows/main.yml`。
2. 推送到 GitHub 后，打开仓库的 `Actions` 页面并运行 `Build unsigned iOS IPA`。
3. 构建成功后，在该次运行页面的 `Artifacts` 中下载 `XuDu-unsigned-ipa`。
4. 将 IPA 导入你使用的自行签名工具，并用自己的 Apple ID 或开发者证书签名后安装。

工作流使用 GitHub 托管的 macOS runner 编译，生成未签名 IPA。下载的文件是 Actions artifact 压缩包，解压后可取得 `XuDu-unsigned.ipa`。

### 使用 Xcode

1. 在 Xcode 选择 `Any iOS Device (arm64)` 或已连接的 iPhone。
2. 选择 `Product > Archive`。
3. 在 Organizer 中选择归档，点击 `Distribute App`。
4. 根据你的开发者账号导出 IPA，再用自己的签名工具完成签名和安装。

本地 Windows 环境没有 Xcode，无法直接构建 IPA。GitHub Actions 工作流需要添加到你的仓库后才能启动云构建。

## 第三方依赖

项目通过 Swift Package Manager 引用 ZIPFoundation（weichsel/ZIPFoundation），仅用于读取 EPUB 压缩包。
