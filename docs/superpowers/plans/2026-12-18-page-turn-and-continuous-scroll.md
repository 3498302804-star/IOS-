# 序读翻页动画与上下连续阅读优化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让四种水平翻页模式呈现不同、稳定的动画，并让上下自动阅读持续平滑推进。

**Architecture:** `ReaderTurnStyle` 生成可测的动画描述；UIKit `PageTurnContainer` 独占水平动画并消费描述。新增的纯 `ReaderAutoScroll.advance` 计算显示帧间距；连续阅读视图的 `CADisplayLink` 控制器驱动 `UITextView`，手势和位置映射继续使用 UIKit 原生滚动。

**Tech Stack:** Swift、SwiftUI、UIKit、QuartzCore、XCTest；不新增依赖。

**Spec:** `docs/superpowers/specs/2026-12-18-page-turn-and-continuous-scroll-design.md`

## Global Constraints

- 保持 iOS 17 及以上和当前 Swift/UIKit/SwiftUI 架构。
- 不更换分页算法或 `UITextView` 阅读组件；不改变书籍数据、书签和阅读位置格式。
- 不改变目录、搜索、亮度、阅读外观或自动阅读速度控件。
- 水平页面步进只由 UIKit 容器动画；“减少动态效果”使水平翻页瞬时完成。
- 竖向每 85% 屏高花费设置菜单选定的 N 秒连续滚动；不改变水平模式的每页间隔语义。设置仍显示“每 N 秒”，说明文字和无障碍标签需表达竖向时滚动一个视口步进。
- 当前项目目录无 Git 元数据；修改主工程，保留旧源码 ZIP，并生成经过校验的新 ZIP。
- Windows 无 Xcode；不把语法检查、ZIP 校验当作 XCTest、编译或模拟器验证。

## Review Focus

- 正向和反向翻页：仿真绕相反页边转动，覆盖的入场边随方向改变，平移的两页同时反向移动（任务 1）。
- 减少动态效果、无动画及动画中再次翻页：即时切换并在容器中保留正确的当前页文本，不遗留透明或偏移的页面（任务 1）。
- 显示帧时间为零/负值、间隔小于等于零或极短章节：不产生 NaN、反向滚动或越过章节末尾（任务 2）。
- 手动拖动、暂停自动阅读、切换水平/上下模式、切章及退出页面：停止或重置显示帧驱动，并保留准确阅读位置（任务 2）。
- 长章节接近末尾和空章节：平滑滚动准确夹到最大位置，并且只触发一次下一章；无下一章时停止（任务 2）。

---

### Task 1: 统一并区分水平翻页动画

**Files:**
- Modify: `XuDu/Models.swift` — 可测的动画种类、方向和时长描述。
- Modify: `XuDu/Views/ReaderPageTurnView.swift` — 唯一动画驱动器、各模式视图状态、清理。
- Modify: `XuDu/Views/ReaderView.swift` — 翻页步进不再启动第二套 SwiftUI 动画；清理未使用的 `ReaderTurnStyle.transition` 代码。
- Test: `XuDuTests/BookTests.swift` — 动画描述与方向映射。

**Interfaces:**
- 新增 `ReaderTurnAnimationKind: Equatable, Sendable`，取值 `.pageCurl`、`.cover`、`.slide`、`.none`。
- 新增 `ReaderTurnAnimation: Equatable, Sendable`，字段 `kind: ReaderTurnAnimationKind`、`direction: ReaderPageTurnDirection`、`duration: TimeInterval`。
- 新增 `ReaderTurnStyle.animation(isForward: Bool, reduceMotion: Bool) -> ReaderTurnAnimation`：仿真 `0.46` 秒，覆盖 `0.34` 秒，平移 `0.28` 秒，无动画 `0` 秒；垂直样式返回 `.none`；启用 Reduce Motion 时任何样式返回 `.none`。

- [x] 在 `BookTests` 写 `testReaderTurnAnimationSeparatesHorizontalStylesAndDirection`：对仿真/覆盖/平移/无动画断言各自 kind 和时长分别是 `.pageCurl/0.46`、`.cover/0.34`、`.slide/0.28`、`.none/0`；仿真、覆盖、平移各自正向方向为 `.forward`、反向方向为 `.backward`；任何样式开 Reduce Motion 时均 `.none`；上下模式始终 `.none`。
- [ ] **未运行：** `xcodebuild -project XuDu.xcodeproj -scheme XuDu -destination 'platform=iOS Simulator' -only-testing:XuDuTests/BookTests/testReaderTurnAnimationSeparatesHorizontalStylesAndDirection test` 在 Windows 因 `xcodebuild` 不存在退出 127；未获得测试红灯结果。
- [x] 实现 `ReaderTurnStyle.animation(isForward:reduceMotion:)` 与上述模型；Reduce Motion 通过当前系统 `UIAccessibility.isReduceMotionEnabled` 传入。
- [x] 修改 `PageTurnContainer.display(_:)`：根据样式、方向和 Reduce Motion 只启动一个容器动画。仿真绕对应页边做透视旋转并显示阴影；覆盖仅移动并覆盖新页；平移使新旧页同时向相反方向移动；无动画立即显示新页。连续更新、布局变化和清理时归位并移除旧页。
- [x] 修改 ReaderView 翻页页码/章节状态更新，移除包裹页面步进的 `withAnimation(turnStyle.animation)`，使 UIKit 成为动画唯一驱动器；删除不再调用的 transition/modifier 与动画访问器。
- [ ] 执行同一 `BookTests` 用例及全套 `BookTests`；在模拟器依次从左右方向体验四种样式，并验证 Reduce Motion 与连续快速翻页没有空白页或残影。无法运行的项目明确记录。

