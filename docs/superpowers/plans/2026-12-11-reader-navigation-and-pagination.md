# 阅读器双向翻页与后台分页实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans。Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让阅读页左缘右拖翻上一页、右缘左拖翻下一页，并避免章节读取和整章 TextKit 排版阻塞主线程。

**Architecture:** 保留现有 `NavigationStack`、`ReaderPage` 与按章分页模型。阅读器隐藏系统返回按钮并提供显式返回；分页输入在主线程快照后交给后台生成任务，使用代次标识阻止过期章节/布局结果覆盖当前状态。

**Tech Stack:** Swift 5、SwiftUI、UIKit/TextKit、XCTest、Xcode。

**Spec:** `docs/superpowers/specs/2026-12-11-reader-edge-swipe-design.md`

## Global Constraints

- 仅修改序读主工程 `XuDu`，不改其他源码快照。
- 左侧边缘向右拖为上一页；右侧边缘向左拖为下一页。
- 阅读页保留显式返回书架按钮；系统侧滑返回不得抢占翻页。
- 不改变垂直翻页映射、自动阅读或书签手势。
- 分页计算在后台执行，只有匹配当前章节和布局代次的结果才可应用。
- 不加入渐进分页或缓存淘汰机制。

## Review Focus

- 左/右相反方向拖动必须得到上一页/下一页映射；正交轴拖动不得误翻页。
- 首章第一页反向拖动不能退出阅读页或越界；章节边界继续使用现有行为。
- 快速切换字号/章节时，旧任务完成不能覆盖新章节或新布局。
- 空章节、读取失败或没有有效分页时必须结束加载状态并显示错误/空态。
- 阅读位置必须在重排和章节返回后仍映射到正确页，加载占位不能永久残留。

---

### Task 1: 水平翻页方向回归

**Files:**
- Modify: `XuDu/Models.swift`
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- Consumes: 现有 `ReaderPageSwipe.direction(translation:for:)`。
- Produces: 现有接口对明确的横向正/负位移分别返回 `.backward` / `.forward`；阈值与正交轴过滤保持一致。

- [ ] **Step 1: 增加方向测试**
  - 增加 `testHorizontalSwipeRightMovesBackward`：`CGSize(width: 96, height: 4)` 对 `.horizontal` 期望 `.backward`。
  - 增加 `testHorizontalSwipeLeftMovesForward`：`CGSize(width: -96, height: 4)` 对 `.horizontal` 期望 `.forward`。
  - 增加边界断言：小于 72pt 的水平位移和垂直主导位移都返回 `nil`。
- [ ] **Step 2: 运行测试确认方向行为**
  - Run: `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - Expected: 两个方向映射通过；若已有断言未覆盖实际缺陷，检查手势与系统导航边界交互的集成验证，不以辅助函数测试替代设备测试。
- [ ] **Step 3: 仅在测试揭示错误映射时修正辅助方向逻辑**
  - 保持生产翻页映射：`.forward` 调 `movePage(by: 1)`，`.backward` 调 `movePage(by: -1)`。
- [ ] **Step 4: 重跑方向测试**
  - Expected: 上一页/下一页方向、阈值和正交轴过滤均通过。

### Task 2: 阅读页接管边缘导航手势

**Files:**
- Modify: `XuDu/Views/ReaderView.swift`

**Interfaces:**
- Consumes: `@Environment(\.dismiss)` 和现有工具栏构建器。
- Produces: 阅读页隐藏系统返回按钮，并在导航栏前导位置提供带“返回书架”无障碍标签的 dismiss 按钮。

- [ ] **Step 1: 添加自定义返回按钮**
  - 在 `ReaderView` 使用 `@Environment(\.dismiss)`；通过 `.navigationBarBackButtonHidden(true)` 隐藏系统边缘返回入口；在 `readerToolbar` 的 `.topBarLeading` 加入显式返回按钮。
- [ ] **Step 2: 构建并检查导航接口**
  - Run: `xcodebuild build -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - Expected: SwiftUI Toolbar 编译成功，书架 `NavigationLink` 结构不变。
