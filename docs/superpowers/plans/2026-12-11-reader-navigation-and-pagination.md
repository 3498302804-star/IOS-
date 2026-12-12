# 序读阅读体验优化实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans。Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 完善序读连续阅读、章节定位、全书搜索与搜索返回，同时保留已修复的双向边缘翻页和流畅排版。

**Architecture:** 保留 `NavigationStack`、现有章节文件格式与 `ReadingPosition`。横向模式继续使用 TextKit 页面；上下模式显示一整章可滚动 `UITextView`。章节读取、排版和全书搜索在后台执行，通过 generation 丢弃过期结果。搜索命中使用段落及 UTF-16 偏移定位并高亮，当前阅读位置仅在内存中暂存，供“回到原阅读位置”恢复。

**Tech Stack:** Swift 5、SwiftUI、UIKit/TextKit、XCTest、Xcode。

**Spec:** `docs/superpowers/specs/2026-12-11-reader-edge-swipe-design.md`

## Global Constraints

- 仅修改序读主工程 `XuDu`；不删除旧版本目录或 IPA。
- 横向模式左缘右拖上一页、右缘左拖下一页；系统返回不抢手势，显式返回书架按钮常驻。
- “上下”模式显示当前整章连续正文；自动阅读每个间隔滚动约 `0.85 * viewportHeight`，章末进入下一章。
- 排版设置变化期间保留旧正文/页面，最新排版结果就绪后原子替换。
- 添加书签入口始终显示清晰图标。
- 目录打开自动滚到当前章节，显示章节编号、标题和当前段落进度。
- 搜索当前书全章段落，大小写不敏感、连续子串匹配，结果按章节/段落顺序。
- 搜索结果跳转后高亮命中词；首次跳转保存原阅读位置，并可反复返回该位置；返回后清除临时搜索状态。
- 搜索、章节读取和排版只应用最新 generation 的后台结果。
- 不实现跨书、模糊或拼音搜索；不改变磁盘书籍格式。
- 旧源码清理单独进行，不属于本计划。

## Review Focus

- 中文、多行段落和 UTF-16 字符偏移在连续滚动、搜索跳转和恢复之间一致。
- 正文重排等待期间旧内容保留，最新结果原子替换，过期结果不能覆盖或结束新任务的加载状态。
- 手动滚动、自动阅读与章节末推进并发时只切换一次章节。
- 空查询、空白查询、无匹配、多匹配和大小写不同的查询返回稳定结果。
- 连续点击多个搜索结果仍返回首次搜索前的位置，不覆盖备份位置。
- 目录跳章清除搜索高亮/返回状态，并从所选章节开头开始。

---

### Task 1: 横向导航、稳定重排和常驻书签按钮

**Files:**
- Modify: `XuDu/Views/ReaderView.swift`
- Modify: `XuDu/Models.swift`（仅在方向契约缺失时）
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- Uses existing `ReaderPageSwipe.direction(translation:for:)` and generation predicate.
- Reader view retains current visible pages while a replacement generation is pending; toolbar bookmark action remains present while immersive controls are hidden.

- [ ] **Step 1: 写回归测试**
  - 左缘右拖的水平向量返回 `.backward`；右缘左拖返回 `.forward`。
  - 竖向主导拖动及小于 72pt 的位移不触发横向翻页。
  - 最新 generation 才允许提交；请求等待期间当前已提交页面仍为可展示状态。
