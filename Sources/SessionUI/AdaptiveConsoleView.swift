import SwiftUI
import UIKit

public enum ConsoleModeTab: String, CaseIterable, Identifiable {
    case hybrid = "触控+输入"
    case trackpadOnly = "全屏触控板"
    case fnKeys = "功能键"

    public var id: String { rawValue }
}

/// Resolution-adaptive console for iPhone Duo bottom half, standard iPhone docked drawer, and iPad split.
/// Automatically adapts key presets across Windows (RDP), macOS (ARD), Linux (VNC), and Terminal (SSH).
public struct AdaptiveConsoleView: View {
    public let protocolKind: RemoteProtocolKind
    public let layoutProfile: AdaptiveLayoutProfile
    public let onSendKey: @MainActor (RemoteKeyDescriptor, Bool) -> Void
    public let onSendText: @MainActor (String) -> Void
    public let onSendShortcut: @MainActor (ShortcutPreset) -> Void
    public let onTrackpadMove: @MainActor (CGPoint) -> Void
    public let onTrackpadClick: @MainActor (Bool) -> Void
    public let onTrackpadScroll: @MainActor (CGPoint) -> Void
    public let onFocusCursor: @MainActor () -> Void
    public let onToggleZoom: @MainActor () -> Void
    public let onCollapseConsole: (@MainActor () -> Void)?
    public let onToggleDebugHUD: @MainActor () -> Void
    public let onDisconnect: @MainActor () -> Void

    @State private var activeTab: ConsoleModeTab = .hybrid
    @State private var stickyModifiers: Set<RemoteKeyDescriptor> = []
    @State private var imeFocused: Bool = false

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    private var keyboardOS: RemoteKeyboardOS { protocolKind.defaultKeyboardOS }
    private var isTerminal: Bool { protocolKind.category == .terminalShell }
    private var compact: Bool { layoutProfile.usesCompactToolbar }

