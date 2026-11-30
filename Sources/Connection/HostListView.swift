import SwiftUI
import UIKit

public struct HostListView: View {
    @Bindable public var store: HostStore
    public let onConnect: (HostProfile) -> Void

    @State private var editingHost: HostProfile?
    @State private var showNewHostSheet = false
    @State private var showSettingsSheet = false
    @State private var showSessionLogSheet = false
    @State private var showInputGuideSheet = false
    @State private var filterKind: RemoteProtocolKind? = nil

    private var filteredHosts: [HostProfile] {
        guard let filterKind else { return store.hosts }
        return store.hosts.filter { $0.protocolKind == filterKind }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !store.hosts.isEmpty {
                    protocolFilterBar
                }

                Group {
                    if filteredHosts.isEmpty {
                        ContentUnavailableView {
                            Label(
                                L10n.t(zh: "还没有远程主机", en: "No Remote Hosts", ja: "リモートホストがありません", ko: "원격 호스트가 없습니다"),
                                systemImage: "network"
                            )
                        } description: {
                            Text(L10n.t(
                                zh: "支持 Windows RDP、VNC、苹果远程桌面与 SSH 终端，填好地址和密码即可连接。",
                                en: "Supports Windows RDP, VNC, Apple Remote Desktop, and SSH. Enter an address and credentials to connect.",
                                ja: "Windows RDP、VNC、Apple Remote Desktop、SSH に対応。アドレスと認証情報を入力して接続できます。",
                                ko: "Windows RDP, VNC, Apple 원격 데스크톱, SSH를 지원합니다. 주소와 자격 증명을 입력해 연결하세요."
                            ))
                        } actions: {
                            Button(L10n.t(zh: "添加远程主机", en: "Add Remote Host", ja: "ホストを追加", ko: "원격 호스트 추가")) {
                                showNewHostSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        List {
                            ForEach(filteredHosts) { host in
                                HostRowView(host: host) {
                                    onConnect(host)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        store.delete(host)
                                    } label: {
                                        Label(L10n.t(zh: "删除", en: "Delete", ja: "削除", ko: "삭제"), systemImage: "trash")
                                    }
                                    Button {
                                        editingHost = host
                                    } label: {
                                        Label(L10n.t(zh: "编辑", en: "Edit", ja: "編集", ko: "편집"), systemImage: "pencil")
                                    }
                                    .tint(.blue)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Decktop")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        showSettingsSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "gearshape.fill")
                            Text(L10n.t(zh: "设置", en: "Settings", ja: "設定", ko: "설정"))
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .accessibilityLabel(L10n.t(zh: "设置", en: "Settings", ja: "設定", ko: "설정"))

                    Button {
                        showInputGuideSheet = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .accessibilityLabel(L10n.t(zh: "键鼠与手势指南", en: "Input Guide", ja: "操作ガイド", ko: "입력 가이드"))
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showSessionLogSheet = true
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    .accessibilityLabel(L10n.t(zh: "查看日志", en: "Logs", ja: "ログ", ko: "로그"))

                    Button {
                        showNewHostSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L10n.t(zh: "添加远程主机", en: "Add Host", ja: "ホスト追加", ko: "호스트 추가"))
                }
            }
            .sheet(isPresented: $showSettingsSheet) {
                AppSettingsSheet()
            }
            .sheet(isPresented: $showSessionLogSheet) {
                SessionLogViewerSheet()
            }
            .sheet(isPresented: $showInputGuideSheet) {
                InputGuideSheet()
            }
            .sheet(isPresented: $showNewHostSheet) {
                HostEditorSheet(profile: HostProfile(), initialPassword: "", initialSSHKey: "") { saved, pwd, key in
                    store.upsert(saved, password: pwd, sshPrivateKey: key)
                }
            }
            .sheet(item: $editingHost) { host in
                let creds = store.credentials(for: host)
                HostEditorSheet(
                    profile: host,
                    initialPassword: creds.password,
                    initialSSHKey: creds.sshPrivateKeyPEM ?? ""
                ) { saved, pwd, key in
                    store.upsert(saved, password: pwd, sshPrivateKey: key)
                }
            }
        }
    }

    private var protocolFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: L10n.t(zh: "全部", en: "All", ja: "すべて", ko: "전체"), kind: nil)
                ForEach(RemoteProtocolKind.allCases) { kind in
                    filterChip(title: kind.shortTag, kind: kind)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func filterChip(title: String, kind: RemoteProtocolKind?) -> some View {
        let selected = filterKind == kind
        return Button {
            filterKind = kind
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color.secondary.opacity(0.14), in: Capsule())
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

private struct HostRowView: View {
    let host: HostProfile
    let onTap: () -> Void

    var body: some View {
        let color = host.protocolKind.accentColor
        Button(action: onTap) {
            HStack(spacing: 14) {
                Image(systemName: host.protocolKind.systemImage)
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 42, height: 42)
                    .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(host.effectiveDisplayName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(host.protocolKind.shortTag)
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(color.opacity(0.16), in: Capsule())
                            .foregroundStyle(color)
                    }
                    Text(host.subtitleSummary)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
        }
    }
}

private struct HostEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var profile: HostProfile
    @State private var password: String
    @State private var sshPrivateKey: String
    @State private var customPortText: String
    @State private var showAdvanced = false
    @State private var discovery = LocalDeviceDiscoveryService()

    let onSave: (HostProfile, String, String) -> Void

    init(
        profile: HostProfile,
        initialPassword: String,
        initialSSHKey: String,
        onSave: @escaping (HostProfile, String, String) -> Void
    ) {
        self._profile = State(initialValue: profile)
        self._password = State(initialValue: initialPassword)
        self._sshPrivateKey = State(initialValue: initialSSHKey)
        self._customPortText = State(initialValue: profile.portOverride.map(String.init) ?? "")
        self.onSave = onSave
    }

    private var descriptor: ProtocolDescriptor { profile.protocolKind.descriptor }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Label(
                            L10n.t(zh: "附近局域网设备", en: "Nearby LAN Devices", ja: "近くの LAN デバイス", ko: "근처 LAN 기기"),
                            systemImage: "dot.radiowaves.left.and.right"
                        )
                        .font(.subheadline.weight(.semibold))

                        Spacer()

                        if discovery.isScanning {
                            ProgressView()
                                .controlSize(.small)
                        }

                        Button(discovery.isScanning
                               ? L10n.t(zh: "停止", en: "Stop", ja: "停止", ko: "중지")
                               : L10n.t(zh: "扫描", en: "Scan", ja: "スキャン", ko: "스캔")) {
                            if discovery.isScanning {
                                discovery.stop()
                            } else {
                                discovery.startScan()
                            }
                        }
                        .font(.subheadline.weight(.medium))
                    }

                    if discovery.permissionDenied {
                        Text(L10n.t(
                            zh: "未授予局域网权限，请前往 iOS「设置 → 隐私与安全性 → 本地网络」开启 Decktop。",
                            en: "Local Network permission denied. Enable Decktop in iOS Settings → Privacy & Security → Local Network."
                        ))
                        .font(.caption)
                        .foregroundStyle(.orange)
                    } else if discovery.hosts.isEmpty {
                        Text(discovery.isScanning
                             ? L10n.t(
                                zh: "正在自动发现局域网内开启 RDP / VNC / SSH 的电脑（无需电脑端装软件）...",
                                en: "Discovering Windows, Mac & Linux hosts on your LAN (zero host install)..."
                             )
                             : L10n.t(
                                zh: "点击「扫描」自动发现同一 Wi-Fi 下的 Windows / Mac / Linux 电脑。",
                                en: "Tap Scan to discover Windows, Mac & Linux computers on the same Wi-Fi."
                             ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(discovery.hosts) { device in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.displayName)
                                            .font(.subheadline.weight(.semibold))
                                        Text(device.ipAddress)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    HStack(spacing: 6) {
                                        ForEach(device.protocols) { proto in
                                            Button {
                                                profile.protocolKind = proto
                                                profile.address = device.ipAddress
                                                if profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                    profile.name = device.displayName
                                                }
                                                customPortText = ""
                                                discovery.stop()
                                                HapticFeedback.modeSwitch()
                                            } label: {
                                                Text(proto.shortTag)
                                                    .font(.caption2.weight(.bold))
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background(proto.accentColor.opacity(0.18), in: Capsule())
                                                    .foregroundStyle(proto.accentColor)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    Picker(L10n.t(zh: "协议", en: "Protocol", ja: "プロトコル", ko: "프로토콜"), selection: $profile.protocolKind) {
                        ForEach(RemoteProtocolKind.allCases) { kind in
                            Label(kind.displayName, systemImage: kind.systemImage).tag(kind)
                        }
                    }

                    TextField(L10n.t(zh: "主机地址（IP 或域名，可选 :端口）", en: "Host Address (IP or domain, optional :port)", ja: "ホストアドレス（IP またはドメイン）", ko: "호스트 주소 (IP 또는 도메인)"), text: $profile.address)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)

                    if let parsed = profile.primaryEndpoint {
                        HStack {
                            Text(L10n.t(zh: "自动识别", en: "Detected", ja: "自動検出", ko: "자동 감지"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(parsed.inferredScope.displayLabel) · \(parsed.displayAddress)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    if descriptor.supportsUsername {
                        TextField(descriptor.usernamePlaceholder, text: $profile.username)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }

                    if descriptor.supportsSSHKey {
                        Picker(L10n.t(zh: "认证方式", en: "Authentication", ja: "認証方式", ko: "인증 방식"), selection: $profile.sshAuthMethod) {
                            ForEach(SSHAuthMethod.allCases) { method in
                                Text(method.displayTitle).tag(method)
                            }
                        }
                    }

                    if !descriptor.supportsSSHKey || profile.sshAuthMethod == .password {
                        SecureField(descriptor.passwordPlaceholder, text: $password)
                    } else {
                        TextEditor(text: $sshPrivateKey)
                            .font(.caption.monospaced())
                            .frame(minHeight: 90)
                            .overlay(alignment: .topLeading) {
                                if sshPrivateKey.isEmpty {
                                    Text(L10n.t(
                                        zh: "粘贴无口令 OpenSSH Ed25519 私钥 (-----BEGIN OPENSSH PRIVATE KEY-----)...",
                                        en: "Paste unencrypted OpenSSH Ed25519 private key..."
                                    ))
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                }
                            }
                    }

                    TextField(L10n.t(zh: "名称（选填，留空使用地址）", en: "Name (optional)", ja: "名前（任意）", ko: "이름 (선택 사항)"), text: $profile.name)
                }

                if let hint = descriptor.setupHint {
                    Section {
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    DisclosureGroup(L10n.t(zh: "高级选项", en: "Advanced Options", ja: "詳細オプション", ko: "고급 옵션"), isExpanded: $showAdvanced) {
                        TextField(L10n.t(zh: "自定义端口（默认 \(profile.protocolKind.defaultPort)）", en: "Custom Port (default \(profile.protocolKind.defaultPort))"), text: $customPortText)
                            .keyboardType(.numberPad)

                        TextField(L10n.t(zh: "备用地址（主地址连不上时自动切换）", en: "Fallback Address (auto-failover)"), text: $profile.fallbackAddress)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)

                        Picker(L10n.t(zh: "键盘布局", en: "Keyboard Layout", ja: "キーボード配列", ko: "키보드 레이아웃"), selection: $profile.keyboardOSOverride) {
                            Text(L10n.t(zh: "自动（\(profile.protocolKind.defaultKeyboardOS.displayTitle)）", en: "Auto (\(profile.protocolKind.defaultKeyboardOS.displayTitle))")).tag(Optional<RemoteKeyboardOS>.none)
                            ForEach(RemoteKeyboardOS.allCases) { os in
                                Text(os.displayTitle).tag(Optional(os))
                            }
                        }

                        if descriptor.supportsDomain {
                            TextField(L10n.t(zh: "Windows 域（个人电脑留空）", en: "Windows Domain (leave blank for PC)"), text: $profile.domain)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }

                        if descriptor.supportsVideoTuning {
                            Picker(L10n.t(zh: "视频编码", en: "Video Codec"), selection: $profile.codecPreference) {
                                ForEach(VideoCodecPreference.allCases) { item in
                                    Text(item.displayTitle).tag(item)
                                }
                            }
                            Picker(L10n.t(zh: "传输策略", en: "Transport"), selection: $profile.transportPreference) {
                                ForEach(TransportPreference.allCases) { item in
                                    Text(item.displayTitle).tag(item)
                                }
                            }
                            Toggle(L10n.t(zh: "同步剪贴板", en: "Clipboard Sync", ja: "クリップボード同期", ko: "클립보드 동기화"), isOn: $profile.enableClipboard)
                        }
                    }
                }
            }
            .navigationTitle(L10n.t(zh: "配置远程主机", en: "Configure Host", ja: "ホスト設定", ko: "호스트 설정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t(zh: "取消", en: "Cancel", ja: "キャンセル", ko: "취소")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t(zh: "保存", en: "Save", ja: "保存", ko: "저장")) {
                        let trimmedPort = customPortText.trimmingCharacters(in: .whitespacesAndNewlines)
                        profile.portOverride = UInt16(trimmedPort)
                        onSave(profile, password, sshPrivateKey)
                        dismiss()
                    }
                    .disabled(!profile.isValid)
                }
            }
            .onAppear {
                if profile.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    discovery.startScan()
                }
            }
            .onDisappear {
                discovery.stop()
            }
        }
    }
}

public struct SessionLogViewerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var logStore = DiagnosticLog.shared
    @State private var copied = false

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                let text = logStore.persistedLogText.isEmpty ? logStore.exportText : logStore.persistedLogText
                Text(text.isEmpty ? L10n.t(zh: "暂无会话日志", en: "No session logs yet", ja: "ログはまだありません", ko: "세션 로그가 없습니다") : text)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .textSelection(.enabled)
            }
            .navigationTitle(L10n.t(zh: "持久化诊断日志", en: "Diagnostics Log", ja: "診断ログ", ko: "진단 로그"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t(zh: "关闭", en: "Close", ja: "閉じる", ko: "닫기")) { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(copied ? L10n.t(zh: "已复制", en: "Copied", ja: "コピー済み", ko: "복사됨") : L10n.t(zh: "复制", en: "Copy", ja: "コピー", ko: "복사")) {
                        let text = logStore.persistedLogText.isEmpty ? logStore.exportText : logStore.persistedLogText
                        UIPasteboard.general.string = text
                        copied = true
                    }
                    Button(L10n.t(zh: "清空", en: "Clear", ja: "消去", ko: "지우기"), role: .destructive) {
                        logStore.clear()
                    }
                }
            }
            .task {
                await logStore.refreshPersistedLog()
            }
        }
    }
}
