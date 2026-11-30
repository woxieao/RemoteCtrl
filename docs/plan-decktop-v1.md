# Decktop V1 核心体验与基础能力开发计划

> **执行提醒**：遵循 `step-by-step-dev` skill；动手前先复习「踩坑与知识点」。

本计划将已对齐的 11 项 Decktop（`RemoteCtrl`）核心开发需求收敛为一份按依赖顺序推进的交付清单，覆盖灵动岛生命周期修复、Decktop 品牌更名与多语言、笔记本级触控板/双屏直点/压力触感/极简键盘/经典皮肤，以及零主机安装局域网发现。整体坚持复用现有控制器边界（`ViewportCamera`、`KeyboardController`、`PointerController`、`HapticFeedback`、`SessionLiveActivityManager`），在 Swift 6 严格并发零告警下逐项交付并同步回写 TaskFlow。

## 名词速查与唯一真源

- **Deck**：下半屏融合输入面，含 `UnifiedLaptopDeckSurface`（键盘/触控板主表面）与 `HardwareMouseButtonBar`（底部三段硬件条）。
- **DeckTheme**：Todo 10 引入的唯一皮肤真源（`Sources/SessionUI/DeckTheme.swift`），收敛底板、键帽、触控板、左右键与装饰元素配色与材质。
- **AppLanguageStore**：Todo 3 引入的唯一语言真源（`Sources/Core/AppLanguageStore.swift`），承载跟随系统与手动语种覆盖，所有可切换语种以母语原名维护在一份清单中。
- **TaskFlow 真源**：每个功能 Todo 标题括号内标注对应 `taskId`，单条 Todo 完成后按 `taskflow` skill 同步回写进度。

## 整份方案设计审视（Step 1）

1. **可复用**：`ViewportCamera`（`Sources/Viewport/ViewportCamera.swift`，`applyManualZoom` / `applyManualPan` / `viewPointToRemote`）已具备本地缩放与坐标换算，Todo 5 与 Todo 6 直接复用；`KeyboardController`（`Sources/Keyboard/KeyboardController.swift`，`beginTrackpadWindowSwitch` / `stepTrackpadWindowSwitch` / `endTrackpadWindowSwitch`）已具备窗口切换器状态机，Todo 6 直接复用；`HapticFeedback`（`Sources/Input/HapticFeedback.swift`）集中管理全部震动入口，Todo 7 直接在内部接入 `CoreHaptics`。
2. **冗余设计**：Todo 5 断开远端捏合缩放后，当场删除 `PointerController.sendPinchZoom` / `resetPinchAccumulator` / `pinchResidual` 与 `KeyboardController` 远端捏合通路；Todo 8 去掉物理左右键文字后当场删除 `MouseButtonPairView.leftMark` / `rightMark`。
3. **重复造轮子**：局域网发现（Todo 11）基于已链接的 `Network.framework`（`project.yml`）直接组合 `NWBrowser` 与 `NWConnection`；压力触感（Todo 7）接入系统 `CoreHaptics.framework`，无第三方依赖。
4. **是否优雅**：基础修复与文案/国际化前置（Todo 1–3），避免后续新增界面反手补多语言或旧品牌名；输入手势与双屏直点紧接推进（Todo 4–6），手感与布局/皮肤收口在稳定手势之上（Todo 7–10），最后落独立连接模块（Todo 11）。
5. **更好的设计模式**：沿用既有分层（`Sources/Core`、`Sources/Connection`、`Sources/Input`、`Sources/Keyboard`、`Sources/Viewport`、`Sources/SessionUI`、`Sources/LiveActivity`、`Sources/App`），SwiftUI View 仅声明布局，状态与协议收敛于对应 Controller / Service。

**裁决**：方案整体沿用现有架构边界、复用率高，按 11 个功能 Todo + 固定末项拆解，待用户确认后进入 Todo 1 开发。

## Todo 列表

- [x] 1. 修复 App 退出后灵动岛残留 Bug（`t_1w7q1t2h`）（已合并为本提交）
- [x] 2. 工程展示名与文案统一更名为 Decktop（`t_blhdrevc`）（已合并为本提交）
- [x] 3. 多语言国际化与显眼语言切换入口（`t_iu2jfpgn`）（已合并为本提交）
- [x] 4. 触控板点击语义重构与两档触感（`t_vfrsiqd4`）（已合并为本提交）
- [x] 5. 双指互斥与本地视口屏幕放大（`t_7vw2vumv`）（已合并为本提交）
- [x] 6. Alt+Tab 快捷按钮与双屏直点协同（`t_c3voti9r`）（已合并为本提交）
- [x] 7. 修饰键 CoreHaptics 压力触感与视触反馈（`t_05861ejg`）（已合并为本提交）
- [x] 8. 触控板模式收敛、无字拟真左右键与首连引导（`t_3e9exym6`）（已合并为本提交）
- [x] 9. 1:1 复刻 iOS 原生样式的极简自绘键盘（`t_1g2t167l`）（已合并为本提交）
- [x] 10. 经典笔记本皮肤体系与首批 5 套预设（`t_i1f53tso`）（已合并为本提交）
- [x] 11. 零主机安装自动发现本地设备（`t_bwooaww3`）（已合并为本提交）
- [x] 12. 本轮改动梳理与冗余/过时代码清理（已合并为本提交）

