# 全局屏幕亮度实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让书架和阅读页共用同一设备亮度，切换与滑块调整均平滑过渡。

**Architecture:** 新增应用级 `ScreenBrightnessController`，由书架根视图持有并观察 scene phase、`readerBrightness` 与 `readerEyeProtection`。控制器保存前台会话开始前的系统亮度，以 CADisplayLink 平滑过渡到目标；离开活动状态时渐变恢复原亮度。`ReaderView` 不再单独写入或恢复系统亮度。

**Tech Stack:** Swift 5、SwiftUI、UIKit、XCTest、CADisplayLink。

**Spec:** `docs/superpowers/specs/2026-12-14-shared-screen-brightness-design.md`

## Global Constraints

- 书架、阅读页及其导航过渡期间亮度保持一致。
- 保留现有亮度滑块、持久化键和护眼模式的亮度上限。
- 用户离开应用后不遗留应用设置的系统亮度。
- 不修改主题背景色、阅读文字颜色或亮度设置界面。

## Review Focus

- 初始亮度低于/高于目标时，过渡单调、不超调；由 `BookTests` 测试插值边界。
- 护眼模式开启/关闭时目标亮度分别受 0.68 上限约束/不受约束；由 `BookTests` 覆盖。
- inactive/background 来回切换时保留同一原始亮度基线，不把渐变中间值误认成系统原亮度；由控制器会话逻辑与生命周期检查覆盖。
- 用户在应用前台期间修改系统亮度后再离开，恢复的基线应仍是进入前捕获值；由控制器会话逻辑与 lifecycle 检查覆盖。
- 阅读器设置页开关/关闭或章节切换不应捕获新基线或恢复系统亮度；由删除 `ReaderView` 局部写入并检查调用点覆盖。

---

### Task 1: 亮度目标与过渡策略

**Files:**
- Modify: `XuDu/Models.swift`
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- Produces: `ScreenBrightnessPolicy.target(brightness:eyeProtection:) -> Double`，结果限制在 `0...1`，护眼时上限为 `0.68`。
- Produces: `ScreenBrightnessPolicy.interpolate(from:to:progress:) -> Double`，progress 夹到 `0...1`，使用 smoothstep 缓动且不超出端点范围。

- [ ] **Step 1: 写失败测试**
  - `testScreenBrightnessTargetClampsValuesAndCapsEyeProtection` 覆盖负数、超过 1、护眼 0.9 得 0.68、非护眼 0.9 得 0.9。
  - `testScreenBrightnessInterpolationIsBoundedAndSmooth` 覆盖 progress 0/0.5/1 和 progress 越界。
- [ ] **Step 2: 执行测试确认 RED**
  - Run: `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - Expected: 当前没有 `ScreenBrightnessPolicy`，新测试无法编译；若 Windows 无 `xcodebuild`，记录环境限制，不伪称 RED。
- [ ] **Step 3: 实现纯亮度策略**
  - 在 `Models.swift` 新增 `ScreenBrightnessPolicy`，插值用 `t * t * (3 - 2 * t)`。
- [ ] **Step 4: 再运行定向 XCTest**
  - Expected: 两项策略测试通过。

### Task 2: 应用级亮度控制器与生命周期

**Files:**
- Create: `XuDu/ScreenBrightnessController.swift`
- Modify: `XuDu/Views/LibraryView.swift`
- Modify: `XuDu/Views/ReaderView.swift`
- Modify: `XuDu.xcodeproj/project.pbxproj`
- Test: `XuDuTests/BookTests.swift`

**Interfaces:**
- `@MainActor final class ScreenBrightnessController`
- `activate(target: Double)` 捕获当前系统亮度（仅首次进入前台时），启动平滑过渡。
- `updateTarget(_ target: Double)` 从当前设备亮度重定向过渡，不重置原亮度基线。
- `deactivate()` 平滑恢复原亮度；完成后清除会话基线。
- `LibraryView` 持有一个控制器实例，以共享的 `readerBrightness` 和 `readerEyeProtection` 驱动它；scene phase 为 `.active` 时激活/更新，其他 phase 时恢复。

- [ ] **Step 1: 写控制器策略/会话测试**
  - 验证开始活动会话后多次 `updateTarget` 不改变首次捕获的原亮度；结束会话恢复该原亮度。
  - 如控制器直接依赖 `UIScreen`，将目标/插值/会话状态留在可独立测试的策略值类型；不要在 XCTest 中修改真实设备亮度。
- [ ] **Step 2: 执行测试确认 RED**
  - Run: `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - Expected: 新会话测试在控制器/会话策略缺失时失败；无 Xcode 时记录限制。
- [ ] **Step 3: 新增控制器并注册工程**
  - 用 `CADisplayLink` 驱动约 0.24 秒 smoothstep 过渡；重定向时从当前 `UIScreen.main.brightness` 起步；停止/完成时 invalidate display link。
  - 只有首次进入前台捕获原亮度；deactivate 完成时恢复并清除基线。
- [ ] **Step 4: 在 `LibraryView` 持有控制器**
  - `@AppStorage` 读取既有键 `readerBrightness`、`readerEyeProtection`。
  - `.onAppear` 和 scene phase active 应用目标；目标设置变化时 update；inactive/background 和视图退出时 deactivate。
- [ ] **Step 5: 删除 `ReaderView` 的局部亮度抢占**
  - 移除进入时捕获、阅读中写亮度、退出/后台恢复亮度的状态与函数；保留电池监测、屏幕常亮和自动阅读生命周期。
- [ ] **Step 6: 运行全量 XCTest 和编译**
  - Run: `xcodebuild test -project XuDu.xcodeproj -scheme XuDu -destination 'generic/platform=iOS Simulator'`
  - Expected: 构建成功，亮度策略/会话测试及既有测试通过。

### Task 3: 交付

**Files:**
- Modify: `XuDu-1.7-edge-swipe-pagination-fix-clean.zip`

- [ ] **Step 1: 静态检查控制器只有应用根层所有者**
  - 确认 `UIScreen.main.brightness` 写入只在 `ScreenBrightnessController`，`ReaderView` 不再写入或恢复亮度。
- [ ] **Step 2: 更新源码归档并检查完整性**
  - `zip -r -FS ...` 后运行 `unzip -t`，确认新 Swift 文件和工程 Sources 引用都在包内。
