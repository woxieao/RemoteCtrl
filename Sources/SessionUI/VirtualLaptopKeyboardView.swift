import SwiftUI
import UIKit

/// Hardware-inspired multi-row virtual laptop keyboard rendering any `BaseKeyboardLayout` subclass.
/// Adapts smoothly to available height and integrates a slim native Chinese IME strip on demand.
public struct VirtualLaptopKeyboardView: View {
    public let keyboard: KeyboardController
    public let deck: InputDeckController

    public init(keyboard: KeyboardController, deck: InputDeckController) {
        self.keyboard = keyboard
        self.deck = deck
    }

    public var body: some View {
        VStack(spacing: 5) {
            if deck.imeActive {
                NativeIMEBar(
                    isActive: Binding(
                        get: { deck.imeActive },
                        set: { deck.imeActive = $0 }
                    ),
                    onCommitText: { keyboard.commitIMEText($0) },
                    onBackspace: { keyboard.sendBackspace() },
                    onEnter: { keyboard.sendEnter() }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            let rows = keyboard.layout.rows(for: keyboard.activeLayer)
            GeometryReader { proxy in
                let rowSpacing: CGFloat = 5
                let totalSpacing = rowSpacing * CGFloat(max(0, rows.count - 1))
                let rowHeight = max(30, (proxy.size.height - totalSpacing) / CGFloat(max(1, rows.count)))

                VStack(spacing: rowSpacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        keyRowView(row, totalWidth: proxy.size.width, height: rowHeight)
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.16), value: deck.imeActive)
    }

    private func keyRowView(_ row: [KeyCap], totalWidth: CGFloat, height: CGFloat) -> some View {
        let keySpacing: CGFloat = 4
        let totalWeight = row.reduce(CGFloat(0)) { $0 + $1.widthWeight }
        let usableWidth = max(1, totalWidth - keySpacing * CGFloat(max(0, row.count - 1)))

        return HStack(spacing: keySpacing) {
            ForEach(row) { cap in
                let keyWidth = usableWidth * (cap.widthWeight / max(0.1, totalWeight))
                KeyCapButton(
                    cap: cap,
                    latchState: latchState(for: cap),
                    shiftVisualActive: keyboard.isShiftActive,
                    imeActive: deck.imeActive,
                    fnActive: keyboard.activeLayer == .fn,
                    height: height
                ) {
                    keyboard.pressKeyCap(cap)
                }
                .frame(width: keyWidth, height: height)
            }
        }
    }

    private func latchState(for cap: KeyCap) -> ModifierLatchState {
        if cap.role == .capsLock {
            return keyboard.capsLockActive ? .locked : .off
        }
        guard let desc = cap.descriptor, cap.role == .modifier else { return .off }
        return keyboard.latchState(for: desc)
    }
}

private struct KeyCapButton: View {
    let cap: KeyCap
    let latchState: ModifierLatchState
    let shiftVisualActive: Bool
    let imeActive: Bool
    let fnActive: Bool
    let height: CGFloat
    let onPress: () -> Void

    private var isHighlighted: Bool {
        if latchState.isActive { return true }
        if cap.role == .imeToggle && imeActive { return true }
        if cap.role == .fnToggle && fnActive { return true }
        return false
    }

    private var backgroundFill: Color {
        if isHighlighted {
            return latchState == .locked ? Color.accentColor : Color.accentColor.opacity(0.72)
        }
        switch cap.role {
        case .character, .space:
            return Color(red: 0.165, green: 0.172, blue: 0.198)
        case .modifier, .capsLock, .action, .navigation, .fnToggle, .imeToggle:
            return Color(red: 0.115, green: 0.122, blue: 0.145)
        }
    }

    private var primaryDisplayText: String {
        if cap.role == .character, shiftVisualActive, let shifted = cap.shiftedLabel {
            return shifted
        }
        return cap.label
    }

    var body: some View {
        Button(action: onPress) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.white.opacity(isHighlighted ? 0.25 : 0.08), lineWidth: 0.8)
                    )

                VStack(spacing: 0) {
                    if let shifted = cap.shiftedLabel, !shiftVisualActive, height >= 36 {
                        Text(shifted)
                            .font(.system(size: 8.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.38))
                            .lineLimit(1)
                    }
                    Text(primaryDisplayText)
                        .font(.system(
                            size: fontSize,
                            weight: cap.role == .character ? .medium : .semibold,
                            design: .rounded
                        ))
                        .foregroundStyle(isHighlighted ? .white : .white.opacity(0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 2)

                if latchState == .locked {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 4, height: 4)
                        .padding(4)
                }
            }
        }
        .buttonStyle(KeyCapPressStyle())
    }

    private var fontSize: CGFloat {
        switch cap.role {
        case .character: height >= 42 ? 15 : 13
        case .space: 11
        case .navigation: 14
        default: height >= 42 ? 11.5 : 10.5
        }
    }
}

private struct KeyCapPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .brightness(configuration.isPressed ? 0.14 : 0)
            .animation(.easeOut(duration: 0.06), value: configuration.isPressed)
    }
}

// MARK: - Slim Native Chinese IME Strip

private struct NativeIMEBar: View {
    @Binding var isActive: Bool
    let onCommitText: @MainActor (String) -> Void
    let onBackspace: @MainActor () -> Void
    let onEnter: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 8) {
            IMEBridgeTextField(
                isActive: $isActive,
                onCommitText: onCommitText,
                onBackspace: onBackspace,
                onEnter: onEnter
            )
            .frame(height: 32)
            .padding(.horizontal, 10)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Button {
                isActive = false
            } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 34, height: 32)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}

private struct IMEBridgeTextField: UIViewRepresentable {
    @Binding var isActive: Bool
    let onCommitText: @MainActor (String) -> Void
    let onBackspace: @MainActor () -> Void
    let onEnter: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> BackspaceAwareIMEField {
        let field = BackspaceAwareIMEField()
        field.placeholder = "系统输入法（支持中文拼音/语音）..."
        field.textColor = .white
        field.font = .systemFont(ofSize: 14)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.returnKeyType = .send
        field.delegate = context.coordinator
        field.onBackwardDeleteWhenEmpty = { context.coordinator.parent.onBackspace() }
        field.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ uiView: BackspaceAwareIMEField, context: Context) {
        context.coordinator.parent = self
        if isActive && !uiView.isFirstResponder {
            uiView.becomeFirstResponder()
        } else if !isActive && uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: IMEBridgeTextField
        init(parent: IMEBridgeTextField) { self.parent = parent }

        func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.isActive { parent.isActive = false }
        }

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

private final class BackspaceAwareIMEField: UITextField {
    var onBackwardDeleteWhenEmpty: (() -> Void)?
    override func deleteBackward() {
        let wasEmpty = (text ?? "").isEmpty && markedTextRange == nil
        super.deleteBackward()
        if wasEmpty { onBackwardDeleteWhenEmpty?() }
    }
}
