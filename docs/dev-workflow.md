# Decktop / RemoteCtrl 开发、云编译、真机安装与日志排查流程

本文档基于仓库配置（`.github/workflows/build-ipa.yml`、`project.yml`、`Packages/DecktopCore/Package.swift`）与本机已验证环境，沉淀 **Windows 本地开发 → GitHub Actions（Xcode 27.1）单测门禁与云编译 → 本地下载验包 → Sideloadly USB 装机 → `pymobiledevice3` 拉日志** 的标准作业流程。

## 1. 端到端闭环一览

```text
Windows 本地开发 (step-by-step-dev + TaskFlow)
  └─▶ 本地 git commit（经确认后）
        └─▶ git pull --rebase github master（吸收上次 CI bot 提交）
              └─▶ git push github master（触发 build-ipa.yml）
                    └─▶ GitHub Actions (xcode-27 单 Job 一次排队 + concurrency 自动取消旧构建，缓存命中约 3–5 分钟)
                          └─ Job [build-ipa]:
                                ├─ swift test --package-path Packages/DecktopCore（单测门禁，不过不出包）
                                ├─ HOMEBREW_NO_AUTO_UPDATE=1 安装 XcodeGen + 命中 FreeRDP / SPM 缓存
                                ├─ xcodegen generate + xcodebuild (-skipPackagePluginValidation) 无签名编译 arm64
                                └─ 打包上传 Release v0.1.0/DuoRDP-unsigned.ipa
                                      └─▶ 本地一键收尾：.\scripts\fetch-ipa.ps1（拉 bot 提交 + 同步 origin + 下载验包）
                                            └─▶ USB 插线 → Sideloadly 点 Start 覆盖安装（约 10 秒，数据保留）
                                                  └─▶ USB (.\scripts\pull-device-log.ps1) / 局域网 UDP 实证排查日志
```

## 2. 双远程仓库约定

| Remote | 地址 | 职责 |
|---|---|---|
| `github`（`master` 上游） | `https://github.com/woxieao/RemoteCtrl.git` | **唯一触发 GitHub Actions 单测、云编译与 Release 出包的仓库** |
| `origin` | `https://codeup.aliyun.com/693eca30f218328a66a1c4a9/RemoteCtrl.git` | 阿里云 Codeup 代码备份仓（不触发 iOS 编译） |

- 出包推送固定走 `github master`，并同步执行 `git push origin master` 备份至阿里云 Codeup。

## 3. 本地开发、单测与提交规范

1. **按 `step-by-step-dev` 逐 Todo 推进**：审核现有代码 → 开发 → 汇报 → 用户确认 → 本地 `git commit`，并按 `taskflow` 同步回写对应任务进度。
2. **纯逻辑下沉 `DecktopCore` 与单元测试门禁**：
   - 不依赖 UIKit / SwiftUI / FreeRDP 的模型、编码器、状态机、解析器与策略统一放在 `Packages/DecktopCore`，并在 `Packages/DecktopCore/Tests/DecktopCoreTests` 配套 Swift Testing 单测。
   - 在具备 Swift 6 工具链的环境可直接执行：
     ```bash
     swift test --package-path Packages/DecktopCore
     ```
   - Windows 本机无 Swift 工具链时，推送后由 GitHub Actions 的 `build-ipa` 单 Job 最先执行全量单测门禁，单测通过后直接在同一台机器继续编译出包（避免拆双 Job 二次排队）。
3. **工程文件与 SPM 插件维护**：
   - `Sources/` 下增删 `.swift` 文件无需手改 `.xcodeproj`，云端由 `xcodegen generate` 根据 `project.yml` 自动生成。
   - 新增系统框架、SPM 包依赖（如 `SwiftNIOSSH`、`SwiftTerm`）、本地化资源或编译宏时，同步更新 `project.yml` 与 `Resources/Info.plist`。
   - `SwiftTerm` 含有构建工具插件 `SwiftTermBuildInfoPlugin`，无头 `xcodebuild` 命令保持携带 `-skipPackagePluginValidation`。
