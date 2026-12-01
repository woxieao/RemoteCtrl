# Decktop 架构重构与单测补齐计划（v2）

> **执行提醒**：遵循 `step-by-step-dev` skill；动手前先复习「踩坑与知识点」。

这一轮做三件事：把输入层和引擎接口里可测的纯逻辑抽到本地 Swift 包 `DecktopCore`，补上单测并接进 CI；用一套与协议无关的输入模型替换按 RDP 格式定义的引擎接口；把 SSH 从探测桩做成真正可用的终端（swift-nio-ssh 负责传输，SwiftTerm 负责终端仿真）。依据是 `architecture-review.md` 的 P0/P1 结论，FreeRDP 桥按通道拆分（P2-1）留到下一轮。

## 名词速查与唯一真源

- **DecktopCore**：新建的本地 SPM 包 `Packages/DecktopCore`，只 import Foundation，不含 UIKit / SwiftUI / FreeRDP。放模型、输入模型、编码器、状态机、策略。App target 通过 `project.yml` 的 `packages` 依赖它。
- **RemoteInput**：与协议无关的输入事件（指针移动、按键、滚轮、文本），唯一真源是 `DecktopCore/Input/RemoteInput.swift`。
- **LogicalKey**：与协议无关的键位标识（纯枚举，US 布局），唯一真源是 `DecktopCore/Input/LogicalKey.swift`。三张线上编码表（RDP 扫描码、X11 keysym、VT100 序列）只在各自的编码器文件里出现。
- **ModifierStateMachine**：自绘键盘和 iOS 键盘工具条共用的修饰键状态机（粘滞 / 按住 / 落锁）。
- **TrackpadGestureMachine**：触控板手势状态机，输入触点样本和时间，输出 `TrackpadIntent`。
- **Clock**：可注入时钟协议，状态机和调度器用它代替 `Task.sleep` / `ContinuousClock.now`，单测用 `ManualClock` 驱动。
- **InteractionTuning**：交互阈值（14pt、360ms、160ms 等）的唯一真源，放在 `DecktopCore/Tuning/InteractionTuning.swift`。

## 整份方案设计审视（Step 1）

1. **可复用**：`DisplayViewportReconciler.computeDesiredResolution`、`AddressParser`、`HostProfile` 解码迁移逻辑本身已经是纯函数，直接迁入包内补测试；RDP 证书 TOFU 的 Keychain 存取（`KeychainStore.trustedFingerprint` / `trustFingerprint`）SSH 主机指纹直接复用；`PointerBehavior` 两个策略保持原样。
2. **冗余设计**：要消掉的平行结构有 `HardwareModifierPhase` 和 `ModifierLatchState` 两套修饰键模型，`RemoteKeyDescriptor` 里并列的三种编码，`finishLockedTrackpadIfNeeded` 与 `resetEverything` 两份退出逻辑，两份「更多」菜单，两份铰链判定，`SSHTransportAdapter` 零实现协议。
3. **重复造轮子**：终端仿真用 SwiftTerm，SSH 传输用 Apple 的 swift-nio-ssh，两者都通过 `project.yml` 的 `packages` 引入；本仓已有的 `TerminalBuffer`（只处理 SGR 颜色和换行）在 SSH 终端 todo 中删除。
4. **是否优雅**：先删死代码、建测试管线，再改输入模型，最后接 SSH；SSH 键盘直接用输入模型 todo 产出的 VT100 编码器，不需要回头改。每个状态机迁入包内后，原来的 UIView / Controller 只负责适配和副作用。
5. **更好的设计模式**：沿用收敛器「上报事实 → 纯逻辑决策 → 外壳执行副作用」的写法；分层改由编译器检查（包内代码 import 不到 UIKit 和 App target）。

**裁决**：按 12 个功能 todo + 固定末项推进。

## Todo 列表

- [x] 1. 删除死 API 与失效配置（已合并为本提交）
- [x] 2. 建立 DecktopCore 包、单测 target 与 CI 门禁（已合并为本提交）
- [x] 3. 协议无关输入模型与三套编码器（已合并为本提交）
- [x] 4. 引擎接口与调用方迁移到 RemoteInput（已合并为本提交）
- [x] 5. ModifierStateMachine 统一修饰键并瘦身 KeyboardController（已合并为本提交）
- [x] 6. RemoteShortcut：按系统映射的快捷动作（已合并为本提交）
- [x] 7. TrackpadGestureMachine 与触控面拆分（已合并为本提交）
- [x] 8. 分辨率、重连策略纯化与错误类型化（已合并为本提交）
- [x] 9. 会话控制器收口与视图编排回收（已合并为本提交）
- [x] 10. SSH 传输：swift-nio-ssh 接入、认证与主机指纹（已合并为本提交）
- [x] 11. SSH 终端：SwiftTerm 渲染与键盘接入（已合并为本提交）
- [x] 12. 目录分层、交互常量与规则文档（已合并为本提交）
- [x] 13. 本轮改动梳理与冗余/过时代码清理（已合并为本提交）

---

## Todo 1：删除死 API 与失效配置

