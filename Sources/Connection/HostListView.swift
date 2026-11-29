import SwiftUI

public struct HostListView: View {
    @Bindable public var store: HostStore
    public let onConnect: (HostProfile) -> Void

    @State private var editingHost: HostProfile?
    @State private var showNewHostSheet = false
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
                            Label("还没有远程主机", systemImage: "network")
                        } description: {
                            Text("支持 Windows RDP、VNC、苹果远程桌面 (ARD) 与 SSH 终端，自动适配所有 iPhone 分辨率、iPad 与 iPhone Duo 折叠屏。")
                        } actions: {
                            Button("添加远程主机") {
                                showNewHostSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        List {
                            ForEach(filteredHosts) { host in
                                Button {
                                    onConnect(host)
                                } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: host.protocolKind.systemImage)
                                            .font(.title3)
                                            .foregroundStyle(accentColor(for: host.protocolKind))
                                            .frame(width: 42, height: 42)
                                            .background(
                                                accentColor(for: host.protocolKind).opacity(0.15),
                                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            )

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(host.name)
                                                    .font(.headline)
                                                    .foregroundStyle(.primary)
                                                Text(host.protocolKind.shortTag)
                                                    .font(.caption2.bold())
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(accentColor(for: host.protocolKind).opacity(0.16), in: Capsule())
                                                    .foregroundStyle(accentColor(for: host.protocolKind))
                                            }
                                            Text(host.subtitleSummary)
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                            Text(protocolDetailSummary(host))
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }

                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.bold())
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 4)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        store.delete(host)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                    Button {
                                        editingHost = host
                                    } label: {
                                        Label("编辑", systemImage: "pencil")
                                    }
                                    .tint(.blue)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("RemoteCtrl")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewHostSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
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
                filterChip(title: "全部", kind: nil)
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

    private func accentColor(for kind: RemoteProtocolKind) -> Color {
        switch kind {
        case .rdp: .blue
        case .vnc: .orange
        case .appleARD: .purple
        case .ssh: .green
        }
    }

    private func protocolDetailSummary(_ host: HostProfile) -> String {
        switch host.protocolKind {
        case .rdp:
            return "\(host.codecPreference.rawValue) · \(host.transportPreference.displayTitle)"
        case .vnc:
            return "RFB 3.8 图形桌面"
        case .appleARD:
            return "macOS 屏幕共享 · ⌘ 键位映射"
        case .ssh:
            return "SSH 终端 · \(host.sshAuthMethod.displayTitle)"
        }
    }
}

private struct HostEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var profile: HostProfile
    @State private var password: String
    @State private var sshPrivateKey: String
    @State private var lanPortText: String
    @State private var wanPortText: String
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
        self._lanPortText = State(initialValue: String(profile.lanEndpoint.port))
        self._wanPortText = State(initialValue: String(profile.wanEndpoint.port))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("连接协议与名称") {
                    Picker("协议类型", selection: $profile.protocolKind) {
                        ForEach(RemoteProtocolKind.allCases) { kind in
                            Label(kind.displayName, systemImage: kind.systemImage).tag(kind)
                        }
                    }
                    .onChange(of: profile.protocolKind) { oldKind, newKind in
                        // Update ports automatically if still on previous protocol's default port
                        if lanPortText == String(oldKind.defaultPort) {
                            lanPortText = String(newKind.defaultPort)
                        }
                        if wanPortText == String(oldKind.defaultPort) {
                            wanPortText = String(newKind.defaultPort)
                        }
                    }

                    TextField("显示名称", text: $profile.name)
                }

                Section("局域网地址（优先直连，可选）") {
                    TextField("IP 或主机名，例如 192.168.1.100", text: $profile.lanEndpoint.host)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("端口（默认 \(profile.protocolKind.defaultPort)）", text: $lanPortText)
                        .keyboardType(.numberPad)
                }

                Section("公网地址（外网自动回退，可选）") {
                    TextField("域名或公网 IP，例如 home.example.com", text: $profile.wanEndpoint.host)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("外网映射端口", text: $wanPortText)
                        .keyboardType(.numberPad)
                }

                Section("认证凭据（安全存入 Keychain）") {
                    if profile.protocolKind != .vnc {
                        TextField(usernamePlaceholder, text: $profile.username)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }

                    if profile.protocolKind == .ssh {
                        Picker("认证方式", selection: $profile.sshAuthMethod) {
                            ForEach(SSHAuthMethod.allCases) { m in
                                Text(m.displayTitle).tag(m)
                            }
                        }
                    }

                    if profile.protocolKind != .ssh || profile.sshAuthMethod == .password {
                        SecureField(passwordPlaceholder, text: $password)
                    } else {
                        TextEditor(text: $sshPrivateKey)
                            .font(.caption.monospaced())
                            .frame(minHeight: 90)
                            .overlay(alignment: .topLeading) {
                                if sshPrivateKey.isEmpty {
                                    Text("粘贴 OpenSSH / PEM 私钥内容...")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                }
                            }
                    }

                    if profile.protocolKind == .rdp {
                        TextField("域（个人电脑留空）", text: $profile.domain)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }

                if profile.protocolKind == .rdp {
                    Section("RDP 画质与传输策略") {
                        Picker("视频编码", selection: $profile.codecPreference) {
                            ForEach(VideoCodecPreference.allCases) { item in
                                Text(item.displayTitle).tag(item)
                            }
                        }
                        Picker("公网传输协议", selection: $profile.transportPreference) {
                            ForEach(TransportPreference.allCases) { item in
                                Text(item.displayTitle).tag(item)
                            }
                        }
                        Toggle("展平态启用 Windows 原生多点触控", isOn: $profile.enableMultiTouch)
                        Toggle("同步双向剪贴板", isOn: $profile.enableClipboard)
                        Toggle("播放远程音频", isOn: $profile.enableAudio)
                    }
                } else if profile.protocolKind == .appleARD {
                    Section("苹果远程桌面提示") {
                        Text("在目标 Mac 的「系统设置 → 通用 → 共享 → 屏幕共享」中开启 VNC 密码即可直连；会话中将自动启用 ⌘ Command / ⌥ Option 快捷键栏。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("配置远程主机")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let def = profile.protocolKind.defaultPort
                        profile.lanEndpoint.port = UInt16(lanPortText) ?? def
                        profile.wanEndpoint.port = UInt16(wanPortText) ?? def
                        onSave(profile, password, sshPrivateKey)
                        dismiss()
                    }
                    .disabled(!profile.lanEndpoint.isConfigured && !profile.wanEndpoint.isConfigured)
                }
            }
        }
    }

    private var usernamePlaceholder: String {
        switch profile.protocolKind {
        case .rdp: "Windows 用户名 / 微软账号"
        case .appleARD: "macOS 用户名（VNC 密码模式可留空）"
        case .ssh: "SSH 用户名（如 root / ubuntu）"
        case .vnc: "用户名"
        }
    }

    private var passwordPlaceholder: String {
        switch profile.protocolKind {
        case .rdp: "Windows 登录密码"
        case .vnc, .appleARD: "VNC 屏幕共享密码"
        case .ssh: "SSH 登录密码"
        }
    }
}
