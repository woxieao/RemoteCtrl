# Decktop / RemoteCtrl（全形态 iPhone / iPhone Duo / iPad 多协议原生远程客户端）

一套 Swift 6 原生代码同时适配 **iPhone 全系列分辨率（竖屏/横屏，iOS 17.0+）**、**iPad** 以及 **iPhone Duo 折叠屏（iOS 27.1+ 原生折叠 API）**，统一支持 **RDP / VNC / 苹果远程桌面 (ARD) / SSH** 四类远程协议。

---

## 核心架构亮点

### 1. 协议无关核心包与多协议引擎（`Packages/DecktopCore/` + `Sources/Engines/`）

- **纯逻辑核心包 `DecktopCore`**：不依赖 UIKit / SwiftUI / FreeRDP，承载主机与协议模型、协议无关输入模型（`LogicalKey` / `RemoteInput`）、三套线上协议编码器（`RDPInputEncoder` / `RFBInputEncoder` / `VT100InputEncoder`）、修饰键与多指触控板状态机、自适应分辨率与重连策略、TOFU 指纹与无口令 Ed25519 私钥解析，并由 CI `swift test` 单测门禁保护。
- **图形桌面协议族 `GraphicalDesktopEngine`**：统一驱动 **RDP / VNC / 苹果远程桌面 (ARD)**，共享 120Hz `MetalViewportView`、Desired-vs-Actual 分辨率收敛器、双向零弹窗剪贴板与双态键鼠触控板：
  - **Windows RDP（`FreeRDPGraphicalEngine`）**：`FreeRDP 3.33.1` + 静态 OpenSSL XCFramework，支持 VideoToolbox H.264/AVC444 硬解、`MS-RDPEUDP` 传输、`[MS-RDPEDISP]` 动态分辨率与 `[MS-RDPECLIP]` 纯文本剪贴板。
  - **VNC / 苹果远程桌面 ARD（`RFBGraphicalEngine`）**：纯 Swift 6 + `Network.framework` 实现 RFB 3.8（支持 None 与 VNC-DES 认证、Raw/CopyRect 渲染、X11 KeySym 与 `ClientCutText` 剪贴板）。
- **字符终端协议族 `TerminalSessionEngine`**：
  - **SSH（`SSHTerminalEngine` + `SSHTerminalViewportView`）**：基于 `apple/swift-nio-ssh` 建立加密 SSH-2 会话（密码与无口令 OpenSSH Ed25519 私钥认证、SHA-256 主机公钥 Keychain TOFU、动态 `WindowChangeRequest`），由 `SwiftTerm` 提供完整 `xterm-256color` 终端仿真渲染与双指捏合缩放字号，键盘输入统一走下屏物理键盘与 `NativeKeyboardHost`。

### 2. 全设备全分辨率自适应布局（`AdaptiveLayoutProfile`）

- **普通直板 iPhone / iPad（iOS 17+）**：根据容器尺寸、安全区计算布局，支持一键展开/收起底部双态键鼠面板，弹收系统输入法不挤压上屏视口。
- **iPhone Duo（iOS 27.1+ 折叠屏）**：通过 `#available(iOS 27.1, *)` 接入 `ReservedRegion(.division)` 折痕避让与 `.onHingeChange` 铰链角度监听，半折自动切换为「上半屏桌面/终端视口 + 下半屏 65% 物理键盘与精密触控板」，展平自动恢复全屏高分画布。

---

## 目录结构

```text
RemoteCtrl/
├── project.yml                             # XcodeGen 声明式工程配置（iOS 17.0+，Xcode 27.1 SDK）
├── AGENTS.md                               # 架构分层与开发规范
├── docs/
│   ├── dev-workflow.md                     # 单测门禁、云编译、Sideloadly 装机与日志排查流程
│   └── interaction-spec.md                 # 下屏键鼠、多指触控板、修饰键与剪贴板交互规格
├── .github/workflows/
│   ├── build-freerdp.yml                   # 一次性编译缓存 FreeRDP 3.33.1 XCFramework
│   └── build-ipa.yml                       # 单测门禁 (unit-tests) + 自动打包 DuoRDP-unsigned.ipa
├── scripts/
│   ├── build-freerdp-xcframework.sh        # OpenSSL + FreeRDP 3.33.1 iOS 静态构建脚本
│   └── log-receiver.ps1                    # Windows 局域网实时日志接收终端
├── Packages/
│   └── DecktopCore/                        # 纯 Foundation 核心逻辑包与 Swift Testing 单测套件
└── Sources/
    ├── App/                                # 应用入口、设置面板与 DecktopCore 统一导出
    ├── Core/                               # 引擎协议契约、自适应形态模型、多语言与协议 UI 扩展
    ├── Connection/                         # 主机管理、Keychain（密码/SSH私钥/TOFU）、网络监控
    ├── Session/                            # 会话控制器、视口分辨率收敛外壳、折叠姿态协调、引擎工厂
    ├── SessionUI/                          # 纯会话视图、双态键鼠宿主、底栏硬件按键与系统键盘桥
    ├── Viewport/                           # 120Hz Metal 视口与弹簧相机、SwiftTerm SSH 终端视口
    ├── Input/                              # 指针控制器、指针策略与触感反馈
    ├── Keyboard/                           # 键盘控制器、键位模型与各系统键位布局
    ├── Engines/                            # RDP / VNC (ARD) / SSH 协议引擎实现
    ├── RDPBridge/                          # FreeRDP 3.33.1 ObjC++ 桥接层
    ├── LiveActivity/ & Shared/             # ActivityKit 灵动岛会话管理与 Widget 共享属性
    └── Diagnostics/                        # 环形日志、局域网 UDP 推流与真机 Debug HUD
```