- **文件**：
  - `Sources/Core/RemoteEngineProtocols.swift`（`GraphicalDesktopEngine.sendTouchBegin/Update/End`、`EngineCapabilities.nativeMultiTouch / udpTransport / hardwareCursor`）
  - `Sources/Engines/RDP/FreeRDPGraphicalEngine.swift`、`Sources/Engines/VNC/RFBGraphicalEngine.swift`（对应实现）
  - `Sources/RDPBridge/FreeRDPClientBridge.h/.mm`（`sendTouch*WithID`、`sendExtendedMouseFlags`、`DuoInputKind::TouchBegin/Update/End/ExtendedMouse`、`DuoRDPConnectionOptions.enableMultiTouch`、`DuoRDPContext.rdpei` 与 RDPEI 通道分支）
  - `Sources/Connection/HostProfile.swift`（`enableMultiTouch` 字段、CodingKeys、编解码）
  - `Sources/Keyboard/KeyboardController.swift`（`isHardwareShiftActive`、`hardwareModifierPhase(for:)`、`isFnActive`、`releaseAllModifiers()`）
- **问题**：全仓递归检索，上述符号只在定义处出现，或者只被同样没有调用方的代码使用；`enableMultiTouch` 在编辑界面没有入口。
- **改法**：
  - 改前：协议强制每个引擎实现触摸方法；三个能力位只有声明；桥接层保留 RDPEI 通道和扩展鼠标通路。
  - 改后：全部删除。解码旧数据时 `enableMultiTouch` 键被忽略（`decodeIfPresent` 不再读取它，旧 JSON 里多出的键不影响解码）。
- **为什么**：后面 Todo 3/4 要重写引擎接口，先删掉不用的面，迁移量更小。

## Todo 2：建立 DecktopCore 包、单测 target 与 CI 门禁

- **文件**：
  - 新增 `Packages/DecktopCore/Package.swift`（`swift-tools-version: 6.0`，Swift 6 语言模式，库 `DecktopCore` + 测试 target `DecktopCoreTests`，测试用 Swift Testing）
  - 新增 `Packages/DecktopCore/Sources/DecktopCore/Model/HostProfile.swift`：从 `Sources/Connection/HostProfile.swift` 迁入 `HostProfile`、`EndpointTarget`、`AddressParser`、`VideoCodecPreference`、`TransportPreference`、`SSHAuthMethod`、`NetworkScope`（`NetworkScope` 去掉中文 rawValue）
  - 新增 `Packages/DecktopCore/Sources/DecktopCore/Model/RemoteProtocolKind.swift`：从 `Sources/Core/RemoteProtocolKind.swift` 迁入 `RemoteProtocolKind`（`shortTag`、`defaultPort`、`category`、`defaultKeyboardOS`）、`RemoteSessionCategory`、`RemoteKeyboardOS`
  - 新增 `Sources/Core/RemoteProtocolKind+UI.swift`：`ProtocolDescriptor`（只含展示字段：`displayName`、`systemImage`、`supports*`、占位文案、`setupHint`）、`accentColor`、`RemoteKeyboardOS.displayTitle`
  - 新增 `Sources/Connection/HostProfile+Display.swift`：三个偏好枚举的 `displayTitle`、`NetworkScope.displayLabel`、`HostProfile.effectiveDisplayName / subtitleSummary`
  - 新增 `Sources/App/DecktopCoreExports.swift`：`@_exported import DecktopCore`
  - 删除 `Sources/Connection/HostProfile.swift`、`Sources/Core/RemoteProtocolKind.swift`
  - `Sources/Connection/HostListView.swift`（`descriptor.defaultPort / defaultKeyboardOS` 改读 `profile.protocolKind`；`inferredScope.rawValue` 改 `displayLabel`）
  - `project.yml`（`packages: DecktopCore: path: Packages/DecktopCore`；`DuoRDP` target 依赖 `package: DecktopCore`）
  - `.github/workflows/build-ipa.yml`（新增 `unit-tests` job 跑 `swift test --package-path Packages/DecktopCore`，`build-ipa` 加 `needs: unit-tests`，单测不过不出包）
  - `.gitignore`（忽略 `.build/`）
  - 新增测试 `Packages/DecktopCore/Tests/DecktopCoreTests/AddressParserTests.swift`、`HostProfileCodingTests.swift`（后续 todo 的测试文件都放在这个目录）
- **问题**：仓库无测试 target；`HostProfile.transportPreference` 的默认值在 `init` 里是 `.tcpOnly`，解码缺省是 `.autoUDP`。
- **改法**：
  - 改前：模型和 UI 展示混在 `Sources/Core`、`Sources/Connection`，`RemoteProtocolKind` import SwiftUI；`ProtocolDescriptor` 与枚举各存一份默认端口。
  - 改后：模型进包，展示文案留在 App 侧 extension；App 模块通过 `DecktopCoreExports.swift` 统一可见包内类型；两处默认值统一为 `.autoUDP`（与已存数据的解码行为一致，已存主机不受影响）。
  - 单测覆盖：IPv4 / 域名 / `host:port` / `[::1]:3389` / 裸 IPv6 / 带 scheme；`classifyScope` 的 10/8、172.16–31、192.168、100.64 CGNAT、`.local`；旧版 `lanEndpoint/wanEndpoint` 记录迁移；缺字段时的默认值；`init` 与解码默认值一致；候选端点去重。
- **为什么**：先用最简单的纯代码打通「包 → 测试 → CI」整条链路，后续 todo 只往里加东西。`@_exported import` 集中在一个文件，因为本机无法编译，逐文件加 import 漏一处要到收尾才暴露。

## Todo 3：协议无关输入模型与三套编码器