---

## Todo 1：修复 App 退出后灵动岛残留 Bug（`t_1w7q1t2h`）

- **文件**：
  - `Sources/LiveActivity/SessionLiveActivityManager.swift`（`SessionLiveActivityManager.start` / `update` / `end` / `beginBackgroundGracePeriod` / `restartActivity` / `endAllActivities`）
  - `Sources/App/DuoRDPApp.swift`（`DuoRDPApp`）
  - `WidgetExtension/DuoRDPWidgetBundle.swift`（`SessionLiveActivityWidget`）
- **问题**：
  - `DuoRDPApp` 未挂载 `UIApplicationDelegateAdaptor`，用户上划杀进程时未触发清理；`end()` 仅启动异步 `Task`，进程终止前无法完成结束调用。
  - `ActivityContent(state: state, staleDate: nil)` 未设过期时间，进程被系统回收后灵动岛持续显示已连接。
  - App 冷启动未清理历史孤儿 Activity；`beginBackgroundGracePeriod` 30 秒宽限期到期回调只结束后台任务，未收尾灵动岛。
- **改法**：
  - 改前：`DuoRDPApp` 无 AppDelegate；`SessionLiveActivityManager` 无冷启动清理与同步终止入口；`staleDate: nil`；`beginBackgroundGracePeriod` 到期仅调 `endBackgroundGracePeriod()`。
  - 改后：
    1. 在 `SessionLiveActivityManager` 新增静态 `cleanupOrphanedActivities()` 与 `endAllActivitiesSynchronously(timeout:)`（通过 `DispatchSemaphore` 在终止窗口内短等待结束全部 Activity）。
    2. 在 `DuoRDPApp` 挂载 `UIApplicationDelegateAdaptor`，`application(_:didFinishLaunchingWithOptions:)` 在无活跃会话时清理孤儿 Activity，`applicationWillTerminate(_:)` 同步调用 `endAllActivitiesSynchronously`。
    3. `restartActivity` / `updateActivity` 为 `ActivityContent` 写入合理 `staleDate`（例如后台进入时设短期过期），`beginBackgroundGracePeriod` 到期回调主动结束 Activity 或置为断开态。
    4. `SessionLiveActivityWidget` 读取 `context.isStale`，过期时渲染灰色断开态文案。
- **为什么**：`applicationWillTerminate` 返回后进程立即被内核回收，纯异步 `Task` 往往被截断；叠加 `staleDate` 与冷启动清理可覆盖强杀、崩溃、系统后台回收全部路径。

---

## Todo 2：工程展示名与文案统一更名为 Decktop（`t_blhdrevc`）

- **文件**：
  - `Resources/Info.plist`（`CFBundleDisplayName`、`NSLocalNetworkUsageDescription`）
  - `Sources/Connection/HostListView.swift`（`HostListView.body` 导航标题）
  - `Sources/SessionUI/InputGuideSheet.swift`（展示文案）
  - `Sources/App/DuoRDPApp.swift`（`.onOpenURL`）
  - `WidgetExtension/DuoRDPWidgetBundle.swift`（`SessionLiveActivityWidget.resumeURL`）
  - `project.yml`（预留 Bundle ID 注释/配置位，暂保持 `com.remotectrl.duordp` 待账号占位锁定）
- **问题**：主屏幕显示名仍为 `DuoRDP`，首页标题为 `RemoteCtrl`，权限描述仍写 `DuoRDP` 且只提及 Windows，品牌展示割裂。
- **改法**：
  - 改前：`CFBundleDisplayName = DuoRDP`；`HostListView` `.navigationTitle("RemoteCtrl")`；权限描述仅含 `DuoRDP` / Windows；URL Scheme 仅认 `duordp`。
  - 改后：
    1. `Resources/Info.plist` 将 `CFBundleDisplayName` 改为 `Decktop`，更新 `NSLocalNetworkUsageDescription` 覆盖 Windows / Mac / Linux 局域网发现与直连，并在 `CFBundleURLSchemes` 同时支持 `decktop` 与既有 `duordp`。
    2. `HostListView` 导航标题与全仓用户可见 UI 展示文案（全仓 `rg "DuoRDP|RemoteCtrl"` 核对）统一改为 `Decktop`。
    3. `DuoRDPApp.onOpenURL` 同时兼容 `decktop://` 与 `duordp://` 拉回，保证已有灵动岛/OTA 平滑过渡。

