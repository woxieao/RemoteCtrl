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
- **下屏统一形态（二态显式切换 + 方案 B 顺手滑鼠 + 笔记本精密多指触控板 + 黄金比例 + 单行顶栏）**：全局统一为 **5 行（65%）物理扫描码键盘** + 底部 ThinkPad 风格三段式硬件条（`HardwareMouseButtonBar`：**左 `L` 物理左键 | 中 `[触控板 / 键盘]` 拇指一键切换 | 右 `R` 物理右键**，独立多点触控并留出 Home 条安全避让边距）。键盘态始终保持 **100% 清晰亮键盘**，同时保留顺手滑光标/双指滚轮（单指划过 `14pt` 或双指同向滚动临时隐去键帽，**松手零延迟即回 100% 亮键盘**）；触控板态展开为 **100% 纯净磨砂大触控板**，支持完整笔记本多指手势（单指零死区移光标/轻点左键/双击/双击按住拖拽、双指轻点右键/自然滚动/互斥捏合缩放 `Ctrl+滚轮`、三指轻点中键/左右交互式 `Alt+Tab` 切窗/上划任务视图/下划显示桌面）。顶部采用单行融合栏（左侧按需浮现零弹窗原生 `PasteButton` + 远端快捷操作 `|` 右侧本地精简控制 `拖拽锁 / 系统输入法 / 收起 / 更多`）；底栏宽裕时（`≥ 375pt`）键盘高度封顶在人体工学黄金区间（`≤ 256pt`，单行 `~46–48pt`），并提供 `InputGuideSheet` 键鼠与手势指南。
- **双向零弹窗剪贴板同步**：RDP 通过 `[MS-RDPECLIP]`（`CLIPRDR`）静态虚拟通道、VNC 通过 `ClientCutText` 实现纯文本双向同步。远端复制文本自动写入手机剪贴板（零系统弹窗），远端复制文件（`CF_HDROP` 等）时完全不干扰远端剪贴板；手机端仅通过零弹窗 `UIPasteboard.general.changeCount` 与 `hasStrings` 检测新文本并在顶栏按需浮现原生 SwiftUI `PasteButton`，点击后零弹窗读取手机文本同步至远端剪贴板并自动触发 `Ctrl+V` / `Cmd+V` 一步粘贴。
- **键帽动态显示与青蓝 `Fn` 色彩分组**：`Shift` 激活（粘滞或长按）时所有双字符键主副互换，实际触发符号居中亮白高亮；26 字母键按 `Shift XOR CapsLock` 动态切换大小写；`Fn` 键常态青蓝文字，所有带 `Fn` 功能的键（`Esc` 的 `` `~ ``、`1~=` 的 `F1~F12`、方向键的 `Home/End/PgUp/PgDn`、`Del` 的 `Ins`）在**右下角**以灰调青蓝常驻副标（与左上角中性灰 `Shift` 形成斜对角平衡），激活 `Fn` 时整键居中亮青蓝高亮。
- **游戏级防误触退出**：远控会话由自定义 UIKit `SessionHostingController` 承载并直接覆写 `preferredScreenEdgesDeferringSystemGestures = .all` 与 `prefersHomeIndicatorAutoHidden = false`（公开 API），四边边缘手势均需双划才退出。
- **修饰键交互与机械落锁震动**：所有组合修饰键（`Fn / Shift / Ctrl / Alt / Win`）统一采用「轻点单次粘滞 + 双手同步按住 + 长按 360ms 机械落锁」：
  - 轻点触发 `light` 微震并蓝/青蓝高亮，按下目标键后自动释放；已高亮的 `Shift / Win` 再点一次发出单按（切 Windows 中/英或打开开始菜单）。
  - 双手同时操作（按住修饰键 < 360ms 内按其他键或双指滚轮）进入临时持续按住态，松手自动释放。
  - 单指长按修饰键 ≥ 360ms 触发两段式「咔-哒」机械锁感震动（`rigid` + `heavy`）并点亮白边与右上角锁图标（`lock.fill`），松手后保持锁定以连续执行多键组合（如锁定 `Fn + Shift` 连续 `Home/End` 选区、锁定 `Ctrl` 配合触控板多选或滚轮缩放），再轻点一下解锁（`soft` 弹开触感）。普通字符键无震动。
- **临时切 iOS 系统键盘**：修饰键工具条必须通过 UIKit 原生 `UITextField.inputAccessoryView` 物理贴紧系统键盘顶边，且弹收系统键盘不得挤压上屏视口或触发远程改分辨率。

## App Store 合规红线

- 仅使用苹果公开 API，满足 App Store 审核要求。
- 后台保活仅使用系统标准 `UIApplication.shared.beginBackgroundTask` + `ActivityKit` 灵动岛一键拉回 + 前台自动重连，严禁使用静音音频等违规后台保活方案（Guideline 2.5.4）。

## FreeRDP 桥接与真机诊断

- 所有鼠标、键盘、触摸、Resize 均通过线程安全队列投递到 `sessionThreadMain` 单线程发送；工作循环每轮必须包裹 `@autoreleasepool`；重连通过 generation 隔离旧线程收尾，避免并发写或误触发断线回调。
- `RemoteSessionView` 必须跨折叠/展开保持单一持久 `MTKView`，严禁在分支条件中销毁重建渲染视图。
- 屏幕自适应分辨率统一采用 **Desired-vs-Actual 收敛器（`DisplayViewportReconciler`）**：无论旋转、折叠、内外屏切换还是展开/收起底栏，只向收敛器上报 `MTKView` 实测尺寸、服务器实际分辨率与 `DISP` 通道就绪事件（`.dynamicDisplayReady`），由单一幂等 `reconcile()` 完成防抖、节流与必达对齐；同时 `FreeRDPClientBridge` 层暂存早到 Resize 作为双保险。所有远端宽高按 4 像素对齐，`[MS-RDPEDISP]` `SendMonitorLayout` 固定传 `PhysicalWidth/Height = 0` 与 `Orientation = ORIENTATION_LANDSCAPE`（0° 旋转）。
- 本机通过 USB 连接测试机时，直接使用 `pymobiledevice3` 拉取 App 沙盒 `Library/Caches/duordp-session.log` 做实证排查。

## 开发、云编译与真机安装流程

- 完整出包、验包、Sideloadly USB 装机与真机日志排查命令详见 `docs/dev-workflow.md`。
- **推送与云编译纪律**：开发完成后先与用户对齐确认，再执行推送触发远程云编译（用户明确授权「可以直接推送」时除外）。
- **双仓同步**：推送 `github master` 触发 GitHub Actions（Xcode 27.1）云编译前先 `git pull --rebase github master`，推送同时顺手同步 `git push origin master` 备份至阿里云 Codeup；云编译绿灯后 `git pull --ff-only github master` 拉回 bot 提交并下载校验最新 `dist/DuoRDP-unsigned.ipa`。