- **文件**：
  - 新增 `DecktopCore/Input/LogicalKey.swift`（字母、数字、符号、功能键、方向、编辑键、修饰键的纯枚举；附 US 布局的 `init?(character:)`、`character`、`shiftedCharacter`、`isLetter`、`isModifier`）
  - 新增 `DecktopCore/Input/RemoteInput.swift`（`pointerMove(x:y:)`、`pointerButton(_:down:x:y:)`、`scroll(delta:horizontal:x:y:)`、`key(_:down:)`、`text(String)`）、`PointerButton`
  - 新增 `DecktopCore/Input/Encoders/RDPInputEncoder.swift`（`LogicalKey → (scancode, extended)`，指针与滚轮 → `PTR_FLAGS`，含负向滚轮补码，文本 → UTF-16 Unicode 事件）
  - 新增 `DecktopCore/Input/Encoders/RFBInputEncoder.swift`（有状态：按钮掩码；`LogicalKey → X11 keysym`，滚轮按钮位，文本 → Latin-1 或 `0x0100_0000 | codepoint`）
  - 新增 `DecktopCore/Input/Encoders/VT100InputEncoder.swift`（有状态：已按下的修饰键与 CapsLock；方向、Home/End、PgUp/PgDn、F1–F12、Ctrl+字母 → 控制字节、Alt → ESC 前缀、Shift / CapsLock 大小写与符号、回车 `\r`、退格 `0x7F`）
  - 新增测试 `RDPInputEncoderTests`、`RFBInputEncoderTests`、`VT100InputEncoderTests`（参数化表驱动）
- **问题**：`RemoteKeyDescriptor` 同时携带三种编码；扫描码表在 `Sources/SessionUI/RemoteKeyboardPresets.swift`；SSH 引擎用 `rdpScancode == 0x1C` 判断回车；VNC 引擎反向解码 RDP 指针标志。
- **改法**：
  - 改前：编码分散在 `RemoteKeyboardPresets`、`RFBGraphicalEngine.sendMouse/sendScroll`、`FreeRDPGraphicalEngine.sendScroll`、`SSHTerminalEngine.sendKey`、`KeyboardController.sendTerminalPhysicalKey`。
  - 改后：三张编码表各自只在对应编码器里出现，键值与现有实现逐项一致；本 todo 只新增包内代码和测试，App 侧暂不改动。
- **为什么**：编码器是纯函数，先单独落地并测全，Todo 4 迁移调用方时有测试兜底。`LogicalKey` 不另设数字编号，键位身份就是 case 本身，避免多一张没有读取方的编号表；指针事件自带坐标，因为 RDP 与 RFB 的每条指针报文都需要坐标。VT100 编码器自己跟踪修饰键，终端会话和图形会话发同一套按键事件。

## Todo 4：引擎接口与调用方迁移到 RemoteInput

- **文件**：
  - `Sources/Core/RemoteEngineProtocols.swift`：`send(_ inputs: [RemoteInput])` 放进基础协议 `RemoteSessionEngine`；`GraphicalDesktopEngine` 只剩 `events`、`sendClipboardText`、`requestResize`；`TerminalSessionEngine` 承载 `events`、`resizeTerminal`（Todo 11 补充 `sendRaw`）；`connect` 参数改为 `ConnectRequest`（端点、凭据、认证方式、初始分辨率、剪贴板、编码、传输）
  - `Sources/Engines/RDP/FreeRDPGraphicalEngine.swift`、`Sources/Engines/VNC/RFBGraphicalEngine.swift`、`Sources/Engines/SSH/SSHTerminalEngine.swift`：内部用对应编码器（RFB 编码器归 `ioQueue` 所有，VT100 编码器加锁）
  - `Sources/Keyboard/KeyboardModels.swift`（`KeyCap.descriptor / fnDescriptor` 改为 `key / fnKey: LogicalKey?`；`KeyboardQuickAction` 只保留 `modifiers + key`）、`Sources/Keyboard/BaseKeyboardLayout.swift`
  - `Sources/Keyboard/KeyboardController.swift`：持有 `(any RemoteSessionEngine)?`，所有按键（含修饰键按下/抬起）统一经 `send` 发出；删除终端专用转换
  - `Sources/Input/PointerController.swift`（改发 `RemoteInput`）、`Sources/Input/PointerBehavior.swift`（删除 `MouseButton`，统一用 `PointerButton`）、`Sources/SessionUI/HardwareMouseButtonBar.swift`、`Sources/SessionUI/NativeKeyboardHost.swift`
  - 删除 `RemoteKeyDescriptor`、`RemotePointerFlags`、`Sources/SessionUI/RemoteKeyboardPresets.swift`、`sendCombo`
  - `Sources/Session/RemoteSessionController.swift`（`connectEndpoint` 改用 `ConnectRequest`，删除 `effectiveProfile` 改写；粘贴组合键改发 `RemoteInput`）
- **问题**：引擎接口按 RDP 格式定义（见评审 P1-1）；会话控制器复制并改写 `HostProfile` 来传分辨率；`KeyboardController` 每处发送都要按会话类型分支。
- **改法**：
  - 改前：`sendMouse(flags: UInt16, x:, y:)`、`sendKey(RemoteKeyDescriptor, isDown:)`、`sendCombo(modifier:asciiChar:)`；终端会话在 `KeyboardController.sendTerminalPhysicalKey` 里另行转换。
  - 改后：`send([.key(.leftControl, down: true), .key(.v, down: true), .key(.v, down: false), .key(.leftControl, down: false)])`；一次调用一批输入，引擎按顺序编码发送；终端会话与图形会话收到同一套按键事件，由 VT100 编码器跟踪修饰键。