---

## Todo 3：多语言国际化与显眼语言切换入口（`t_iu2jfpgn`）

- **文件**：
  - 新增 `Sources/Core/AppLanguageStore.swift`（`AppLanguage`、`AppLanguageStore`、字符串查找辅助 `L10n`）
  - 新增 `Sources/App/AppSettingsSheet.swift`（显眼设置页与顶部多语言切换卡片）
  - 新增 `Resources/Localizable.xcstrings`（或各语种 `.lproj/Localizable.strings`，与 `project.yml` 资源配置对齐）
  - `Sources/App/DuoRDPApp.swift`、`Sources/Connection/HostListView.swift`、`Sources/SessionUI/LowerInputDeckView.swift`、`Sources/SessionUI/RemoteSessionView.swift`、`Sources/SessionUI/InputGuideSheet.swift`、`Sources/SessionUI/RemoteSessionController.swift`、`WidgetExtension/DuoRDPWidgetBundle.swift`
- **问题**：当前所有 UI 文案均为硬编码中文，且首页缺少统一设置入口与显眼语言切换控件。
- **改法**：
  - 改前：文案散落硬编码在各 View/Controller，首页顶栏仅有日志与指南图标，无设置入口。
  - 改后：
    1. 建立 `AppLanguageStore`（唯一语种清单真源），支持 `.system`（默认跟随系统语言）及显式语种（首批完整覆盖 `简体中文`、`English`，结构预留 `日本語`、`한국어` 等扩展），每个语种始终以**母语原名**展示（如 `简体中文`、`English`、`日本語`、`한국어`），持久化到 `UserDefaults` 并通过 SwiftUI `.environment(\.locale, ...)` 实时生效。
    2. 在 `HostListView` 导航栏显眼位置放置设置入口（齿轮图标 + 清晰标签，保留日志与指南归位或并列），打开 `AppSettingsSheet`，顶部显著展示带地球图标的「语言 / Language」切换区。
    3. 抽取主机列表、主机表单、会话状态/断线重连提示、顶栏/更多菜单、输入指南与设置页全部用户可见文案进入本地化资源，更新 `project.yml` 确保资源打入 App 包。

---

## Todo 4：触控板点击语义重构与两档触感（`t_vfrsiqd4`）

- **文件**：
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`（`UnifiedLaptopDeckUIView` 触控板状态机 `touchesBegan` / `touchesMoved` / `touchesEnded` / `evaluateLockedTrackpadPendingTap`）
  - `Sources/Input/PointerController.swift`（`PointerController` 左/右键按压与点击接口）
  - `Sources/Input/HapticFeedback.swift`（`leftClick` / `rightClick` 两档差异化触感）
- **问题**：
  - 单指滑动光标过程中，另一指轻点触控板无法触发左键点击/进入拖拽；
  - 触控板单指长按未映射右键，且左键与右键的触感区分度不足。
- **改法**：
  - 改前：`.trackpadMove` 下追加第二指直接升级为双指滚轮/捏合，无法边滑边点；触控板长按无右键分支；`leftClick`（`light` 0.72）与 `rightClick`（`medium` 0.82）手感偏近。
  - 改后：
    1. **滑动中双指协同点击/拖拽**：处于单指滑光标态且移动手指未抬起时，支持两种触发路径——左手按底部物理左键（已有独立多点触控，确保与主表面抬手互不补发点击），或第二指在触控板轻点/按住（若第二指短按即抬起发一次左键点击且主指可继续移动；若第二指按住不放则立即按下左键进入拖拽，随主指继续移动，任一结束条件干净抬起左键且不补发单击）。
    2. **单指单击左键 + 长按 ≥360ms 右键**：单指落点静止超过 360ms 且未触发移动/多指时，触发一次右键点击（并标记该次触摸已消费，抬手不再补发左键）；短按抬手发左键单击。
    3. **两档可分辨触感**：`HapticFeedback.leftClick()` 保持轻脆短震，`HapticFeedback.rightClick()` 改为更沉稳的 `rigid` 高强度或双拍触感，与左键形成清晰指尖区分。
    4. **优先级仲裁**：长按右键触发后屏蔽同一轮双指轻点右键；物理 L/R 键按下期间屏蔽触控板手势补发点击，确保单次动作仅产生一次点击。

---

## Todo 5：双指互斥与本地视口屏幕放大（`t_7vw2vumv`）

- **文件**：
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`（`UnifiedLaptopDeckUIView` 双指判别与缩放/拖拽回调）
  - `Sources/Viewport/ViewportCamera.swift`（`ViewportCamera.applyManualZoom` / `applyManualPan` / `scale` 区间 `1.0...4.0`）
  - `Sources/Viewport/MetalViewportView.swift`（`Coordinator.handleTwoFingerPan` / `handlePinch` / `handleSinglePan`）
  - `Sources/Input/PointerController.swift`（删除 `sendPinchZoom` / `resetPinchAccumulator` / `pinchResidual`）
  - `Sources/Keyboard/KeyboardController.swift`（删除 `beginTrackpadPinchZoom` / `endTrackpadPinchZoom`）
  - `Sources/SessionUI/LowerInputDeckView.swift`（传入 `session.camera`）
