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
- **下屏默认形态**：1:1 笔记本 C 面常驻（免唤起）——上方 6 行物理扫描码键盘 + 下方 100% 全宽精准触摸板与物理左右键。
- **纯实体键盘语义**：物理键盘画布走 UIKit 多点触控，按下即 `DOWN`、松手即 `UP`，全键发送标准硬件扫描码（Scancode）直驱远端系统输入法（Windows 微软拼音 / 电脑搜狗），不与粘滞状态混用。
- **临时切 iOS 系统键盘**：修饰键工具条必须通过 UIKit 原生 `UITextField.inputAccessoryView` 物理贴紧系统键盘顶边，且弹收系统键盘不得挤压上屏视口或触发远程改分辨率。

## App Store 合规红线

- 仅使用苹果公开 API，满足 App Store 审核要求。
- 后台保活仅使用系统标准 `UIApplication.shared.beginBackgroundTask` + `ActivityKit` 灵动岛一键拉回 + 前台自动重连，严禁使用静音音频等违规后台保活方案（Guideline 2.5.4）。

## FreeRDP 桥接与真机诊断

- 所有鼠标、键盘、触摸、Resize 均通过线程安全队列投递到 `sessionThreadMain` 单线程发送；工作循环每轮必须包裹 `@autoreleasepool`；重连通过 generation 隔离旧线程收尾，避免并发写或误触发断线回调。
- 同一活跃会话内锁定远程 DPI 缩放，折叠/展开待折痕稳定后合并为单次 Resize。
- 本机通过 USB 连接测试机时，直接使用 `pymobiledevice3` 拉取 App 沙盒 `Library/Caches/duordp-session.log` 做实证排查。