- **为什么**：一次调用一批，RFB 引擎可以在一个 `ioQueue.async` 里发完一组组合键，减少组合键中途插入其他事件的窗口（推断）。RDP 初次连接的 `desktopScaleFactor` 仍固定 150，行为不变。

## Todo 5：ModifierStateMachine 统一修饰键并瘦身 KeyboardController

- **文件**：
  - 新增 `DecktopCore/Time/Clock.swift`（`protocol DecktopClock: Sendable { var now: TimeInterval { get } }`、`SystemClock`），测试目录新增 `ManualClock`；Todo 7/8 复用
  - 新增 `DecktopCore/Keyboard/ModifierKey.swift`（`ctrl / shift / alt / meta / fn`，附左右侧到 `LogicalKey` 的映射）
  - 新增 `DecktopCore/Keyboard/ModifierStateMachine.swift`：`ModifierPhase`（`off / latched / holding / locked`）；输入 `touchDown / forcePress / touchUp / tap / otherKeyPressed / pointerAction / consumeLatched / tick(now) / releaseAll / setOS`，输出 `[ModifierEffect]`（按键按下/抬起、单发、状态变化）
  - 新增测试 `ModifierStateMachineTests`
  - `Sources/Keyboard/KeyboardController.swift`：两种输入源（自绘键盘、iOS 键盘工具条）都走同一个状态机；删除 `HardwareModifierPhase`、`ModifierLatchState`、`fnPhase`、`activeModifierTouches / latchedModifiers / lockedModifiers / heldWireModifiers / modifierStates`
  - `Sources/Keyboard/KeyboardModels.swift`、`Sources/Keyboard/BaseKeyboardLayout.swift`：`KeyCap` 增加 `modifier: ModifierKey?`、`layerTarget: CompactKeyboardLayer?`
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`、`Sources/SessionUI/NativeKeyboardHost.swift`：调用方改用新接口；落锁计时由 `CADisplayLink` 驱动状态机 `tick`
- **问题**：两套修饰键模型；`id.lowercased().contains("ctrl")`、`case "k-layer-123"` 这类字符串识别。
- **改法**：
  - 改前：`hardwareModifierTouchDown / ForcePressTriggered / LockDetentReached / TouchUp` + `handleModifierTap` 两条路径。
  - 改后：一个状态机，两种输入源只是事件来源不同。
  - 单测覆盖：轻点粘滞后被下一个键消费；Shift / Win 再点一次发出单按；按住期间按其他键进入按住态、松手释放；长按 360ms 落锁、再点解锁；指针动作把待定修饰键提升为按住；`releaseAll` 为所有已按下的键发出抬起事件。

## Todo 6：RemoteShortcut：按系统映射的快捷动作

- **文件**：
  - 新增 `DecktopCore/Keyboard/RemoteShortcut.swift`：`enum RemoteShortcut`（`windowSwitchBegin(forward:) / windowSwitchStep(forward:) / windowSwitchEnd / quickWindowSwitch / taskView / showDesktop / paste / copy / undo / spotlight / terminalInterrupt / terminalClear / terminalEOF / terminalSuspend`），`func inputs(for os: RemoteKeyboardOS, heldModifiers: Set<LogicalKey>) -> [RemoteInput]`
  - `DecktopCore/Keyboard/ModifierStateMachine.swift`：补充 `wireHeldKeys: Set<LogicalKey>`
  - 新增测试 `RemoteShortcutTests`（Windows / macOS / Linux / Terminal 各动作及 `heldModifiers` 去重对应的按键序列）
  - `Sources/Keyboard/KeyboardController.swift`：删除 `beginTrackpadWindowSwitch / stepTrackpadWindowSwitch / endTrackpadWindowSwitch / triggerQuickWindowSwitch / triggerTrackpadMissionControl / triggerTrackpadShowDesktop`，统一为 `perform(_ shortcut:)`
  - `Sources/Keyboard/KeyboardModels.swift`（`KeyboardQuickAction` 改为持有 `shortcut: RemoteShortcut`）、`Sources/Keyboard/BaseKeyboardLayout.swift`、`Sources/Session/RemoteSessionController.swift`（`pasteFromLocalDevice` 调 `keyboard.perform(.paste)`）、`Sources/SessionUI/LowerInputDeckView.swift`、`Sources/SessionUI/UnifiedLaptopDeckSurface.swift`、`Sources/Viewport/MetalViewportView.swift`
- **问题**：系统快捷键映射散落在 `KeyboardController`、`BaseKeyboardLayout` 子类、`RemoteSessionController` 三处，各自判断 `activeOS == .macOS`。
- **改法**：
  - 改前：`KeyboardController.triggerTrackpadMissionControl` 里 `switch activeOS`；`MacOSKeyboardLayout.makeQuickActions` 另写一份 Cmd 组合；`RemoteSessionController.pasteFromLocalDevice` 自己选 Ctrl / Cmd。
  - 改后：一份 `RemoteShortcut` 映射表，触控板手势、顶栏按钮、粘贴流程都调用 `keyboard.perform(.paste)` 这类接口。

## Todo 7：TrackpadGestureMachine 与触控面拆分

- **文件**：
  - 新增 `DecktopCore/Trackpad/TrackpadGestureMachine.swift`：输入 `began / moved / ended([TouchSample], cancelled:)`、`tick(now:)`；输出 `[TrackpadIntent]`；包含键盘态「顺手滑」判定和触控板态 1/2/3 指手势
  - 新增测试 `TrackpadGestureMachineTests`
  - `Sources/SessionUI/UnifiedLaptopDeckSurface.swift`：只保留 `UITouch → TouchSample` 转换、`CADisplayLink` 驱动 `tick`、把 intent 分发给 `PointerController` / `KeyboardController` / `ViewportCamera`；删除 `GestureSession`、20 个度量字段、`Task.sleep` 计时器、`finishLockedTrackpadIfNeeded` 与 `resetEverything` 的重复退出逻辑
  - 拆出 `Sources/SessionUI/Deck/KeycapCanvasView.swift`、`Sources/SessionUI/Deck/TrackpadPlateView.swift`
- **问题**：见评审 P0-1。
- **改法**：
  - 改前：14 个状态的 `GestureSession` 和手势判断写在 UIView 里。
  - 改后：状态机退出时统一产出收尾 intent（结束拖拽、结束切窗、松开按键），UIView 只有一条 `cancelAll()` 路径。
  - 单测覆盖：单指轻点左键；轻点后再按住移动进入拖拽；双指轻点右键；三指轻点中键；长按 360ms 右键；双指同向滚动；双指反向捏合进入缩放且不会中途变回滚动；三指横滑每 54pt 切一次窗；180ms 内到达的第三指升级为三指手势；键盘态滑动 14pt 取消按键并转为移动；两指按下间隔超过 160ms 判定为连续打字。

## Todo 8：分辨率、重连策略纯化与错误类型化

- **文件**：
  - 新增 `DecktopCore/Display/ResolutionPolicy.swift`（`computeDesiredResolution` 迁入：4 像素对齐、最小短边、长边上下限、DPI 一次性锁定 150/125）
  - 新增 `DecktopCore/Display/ReconcileScheduler.swift`（防抖 340ms、最小派发间隔 650ms、同一目标最多重试 2 次，基于 `DecktopClock`）
  - 新增 `DecktopCore/Session/ReconnectPolicy.swift`（退避 1/2/4/8/12/15 秒、最多 6 次、端点按主地址→备用地址回退、认证失败停止重连、`beginConnect()` 统一首次与立即重连起点）
  - 新增 `DecktopCore/Session/SessionError.swift`（`authenticationFailed`、`network`、`protocolError(code:)`、`remoteClosed`）
  - 新增测试 `ResolutionPolicyTests`、`ReconcileSchedulerTests`、`ReconnectPolicyTests`
  - `Sources/Session/DisplayViewportReconciler.swift`：保留 `@MainActor` 外壳，决策交给包内调度器
  - `Sources/Session/RemoteSessionController.swift`：删除 `isAuthenticationFailure` 字符串匹配，改用 `SessionError` 与 `ReconnectPolicy`
  - `Sources/Core/RemoteEngineProtocols.swift`、`Sources/RDPBridge/FreeRDPClientBridge.h/.mm` 及各引擎：`disconnected(error: String?)` 改为 `disconnected(SessionError?)`；FreeRDP 桥透传 `freerdp_get_last_error` 错误码由 `SessionError.fromFreeRDP` 映射
- **问题**：认证失败靠 `message.contains("password")` 判断；重连逻辑和计时散落在控制器里，没法测试。
- **改法**：
  - 改前：`RemoteSessionController.handleDisconnect / scheduleAutoReconnect` 里直接写退避数组和次数判断；`DisplayViewportReconciler.reconcile` 里用 `Task.sleep` 做防抖和节流。
  - 改后：控制器把「断开了、错误是什么」交给 `ReconnectPolicy`，拿回「下一个端点 / 等几秒 / 停止」；收敛器外壳把事实交给 `ReconcileScheduler`，拿回「何时派发什么分辨率」。
  - 单测覆盖：分辨率 4 像素对齐、超宽横屏补足短边、长边夹到 1280–3072；未收到 DISP 就绪不派发、已收敛不派发、650ms 内不重复派发、同一目标最多重试 2 次；退避序列、最多 6 次、主地址失败转备用地址、认证失败立即停止。

## Todo 9：会话控制器收口与视图编排回收

- **文件**：
  - `Sources/Session/RemoteSessionController.swift`：子控制器改为 `private`；新增意图方法 `expandDeck() / collapseDeck() / toggleTrackpad() / toggleSystemKeyboard() / setKeyboardOS(_:) / resetViewport()`；底栏停靠变化时重置相机的逻辑移入控制器
  - 新增 `Sources/SessionUI/SessionMoreMenu.swift`：合并 `RemoteSessionView.minimalFloatingPill` 与 `LowerInputDeckView.moreMenu` 两份菜单，文案统一走 `L10n`
  - `Sources/SessionUI/RemoteSessionView.swift`、`Sources/SessionUI/LowerInputDeckView.swift`：只绑定控制器的只读状态和意图方法
  - `Sources/Session/DevicePostureCoordinator.swift`：铰链判定唯一保留在这里，暴露 `splitMetrics(for:)`；删除 `RemoteSessionView.computeSplitMetrics` 里的重复判定
  - `Sources/Viewport/MetalViewportView.swift`：去掉对 `KeyboardController` 的依赖，点击事件交给控制器提供的 `onViewportTap` 意图
  - `Sources/Diagnostics/DebugHUDView.swift`：去掉对 `DevicePostureCoordinator` 的直接依赖，改接值与回调
  - `Sources/Session/RemoteSessionController.swift`、`SessionLiveActivityManager` 调用处：状态文案统一走 `L10n`
- **问题**：子控制器全部公开，视图自己做跨对象编排（展开底栏要同时调 `deck` 和 `posture`）；两份菜单文案一份硬编码中文一份走 `L10n`；Metal 视口依赖键盘控制器。
- **改法**：
  - 改前：`RemoteSessionView` 里 `session.deck.showUnifiedDeck(lockTrackpad: false); session.posture.toggleConsoleDrawer()`，`LowerInputDeckView` 收起时又写一遍；`.onChange(of: isConsoleDocked) { session.camera.resetOverview() }` 放在视图里。
  - 改后：视图只调 `session.expandDeck()` / `session.collapseDeck()`；联动逻辑全部在控制器内部；视图拿不到子控制器。

## Todo 10：SSH 传输：swift-nio-ssh 接入、认证与主机指纹

- **文件**：
  - `project.yml`（`packages` 引入 `apple/swift-nio-ssh` 0.15.x 与 `apple/swift-nio` 2.81+，显式链接 `NIOSSH`、`NIOCore`、`NIOPosix`、`NIOFoundationCompat` 与 `CryptoKit.framework`）
  - `Sources/Core/RemoteEngineProtocols.swift`、`Sources/Session/RemoteSessionController.swift`：`ConnectRequest` 增加 `sshAuthMethod: SSHAuthMethod`
  - `Sources/Engines/SSH/SSHTerminalEngine.swift`：重写为基于 swift-nio-ssh 的实现：`ClientBootstrap` + `NIOSSHHandler`，用户认证代理（密码、Ed25519 私钥），服务器认证代理（主机指纹），`session` 子通道开启半关闭，依次发送 `PseudoTerminalRequest(term: "xterm-256color")` 与 `ShellRequest`，尺寸变化发送 `WindowChangeRequest`；通道数据经 `AsyncStream` 送回主线程；断开与错误映射到 `SessionError`；删除 `SSHTransportAdapter` 协议与横幅探测、本地回显模式
  - 新增 `DecktopCore/Security/OpenSSHEd25519KeyParser.swift`：解析 `-----BEGIN OPENSSH PRIVATE KEY-----` 格式的 Ed25519 私钥，输出 32 字节种子；带口令加密的私钥返回明确错误
  - 新增 `DecktopCore/Security/FingerprintTrust.swift`：`evaluate(saved:presented:) -> .firstSeen / .unchanged / .changed`，三种结果都放行，只决定写什么日志；RDP 与 SSH 共用
  - `Sources/Engines/RDP/FreeRDPGraphicalEngine.swift`（`bridgeShouldTrustCertificateHost` 改用 `FingerprintTrust`，行为保持自动信任并更新）
  - `Sources/Connection/KeychainStore.swift`：复用指纹存取，SSH 键名 `ssh:<host>:<port>`，指纹为主机公钥的 SHA256
  - `Sources/Connection/HostListView.swift`、`Sources/Connection/HostProfile+Display.swift`（私钥认证标题与输入框说明统一为 Ed25519 私钥）
  - 新增测试 `OpenSSHEd25519KeyParserTests`（`ssh-keygen -t ed25519` 生成的无口令样例、带口令样例报错、截断数据报错）、`FingerprintTrustTests`
- **问题**：SSH 目前只是 TCP 横幅探测加本地回显，`SSHTransportAdapter` 没有实现。
- **改法**：
  - 改前：`SSHTerminalEngine.connect` 在没有适配器时开一个 `NWConnection` 读服务器横幅，打印开发提示，之后的输入原样回显。
  - 改后：`connect` 建立加密会话并申请 PTY，输出字节通过 `.output(Data)` 事件送出，输入通过 `send([RemoteInput])` 经 `VT100InputEncoder` 写入 PTY；主机指纹按首次信任、变化后自动更新处理，与 RDP 一致。
  - **为什么用 swift-nio-ssh**：SSH 是加密协议，只能用现成实现。目标机器是近几年的 Linux / macOS / Windows，登录方式为密码或 Ed25519 私钥，正好落在它支持的范围内（Ed25519 / ECDSA、AES-GCM、x25519）；纯 Swift、Apple 维护，不用改 FreeRDP 编译脚本。它没有 OpenSSH 私钥文件解析，所以由 `OpenSSHEd25519KeyParser` 补上。

## Todo 11：SSH 终端：SwiftTerm 渲染与键盘接入

- **文件**：
  - `project.yml`（`packages` 引入 `migueldeicaza/SwiftTerm` `from: "1.99.0"`，`DuoRDP` 链接 `SwiftTerm`）
  - `.github/workflows/build-ipa.yml`（`xcodebuild` 增加 `-skipPackagePluginValidation`，放行 `SwiftTermBuildInfoPlugin` 构建工具插件）
  - `Sources/Core/RemoteEngineProtocols.swift`、`Sources/Engines/SSH/SSHTerminalEngine.swift`：`TerminalSessionEngine` 增加 `sendRaw(_ data: Data)` 回写终端查询应答与 TUI 鼠标序列；删除无发送方的 `TerminalSessionEvent.titleChanged`
  - 新增 `Sources/Viewport/SSHTerminalViewportView.swift`：定义私有子类 `NonFirstResponderTerminalView: TerminalView`（覆写 `canBecomeFirstResponder` 与 `becomeFirstResponder()` 返回 `false`，实例 `inputAccessoryView = nil`）及 `@MainActor final class SSHTerminalCoordinator`；尺寸变化回调 `resizeTerminal`，标题回调更新会话标题，OSC 52 复制接入零弹窗剪贴板，`clipboardRead` 返回 `nil`，双指捏合缩放字号（10–24pt）
  - 删除 `Sources/Engines/SSH/TerminalBuffer.swift`、`Sources/Viewport/TerminalViewportView.swift`
  - `Sources/Session/RemoteSessionController.swift`、`Sources/SessionUI/RemoteSessionView.swift`：`.output(Data)` 直接经 `SSHTerminalCoordinator` 喂给 `TerminalView`；删除 `terminalBuffer`、`terminalFontSize`
- **问题**：现有 `TerminalBuffer` 只处理 SGR 颜色和换行，vim、top、less、补全时的光标移动都无法正确显示。
- **改法**：
  - 改前：`TerminalBuffer.append` 按行拼接彩色文本，`TerminalViewportView` 用 SwiftUI `LazyVStack` 渲染。
  - 改后：服务器输出原样喂给 SwiftTerm 的终端仿真器，由它处理光标定位、清屏、备用屏、滚动区域、256/真彩色并渲染；键盘输入继续统一走底栏和 `NativeKeyboardHost`。
- **为什么用 SwiftTerm**：服务器发来的是夹带 VT100 / xterm 控制序列的字节流，完整实现这些序列是一个独立的大工程；SwiftTerm 是成熟的 MIT 协议 xterm 仿真库，自带 iOS 渲染视图。

## Todo 12：目录分层、交互常量与规则文档

- **文件**：
  - 新建 `Sources/Session/`：移入 `RemoteSessionController`、`DisplayViewportReconciler`、`DevicePostureCoordinator`；`Sources/SessionUI/` 只留视图
  - `Sources/Core/RemoteEngineProtocols.swift`：`ActiveSessionEngine` 与 `RemoteEngineFactory` 移到 `Sources/Session/RemoteEngineFactory.swift`
  - 新增 `DecktopCore/Tuning/InteractionTuning.swift`：Todo 5/7/8 中用到的阈值集中到这里，状态机、策略和视图桥从这里读取
  - 新增 `docs/interaction-spec.md`：承接 AGENTS.md 里的像素级交互规格
  - `AGENTS.md`、`README.md`：目录清单与架构说明按实际更新（含 `Packages/DecktopCore`、`Session/`、`Viewport/`、`Diagnostics/`、`App/`、`Shared/`）；交互规格改为链接 `docs/interaction-spec.md`；补一条「纯逻辑放 DecktopCore 并配单测」
  - `docs/dev-workflow.md`：补单测命令与 `unit-tests` 门禁说明
- **问题**：`Core` 依赖具体引擎和 `HostProfile`；`SessionUI/` 里混着无 UI 的控制器；AGENTS.md 的目录清单过期，交互数值在规则文件和代码里各写一份。
- **改法**：
  - 改前：`Sources/SessionUI/RemoteSessionController.swift` 等无 UI 对象与视图同目录；阈值以 `private let` 散落在各类型里。
  - 改后：目录名能直接看出是否允许写 UI；阈值只在 `InteractionTuning` 定义；AGENTS.md 只写原则和目录清单。

## Todo 13：本轮改动梳理与冗余/过时代码清理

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

（可选，只能追加，不替代上面六步）

- `Packages/DecktopCore` 内不得出现 `import UIKit` / `import SwiftUI`。
- 三张线上编码表（RDP 扫描码、X11 keysym、VT100）各自只在对应编码器文件里出现。
- `InteractionTuning` 之外不再出现手势、修饰键、收敛器的阈值字面量。
- **清理结果记录**：全量通读 `3baa220..HEAD` 全部 79 个 diff 文件；删除 0 调用属性与重复方法（`ModifierStateMachine.activeLogicalKeys` / `defaultLockDuration`、`FingerprintDisposition.requiresPersist`、`ReconnectPolicy.hasEverConnected` / `defaultBackoffSeconds` / `defaultMaxAttempts` 并将 `beginInitialConnect` 与 `beginImmediateReconnect` 合一为 `beginConnect()`、`DevicePostureCoordinator.hasHardwareHinge`、`BaseKeyboardLayout.displayTitle`）；收窄单模块内部可见性（`RemoteEngineFactory` / `ActiveSessionEngine`、`RemoteSessionController.refreshLocalClipboardIndicator`、`DevicePostureCoordinator` 内部状态、`BaseKeyboardLayout` 子类与辅助方法、三套编码器内部静态辅助函数）；补齐 `InteractionTuning` 剩余修饰键基线半径、键帽命中容差、双指缩放死区与分辨率短长边阈值；`HostProfile+Display` 的私钥认证展示名统一为「Ed25519 私钥」；核验三项额外检查点全部满足。

---

## 提交与收尾

- 每个 todo 确认后本地 commit，开发期间不推送。
- 固定末项完成后，按 skill Step 5 soft reset 合并为一个提交；推送触发云编译和单测前，先与用户确认。

## 踩坑与知识点

### 知识点

- **本机无 Swift 工具链**：Windows 上 `swift` 命令不存在，编译和单测只能在 GitHub Actions（`xcode-27` runner）上跑。开发期间不推送，所以各 todo 只能靠逐行自查，整轮的编译错误和单测失败会在收尾推送后集中暴露，收尾要预留一轮修复。（Todo 2）
- **DecktopCore 全模块可见**：`Sources/App/DecktopCoreExports.swift` 用 `@_exported import DecktopCore`，App 内任何文件无需再写 `import DecktopCore`；包内展示文案一律放 App 侧 extension（`RemoteProtocolKind+UI.swift`、`HostProfile+Display.swift`）。（Todo 2）
- **单测写法**：可变编码器 / 状态机的调用结果先存进 `let`，再交给 `#expect`；不在 `#expect` 里直接调用 mutating 方法或传 `&` 参数（宏展开会把表达式包进闭包，本机无法编译验证，统一规避）。（Todo 3）
- **滚轮方向沿用旧行为**：`RemoteInput.scroll` 的符号与旧 `sendScroll` 一致；RFB 水平正值映射到按钮位 `0x20`（X11 按钮 6），与 RDP 水平正值的方向是否一致未核实，本轮不改。（Todo 3）
- **跨系统修饰键切换与 CADisplayLink 弱代理**：`ModifierKey.meta` 在 `.macOS` 映射 `.leftCommand`（RFB `0xFFE7`）、在 Windows/Linux 映射 `.leftSuper`（RFB `0xFFEB`），`ModifierStateMachine.setOS` 先按切换前的 `os` 释放所有 `wireHeld` 键再改 `os`；UIKit `CADisplayLink` 会强引用 target，统一通过 `@MainActor` `NSObject` 弱代理类（`weak var owner` + `@objc func step()`）驱动 `tick`，Todo 7 触控板 `tick` 沿用同一代理。（Todo 5）
- **状态机时间戳初值用 Optional**：手势状态机里的「上次单击时间」用 `TimeInterval? = nil` 表示尚无历史点击；若用 `0` 作哨兵值，`ManualClock(now: 0)` 在 `t = 0` 的首次按下会误命中 `now - 0 <= 0.28` 双击窗口。（Todo 7）
- **docs 改动不触发出包**：`build-ipa.yml` 的 `paths-ignore` 包含 `docs/**`，只改 plan 不会触发云编译。
- **Bundle ID 暂不改名**：`PRODUCT_NAME: DuoRDP`、`com.remotectrl.duordp` 维持现状，见 `docs/dev-workflow.md` 第 7 节；本轮不动品牌命名。
- **swift-nio-ssh 能力边界与 Swift 6 隔离**：只支持 Ed25519 / ECDSA、AES-GCM、x25519，登录方式只有密码和公钥；没有 OpenSSH 私钥文件解析。`session` 子通道必须开启半关闭（`ChannelOptions.allowRemoteHalfClosure`），否则行为异常（官方 README）。`NIOSSHHandler` 显式声明 `@available(*, unavailable) extension NIOSSHHandler: Sendable`，建子通道必须在 `rootChannel.eventLoop.flatSubmit` 内用 `pipeline.syncOperations.handler(type: NIOSSHHandler.self)` 同步取用；主机公钥原始字节通过公开构造器 `String(openSSHPublicKey:)` 的第二段 Base64 解码再算 SHA-256。（Todo 10）
- **SwiftTerm 构建插件与第一响应者隔离**：`SwiftTerm`（`1.99.x`）的 `Package.swift` 挂载了 `SwiftTermBuildInfoPlugin`，无头 `xcodebuild` 需传 `-skipPackagePluginValidation` 放行插件校验。iOS `TerminalView` 内部手势会调用 `becomeFirstResponder()`，而 `inputAccessoryView` 为 `public`（非 `open`），因此子类只覆写 `open` 的 `canBecomeFirstResponder` 与 `becomeFirstResponder()` 返回 `false` 并在 `init` 内置空 `inputAccessoryView = nil`；终端查询应答（DSR/DA1）与 TUI 鼠标上报通过 `TerminalViewDelegate.send(source:data:)` 经 `TerminalSessionEngine.sendRaw(_:)` 直写 PTY。（Todo 11）