- **问题**：
  - `UnifiedLaptopDeckUIView.evaluateLockedTrackpadPendingTap` 仅对比 `abs(spanDelta)` 与 `centroidDist`，缺少方向向量校验，双指滚动偶发误触发捏合。
  - 下屏触控板捏合当前发送远端 `Ctrl+Wheel`，会改动远端应用缩放比；需求改为本地视口屏幕放大（`1.0x~4.0x`），放大期间可同步拖拽、松手保持、捏回 `1.0x` 还原。
- **改法**：
  - 改前：触控板双指进入 `.trackpadPinchZoom` → `keyboard.beginTrackpadPinchZoom()` + `pointer.sendPinchZoom`；`ViewportCamera` 仅由上屏 `MetalViewportView` 手势驱动。
  - 改后：
    1. 当场删除 `PointerController.sendPinchZoom` / `resetPinchAccumulator` / `pinchResidual` 及 `KeyboardController.beginTrackpadPinchZoom` / `endTrackpadPinchZoom`。
    2. 在 `UnifiedLaptopDeckUIView` 引入**方向向量点积 + 比例阈值 + 抬手前锁死（Latch）**：计算两指相对起点位移向量 $\vec{v}_1, \vec{v}_2$，同向（余弦相似度 > 0.35 且质心移动达标）立即锁死 `.trackpadScroll` 直至全部抬手；相向/反向（余弦相似度 < -0.15 且间距比例变化 `|spanNow / initialPinchSpan - 1| >= 0.14` 或 `abs(spanDelta) >= 24pt`）锁死 `.trackpadLocalZoom`。
    3. `.trackpadLocalZoom` 直接驱动共享的 `ViewportCamera`（缩放区间收束为 `1.0...4.0`）：缩放同时叠加双指质心偏移调用 `applyManualPan` 实现边放大边拖拽；松手保持当前 `scale`（低于 `1.04` 时吸附回 `1.0` 正常分辨率）。
    4. `MetalViewportView` 保持 `scale > 1.04` 时单指/双指拖拽平移本地视野并边界钳位，最小 `1.0x` 为正常分辨率；更新 `InputGuideSheet` 中双指手势说明。

---

## Todo 6：Alt+Tab 快捷按钮与双屏直点协同（`t_c3voti9r`）

- **文件**：
  - `Sources/Keyboard/KeyboardController.swift`（新增 `isWindowSwitcherActive`、`triggerQuickWindowSwitch()`，复用 `beginTrackpadWindowSwitch` / `stepTrackpadWindowSwitch` / `endTrackpadWindowSwitch`）
  - `Sources/SessionUI/LowerInputDeckView.swift`（顶栏新增支持短按/长按/左右划的 `Alt+Tab` 快捷按钮视图）
  - `Sources/Viewport/MetalViewportView.swift`（`Coordinator.handleTap`）
  - `Sources/SessionUI/RemoteSessionView.swift`（向 `MetalViewportView` 透传 `keyboard` 或直点回调）
  - `Sources/Input/PointerController.swift`（新增 `directTap(at:)` 绝对定位点击）
- **问题**：
  - 顶栏快捷操作只有一次性点击按钮，缺少可短按秒切、长按呼出并选窗的 `Alt+Tab` 快捷钮。
  - 长按 `Alt+Tab` 打开窗口切换面板时，右手直接点击上屏窗口缩略图无法一步选中并释放 `Alt`；左手按住下屏 `Ctrl`/`Shift` 时，右手直点上屏未将待决修饰键提升为线上传输态并执行绝对点击。