### Task 2: 连续自动滚动和手动交互

**Files:**
- Modify: `XuDu/Models.swift` — 基于帧增量的纯滚动计算。
- Modify: `XuDu/Views/ReaderContinuousTextView.swift` — `CADisplayLink` 生命周期、自动步进和拖动通知。
- Modify: `XuDu/Views/ReaderView.swift` — 自动滚动启动/暂停/切章、下一章及最后一章、页面生命周期。
- Modify: `XuDu/Views/ReaderSettingsView.swift` — 自动阅读间隔文案和辅助标签与竖向“每 85% 屏高花费 N 秒”的语义一致。
- Test: `XuDuTests/BookTests.swift` — 速度、帧增量、边界、停止。

**Interfaces:**
- 替换 `ReaderAutoScroll.step(offset:viewportHeight:contentHeight:)` 为 `ReaderAutoScroll.advance(offset:viewportHeight:contentHeight:elapsed:interval:) -> ReaderAutoScroll?`，返回现有 `.scroll(to:)` 或 `.chapterEnd`。
- 当 `elapsed > 0` 且 `interval > 0` 时步长为 `elapsed * viewportHeight * 0.85 / interval`，返回位置最多到 `contentHeight - viewportHeight`；间隔不正或视口/内容高度无效返回 `nil`。若当前位置距末尾不超过一步则返回 `.scroll(to: maximumOffset)` 以连续走完剩余距离；已抵达末尾才返回 `.chapterEnd`。
- `ReaderContinuousTextView.AutoScrollController` 作为 `@MainActor` 类，提供 `attach(to:)`、`start(interval:onChapterEnd:)`、`stop()`；`CADisplayLink` 每帧传入真实 `targetTimestamp - timestamp` 并计算增量，章节末回调最多一次，`stop()` 失效帧并清理闭包。

- [x] 用字面期望写 `testContinuousAutoScrollAdvancesProportionallyToFrameTime`：视口 `600`、内容 `2_000`、间隔 `3`、当前 `0`、帧 `0.5` 秒得 `85`；相同参数帧 `1/60` 秒得约 `2.833333`；帧时间翻倍则位移翻倍。
- [x] 写 `testContinuousAutoScrollClampsAtChapterEndAndRejectsInvalidTiming`：视口 `600`、内容 `2_000`、最大偏移 `1_400`；当前 `1_390`、帧 `0.5`、间隔 `3` 先滚至 `1_400`；已处于 `1_400` 才返回 `.chapterEnd`；非正帧/间隔和无效尺寸返回 `nil`；没有可滚动内容立即返回 `.chapterEnd`。
- [ ] **未运行：** `xcodebuild -project XuDu.xcodeproj -scheme XuDu -destination 'platform=iOS Simulator' -only-testing:XuDuTests/BookTests test` 因 `xcodebuild` 不存在退出 127；未获得测试红灯结果。
- [x] 实现 `ReaderAutoScroll.advance`，只用有限且大于零的 `elapsed`、`interval` 计算位置；不让插值越过内容底端。
- [x] 在 `ReaderContinuousTextView.AutoScrollController` 中按间隔创建 `CADisplayLink`，通过新模型增量设置 `UITextView` 的 contentOffset；测试屏幕无关的帧计算仍留在 `ReaderAutoScroll`。
- [x] 将控制器绑定至 ReaderView 当前连续文本视图；上下自动阅读开启时启动，暂停、改速、换模式、切章加载、后台/退出时停止；新章节载入后如仍为自动阅读状态再启动。手动拖动开始时暂停自动阅读；末章读完停止。
- [x] 更新间隔设置的可见文案和 accessibility label：水平模式保留“每 N 秒”翻页语义；上下模式说明每 N 秒连续滚过 85% 屏高。
- [ ] **未运行：** `BookTests` XCTest 与模拟器交互无法在当前 Windows/Xcode 缺失环境运行；14 个 Swift 文件已通过 Tree-sitter 语法解析（非类型检查）。四种动画视觉、Reduce Motion、手动惯性、自动阅读速度及章节边界均待 macOS/iOS 设备验证。
- [x] 生成独立 ZIP，包含原项目文件与本次两份设计/计划；CRC、项目配置 XML/Plist/JSON 和逐文件内容校验通过。旧源码 ZIP 保持原样。
