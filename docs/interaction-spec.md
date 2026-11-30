# Decktop / DuoRDP 键鼠、触控板与会话交互规格

本文档承载下屏键鼠面板、多指触控板、修饰键状态机、双向零弹窗剪贴板与系统防误触的详细交互规格。所有手势、修饰键、视口收敛与重连数值阈值的唯一真源为 `Packages/DecktopCore/Sources/DecktopCore/Tuning/InteractionTuning.swift`。

## 1. 下屏统一形态（二态显式切换 + 顺手滑鼠 + 精密多指触控板 + 单行顶栏）

- **整体结构**：全局统一为 **5 行（65%）物理扫描码键盘**（支持一键切换 iPhone 极简布局）+ 底部 ThinkPad 风格三段式硬件条（`HardwareMouseButtonBar`：**左 `L` 物理左键 | 中 `[触控板 / 键盘]` 拇指一键切换 | 右 `R` 物理右键**，独立多点触控并留出 Home 条安全避让边距）。
- **黄金高度区间**：底栏宽裕时（`≥ 375pt`）键盘高度封顶在人体工学黄金区间（`≤ 256pt`，单行 `~46–48pt`），并提供 `InputGuideSheet` 键鼠与手势指南。
- **单行融合顶栏**：左侧按需浮现零弹窗原生 `PasteButton`、键盘密度切换与远端系统快捷操作（图形会话附可长按横滑步进的 `Alt+Tab` / `⌘Tab` 胶囊）；右侧提供本地控制（`触控板切换 / 拖拽锁 / 系统输入法 / 收起 / 更多`）。
- **键盘态顺手滑鼠与滚轮**：常态保持 100% 清晰亮键盘；图形会话下，单指划过 `InteractionTuning.Trackpad.singleGlideThreshold` 或双指同向滚动临时隐去键帽切换为光标移动/滚轮，松手零延迟恢复 100% 亮键盘；滑鼠途中第二指轻点触发左键单击、按住进入左键拖拽；双指落点间隔超过 `twoFingerRolloverWindowSec` 立即判定为连续打字。
- **触控板态完整笔记本多指手势**：展开为 100% 纯净磨砂大触控板：
  - **单指**：移光标、轻点左键、双击、双击按住拖拽（`doubleTapWindowSec` 内二次按下滑动）、原地长按 `longPressRightClickSec` 右键。
  - **双指**：轻点右键、同向自然滚动、反向或单指锚定捏合缩放本地视口（缩放激活后与滚动互斥）。
  - **三指**：轻点中键、左右横滑打开交互式 `Alt+Tab` / `⌘Tab` 并按 `threeFingerWindowStepX` 步进切窗、上划任务视图 / Mission Control、下划显示桌面。

## 2. 键帽动态显示与青蓝 `Fn` 色彩分组

- `Shift` 激活（粘滞、按住或锁定）时所有双字符键主副互换，实际触发符号居中亮白高亮；26 个字母键按 `Shift XOR CapsLock` 动态切换大小写。
- `Fn` 键常态青蓝文字；所有带 `Fn` 功能的键（`Esc` 的 `` `~ ``、`1~=` 的 `F1~F12`、方向键的 `Home/End/PgUp/PgDn`、`Del` 的 `Ins`）在右下角以灰调青蓝常驻副标，与左上角中性灰 `Shift` 副标形成斜对角平衡；激活 `Fn` 时整键居中亮青蓝高亮。

## 3. 修饰键交互与机械落锁震动（`ModifierStateMachine`）

所有组合修饰键（`Fn / Shift / Ctrl / Alt / Win(Cmd)`）在自绘键盘与系统键盘辅助条共用同一套 `ModifierStateMachine`（`off / latched / holding / locked`）：

- **轻点单次粘滞**：轻点触发 `light` 微震并高亮，按下目标键或执行指针点击后自动消费释放；已处于粘滞态的 `Shift / Win` 再点一次发出单按（切 Windows 中/英输入法或打开开始菜单）。
- **双手同步按住**：按住修饰键期间（未满落锁时长）按下其他键、触发重压/接触面突增或发起双指滚轮/点击，立即提升为持续按住态（`holding`），松手自动释放。
- **长按机械落锁**：单指长按修饰键达到 `InteractionTuning.Modifier.lockHoldDurationSec`（或辅助条二次点击非单发修饰键）触发两段式「咔-哒」机械锁感震动（`rigid` + `heavy`），点亮白边与右上角锁图标（`lock.fill`），松手保持锁定以连续执行多键组合，再轻点一下解锁（`soft` 弹开触感）。普通字符键无震动。

## 4. 临时切 iOS 系统键盘（`NativeKeyboardHost`）

- 修饰键与方向/功能键工具条通过 UIKit 原生 `UITextField.inputAccessoryView` 物理贴紧系统或第三方输入法顶边。
- 弹收系统键盘保持上屏容器尺寸稳定，不挤压视口、不触发远程改分辨率。
- SSH 会话中 `SwiftTerm` `TerminalView` 子类禁用第一响应者（`canBecomeFirstResponder = false`），所有按键与输入法提交统一经底栏与 `NativeKeyboardHost` 编码发送。

## 5. 双向零弹窗剪贴板同步

- **远端 → 手机**：RDP 通过 `[MS-RDPECLIP]`（`CLIPRDR`）静态虚拟通道、VNC 通过 `ClientCutText`、SSH 通过 `SwiftTerm` OSC 52 回调接收纯文本，直接写入 `UIPasteboard.general.string`（零系统弹窗）并记录 `changeCount`；远端复制文件（`CF_HDROP` 等）时不干扰远端剪贴板。
- **手机 → 远端**：仅通过零弹窗的 `UIPasteboard.general.changeCount` 与 `hasStrings` 检测本机新文本，在顶栏按需浮现原生 SwiftUI `PasteButton`；用户点击后零弹窗读取文本同步至远端剪贴板并自动触发 `RemoteShortcut.paste`（图形会话）或文本直发（SSH 会话）。

## 6. 游戏级防误触退出

- 远控会话由自定义 UIKit `SessionHostingController` 承载，覆写公开 API `preferredScreenEdgesDeferringSystemGestures = .all` 与 `prefersHomeIndicatorAutoHidden = false`，四边系统边缘手势均需双划才退出。