- **改法**：
  - 改前：`LowerInputDeckView` 顶栏快捷按钮为普通 SwiftUI `Button`；`MetalViewportView.Coordinator.handleTap` 仅按当前 `pointer.mode` 转发给 `activeBehavior`。
  - 改后：
    1. 在 `KeyboardController` 暴露 `isWindowSwitcherActive`（`gestureHeldModifier != nil`）、`hasActivePointerModifier`（`Ctrl`/`Shift` 正处于触摸/粘滞/锁定态）及 `triggerQuickWindowSwitch()`（发送一次 `Alt+Tab` / `Cmd+Tab` 立即释放）。
    2. 在 `LowerInputDeckView` 左侧快捷区新增 UIKit/多手势 `WindowSwitchShortcutButton`：短按（< 220ms）触发 `triggerQuickWindowSwitch()` 秒切上一窗；长按（≥ 220ms）调用 `beginTrackpadWindowSwitch(forward: true)` 呼出切换器，手指不松左右划按步长调用 `stepTrackpadWindowSwitch`，松手调用 `endTrackpadWindowSwitch()`。
    3. 在 `MetalViewportView.Coordinator.handleTap` 中接入两项双屏直点优先级：
       - 若 `keyboard.isWindowSwitcherActive` 为真：通过 `camera.viewPointToRemote` 算准远端坐标 → `pointer.directTap(at: remote)` → `keyboard.endTrackpadWindowSwitch()` 一步切窗；
       - 若 `keyboard.hasActivePointerModifier` 为真：先 `keyboard.promotePendingModifiersForPointerAction()` 确保 `Ctrl`/`Shift` 已下发远端 → `pointer.directTap(at: remote)` 完成带修饰键绝对多选/连选。

---

## Todo 7：修饰键 CoreHaptics 压力触感与视触反馈（`t_05861ejg`）

