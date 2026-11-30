# DuoRDP / RemoteCtrl 开发规范

## 架构与分层

- 严格按职责目录分层：
  - `Packages/DecktopCore`：纯 `Foundation` 本地 Swift 包（主机与协议模型、`LogicalKey` / `RemoteInput` 与 RDP/RFB/VT100 编码器、修饰键/快捷键/触控板手势状态机、分辨率与重连策略、TOFU 与 OpenSSH Ed25519 私钥解析、`InteractionTuning` 阈值真源）及 `DecktopCoreTests` 单测套件。
  - `Sources/App`：应用入口、设置面板与 `@_exported import DecktopCore` 统一导出。
  - `Sources/Core`：引擎协议契约（`RemoteSessionEngine` / `GraphicalDesktopEngine` / `TerminalSessionEngine`）、自适应形态模型、多语言与协议 UI 描述扩展。
  - `Sources/Connection`：主机列表与表单、持久化存储、Keychain 凭据与指纹存取、局域网探测与网络路径监听。
  - `Sources/Session`：无视图的会话协调根（`RemoteSessionController`）、分辨率收敛外壳（`DisplayViewportReconciler`）、折叠姿态协调器（`DevicePostureCoordinator`）与引擎工厂（`RemoteEngineFactory`）。
  - `Sources/SessionUI`：纯会话视图与 UIKit 键鼠宿主（`RemoteSessionView`、`LowerInputDeckView`、`SessionMoreMenu`、`UnifiedLaptopDeckSurface`、`Deck/`、`HardwareMouseButtonBar`、`NativeKeyboardHost` 等）。
  - `Sources/Viewport`：120Hz Metal 桌面视口与弹簧相机（`MetalViewportView`、`ViewportCamera`）及 `SwiftTerm` SSH 终端视口（`SSHTerminalViewportView`）。
  - `Sources/Input`：指针控制器、指针策略（触控板/直触）与下屏模式状态、触感反馈。
  - `Sources/Keyboard`：自绘与系统键盘控制器、键位模型与各系统键位布局。
  - `Sources/Engines`：RDP（`FreeRDPGraphicalEngine`）、VNC / ARD（`RFBGraphicalEngine`）、SSH（`SSHTerminalEngine`）协议引擎实现。
  - `Sources/RDPBridge`：FreeRDP 3.33.1 ObjC++ 桥接层。
  - `Sources/LiveActivity`、`Sources/Shared`：ActivityKit 灵动岛会话状态管理与 Widget 共享属性。
  - `Sources/Diagnostics`：环形诊断日志、局域网 UDP 日志推流与 `DebugHUDView`。
- 所有不依赖 UIKit / SwiftUI / FreeRDP 的状态机、编码器、解析器与策略放入 `Packages/DecktopCore` 并配套单测；手势、修饰键、视口收敛与重连阈值唯一定义在 `Packages/DecktopCore/Sources/DecktopCore/Tuning/InteractionTuning.swift`。
- SwiftUI View 仅负责声明式布局与绑定；连接生命周期、重连、视口分辨率计算、指针状态机、键盘状态机、灵动岛管理必须收敛在对应 Controller 中，避免 God View。
- 按目标系统（Windows / macOS / Linux / SSH）与协议（RDP / VNC / ARD / SSH）的差异通过基类、策略或独立编码器封装，不散落大段 `switch`。
- Swift 6 严格并发模式（`SWIFT_STRICT_CONCURRENCY: complete`）下保持零告警编译。

## 代码洁癖

- 不写隐式覆盖用户既有配置的兼容兜底代码；主机配置选什么参数就按什么参数执行。
- 已取消或被否掉的交互直接删除对应逻辑与开关，不留失效配置项。

## UI 与交互（Less-is-More）

- 界面简洁克制，不堆状态说明文字墙；表单主区仅保留核心字段，进阶项收进 `DisclosureGroup("高级选项")`。
- 系统及硬件图标优先采用标准 SF Symbols（例如 `square.grid.2x2.fill` 表示 Windows 键）。
- 下屏双态键鼠面板、多指触控板手势、键帽动态显示、修饰键机械落锁、系统输入法辅助条、双向零弹窗剪贴板与防误触退出的完整规格详见 `docs/interaction-spec.md`。

## App Store 合规红线

- 仅使用苹果公开 API，满足 App Store 审核要求。
- 后台保活仅使用系统标准 `UIApplication.shared.beginBackgroundTask` + `ActivityKit` 灵动岛一键拉回 + 前台自动重连，严禁使用静音音频等违规后台保活方案（Guideline 2.5.4）。

## FreeRDP 桥接与真机诊断

- 所有鼠标、键盘、Resize 均通过线程安全队列投递到 `sessionThreadMain` 单线程发送；工作循环每轮必须包裹 `@autoreleasepool`；重连通过 generation 隔离旧线程收尾，避免并发写或误触发断线回调。
- `RemoteSessionView` 必须跨折叠/展开保持单一持久 `MTKView`，严禁在分支条件中销毁重建渲染视图。
- 屏幕自适应分辨率统一采用 **Desired-vs-Actual 收敛器（`DisplayViewportReconciler` + `ReconcileScheduler`）**：无论旋转、折叠、内外屏切换还是展开/收起底栏，只向收敛器上报 `MTKView` 实测尺寸、服务器实际分辨率与 `DISP` 通道就绪事件（`.dynamicDisplayReady`），由幂等调度完成防抖、节流与必达对齐；同时 `FreeRDPClientBridge` 层暂存早到 Resize 作为双保险。所有远端宽高按 4 像素对齐，`[MS-RDPEDISP]` `SendMonitorLayout` 固定传 `PhysicalWidth/Height = 0` 与 `Orientation = ORIENTATION_LANDSCAPE`（0° 旋转）。
- 本机通过 USB 连接测试机时，直接使用 `pymobiledevice3` 拉取 App 沙盒 `Library/Caches/duordp-session.log` 做实证排查。

## 开发、云编译与真机安装流程

- 完整单测门禁、出包、验包、Sideloadly USB 装机与真机日志排查命令详见 `docs/dev-workflow.md`。
- **推送与云编译纪律**：开发完成后先与用户对齐确认，再执行推送触发远程云编译（用户明确授权「可以直接推送」时除外）。
- **双仓同步**：推送 `github master` 触发 GitHub Actions（Xcode 27.1）云编译前先 `git pull --rebase github master`，推送同时顺手同步 `git push origin master` 备份至阿里云 Codeup；云编译绿灯后 `git pull --ff-only github master` 拉回 bot 提交并下载校验最新 `dist/DuoRDP-unsigned.ipa`。
