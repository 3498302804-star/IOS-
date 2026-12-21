# 序读

序读 1.7（Build 11）是一款简洁的本地小说阅读器。它支持从 iPhone 的“文件”导入 TXT 和未加密 EPUB，书籍、章节和阅读进度都保存在应用沙盒中。

## Build 11 自动阅读验证

“上下”模式仍按所选时间滚动约 85% 屏高。原生视口按像素移动，图层补偿不足一个像素的位移。支持 ProMotion 的 iPhone 在自动滚动期间请求高刷新率，实际帧率由系统决定。连续自动滚动时，从首个未保存的位置变化起约 10 秒保存一次，暂停后恢复短延时保存；退出或进入后台仍立即保存。

在 Xcode 中运行 `XuDu` 的完整测试，尤其检查 `testAutoReadingMovesTextEveryFrameEvenBelowOnePixel`、`testAutoReadingAccountsForSkippedFramesWithoutCatchingUpAfterLongStalls`、`testAutoReadingHandsOffAtBottomOnlyOnce` 和 `testSlowAutoReadingDoesNotTreatTimeOnOneLineAsAPause`。这些测试不测量真机屏幕帧率。

实机对照时，在同一台设备上用相同章节、字号、亮度和电量模式分别运行 Build 10 和 11。选择“上下”，用 20 秒档和 3 秒档各读 30 秒，观察细小停顿和突然跳行，用 Instruments 的 Animation Hitches 记录卡顿。再测试拖动暂停、章末衔接、切后台及重开恢复。分别在普通屏和 ProMotion 设备上记录机型、系统版本和测试结果。

## 当前功能

- 书架列表、最近导入的书籍和删除确认
- 从“文件”多选导入 TXT 或 EPUB
- 使用 iOS 原生文件选择器多选 TXT 或 EPUB，导入完成后显示结果并清理临时副本
- TXT 常见中文编码识别、混合换行处理和章节标题识别
- 支持在“文件”中选择导入，也支持从系统文件菜单直接用序读打开 TXT 和 EPUB
- EPUB 按 OPF spine 顺序读取正文，支持相对路径和 URL 编码路径
- 阅读进度按章节、段落和段内字符偏移恢复
- 目录自动定位当前章节并显示当前段落进度
- 上下模式以整章连续滚动阅读，可自动匀速滚动到下一章
- 支持搜索整本书，跳转后高亮命中并返回搜索前位置
- 目录、上一章、下一章、点按或左右滑动翻页
- 可保存书签，并按章节回到对应段落
- 可保存字号、系统/衬线/圆体/等宽字体、七种文字颜色和书页背景
- 自定义阅读背景、屏幕亮度和自动调低亮度的护眼模式
- 仿真、覆盖、平移、上下和无动画翻页样式
- 连续阅读模式支持可暂停的自动滚动；横向翻页模式支持 3 至 20 秒自动翻页
- 调整行间距、段间距和页边距，以及阅读时屏幕常亮
- 单手点按翻页、阅读进度/时间/电量显示和下拉添加书签
- 可在阅读状态栏显示当前章节页码或全书阅读百分比
- 可切换手机状态栏显示，并在阅读时保持屏幕常亮
- 阅读位置在翻页时即时更新，暂停翻页后自动保存，并在退出或切到后台时立即保存
- 左侧边缘向右拖翻上一页，右侧边缘向左拖翻下一页；阅读页提供独立返回书架按钮
- 章节读取、分页和全书搜索在后台执行；快速切章或调整排版时丢弃过期结果，并保留已显示正文直到替换内容就绪
- 使用随附的自制渐彩门扉 App 图标
- iOS 17 及以上，原生 SwiftUI

## 在 Mac 上打开

1. 将整个 `XuDu` 文件夹复制到 Mac。
2. 用 Xcode 打开 `XuDu.xcodeproj`。
3. 第一次打开时等待 Xcode 解析 ZIPFoundation Swift Package。
4. 在项目的 `Signing & Capabilities` 中选择你自己的 Apple Developer Team，并按需要修改 Bundle Identifier。
5. 连接 iPhone 或选择模拟器，运行 `XuDu` scheme。

## 生成可自行签名的 IPA

### 使用 GitHub Actions

1. 解压源码包，将解压得到的 `XuDu` 文件夹内全部内容上传到仓库根目录，确认 `.github/workflows/main.yml` 和 `XuDu.xcodeproj` 都直接位于仓库根目录下。不要把 ZIP 压缩包直接上传到仓库。
2. 推送到 GitHub 后，打开仓库的 `Actions` 页面并运行 `Build unsigned iOS IPA`。
3. 构建成功后，在该次运行页面的 `Artifacts` 中下载 `XuDu-1.7-unsigned-ipa`。
4. 解压下载的 artifact，即可取得 `XuDu-1.7-unsigned.ipa`。
5. 将 IPA 导入你使用的自行签名工具，并用自己的 Apple ID 或开发者证书签名后安装。

工作流使用 GitHub 托管的 macOS runner 编译，生成 iOS 17 及以上设备使用的未签名 IPA。下载的文件是 Actions artifact 压缩包，解压后可取得 `XuDu-1.7-unsigned.ipa`。

### 使用 Xcode

1. 在 Xcode 选择 `Any iOS Device (arm64)` 或已连接的 iPhone。
2. 选择 `Product > Archive`。
3. 在 Organizer 中选择归档，点击 `Distribute App`。
4. 根据你的开发者账号导出 IPA，再用自己的签名工具完成签名和安装。

本地 Windows 环境没有 Xcode，无法直接构建 IPA。GitHub Actions 工作流需要添加到你的仓库后才能启动云构建。

## 第三方依赖

项目通过 Swift Package Manager 引用 ZIPFoundation（weichsel/ZIPFoundation），仅用于读取 EPUB 压缩包。