- **文件**：
  - `project.yml`（`DuoRDP` target 依赖新增 `- sdk: CoreHaptics.framework`）
  - `Sources/Input/HapticFeedback.swift`（接入 `CHHapticEngine`、波形播放与旧机型安全回退）
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`（`touchesBegan` 预热、`touchesMoved` 监测 `UITouch.majorRadius` 面积突增与静止校验、键帽弹性形变动画）
  - `Sources/Keyboard/KeyboardController.swift`（新增修饰键重按即时生效分支 `hardwareModifierForcePressTriggered(_:)`，区分重按与 360ms 落锁）
  - `Sources/SessionUI/InputGuideSheet.swift`（补充重按与长按落锁差异说明）
- **问题**：当前修饰键仅依赖 `UIImpactFeedbackGenerator` 固定波形与单一 360ms 定时器，缺少低延迟微动双脉冲手感与「重按加速即时生效」通道。
- **改法**：
  - 改前：`HapticFeedback` 仅封装 UIKit Impact/Selection；修饰键只有轻点粘滞、双手同时按住与 360ms 落锁。
  - 改后：
    1. `project.yml` 链接 `CoreHaptics.framework`；`HapticFeedback` 懒加载并自动恢复 `CHHapticEngine`，提供高锐度（`sharpness` 0.85~1.0）瞬态微动波形（按下 + 轻回弹双脉冲），在不支持设备或引擎异常时自动回退至 `UIImpactFeedbackGenerator`；`touchesBegan` 立即预热。
    2. 在 `UnifiedLaptopDeckUIView` 记录修饰键落指初始 `majorRadius`（兼容支持硬件 `force` 的机型），当落指后 90~280ms 内静止且 `majorRadius` 增幅超过阈值（或 `force / maximumPossibleForce >= 0.65`）时，触发 `hardwareModifierForcePressTriggered(_:)`：立即进入持续按住态（下发远端修饰键按下 + 专属 `CoreHaptics` 清脆重按脉冲 + 键帽同帧弹性缩放动画），抬手干净释放，不进入 360ms 落锁。
    3. 轻按保持不动满 360ms 仍触发机械落锁（白边 + 锁图标），两者互斥且在 `InputGuideSheet` 写清手势差异。

---

## Todo 8：触控板模式收敛、无字拟真左右键与首连引导（`t_3e9exym6`）

- **文件**：
  - `Sources/SessionUI/HardwareMouseButtonBar.swift`（`MouseButtonPairView` 拟真无字左右键 + 纯触控板态中间切换钮收窄让位）
  - `Sources/SessionUI/LowerInputDeckView.swift`（顶栏右上角同源「键盘/触控板」切换按钮 + 首次连接一次性引导浮层）
  - 新增 `Sources/SessionUI/DeckOnboardingOverlay.swift`（一次性首连引导动画视图与 `UserDefaults` 持久标记）
- **问题**：
  - 底部左右物理键写有「左键 / 右键 / L / R」文字，视觉不够像真实笔记本硬件键。
  - 纯触控板态下中间切换钮占 32% 宽度，挤压左右物理键面积；顶栏右上角缺少同源切换入口。
  - 新用户首次连接不知道在键盘上直接滑动即可唤出触控板，也不知道可从右上角切换。
- **改法**：
  - 改前：`MouseButtonPairView` 使用 `leftMark` / `rightMark` 文字标签，三段固定 `0.34 / 0.32 / 0.34`；顶栏无键盘/触控板切换钮；无首连引导。
  - 改后：
    1. 删除 `MouseButtonPairView` 中 `leftMark` / `rightMark` 文字标签，改用真实笔记本左右键造型（微凹/顶边高光斜边、按压下沉内阴影、细腻居中缝线与微弱触感凸点/细条）；纯触控板态下将中间切换钮收窄为紧凑胶囊（命中热区保持 `>= 44pt`），把更多宽度让给拟真左右物理键。
    2. 在 `LowerInputDeckView` 顶栏右侧增加与 `session.deck.isTrackpadLocked` 同源的「键盘/触控板」切换微按钮。
    3. 新增 `DeckOnboardingOverlay`：首次进入图形会话且持久化标记为未展示时，在下屏展示轻量非阻塞引导动画（演示「键盘面滑动唤出触控板」+ 指向「右上角切换按钮」），点击已知晓或首次主动滑动/切换后写入持久标记，后续连接不再出现。

---

## Todo 9：1:1 复刻 iOS 原生样式的极简自绘键盘（`t_1g2t167l`）

- **文件**：
  - `Sources/Keyboard/KeyboardModels.swift`（新增 `KeyboardDensityMode`：`.full65` / `.compactPhone` 与手机键盘切层类型 `.alpha` / `.numeric` / `.symbols`）
  - `Sources/Keyboard/BaseKeyboardLayout.swift`（新增 1:1 iOS 手机布局生成方法 `makeCompactPhoneRows(layer:)`）
  - `Sources/Keyboard/KeyboardController.swift`（管理 `densityMode` 持久化、默认 `.full65` 及手机键盘 `123` / `#+=` / `ABC` 切层状态）
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`（`KeycapCanvasView` 支持 1:1 iOS 原生手机键盘几何比例、圆角、底部投影、灰白键帽配色与按压弹泡渲染）
  - `Sources/SessionUI/LowerInputDeckView.swift`（提供全键盘 ↔ iPhone 极简键盘快捷切换入口）
- **问题**：当前仅有一套 5 行 65% 物理键盘，在单手或轻度输入场景键帽偏密；需要新机默认保留 65% 全功能键盘展示专业能力，同时可一键切到 1:1 自绘复刻苹果原生 iPhone 键盘布局与样式（仍发硬件扫描码直驱远端输入法）。
- **改法**：
  - 改前：`BaseKeyboardLayout.makeRows()` 仅返回 5 行 65% 键盘；`KeycapCanvasView` 仅按深色物理键帽样式绘制。
  - 改后：
    1. 在 `KeyboardController` 新增持久化属性 `densityMode`（默认 `.full65`）与 `compactLayer`（`.alpha` / `.numeric` / `.symbols`）。
    2. 在 `BaseKeyboardLayout` 按 iOS 原生 4 行手机键盘精确比例实现字母层（`Q-P` 10 键、`A-L` 9 键居中缩进、`Shift + Z-M + ⌫`、`123 + 常用修饰/快捷 + Space + Return`）、数字标点层（`123`）与扩展符号层（`#+=`），全部映射标准远端硬件扫描码。
    3. `KeycapCanvasView` 在 `.compactPhone` 模式下按 iOS 原生键盘视觉规范绘制（键帽圆角、1pt 底边阴影、功能键与字符键明度分层、按下字符弹泡预览），同时保留顶部单行栏与顺手滑鼠手势。
    4. 在 `LowerInputDeckView` 顶栏/菜单提供快捷切换按钮，切态即刻生效并持久化。

---

## Todo 10：经典笔记本皮肤体系与首批 5 套预设（`t_i1f53tso`）

