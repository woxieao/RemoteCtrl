# RemoteCtrl（全形态 iPhone / iPhone Duo / iPad 多协议原生远程客户端）

一套代码同时适配 **iPhone 全系列分辨率（SE / mini / 标准 / Pro Max 竖横屏，iOS 17.0+）**、**iPad** 以及 **iPhone Duo 折叠屏（iOS 27.1+ 原生折叠 API）**，并在架构层统一抽象 **RDP / VNC / 苹果远程桌面 (ARD) / SSH** 四类远程协议。

---

## 核心架构亮点

### 1. 多协议统一抽象（`Sources/Core/` + `Sources/Engines/`）

- **顶层抽象 `RemoteSessionEngine`**：所有协议共享局域网/公网双地址回退、Keychain 凭据与 SSH 私钥存储、TOFU 指纹信任、`NWPathMonitor` 断网重连和统一诊断日志。
- **图形桌面协议族 `GraphicalDesktopEngine`**：统一驱动 **RDP / VNC / 苹果远程桌面 (ARD)**，共享同一套 120Hz `MetalViewportView`、纯客户端四级 `FocusAnchorEngine`（点击锚点 + I-Beam 光标识别 + Metal 帧差分打字尾随 + 闪烁光标吸附）与精密触控板：
  - **Windows RDP（`FreeRDPGraphicalEngine`）**：`FreeRDP 3.33.1` + 静态 OpenSSL 黑盒 XCFramework，启用 Apple 原生 VideoToolbox H.264/AVC444 硬解、`MS-RDPEUDP` 公网抗丢包与 `MS-RDPEI` 原生多点触控。
  - **VNC / 苹果远程桌面 ARD（`RFBGraphicalEngine`）**：纯 Swift 6 + `Network.framework` 实现 RFB 3.8（支持 None & VNC-DES 认证、Raw/CopyRect 渲染、X11 KeySym 与剪贴板）；ARD 模式自动切换为 `⌘ Cmd / ⌥ Opt / 聚焦搜索` 快捷栏。
- **字符终端协议族 `TerminalSessionEngine`**：
  - **SSH（`SSHTerminalEngine` + `TerminalBuffer` + `TerminalViewportView`）**：ANSI 彩色渲染、捏合缩放字号、自动滚底、符号快输栏（`| ~ / - _ $ &`）与 `Ctrl+C / Ctrl+D / Ctrl+L / Ctrl+Z` 快捷条，预留 `SSHTransportAdapter` 接口用于接入 `apple/swift-nio-ssh`。

### 2. 全设备全分辨率自适应抽象（`AdaptiveLayoutProfile`）

- **普通直板 iPhone（iOS 17+ 全尺寸竖屏/横屏）**：动态根据屏幕宽高、安全区和系统键盘高度计算布局；弹出系统键盘时，`ViewportCamera.bottomOccludedFraction` 自动把聚焦输入区上移到不被键盘遮挡的上半可视区；可一键展开/收起底部控制台抽屉。
- **iPhone Duo（iOS 27.1+ 折叠屏）**：通过 `#available(iOS 27.1, *)` 启用原生 `ArrangementView(.overlay)`、`ReservedRegion` 折痕避让与 `.onHingeChange` 铰链角度监听——半折自动切换为「上半屏自动聚焦画布 + 下半屏键盘与触控板」，展平自动恢复全屏高分画布。
- **iPad / 大屏展平态**：默认全屏高分铺满 + 底部 Liquid Glass 迷你胶囊。

---

## 目录结构

```text
RemoteCtrl/
├── project.yml                             # XcodeGen 声明式工程配置（iOS 17.0+，Xcode 27.1 SDK）
├── .github/workflows/
│   ├── build-freerdp.yml                   # 一次性编译缓存 FreeRDP 3.33.1 XCFramework
│   └── build-ipa.yml                       # 日常 push 自动打包未签名 DuoRDP-unsigned.ipa
├── scripts/
│   ├── build-freerdp-xcframework.sh        # OpenSSL + FreeRDP 3.33.1 iOS 静态构建脚本
│   └── log-receiver.ps1                    # Windows 局域网实时日志接收终端
└── Sources/
    ├── App/                                # App 入口
    ├── Core/                               # RemoteProtocolKind、RemoteEngineProtocols、AdaptiveLayoutProfile
    ├── Engines/
    │   ├── RDP/                            # FreeRDPGraphicalEngine
    │   ├── VNC/                            # RFBGraphicalEngine（VNC + Apple ARD）
    │   └── SSH/                            # SSHTerminalEngine + TerminalBuffer
    ├── RDPBridge/                          # FreeRDP 3.33.1 极薄 ObjC++ 桥接
    ├── Connection/                         # 多协议主机管理、Keychain（密码/SSH私钥/TOFU）、网络监控
    ├── Viewport/                           # 120Hz 键盘避让弹簧相机、Metal Shader、MTKView、SSH 终端视图
    ├── Focus/                              # 通用 I-Beam 光标识别与纯客户端四级聚焦引擎
    ├── SessionUI/                          # 全形态姿态协调、四套 OS 键位预设、自适应控制台与统一会话视图
    └── Diagnostics/                        # 环形日志、局域网 UDP 推流与真机 Debug HUD
```

---

## Windows 开发 + GitHub Actions 出包 + 真机侧载流程

1. 推送代码到 GitHub 仓库（公有或私有均可）。
2. 在 GitHub **Actions** 中手动运行一次 **Build FreeRDP XCFramework (Cached Core)**，等待生成 `freerdp-3.33.1` 缓存 Release。
3. 之后每次 `git push`，**Build DuoRDP Unsigned IPA (Sideloadly)** 会自动产出 `DuoRDP-unsigned.ipa`（约 2–4 分钟）。
4. 在 Windows 用 **Sideloadly** 或 **SideStore** 配合免费 Apple ID 装进任意 iOS 17+ 的普通 iPhone 或 iPhone Duo 真机。
5. 在 Windows 运行 `.\scripts\log-receiver.ps1 -Port 19876`，在手机端 Debug HUD 填入电脑局域网 IP 即可实时收看真机日志。