- [ ] **Step 2: 尝试 XCTest 验证 RED**
  - Run: `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - 若无 Xcode，记录工具缺失，不伪称看见 RED。
- [ ] **Step 3: 实现稳定重排和工具栏入口**
  - 布局变更开始时不清空已显示页；后台页就绪后仅由当前 generation 替换。
  - 书签按钮移出受 `isShowingControls` 条件控制的工具组，设置清晰的 bookmark SF Symbol 与无障碍标签。
- [ ] **Step 4: 再次运行定向测试并核对导航**
  - 确认横向方向契约及页集提交状态符合预期；系统返回仍由自定义返回按钮替代。

### Task 2: 上下模式连续整章阅读

**Files:**
- Modify: `XuDu/Views/ReaderView.swift`
- Modify: `XuDu/Models.swift`
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- Consumes: `ReaderPaginationPage`、章节段落、`ReadingPosition`。
- Produces: vertical mode `ReaderContinuousTextView`，输入为整章 attributed text 与高亮 ranges；滚动回调输出章节/段落/UTF-16 offset；可按该位置 programmatically scroll。

- [ ] **Step 1: 写位置映射测试**
  - 纯函数把段落列表转换为段落范围及 UTF-16 全文；验证中文、多段换行、段首和段内偏移双向映射。
  - 自动阅读距离为 viewport 的 85%；EOF 只触发一次下一章加载。
- [ ] **Step 2: 运行定向 XCTest 验证 RED**
  - Expected: 当前逐页 vertical 路径不提供连续文本位置映射。
- [ ] **Step 3: 实现整章 UITextView 滚动视图**
  - vertical 模式使用单个可滚动、不可编辑 UITextView 显示完整章节；非 vertical 保留现有分页视图。
  - 保持字体、文字颜色、行/段间距、边距和背景一致。
  - 滚动回调将 `contentOffset` 通过 TextKit 映射为 `ReadingPosition` 并走现有防抖持久化。
- [ ] **Step 4: 实现跳转、恢复和自动阅读**
  - 当前章加载/设置重排完成后定位到保存的段内偏移。
  - 自动阅读按 `0.85 * viewportHeight` 平滑滚动；到章末一次性启动下一章；背景/暂停时停止并保存。
- [ ] **Step 5: 运行连续阅读与边界测试**
  - 验证段落完整、偏移往返、章节末唯一推进和设置后位置恢复。

### Task 3: 目录当前章定位

**Files:**
- Modify: `XuDu/Views/ReaderView.swift`
- Modify: `XuDu/Models.swift`（仅当需要独立进度格式化函数）
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- `ContentsView(book:selectedChapter:currentPosition:selectChapter:)` 接收当前阅读位置。
- `ContentsRow` 展示章节序号、标题及仅当前章节显示的“第 N / M 段”。

- [ ] **Step 1: 写进度文本测试**
  - paragraph 为 4、当前章 20 段时显示“第 5 / 20 段”；空章节不越界。
- [ ] **Step 2: 验证 RED**
- [ ] **Step 3: 用 ScrollViewReader 定位选中章节**
  - 每行 id 使用章节索引；sheet 出现后滚到 selectedChapter 并高亮当前行。
  - 选择其他章节清除搜索临时状态，再由连续滚动/分页模式从章节开头进入。
- [ ] **Step 4: 运行目录模型测试与静态检查**

### Task 4: 全书搜索、命中高亮和返回原位置

**Files:**
- Create: `XuDu/BookSearch.swift`（若新增文件，需在 `project.pbxproj` app target Sources 注册）
- Modify: `XuDu/Views/ReaderView.swift`
- Modify: `XuDu/Models.swift`
- Modify: `XuDu.xcodeproj/project.pbxproj`（仅创建新文件时）
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- `BookSearchResult: Identifiable, Sendable { id: UUID, position: ReadingPosition, excerpt: String, matchRanges: [Range<Int>] }`，`matchRanges` 为段内 UTF-16 ranges。
- `BookSearch.search(query: String, chapters: [[String]]) -> [BookSearchResult]`。
- Search sheet 由 `search(query:)` 的后台 Task 填充，选择结果回调接收 `BookSearchResult`。

- [ ] **Step 1: 写搜索函数测试**
  - 多章节、多段命中按原书顺序；重复命中范围完整；大小写不敏感；空白 query 返回空；中文连续 substring 命中 offset/range 精确。
- [ ] **Step 2: 运行定向测试验证 RED**
- [ ] **Step 3: 实现纯值搜索函数**
  - 按字符边界构造 ranges，统一 UTF-16 坐标，excerpt 限定长度但 ranges 相对完整原段。
- [ ] **Step 4: 新增搜索 sheet 与过期任务保护**
  - 从阅读菜单打开；后台逐章用 `LibraryDisk.readChapter` 扫描；query generation 变化时丢弃旧结果；提供无结果、空查询和加载状态。
- [ ] **Step 5: 命中跳转并可恢复原位置**
  - 第一次选择结果前保存原 `ReadingPosition`；其后继续点其它结果不覆盖原位置。
  - 更新当前章节/段落/offset，在 UITextView 中滚到命中字符并高亮；横向模式先异步生成页面，再滚到含该 offset 的页，并通过 TextKit/UITextView selection 或 attributed highlight 高亮命中。
  - 显示“回到原阅读位置”；触发后恢复暂存位置，清空 backup 与搜索高亮。
  - 手动目录跳章/用户继续翻阅时，按实现约定保留返回按钮直到显式返回；若用户开始普通阅读移动，记录设计裁定并测试。
- [ ] **Step 6: 运行搜索单测**

### Task 5: 最终检查与交付

**Files:**
- Modify: `README.md`
- Inspect: 全部源文件、测试与 `project.pbxproj`
- Deliver: `XuDu-1.7-edge-swipe-pagination-fix-clean.zip`（更新为最新完整源码包）

- [ ] **Step 1: 运行完整 XCTest**
  - `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - 若当前 Windows 没有 Xcode，记录无法运行，不宣称通过。
- [ ] **Step 2: 静态检查**
  - 检查 Swift 界面条件、Sendable/actor 边界、Xcode project 引用、冲突标记、ZIP 文件清单和压缩完整性。
- [ ] **Step 3: iPhone 手动验证清单**
  - 上下连续滚动/自动阅读/章末切换；设置中正文不闪白；书签图标可见；目录定位当前章；跨章搜索、命中高亮、返回原处、无匹配状态。
- [ ] **Step 4: 更新 README 并重新打包发送完整源码**
