import Foundation
import SwiftTerm
import SwiftUI
import UIKit

/// Main-actor byte relay that feeds SSH PTY output chunks directly into a live `SwiftTerm.TerminalView`.
@MainActor
public final class SSHTerminalCoordinator {
    private weak var terminalView: TerminalView?
    private var pendingChunks: [Data] = []
    private var pendingByteCount: Int = 0
    private static let maxPendingBytes = 65_536

    public init() {}

    public func feed(_ data: Data) {
        guard !data.isEmpty else { return }
        if let view = terminalView {
            let bytes = [UInt8](data)
            view.feed(byteArray: bytes[...])
        } else {
            pendingChunks.append(data)
            pendingByteCount += data.count
            while pendingByteCount > Self.maxPendingBytes, !pendingChunks.isEmpty {
                let dropped = pendingChunks.removeFirst()
                pendingByteCount -= dropped.count
            }
        }
    }

    fileprivate func attach(_ view: TerminalView) {
        terminalView = view
        guard !pendingChunks.isEmpty else { return }
        let chunks = pendingChunks
        pendingChunks.removeAll()
        pendingByteCount = 0
        for chunk in chunks {
            let bytes = [UInt8](chunk)
            view.feed(byteArray: bytes[...])
        }
    }
}

/// Subclass of `SwiftTerm.TerminalView` that declines first-responder status so keyboard input
/// stays routed exclusively through DuoRDP's lower deck and `NativeKeyboardHost`.
private final class NonFirstResponderTerminalView: TerminalView {
    init(initialFont: UIFont) {
        super.init(frame: .zero, font: initialFont)
        inputAccessoryView = nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFirstResponder: Bool { false }
    override func becomeFirstResponder() -> Bool { false }
}

/// SwiftTerm-backed interactive `xterm-256color` viewport for SSH sessions.
public struct SSHTerminalViewportView: UIViewRepresentable {
    public let coordinator: SSHTerminalCoordinator
    public let onResize: @MainActor (Int, Int) -> Void
    public let onSendRaw: @MainActor (Data) -> Void
    public let onTitleChanged: @MainActor (String) -> Void
    public let onClipboardCopy: @MainActor (String) -> Void

    public init(
        coordinator: SSHTerminalCoordinator,
        onResize: @escaping @MainActor (Int, Int) -> Void,
        onSendRaw: @escaping @MainActor (Data) -> Void,
        onTitleChanged: @escaping @MainActor (String) -> Void,
        onClipboardCopy: @escaping @MainActor (String) -> Void
    ) {
        self.coordinator = coordinator
        self.onResize = onResize
        self.onSendRaw = onSendRaw
        self.onTitleChanged = onTitleChanged
        self.onClipboardCopy = onClipboardCopy
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            onResize: onResize,
            onSendRaw: onSendRaw,
            onTitleChanged: onTitleChanged,
            onClipboardCopy: onClipboardCopy
        )
    }

    public func makeUIView(context: Context) -> TerminalView {
        let initialFont = UIFont.monospacedSystemFont(ofSize: Coordinator.defaultFontSize, weight: .regular)
        let view = NonFirstResponderTerminalView(initialFont: initialFont)
        view.nativeBackgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0)
        view.nativeForegroundColor = UIColor(red: 0.92, green: 0.94, blue: 0.97, alpha: 1.0)
        view.caretColor = UIColor(red: 0.32, green: 0.86, blue: 0.90, alpha: 1.0)
        view.terminalDelegate = context.coordinator

        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        view.addGestureRecognizer(pinch)

        coordinator.attach(view)
        return view
    }

    public func updateUIView(_ uiView: TerminalView, context: Context) {
        context.coordinator.onResize = onResize
        context.coordinator.onSendRaw = onSendRaw
        context.coordinator.onTitleChanged = onTitleChanged
        context.coordinator.onClipboardCopy = onClipboardCopy
    }

    @MainActor
    public final class Coordinator: NSObject, TerminalViewDelegate {
        static let defaultFontSize: CGFloat = 13
        private static let minFontSize: CGFloat = 10
        private static let maxFontSize: CGFloat = 24

        var onResize: @MainActor (Int, Int) -> Void
        var onSendRaw: @MainActor (Data) -> Void
        var onTitleChanged: @MainActor (String) -> Void
        var onClipboardCopy: @MainActor (String) -> Void

        private var currentFontSize: CGFloat = defaultFontSize
        private var pinchStartFontSize: CGFloat = defaultFontSize
        private var lastReportedCols: Int = 0
        private var lastReportedRows: Int = 0

        init(
            onResize: @escaping @MainActor (Int, Int) -> Void,
            onSendRaw: @escaping @MainActor (Data) -> Void,
            onTitleChanged: @escaping @MainActor (String) -> Void,
            onClipboardCopy: @escaping @MainActor (String) -> Void
        ) {
            self.onResize = onResize
            self.onSendRaw = onSendRaw
            self.onTitleChanged = onTitleChanged
            self.onClipboardCopy = onClipboardCopy
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let terminalView = recognizer.view as? TerminalView else { return }
            switch recognizer.state {
            case .began:
                pinchStartFontSize = currentFontSize
            case .changed:
                let clamped = min(
                    Self.maxFontSize,
                    max(Self.minFontSize, (pinchStartFontSize * recognizer.scale).rounded())
                )
                guard clamped != currentFontSize else { return }
                currentFontSize = clamped
                terminalView.font = UIFont.monospacedSystemFont(ofSize: clamped, weight: .regular)
            default:
                break
            }
        }

        // MARK: - TerminalViewDelegate

        public func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            guard newCols > 0, newRows > 0 else { return }
            guard newCols != lastReportedCols || newRows != lastReportedRows else { return }
            lastReportedCols = newCols
            lastReportedRows = newRows
            onResize(newCols, newRows)
        }

        public func setTerminalTitle(source: TerminalView, title: String) {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            onTitleChanged(trimmed)
        }

        public func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        public func send(source: TerminalView, data: ArraySlice<UInt8>) {
            guard !data.isEmpty else { return }
            onSendRaw(Data(data))
        }

        public func scrolled(source: TerminalView, position: Double) {}

        public func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {}

        public func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}

        public func bell(source: TerminalView) {
            HapticFeedback.keyTap()
        }

        public func clipboardCopy(source: TerminalView, content: Data) {
            guard let text = String(data: content, encoding: .utf8), !text.isEmpty else { return }
            onClipboardCopy(text)
        }

        public func clipboardRead(source: TerminalView) -> Data? {
            nil
        }

        public func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}

        public func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
