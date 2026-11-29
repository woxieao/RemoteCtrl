import SwiftUI

public struct TerminalViewportView: View {
    public let buffer: TerminalBuffer
    @Binding public var fontSize: CGFloat

    public init(buffer: TerminalBuffer, fontSize: Binding<CGFloat>) {
        self.buffer = buffer
        self._fontSize = fontSize
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView([.vertical, .horizontal], showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(buffer.lines) { line in
                        lineView(line)
                            .id(line.id)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("terminal-bottom-anchor")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(red: 0.06, green: 0.07, blue: 0.09))
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        let next = fontSize * value.magnification
                        fontSize = min(24, max(10, next))
                    }
            )
            .onChange(of: buffer.lines.count) { _, _ in
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo("terminal-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private func lineView(_ line: TerminalLine) -> some View {
        let attributed = line.spans.reduce(Text("")) { partial, span in
            var piece = Text(span.text)
                .foregroundColor(span.foreground.swiftUIColor)
            if span.isBold {
                piece = piece.bold()
            }
            return partial + piece
        }
        return attributed
            .font(.system(size: fontSize, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: true, vertical: false)
    }
}
