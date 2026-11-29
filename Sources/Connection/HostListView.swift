import SwiftUI
import UIKit

public struct HostListView: View {
    @Bindable public var store: HostStore
    public let onConnect: (HostProfile) -> Void

    @State private var editingHost: HostProfile?
    @State private var showNewHostSheet = false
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
                            Label("还没有远程主机", systemImage: "network")
                        } description: {
                            Text("支持 Windows RDP、VNC、苹果远程桌面与 SSH 终端，填好地址和密码即可连接。")
                        } actions: {
                            Button("添加远程主机") {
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
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        showSessionLogSheet = true
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    .accessibilityLabel("查看日志")

                    Button {
                        showInputGuideSheet = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .accessibilityLabel("键鼠与手势指南")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewHostSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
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
                    Picker("协议", selection: $profile.protocolKind) {
                        ForEach(RemoteProtocolKind.allCases) { kind in
                            Label(kind.displayName, systemImage: kind.systemImage).tag(kind)
                        }
                    }

                    TextField("主机地址（IP 或域名，可选 :端口）", text: $profile.address)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)

                    if let parsed = profile.primaryEndpoint {
                        HStack {
                            Text("自动识别")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(parsed.inferredScope.rawValue) · \(parsed.displayAddress)")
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
                        Picker("认证方式", selection: $profile.sshAuthMethod) {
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
                                    Text("粘贴 OpenSSH / PEM 私钥...")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                }
                            }
                    }

                    TextField("名称（选填，留空使用地址）", text: $profile.name)
                }

                if let hint = descriptor.setupHint {
                    Section {
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    DisclosureGroup("高级选项", isExpanded: $showAdvanced) {
                        TextField("自定义端口（默认 \(descriptor.defaultPort)）", text: $customPortText)
                            .keyboardType(.numberPad)

                        TextField("备用地址（主地址连不上时自动切换）", text: $profile.fallbackAddress)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)

                        Picker("键盘布局", selection: $profile.keyboardOSOverride) {
                            Text("自动（\(descriptor.defaultKeyboardOS.displayTitle)）").tag(Optional<RemoteKeyboardOS>.none)
                            ForEach(RemoteKeyboardOS.allCases) { os in
                                Text(os.displayTitle).tag(Optional(os))
                            }
                        }

                        if descriptor.supportsDomain {
                            TextField("Windows 域（个人电脑留空）", text: $profile.domain)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }

                        if descriptor.supportsVideoTuning {
                            Picker("视频编码", selection: $profile.codecPreference) {
                                ForEach(VideoCodecPreference.allCases) { item in
                                    Text(item.displayTitle).tag(item)
                                }
                            }
                            Picker("传输策略", selection: $profile.transportPreference) {
                                ForEach(TransportPreference.allCases) { item in
                                    Text(item.displayTitle).tag(item)
                                }
                            }
                            Toggle("同步剪贴板", isOn: $profile.enableClipboard)
                        }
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
                        let trimmedPort = customPortText.trimmingCharacters(in: .whitespacesAndNewlines)
                        profile.portOverride = UInt16(trimmedPort)
                        onSave(profile, password, sshPrivateKey)
                        dismiss()
                    }
                    .disabled(!profile.isValid)
                }
            }
        }
    }
}

private struct SessionLogViewerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var logStore = DiagnosticLog.shared
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                let text = logStore.persistedLogText.isEmpty ? logStore.exportText : logStore.persistedLogText
                Text(text.isEmpty ? "暂无会话日志" : text)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .textSelection(.enabled)
            }
            .navigationTitle("持久化诊断日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(copied ? "已复制" : "复制") {
                        let text = logStore.persistedLogText.isEmpty ? logStore.exportText : logStore.persistedLogText
                        UIPasteboard.general.string = text
                        copied = true
                    }
                    Button("清空", role: .destructive) {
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