- **文件**：
  - 新增 `Sources/SessionUI/DeckTheme.swift`（`DeckThemeID`、`DeckTheme` 唯一真源、5 套经典预设 + 默认现代深灰、`DeckThemeStore` 持久化）
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`（底板、键帽、字体、修饰键高亮/落锁、Fn 副标、触控板材质与装饰细节读取 `DeckTheme`）
  - `Sources/SessionUI/HardwareMouseButtonBar.swift`（拟真左右键与中缝纹理读取 `DeckTheme`，支持 ThinkPad 红线/金属拉丝等特征）
  - `Sources/SessionUI/LowerInputDeckView.swift`（顶栏背景/分隔线读取 `DeckTheme` + 快捷菜单接入皮肤切换）
  - `Sources/App/AppSettingsSheet.swift`（新增可视化预览卡片式皮肤选择器）
- **问题**：Deck 视觉颜色与样式目前硬编码分散在 `UnifiedLaptopDeckSurface`、`HardwareMouseButtonBar` 与 `LowerInputDeckView`，不支持切换主题皮肤。
- **改法**：
  - 改前：各 UIView 内硬编码 `UIColor` 与圆角/描边参数。
  - 改后：
    1. 定义 `DeckTheme` 结构体与 `DeckThemeStore`（`@Observable` + `UserDefaults` 持久化），统一管理：底板材质与纹理、字符键/功能键/空格键配色与描边高光、键帽字体风格、Shift/Fn/落锁高亮色、触控板面板底色与边框、拟真左右键样式、装饰特征（如 ThinkPad 经典红点/红条、复古机斜纹槽）。
    2. 实现默认现代深灰 + 首批 **5 套经典预设**：
       - **Macintosh 1984**（经典暖米白机身 + 复古深褐/暖灰键帽 + 复古字形）
       - **PowerBook 经典**（石墨灰机身 + 深炭凹面键帽 + 经典银灰触控板）
       - **铝壳 MacBook**（阳极银白铝合金底板 + 黑色孤岛键帽 + 玻璃质感大触控板）
       - **ThinkPad 经典**（哑光碳黑底板 + 黑灰键帽 + 标志性小红点视觉点缀与红条拟真左右键）
       - **复古 Windows 机械（95/Model M 风）**（经典灰白双色键帽 + 硬朗立体斜边与深灰功能键）
    3. `UnifiedLaptopDeckSurface`、`HardwareMouseButtonBar`、`LowerInputDeckView` 全面消费 `DeckTheme`；在 `AppSettingsSheet` 与会话「更多」菜单提供带缩略预览的即时皮肤切换器（零闪烁，重启保留）。

---

## Todo 11：零主机安装自动发现本地设备（`t_bwooaww3`）

- **文件**：
  - 新增 `Sources/Connection/LocalDeviceDiscoveryService.swift`（`DiscoveredHost`、`LocalDeviceDiscoveryService`）
  - `Resources/Info.plist`（新增 `NSBonjourServices`：`_rfb._tcp`、`_ssh._tcp`、`_smb._tcp`、`_workstation._tcp`）
  - `Sources/Connection/HostListView.swift`（在 `HostEditorSheet` / `HostListView` 接入「附近设备」扫描与一键填入表单）
- **问题**：新用户每次添加局域网电脑必须手查 IP 与端口；电脑端无需安装任何辅助软件即可在局域网自动发现 Windows（RDP）、Mac（VNC/SSH）与 Linux（SSH）。
- **改法**：
  - 改前：`HostEditorSheet` 仅支持手动输入主机地址；`Info.plist` 仅有 `NSLocalNetworkUsageDescription`，未声明 `NSBonjourServices`。
  - 改后：
    1. `Resources/Info.plist` 补充 `NSBonjourServices` 声明（`_rfb._tcp`、`_ssh._tcp`、`_smb._tcp`、`_workstation._tcp`）。
    2. 实现 `LocalDeviceDiscoveryService`（基于系统 `Network.framework`）：
       - **Bonjour/mDNS 层**：用 `NWBrowser` 并行监听 4 类服务，毫秒解析出 Mac/Linux 主机名、IPv4 地址与对应协议；
       - **按需局域网探测层**：打开扫描时读取本机 Wi-Fi IPv4 与掩码（限 `/24` 及以内，防超大网段），以 32~48 并发、`NWConnection` 400ms 超时轻量探测 `3389 (RDP)`、`5900 (VNC)`、`22 (SSH)`，并对命中 IP 异步发 NetBIOS Name Query（UDP 137）或反向解析获取 Windows 计算机名；
       - **按 IP 融合去重**：合并同一台机器的多个协议标签（如同时开 RDP 与 SSH），视图关闭时立即取消全部探测任务释放连接。
    3. 在 `HostEditorSheet` 顶部提供「扫描局域网设备」折叠/弹窗入口，实时展示设备名、IP 与协议徽章，点击直接回填主机名、地址、协议与端口；局域网权限被拒时展示清晰的系统设置引导。

---

## Todo 12：本轮改动梳理与冗余/过时代码清理

> 本节是 step-by-step-dev 固定原文，禁止改写、删减、落地成符号清单。执行前从 skill 重新 `read_file` 原文并逐字比对，不一致先恢复。

**时机**：全部功能 todo commit 之后、Step 5 soft reset 之前。每个有本轮改动的仓库各走一遍下面六步，缺一步不得 commit。

**基准**：每个仓库的 base = 本轮第一个功能 todo commit 的父提交，写进汇报。

1. **读全量 diff**：`git diff <base>..HEAD`，逐文件、逐 hunk 读完。输出被截断就按文件分批读，直到每个文件都读过。只看 `--stat`、只 grep 某些符号，都算没读。
2. **新增 / 改动符号查调用方**：本轮新增或改了签名的函数、组件、hook、导出、配置项、DTO / 类型字段、参数、常量，逐个全仓 `rg` 找调用方。0 处 → 删。只剩 1 处且在同一模块 → 收进调用方文件，取消导出。
3. **删除符号查连带失效**：本轮删掉或改了语义的每个符号，顺着查它独占的东西：配置项、类型字段、import、辅助函数、样式、注释和文档里的引用。失去最后一个读取方的，一并删除。
4. **注释与文档逐句核对**：本轮新增或改动的每条注释、每段文档（含本轮自己写的），逐句对照代码现状核对。写错的改，过期的删。
5. **偏差回溯**：列出本轮每一条「与 plan 的偏差」和中途裁决，逐条检查它是否让更早 todo 已提交的代码、注释、文档、配置过时，过时的改。
6. **多份实现对齐**：同一能力有多份实现（跨仓库复制、同构组件、前后端各一份常量）时，逐项比对结构、导出、文件放置、命名，不一致的对齐。

**范围**：本轮 diff 触及的文件与符号，加上因本轮改动失去调用方的代码，不论是不是本轮写的。

**删还是问**：
- 全仓 `rg` 确认 0 调用 → 直接删，写进「清理项」，不问用户
- rg 查不全、说不清还在不在用的（按字符串 / 反射 / 配置名动态调用、跨仓库或外部系统调用、对外 HTTP 契约字段）→ `ask_question`，列清已查范围

**汇报必须包含以下四节，缺一节视为未完成**：
- **已读 diff 文件**：按仓库列出本轮 diff 的全部文件，与 `git diff --stat <base>..HEAD` 的文件数一一对上
- **清理项**：路径 + 符号 + 属于第几步 + 原因
- **查过但保留**：路径 + 符号 + 保留理由（有调用方写调用方位置）
- **存疑已问**：路径 + 符号 + rg 为什么查不全 + 用户答复；没有写「无」

### 本 plan 额外检查点

- 确认 `PointerController.sendPinchZoom` / `resetPinchAccumulator` / `pinchResidual` 与 `KeyboardController` 中远端捏合缩放通路无残留引用
- 确认 `HardwareMouseButtonBar` 去除文字后无残留 `leftMark` / `rightMark` 及死约束
- 确认 UI 展示层无残留 `DuoRDP` / `RemoteCtrl` 旧展示名（保留既有 URL Scheme `duordp://` 兼容）
<!-- 固定末项原文 END -->