4. **Swift 6 严格并发零告警**：`project.yml` 与 `Packages/DecktopCore/Package.swift` 均开启 Swift 6 语言模式与严格并发检查，新增 `@MainActor` / `Sendable` / 异步回调须自查隔离边界。
5. **Push 边界**：开发完成后必须先与用户对齐确认，再执行推送触发远程云编译（用户明确说明「可以直接推送」时除外）。

## 4. 触发云编译、监控与本地验包

### 4.1 推送触发

```powershell
# 1. 吸收上次 CI bot 自动推送的 [skip ci] 提交，防止历史分叉
git pull --rebase github master

# 2. 推送到 github 触发 .github/workflows/build-ipa.yml，并同步备份到阿里云 Codeup
git push github master
git push origin master
```

**触发规则**：
- 改动 `Packages/`、`Sources/`、`Resources/`、`WidgetExtension/`、`project.yml` 均会自动触发单测与编译。
- `paths-ignore` 包含 `README.md`、`docs/**`、`sidestore-source.json`、`apps.json`，仅修改这些路径不触发构建。
- `build-freerdp.yml` 仅在升级 FreeRDP / OpenSSL 版本时手动 `workflow_dispatch` 运行，日常打包直接复用 Release `freerdp-3.33.1` 缓存。

### 4.2 本机轮询云编译结果（无需 `gh` CLI）

```powershell
$py = "C:\Users\Lenovo\AppData\Local\Programs\Python\Python312\python.exe"
curl.exe -s "https://api.github.com/repos/woxieao/RemoteCtrl/actions/runs?per_page=3" | & $py -c "import sys,json; [print(f'#{r[\"run_number\"]} [{r[\"status\"]}/{r[\"conclusion\"]}] {r[\"id\"]} {r[\"head_commit\"][\"message\"].splitlines()[0]}') for r in json.load(sys.stdin).get('workflow_runs',[])]"
```

单测或编译失败时查具体失败步骤与 `job_id`（把 `<run_id>` 替换为上面输出的 id）：

```powershell
curl.exe -s "https://api.github.com/repos/woxieao/RemoteCtrl/actions/runs/<run_id>/jobs" | & $py -c "import sys,json; [print(j['name'], j['id'], [(s['name'], s['conclusion']) for s in j['steps'] if s['conclusion']!='success']) for j in json.load(sys.stdin).get('jobs',[])]"
```

拉取失败 Job 的编译报错原文（自动通过 `git credential` 取 token，并在 302 跳转 Azure Blob 时剥离 `Authorization` 头防 `401`）：

```powershell
$jobId = "<job_id>"
& $py -c "
import subprocess, urllib.request, sys
class NoAuthRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        nr = super().redirect_request(req, fp, code, msg, headers, newurl)
        if nr and 'Authorization' in nr.headers:
            del nr.headers['Authorization']
        return nr
p = subprocess.run(['git', 'credential', 'fill'], input='protocol=https\nhost=github.com\n\n', text=True, capture_output=True)
token = next((l.split('=',1)[1].strip() for l in p.stdout.splitlines() if l.startswith('password=')), '')
opener = urllib.request.build_opener(NoAuthRedirect)
req = urllib.request.Request(f'https://api.github.com/repos/woxieao/RemoteCtrl/actions/jobs/{sys.argv[1]}/logs', headers={'User-Agent':'Decktop-CI','Authorization':f'Bearer {token}'})
lines = opener.open(req, timeout=30).read().decode('utf-8', errors='replace').splitlines()
for i, l in enumerate(lines):
    if ' error:' in l or 'BUILD FAILED' in l:
        print('\n'.join(lines[max(0,i-1):min(len(lines),i+4)]), '\n---')
" $jobId
```

### 4.3 绿灯后收尾：拉回 Bot 提交 + 同步备份仓 + 下载校验本地 IPA

推荐直接运行一键收尾脚本：

```powershell
.\scripts\fetch-ipa.ps1
```

等价手动命令如下：

