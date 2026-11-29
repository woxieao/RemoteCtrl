import SwiftUI
import UIKit

/// Native UIKit text-input bridge summoning the user's iOS system or third-party keyboard
/// (Sogou, WeChat Input, Apple Pinyin/Voice) with a genuine UIKit `inputAccessoryView` physically
/// docked to the exact top edge of whatever keyboard is displayed — zero overlap/occlusion possible.
public struct NativeKeyboardHost: UIViewRepresentable {
    public let isActive: Bool
    public let keyboard: KeyboardController
    public let onDismissedBySystem: @MainActor () -> Void

    public init(
        isActive: Bool,
        keyboard: KeyboardController,
        onDismissedBySystem: @escaping @MainActor () -> Void
    ) {
        self.isActive = isActive
        self.keyboard = keyboard
        self.onDismissedBySystem = onDismissedBySystem
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> NativeRemoteInputField {
        let field = NativeRemoteInputField(frame: .zero)
        field.backgroundColor = .clear
        field.textColor = .clear
        field.tintColor = .clear
        field.keyboardAppearance = .dark
        field.autocorrectionType = .default
        field.spellCheckingType = .no
        field.autocapitalizationType = .none
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.returnKeyType = .default
        field.delegate = context.coordinator
        field.onBackwardDeleteWhenEmpty = {
            context.coordinator.parent.keyboard.sendBackspace()
        }
        field.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)

        // Attach genuine UIKit inputAccessoryView so Apple / Sogou keyboards can never cover our bar
        let accessoryView = context.coordinator.makeAccessoryView()
        field.inputAccessoryView = accessoryView
        return field
    }

    public func updateUIView(_ uiView: NativeRemoteInputField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.updateAccessoryRoot()

        if isActive && !uiView.isFirstResponder {
            Task { @MainActor in
                if coordinator.parent.isActive && !uiView.isFirstResponder {
                    uiView.becomeFirstResponder()
                }
            }
        } else if !isActive && uiView.isFirstResponder {
            Task { @MainActor in
                if !coordinator.parent.isActive && uiView.isFirstResponder {
                    uiView.resignFirstResponder()
                }
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: NativeKeyboardHost
        private var accessoryHost: UIHostingController<OSKeyboardAccessoryRibbon>?

        init(parent: NativeKeyboardHost) {
            self.parent = parent
        }

        func makeAccessoryView() -> UIView {
            let root = OSKeyboardAccessoryRibbon(keyboard: parent.keyboard) { [weak self] in
                self?.parent.onDismissedBySystem()
            }
            let host = UIHostingController(rootView: root)
            host.view.backgroundColor = UIColor(red: 0.095, green: 0.10, blue: 0.12, alpha: 1.0)
            host.view.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44)
            host.view.autoresizingMask = [.flexibleWidth]
            self.accessoryHost = host
            return host.view
        }

        func updateAccessoryRoot() {
            accessoryHost?.rootView = OSKeyboardAccessoryRibbon(keyboard: parent.keyboard) { [weak self] in
                self?.parent.onDismissedBySystem()
            }
        }

        public func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.isActive {
                parent.onDismissedBySystem()
            }
        }

        public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.keyboard.sendEnter()
            return false
        }

        @objc func textDidChange(_ textField: UITextField) {
            guard textField.markedTextRange == nil else { return }
            guard let text = textField.text, !text.isEmpty else { return }
            parent.keyboard.commitNativeText(text)
            textField.text = ""
        }
    }
}

public final class NativeRemoteInputField: UITextField {
    var onBackwardDeleteWhenEmpty: (() -> Void)?

    public override func deleteBackward() {
        let wasEmpty = (text ?? "").isEmpty && markedTextRange == nil
        super.deleteBackward()
        if wasEmpty {
            onBackwardDeleteWhenEmpty?()
        }
    }
}

// MARK: - Native UIKit InputAccessory Ribbon Physically Glued Above iOS / Sogou Keyboard

public struct OSKeyboardAccessoryRibbon: View {
    public let keyboard: KeyboardController
    public let onDismissKeyboard: () -> Void

    public init(keyboard: KeyboardController, onDismissKeyboard: @escaping () -> Void) {
        self.keyboard = keyboard
        self.onDismissKeyboard = onDismissKeyboard
    }

    public var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    if keyboard.activeLayer == .fn {
                        ForEach(keyboard.layout.makeFunctionKeys()) { cap in
                            accessoryKeyButton(cap)
                        }
                    } else {
                        ForEach(keyboard.layout.makeModifierKeys()) { cap in
                            accessoryKeyButton(cap)
                        }

                        ribbonDivider

                        ForEach(keyboard.layout.makeNavigationKeys()) { cap in
                            accessoryKeyButton(cap)
                        }

                        ribbonDivider

                        ForEach(keyboard.layout.makeQuickActions()) { action in
                            quickActionButton(action)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Button(action: onDismissKeyboard) {
                HStack(spacing: 4) {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 13, weight: .semibold))
                    Text("切回")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color.accentColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起系统输入法")
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .background(Color(red: 0.095, green: 0.10, blue: 0.12))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
        }
    }

    private var ribbonDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }

    private func accessoryKeyButton(_ cap: KeyCap) -> some View {
        let latch: ModifierLatchState = {
            guard cap.role == .modifier, let desc = cap.descriptor else { return .off }
            return keyboard.latchState(for: desc)
        }()
        let highlighted = latch.isActive || (cap.role == .fnToggle && keyboard.activeLayer == .fn)
        let activeSymbol: String? = {
            guard let sym = cap.symbolName else { return nil }
            return (highlighted && sym == "shift") ? "shift.fill" : sym
        }()

        return Button {
            keyboard.pressKeyCap(cap)
        } label: {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let sym = activeSymbol {
                        Image(systemName: sym)
                            .font(.system(size: 13, weight: .semibold))
                    } else {
                        Text(cap.label)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(highlighted ? .white : .white.opacity(0.88))
                .padding(.horizontal, 10)
                .frame(minWidth: 34, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(highlighted ? Color.accentColor : Color.white.opacity(0.10))
                )

                if latch == .locked {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 4, height: 4)
                        .padding(3)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func quickActionButton(_ action: KeyboardQuickAction) -> some View {
        Button {
            keyboard.triggerQuickAction(action)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: action.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                Text(action.title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.88))
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