### 踩坑记录

- **浮点时钟累加边界误差**（Todo 5 / 收尾云测）：`ManualClock(now: 5.0)` 连续 `advance(0.35)` + `advance(0.01)` 后 `now - touchDownTime == 0.35999999999999943`，导致精确比较 `>= 0.36` 在边界 tick 未触发落锁 → IEEE-754 双精度小数累加存在 ULP 舍入差 → 与 `ReconcileScheduler` 对齐，状态机 `tick` 到期比较统一容忍 `1e-6` 秒误差（`>= duration - 1e-6`）；❌ 勿再试：对累加后的 `TimeInterval` 做零容差精确阈值比较。
- **CADisplayLink 弱代理 Region Isolation 报错**（Todo 5 / 收尾云编译）：未标 `@MainActor` 的嵌套代理类在 `nonisolated @objc func step()` 内调 `MainActor.assumeIsolated { owner?.handleDisplayLink() }` 触发 Swift 6.4 `sending 'self' risks causing data races` → 非 `Sendable` 的 `self` 从 `nonisolated` 域跨入 `@MainActor` 闭包违反区域隔离 → 将代理声明为 `@MainActor private final class DeckDisplayLinkProxy: NSObject` 直接在主 actor 上暴露 `@objc func step()`；❌ 勿再试：在非 `Sendable` 非隔离代理的实例方法内用 `MainActor.assumeIsolated` 捕获 `self`。