---

## 提交与收尾

1. 每个功能 Todo（1–11）按 `step-by-step-dev` 走：**审核 → 开发 → 汇报 → 用户确认 → 单独 commit（不 push）**，并同步通过 `taskflow` 回写对应 `taskId` 的 Todo 进度与 commit 哈希。
2. 全部功能 Todo commit 完成后，执行 **Todo 12（本轮改动梳理与冗余/过时代码清理）** 并 commit。
3. 最后进入 **Step 5 收尾**：执行仓库整体验证（注意本机为 Windows，iOS Xcode 编译校验按工作区约定通过 CI / macOS 构建确认，源码静态检查 0 语法/并发问题）→ `git reset --soft <第一个功能 todo commit 的父提交>` → 整理本 plan 为最终方案 → 合格后自行最终 commit（不 push）并输出收尾汇报。

## 踩坑与知识点

### 知识点
- **灵动岛同步结束防主线程死锁与启停竞态**：`applicationWillTerminate` 运行在 `@MainActor`，同步等待清理全部 `Activity` 必须走 `Task.detached` 执行 `nonisolated static endAllActivities()` 再发 `DispatchSemaphore` 信号，避免阻塞主线程导致 `@MainActor` 死锁；同时用 `generation` 隔离 `start()` 与 `end()` 并发，防止秒连秒退残留幽灵 Activity（todo 1 / `Sources/LiveActivity/SessionLiveActivityManager.swift`）。
- **Swift 6 `withTaskGroup` 闭包约束**：嵌套函数不可捕获 `inout TaskGroup` 参数，并发限流应直接展开在 `withTaskGroup` 循环体内；`IPv4Address` 格式化优先直接读 4 字节 `rawValue` 避免 `%en0` 后缀与格式差异（todo 11 / `Sources/Connection/LocalDeviceDiscoveryService.swift`）。
- **Todo 12 清理项沉淀**：移除无调用方的 `DeckTheme.isLightDeckChrome`、`LocalDeviceDiscoveryService.localSubnetSummary` / `SubnetInfo`、`WindowSwitchShortcutButton.height`，并同步刷新 `LowerInputDeckView` 头部注释；额外检查点三项（远端捏合缩放、`leftMark`/`rightMark`、UI 旧品牌名）全仓 `rg` 0 残留。

### 踩坑记录
