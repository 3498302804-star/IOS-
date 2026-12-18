# 序读全书搜索优化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 减少长篇书籍连续输入时无效的磁盘读取和内存占用。

**Architecture:** `BookSearch` 负责可取消的防抖和逐章匹配；`ReaderView` 管理搜索任务的生命周期和结果发布。保留现有搜索页与磁盘读取接口。

**Tech Stack:** Swift、SwiftUI、Foundation、Swift Concurrency、XCTest。

**Spec:** `docs/superpowers/specs/2026-12-18-book-search-performance-design.md`

## Global Constraints

- 保持 iOS 17 及以上，不新增依赖，不改变书库格式或界面布局。
- 本轮不加入缓存或索引。
- 不改变搜索数量和匹配规则。
- Windows 无 Xcode；这里不把源码检查或打包结果视为 iOS 编译、XCTest 或真机性能验证。
- 当前主工程是本地源码目录，不初始化 Git，不覆盖旧源码包或旧副本。

## Review Focus

- 快速连续输入：延迟未结束不读盘，取消的查询不读下一章或发布结果（任务 1）。
- 关闭搜索页再打开：取消正在进行的任务，保留已完成结果，恢复未完成查询（任务 1）。
- 清空或输入纯空白：立即取消，不开始读取，不显示旧结果（任务 1）。
- 章节文件无法读取：保留现有错误和重试，不把半本书的结果当成完整结果（任务 1）。
- 混排 emoji 的多章节、多次命中：保持结果顺序、偏移和命中长度（任务 1）。

### 任务 1：防抖、逐章搜索和页面生命周期

**Files:**
- Modify: `XuDu/Models.swift` — 查询执行、逐章读取回调及取消检查。
- Modify: `XuDu/Views/ReaderView.swift` — 创建、取消和恢复查询；仅当前请求可以发布结果。
- Test: `XuDuTests/BookTests.swift` — 延迟、取消、空白查询、错误及结果兼容。

**Interfaces:**
- 现存 `LibraryDisk.readChapter(bookID: UUID, index: Int) throws -> [String]`、`BookSearchResult`、`BookSearchInput` 和 `BookSearchBatch` 不改变。
- 新增 `BookSearch.run(query: String, chapterTitles: [String], sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }, loadChapter: (Int) throws -> [String]) async throws -> [BookSearchResult]`，让测试可控制睡眠、记录读章顺序。保留现有 `BookSearch.search(query:chapters:chapterTitles:)` 签名及匹配语义；二者共用段落匹配实现。

- [x] 在 `BookTests` 添加以下回归断言（用注入的 `sleep`，不等待真实时钟）：
  - `testBookSearchWaitsBeforeReadingChaptersAndPreservesMatchPositions`：`sleep` 收到 `.milliseconds(250)` 时 `reads == []`；查询 `apple`，章节为 `[["Apple apple", "😀APPLE"], ["中Apple文", "另一段"]]`，读取顺序为 `[0, 1]`，命中位置 `(0,0,0)、(0,0,6)、(0,1,2)、(1,0,1)`，长度均为 `5`。
  - `testBookSearchDoesNotReadWhenDelayIsCancelled`：注入 `sleep` 抛 `CancellationError()`，断言向上传递取消且 `reads == []`。
  - `testBookSearchStopsReadingAfterCancellationDuringScan`：用自身任务的取消句柄在读取第 0 章时取消，断言抛 `CancellationError` 且 `reads == [0]`。
  - `testBookSearchSkipsDelayAndReadForWhitespace`：对 `" \n\t"` 断言没有延迟调用、没有读取、结果为空。
  - `testBookSearchPropagatesReadFailureWithoutScanningRemainingChapters`：第 1 章抛测试错误，断言收到相同错误且 `reads == [0, 1]`，随后一次新查询可完整读取 `[0, 1, 2]`。
- [ ] 在 macOS 用 `xcodebuild -project XuDu.xcodeproj -scheme XuDu -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -only-testing:XuDuTests/BookTests test` 验证红灯，预期先因 `BookSearch.run` 尚未定义而失败；`SIMULATOR_ID` 取本机已启动模拟器的 UUID。Windows 无 Xcode 时记录未运行，不模拟红灯。
- [x] 实现 `BookSearch.run`：先规范化空白，再调用 `sleep(.milliseconds(250))`；在读章前、读章后和匹配循环中检查取消。每章单独扫描，累积命中结果，不累积所有章节正文。同段落的重叠命中仍按现有规则处理。
- [x] 接入 `ReaderView.scheduleBookSearch()`：取消并清理旧任务；只有当前 generation 可以发布结果。通过搜索页呈现状态变化取消未完成任务并清理等待状态，保留关键词与已完成结果；重新打开时仅重启被关闭打断的查询。读章错误走现有错误/重试界面。取消不显示错误、不改变阅读位置。
- [ ] 在同一 Xcode 测试命令下验证新增用例和现有高亮、返回原位回归。用模拟器快速改词、清空、关闭后重开两次（分别在未完成和已完成状态），验证没有过时结果或卡在“正在搜索”；保留关键词和合适的结果。**当前：Windows 无 `xcodebuild`，XCTest 和模拟器验证未运行；14 个 Swift 文件已通过静态语法解析。**
- [x] 独立审查后，在关键词绑定写入时同步废止旧查询，并在发布前核对当前关键词；已加改词和清空的匹配判定测试。
- [ ] 交付前生成独立于旧包的新源码 ZIP，仅收录主工程源码、项目配置、文档和现有工作流，并校验 ZIP 内容。