- [ ] **Step 3: 在 iPhone 上验证手势优先级**
  - 左缘向右拖翻上一页且不退出阅读器；右缘向左拖翻下一页；点显式返回按钮回书架；第一页左缘拖动按现有章节边界规则停留/上一章，不触发系统返回。

### Task 3: 后台生成章节分页并隔离过期结果

**Files:**
- Modify: `XuDu/Views/ReaderView.swift`
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- Consumes: 现有 `ReaderPagination.makePages(paragraphs:chapter:size:font:textColor:lineSpacing:paragraphSpacing:) -> [ReaderPage]`。
- Produces: `ReaderPaginationConfiguration` 与 `ReaderPaginationInput`（均为 Sendable 纯值），`ReaderPaginationPage`（纯文本与 `ReadingPosition`），后台任务代次标识及加载状态；仅当前代次可设置 `pages/currentPageIndex/currentParagraph/currentOffset`。

- [ ] **Step 1: 定义分页输入/结果的可测试边界**
  - 为纯文本页范围与位置映射建立最小可测逻辑（新增 `ReaderPagination` 的 Sendable 输入快照/结果结构，或等价纯函数）；UIKit 的 TextKit 对象只在后台任务内部创建，不跨 actor 传递。
- [ ] **Step 2: 先写失败测试**
  - 测试跨多页长段落：生成页文本拼接后完整等于原文，页偏移单调且定位恢复到包含目标 offset 的页。
  - 测试章节/布局代次：较旧代次的完成结果不得覆盖新代次的页集。
  - 测试空正文/无有效页面时加载状态结束且页索引归零。
- [ ] **Step 3: 运行测试确认 RED**
  - Run: 定向运行 `XuDuTests` 中新增分页用例。
  - Expected: 代次隔离或恢复行为在实现前至少一项按预期失败；若无法测试 Task 时序，则将代次比较抽成纯函数并测其可见提交判定。
- [ ] **Step 4: 将章节读取与分页调度移出主线程**
  - 在导航到新章节时立即取消旧分页任务、增加代次、设置加载状态；章节磁盘读取和 TextKit 排版在后台执行。
  - 在尺寸/字号/字体/行距等布局变化时复用同一代次流程，保留当前 `ReadingPosition`，仅在最新任务返回后映射当前页。
  - 回到主线程应用结果前比较代次及章节；丢弃旧结果。处理空页与错误分支，确保加载状态关闭。
  - 阅读页显示加载指示器期间仍显示背景与工具栏，不让旧页误充新章节内容。
- [ ] **Step 5: 运行定向测试确认 GREEN**
  - Expected: RED 测例通过，旧代次无法覆盖最新页集，页文本与阅读位置保持正确。
- [ ] **Step 6: 运行完整测试套件**
  - Run: `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - Expected: 所有现有导入、持久化、分页和新增方向测试通过。
- [ ] **Step 7: 验证设备交互与长章节流畅性**
  - 在 iPhone 模拟器或真机打开长 TXT/EPUB，快速切章节、快速连翻、改字号后继续翻页；检查正文最终出现、旧章节内容不闪回、控件可响应、阅读位置可恢复。

### Task 4: 最终检查与源码交付

**Files:**
- Inspect: 全部变更的 `XuDu` 源码与 `XuDuTests/BookTests.swift`
- Deliver: 修复后的 `XuDu` 源码目录或压缩包

- [ ] **Step 1: 检查差异与项目状态**
  - Run: `git status --short` 和 `git diff --check`（若目标目录无 Git 元数据，记录并改用基线逐文件比较）。
- [ ] **Step 2: 对照设计检查范围**
  - 确认导航、并发分页、过期任务、错误和空页处理符合设计，未改其他快照。
- [ ] **Step 3: 交付源码**
  - 将完整修复后的 `XuDu` 工程打包为独立 ZIP 并发送给用户；若缺少 Xcode，明确标注尚未完成 iOS 构建/设备验证。
