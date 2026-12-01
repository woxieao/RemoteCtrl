import SwiftUI

/// One-time non-blocking onboarding animation shown on the first connected graphical session
/// demonstrating both ways to use the laptop trackpad: gliding directly over keys or tapping the top-right toggle.
public struct DeckOnboardingOverlay: View {
    public static let seenStorageKey = "decktop.onboarding.deckGestureSeen.v1"

    public let onDismiss: () -> Void
    @State private var slideProgress: CGFloat = 0
    @State private var pulseToggle: Bool = false

    public init(onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
    }

    public static var hasSeen: Bool {
        UserDefaults.standard.bool(forKey: seenStorageKey)
    }

    public static func markSeen() {
        UserDefaults.standard.set(true, forKey: seenStorageKey)
    }

    public var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                // Animated fingertip glide demonstration
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 72, height: 34)

                    Capsule()
                        .fill(Color.cyan.opacity(0.35))
                        .frame(width: max(12, 46 * slideProgress), height: 4)
                        .padding(.leading, 12)

                    Image(systemName: "hand.point.up.left.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .offset(x: 10 + 40 * slideProgress, y: 2)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t(
                        zh: "键盘面直接滑动即可唤出触控板",
                        en: "Glide over keys to wake the trackpad",
                        ja: "キーボード上をスライドしてトラックパッド起動",
                        ko: "키보드 위를 밀어 바로 트랙패드 사용"
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)

                    Text(L10n.t(
                        zh: "或轻点底部中央触控板按键锁定纯触控板 / 切回键盘",
                        en: "Or tap the bottom center trackpad button to toggle modes",
                        ja: "下中央のボタンで純トラックパッドとキーボードを切替可能",
                        ko: "하단 중앙 버튼으로 순수 트랙패드와 키보드를 전환할 수 있습니다"
                    ))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                }

                Spacer(minLength: 4)

                Image(systemName: "rectangle.and.hand.point.up.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.cyan)
                    .frame(width: 28, height: 28)
                    .background(Color.cyan.opacity(pulseToggle ? 0.28 : 0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .scaleEffect(pulseToggle ? 1.08 : 0.96)
            }

            Button {
                Self.markSeen()
                onDismiss()
            } label: {
                Text(L10n.t(zh: "知道了", en: "Got It", ja: "了解", ko: "확인"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.92), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(red: 0.06, green: 0.07, blue: 0.10).opacity(0.76))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.cyan.opacity(0.32), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
        .padding(.horizontal, 14)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                slideProgress = 1.0
            }
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                pulseToggle = true
            }
        }
    }
}