```powershell
# 1. 拉回 CI 绿灯后 github-actions[bot] 自动推送的 [skip ci] 提交，并同步阿里云备份仓
git pull --ff-only github master
git push origin master

# 2. 下载最新 Release 包到本地 dist/DuoRDP-unsigned.ipa
New-Item -ItemType Directory -Force -Path dist | Out-Null
curl.exe -fL "https://github.com/woxieao/RemoteCtrl/releases/download/v0.1.0/DuoRDP-unsigned.ipa" -o dist/DuoRDP-unsigned.ipa

# 3. 校验主 App 与 WidgetExtension 的展示名、版本号、Build 号与包体完整
$py = "C:\Users\Lenovo\AppData\Local\Programs\Python\Python312\python.exe"
& $py -c "
import zipfile, plistlib, os
p = 'dist/DuoRDP-unsigned.ipa'
print('IPA bytes:', os.path.getsize(p))
with zipfile.ZipFile(p) as z:
    for inner in ['Payload/DuoRDP.app/Info.plist', 'Payload/DuoRDP.app/PlugIns/DuoRDPWidget.appex/Info.plist']:
        info = plistlib.loads(z.read(inner))
        print(inner, '-> display:', info.get('CFBundleDisplayName'), 'ver:', info.get('CFBundleShortVersionString'), 'build:', info.get('CFBundleVersion'))
"
```

## 5. 同步安装到 iPhone（Sideloadly USB）

本机已就绪的装机工具链：
- **Sideloadly**：`C:\Users\Lenovo\AppData\Local\Sideloadly\sideloadly.exe`
- **iTunes / Apple Mobile Device Service**：维持运行，提供 USB 通信与 `usbmuxd`（`127.0.0.1:27015`）

安装步骤：
1. USB 插上 iPhone 并解锁。
2. 打开 **Sideloadly**，拖入刚下载校验好的 `T:\Projects\RemoteCtrl\dist\DuoRDP-unsigned.ipa`。
3. 点击 **Start**，约 10 秒完成重签并覆盖安装（Keychain 凭据与主机列表完整保留），显示 Done 后即可拔线或继续插线抓日志。

## 6. 真机实证日志排查

### 方式 A：USB 拉取沙盒完整会话日志（主力推荐）

本机已安装 `pymobiledevice3`（v11.67.1）。由于 Sideloadly 免费 Apple ID 重签会在 Bundle ID 后拼接 Team 后缀（例如 `com.remotectrl.duordp.788966M582`），直接运行自动匹配前缀的一键脚本即可拉取：

```powershell
.\scripts\pull-device-log.ps1
```

拉取到 `dist/device-duordp-session-latest.log`（`.gitignore` 已忽略）后直接读取做时间线与根因排查；遇到跨 App 网络问题时，还可通过 `pymobiledevice3` 的 `OsTraceService` 实时查看手机 `wifid` / `symptomsd` 网卡流量，或用 `HouseArrestService` 读取开启文件共享的对照 App 日志。

### 方式 B：局域网实时 UDP 日志

```powershell
.\scripts\log-receiver.ps1 -Port 19876
```

在手机会话的「诊断面板（Debug HUD）」填入电脑局域网 IP 与端口 `19876`，终端实时接收日志。

## 7. 侧载阶段的改名兼容约束

在苹果个人开发者账号占位并切到 App Store 正式 Bundle ID 前，展示名 `Decktop` 遵守以下边界，确保云编译与覆盖安装不掉数据：

- **统一改为 `Decktop`**：`Resources/Info.plist` 的 `CFBundleDisplayName` 与应用内全部界面展示文案。
- **暂维持现状**：`project.yml` 的 `PRODUCT_NAME: DuoRDP`、`scheme: DuoRDP`、`PRODUCT_BUNDLE_IDENTIFIER: com.remotectrl.duordp` 及产物文件名 `DuoRDP-unsigned.ipa`（与 `.github/workflows/build-ipa.yml` 及 `pymobiledevice3` 拉日志用的 Bundle ID 保持一致）。
- **效果**：手机主屏幕图标与 App 内部全面显示 **Decktop**，Sideloadly 识别为同一 `bundleIdentifier` 直接覆盖更新，保留全部 Keychain 与主机配置。