    public var body: some View {
        VStack(spacing: compact ? 6 : 10) {
            topActionBar
            modifierRibbon

            if isTerminal {
                terminalSymbolRow
                imeInputBar
                Spacer(minLength: 0)
            } else {
                switch activeTab {
                case .hybrid:
                    VStack(spacing: compact ? 6 : 10) {
                        imeInputBar
                        AdaptiveTrackpadView(
                            onMove: onTrackpadMove,
                            onLeftClick: {
                                lightHaptic.impactOccurred()
                                onTrackpadClick(false)
                            },
                            onRightClick: {
                                mediumHaptic.impactOccurred()
                                onTrackpadClick(true)
                            },
                            onScroll: onTrackpadScroll
                        )
                        .frame(maxHeight: .infinity)
                    }
                case .trackpadOnly:
                    AdaptiveTrackpadView(
                        onMove: onTrackpadMove,
                        onLeftClick: {
                            lightHaptic.impactOccurred()
                            onTrackpadClick(false)
                        },
                        onRightClick: {
                            mediumHaptic.impactOccurred()
                            onTrackpadClick(true)
                        },
                        onScroll: onTrackpadScroll
                    )
                    .frame(maxHeight: .infinity)
                case .fnKeys:
                    functionKeysGrid
                }
            }
        }
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 6 : 10)
        .background(.ultraThinMaterial)
    }

    private var topActionBar: some View {
        HStack(spacing: compact ? 5 : 8) {
            if !isTerminal {
                Picker("模式", selection: $activeTab) {
                    ForEach(ConsoleModeTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
            } else {
                Label("SSH 控制台", systemImage: "terminal")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if !isTerminal {
                toolbarIconButton("scope", label: "聚焦光标") {
                    lightHaptic.impactOccurred()
                    onFocusCursor()
                }
                toolbarIconButton("plus.magnifyingglass", label: "切换缩放") {
                    lightHaptic.impactOccurred()
                    onToggleZoom()
                }
            }

            if let onCollapseConsole {
                toolbarIconButton("chevron.down", label: "收起控制台") {
                    lightHaptic.impactOccurred()
                    onCollapseConsole()
                }
            }

            toolbarIconButton("ladybug", label: "调试面板", action: onToggleDebugHUD)

            Button(role: .destructive, action: onDisconnect) {
                Image(systemName: "xmark")
                    .font(.system(size: compact ? 12 : 14, weight: .bold))
                    .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)
            }
            .buttonStyle(.bordered)
        }
    }

    private func toolbarIconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
                .frame(width: compact ? 28 : 34, height: compact ? 28 : 32)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label)
    }

    private var modifierRibbon: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(RemoteKeyboardPresets.modifierRow(for: keyboardOS)) { key in
                    let isActive = stickyModifiers.contains(key)
                    Button {
                        lightHaptic.impactOccurred()
                        handleKeyTap(key)
                    } label: {
                        Text(key.label)
                            .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
                            .padding(.horizontal, compact ? 9 : 11)
                            .padding(.vertical, compact ? 5 : 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.18))
                            )
                            .foregroundStyle(isActive ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 20)

                ForEach(RemoteKeyboardPresets.shortcuts(for: keyboardOS)) { preset in
                    Button {
                        mediumHaptic.impactOccurred()
                        onSendShortcut(preset)
                    } label: {
                        Text(preset.title)
                            .font(.system(size: compact ? 11 : 12, weight: .medium))
                            .padding(.horizontal, compact ? 8 : 10)
                            .padding(.vertical, compact ? 5 : 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.16))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 20)

                ForEach(RemoteKeyboardPresets.navRow) { key in
                    Button {
                        lightHaptic.impactOccurred()
                        tapTransientKey(key)
                    } label: {
                        Text(key.label)
                            .font(.system(size: compact ? 12 : 13, weight: .medium, design: .monospaced))
                            .padding(.horizontal, compact ? 8 : 9)
                            .padding(.vertical, compact ? 5 : 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.secondary.opacity(0.14))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var terminalSymbolRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(RemoteKeyboardPresets.terminalSymbols, id: \.self) { sym in
                    Button {
                        lightHaptic.impactOccurred()
                        onSendText(sym)
                    } label: {
                        Text(sym)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .frame(minWidth: 32, minHeight: 30)
                            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var imeInputBar: some View {
        HStack(spacing: 8) {
            AdaptiveIMEField(
                isActive: $imeFocused,
                placeholder: isTerminal ? "输入命令并回车发送..." : "点击调用系统输入法中英文打字...",
                onCommitText: { text in
                    if !stickyModifiers.isEmpty, text.count == 1, let ch = text.first,
                       let mod = stickyModifiers.first {
                        onSendShortcut(ShortcutPreset(title: "combo", modifier: mod, asciiChar: ch))
                        releaseStickyModifiers()
                    } else {
                        onSendText(text)
                    }
                },
                onBackspace: { tapTransientKey(RemoteKeyboardPresets.backspace) },
                onEnter: { tapTransientKey(RemoteKeyboardPresets.enter) }
            )
            .frame(height: compact ? 36 : 40)
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.secondary.opacity(0.14))
            )

            Button {
                imeFocused.toggle()
            } label: {
                Image(systemName: imeFocused ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: compact ? 38 : 44, height: compact ? 36 : 40)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(imeFocused ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var functionKeysGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(RemoteKeyboardPresets.functionKeys) { key in
                Button {
                    lightHaptic.impactOccurred()
                    tapTransientKey(key)
                } label: {
                    Text(key.label)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .frame(maxWidth: .infinity, minHeight: compact ? 34 : 42)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.secondary.opacity(0.16))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func handleKeyTap(_ key: RemoteKeyDescriptor) {
        if key.isModifier {
            if stickyModifiers.contains(key) {
                stickyModifiers.remove(key)
                onSendKey(key, false)
            } else {
                stickyModifiers.insert(key)
                onSendKey(key, true)
            }
        } else {
            tapTransientKey(key)
        }
    }

    private func tapTransientKey(_ key: RemoteKeyDescriptor) {
        onSendKey(key, true)
        onSendKey(key, false)
        releaseStickyModifiers()
    }

    private func releaseStickyModifiers() {
        for mod in stickyModifiers {
            onSendKey(mod, false)
        }
        stickyModifiers.removeAll()
    }
}

private struct AdaptiveIMEField: UIViewRepresentable {
    @Binding var isActive: Bool
    let placeholder: String
    let onCommitText: @MainActor (String) -> Void
    let onBackspace: @MainActor () -> Void
    let onEnter: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> BackspaceAwareField {
        let tf = BackspaceAwareField()
        tf.placeholder = placeholder
        tf.font = .systemFont(ofSize: 15)
        tf.autocorrectionType = .no
        tf.autocapitalizationType = .none
        tf.returnKeyType = .send
        tf.delegate = context.coordinator
        tf.onBackwardDeleteWhenEmpty = { context.coordinator.parent.onBackspace() }
        tf.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        return tf
    }

    func updateUIView(_ uiView: BackspaceAwareField, context: Context) {
        context.coordinator.parent = self
        if uiView.placeholder != placeholder { uiView.placeholder = placeholder }
        if isActive && !uiView.isFirstResponder {
            uiView.becomeFirstResponder()
        } else if !isActive && uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AdaptiveIMEField
        init(parent: AdaptiveIMEField) { self.parent = parent }

        func textFieldDidBeginEditing(_ textField: UITextField) { parent.isActive = true }
        func textFieldDidEndEditing(_ textField: UITextField) { parent.isActive = false }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onEnter()
            return false
        }

        @objc func textDidChange(_ textField: UITextField) {
            guard textField.markedTextRange == nil else { return }
            guard let text = textField.text, !text.isEmpty else { return }
            parent.onCommitText(text)
            textField.text = ""
        }
    }
}

private final class BackspaceAwareField: UITextField {
    var onBackwardDeleteWhenEmpty: (() -> Void)?
    override func deleteBackward() {
        let wasEmpty = (text ?? "").isEmpty && markedTextRange == nil
        super.deleteBackward()
        if wasEmpty { onBackwardDeleteWhenEmpty?() }
    }
}

private struct AdaptiveTrackpadView: UIViewRepresentable {
    let onMove: @MainActor (CGPoint) -> Void
    let onLeftClick: @MainActor () -> Void
    let onRightClick: @MainActor () -> Void
    let onScroll: @MainActor (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onMove: onMove, onLeftClick: onLeftClick, onRightClick: onRightClick, onScroll: onScroll)
    }

    func makeUIView(context: Context) -> UIView {
        let pad = UIView()
        pad.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(0.55)
        pad.layer.cornerRadius = 16
        pad.layer.borderWidth = 1
        pad.layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
        pad.isMultipleTouchEnabled = true

        let label = UILabel()
        label.text = "精密触控板 · 单指移动/轻点左键 · 双指右键/滚动"
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .tertiaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        pad.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: pad.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: pad.bottomAnchor, constant: -8)
        ])

        let oneFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMove(_:)))
        oneFingerPan.minimumNumberOfTouches = 1
        oneFingerPan.maximumNumberOfTouches = 1
        pad.addGestureRecognizer(oneFingerPan)

        let twoFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleScroll(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        pad.addGestureRecognizer(twoFingerPan)

        let leftTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLeftTap))
        leftTap.numberOfTouchesRequired = 1
        pad.addGestureRecognizer(leftTap)

        let rightTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleRightTap))
        rightTap.numberOfTouchesRequired = 2
        pad.addGestureRecognizer(rightTap)

        return pad
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject {
        let onMove: @MainActor (CGPoint) -> Void
        let onLeftClick: @MainActor () -> Void
        let onRightClick: @MainActor () -> Void
        let onScroll: @MainActor (CGPoint) -> Void

        init(
            onMove: @escaping @MainActor (CGPoint) -> Void,
            onLeftClick: @escaping @MainActor () -> Void,
            onRightClick: @escaping @MainActor () -> Void,
            onScroll: @escaping @MainActor (CGPoint) -> Void
        ) {
            self.onMove = onMove
            self.onLeftClick = onLeftClick
            self.onRightClick = onRightClick
            self.onScroll = onScroll
        }

        @objc func handleMove(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let trans = gesture.translation(in: view)
            let vel = gesture.velocity(in: view)
            gesture.setTranslation(.zero, in: view)

            let speed = hypot(vel.x, vel.y)
            let gain = min(3.2, max(1.15, 1.15 + (speed / 700.0) * 1.4))
            onMove(CGPoint(x: trans.x * gain, y: trans.y * gain))
        }

        @objc func handleScroll(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let trans = gesture.translation(in: view)
            gesture.setTranslation(.zero, in: view)
            onScroll(trans)
        }

        @objc func handleLeftTap() { onLeftClick() }
        @objc func handleRightTap() { onRightClick() }
    }
}
