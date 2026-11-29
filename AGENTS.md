# DuoRDP / RemoteCtrl 开发规范

## 架构与分层

- 严格按职责目录分层：`Sources/Core`、`Sources/Connection`、`Sources/Input`、`Sources/Keyboard`、`Sources/SessionUI`、`Sources/Engines`、`Sources/RDPBridge`、`Sources/LiveActivity`。
- SwiftUI View 仅负责声明式布局与绑定；连接生命周期、重连、视口分辨率计算、指针状态机、键盘状态机、灵动岛管理必须收敛在对应 Controller 中，避免 God View。
- 按目标系统（Windows / macOS / Linux / SSH）与协议（RDP / VNC / ARD / SSH）的差异通过基类/策略抽象封装，不散落大段 `switch`。
- Swift 6 严格并发模式（`SWIFT_STRICT_CONCURRENCY: complete`）下保持零告警编译。

## 代码洁癖

- 不写隐式覆盖用户既有配置的兼容兜底代码；主机配置选什么参数就按什么参数执行。
- 已取消或被否掉的交互直接删除对应逻辑与开关，不留失效配置项。

## UI 与交互（Less-is-More）

- 界面简洁克制，不堆状态说明文字墙；表单主区仅保留核心字段，进阶项收进 `DisclosureGroup("高级选项")`。
- 系统及硬件图标优先采用标准 SF Symbols（例如 `square.grid.2x2.fill` 表示 Windows 键）。
- **下屏统一形态（键鼠合一 Morph）**：取消独立空白触摸板，全姿势统一为 **满尺寸物理扫描码键盘（默认紧凑 5 行 65%，菜单可切完整 6 行并持久化）+ 底部常驻物理左/右键条（`HardwareMouseButtonBar`）**。单指滑动（`> 13pt`）、双指同向滚轮、或按住物理 `L/R` 键触摸键盘面时，键盘以 120Hz 平滑淡出变形为标准笔记本精准触控板样式（底部物理左右键保持不变），完整支持单指移光标、双指自然滚动、单指轻点左键、双指轻点右键、双击按住拖拽与双指快打防误触，抬手短暂惯性窗口后自动恢复键盘；顶栏亦可一键锁定纯触控板或切换 iOS 系统输入法。
- **修饰键交互与 H1 分层震动**：所有组合修饰键（`Fn / Shift / Ctrl / Alt / Win`）统一采用「单点粘滞 + 按住持续」：轻点触发 `light` 微震并蓝色高亮，按下目标键后自动释放；按住 ≥ 240ms 触发 `rigid` 顿挫震动 + 亮白描边进入持续按住态，可连续组合多键（含按住 `Ctrl` + 双指滚轮缩放），松手触发 `soft` 回弹释放；已高亮的 `Shift / Win` 再点一次发出单按（切 Windows 中/英或打开开始菜单）。普通字符键无震动。
- **临时切 iOS 系统键盘**：修饰键工具条必须通过 UIKit 原生 `UITextField.inputAccessoryView` 物理贴紧系统键盘顶边，且弹收系统键盘不得挤压上屏视口或触发远程改分辨率。

## App Store 合规红线

- 仅使用苹果公开 API，满足 App Store 审核要求。
- 后台保活仅使用系统标准 `UIApplication.shared.beginBackgroundTask` + `ActivityKit` 灵动岛一键拉回 + 前台自动重连，严禁使用静音音频等违规后台保活方案（Guideline 2.5.4）。

## FreeRDP 桥接与真机诊断

- 所有鼠标、键盘、触摸、Resize 均通过线程安全队列投递到 `sessionThreadMain` 单线程发送；工作循环每轮必须包裹 `@autoreleasepool`；重连通过 generation 隔离旧线程收尾，避免并发写或误触发断线回调。
- `RemoteSessionView` 必须跨折叠/展开保持单一持久 `MTKView`，严禁在分支条件中销毁重建渲染视图。
- 同一活跃会话内锁定远程 DPI 缩放，缓存水平折痕高度并防抖节流合并为单次 Resize；所有远端宽高按 4 像素对齐，`[MS-RDPEDISP]` `SendMonitorLayout` 固定传 `PhysicalWidth/Height = 0` 与 `Orientation = ORIENTATION_LANDSCAPE`（0° 旋转）。
- 本机通过 USB 连接测试机时，直接使用 `pymobiledevice3` 拉取 App 沙盒 `Library/Caches/duordp-session.log` 做实证排查。
