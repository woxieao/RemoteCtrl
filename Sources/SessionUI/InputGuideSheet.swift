import SwiftUI

/// Concise, visual quick-reference sheet explaining trackpad multi-touch gestures,
/// physical keyboard modifier lock, and zero-popup clipboard sync.
public struct InputGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section(L10n.t(zh: "精密触控板手势", en: "Precision Trackpad Gestures", ja: "トラックパッドジェスチャー", ko: "정밀 트랙패드 제스처")) {
                    guideRow(
                        icon: "hand.tap",
                        color: .blue,
                        title: L10n.t(zh: "单指轻点左键 · 长按右键 · 边滑边点", en: "Tap Left · Long-Press Right · Slide & Click"),
                        detail: L10n.t(
                            zh: "轻点发左键（轻震），长按 ≥0.36 秒发右键（重震）；单指滑光标时另一指轻点/按住或按底栏物理左键可即时点击与拖拽",
                            en: "Tap for left-click (light haptic), long-press ≥0.36s for right-click (firm haptic); tap/hold a second finger or bottom left button while gliding to click or drag"
                        )
                    )
                    guideRow(
                        icon: "hand.point.up.left.and.text",
                        color: .cyan,
                        title: L10n.t(zh: "双指滚轮 · 双指本地屏幕放大", en: "Two-Finger Scroll · Local Screen Zoom"),
                        detail: L10n.t(
                            zh: "两指同向滑动自然滚动；两指反向捏合缩放本地屏幕（1x–4x，不改远端分辨率），放大时可同步拖拽视野，捏回 1x 还原",
                            en: "Two parallel fingers scroll naturally; pinch expands/shrinks the local viewport (1x–4x without altering remote layout) with live pan and snap-back at 1x"
                        )
                    )
                    guideRow(
                        icon: "rectangle.stack",
                        color: .indigo,
                        title: L10n.t(zh: "三指横划 & Alt+Tab 快捷切窗", en: "Three-Finger Swipe & Alt+Tab Button"),
                        detail: L10n.t(
                            zh: "短按 Alt+Tab 秒切上一窗；长按呼出窗口列表，右手直接点上屏缩略图或左手左右划选窗；三指横划同样支持交互式切窗",
                            en: "Tap Alt+Tab to switch to last window; hold to open the switcher and tap any thumbnail directly on the upper screen or slide horizontally"
                        )
                    )
                    guideRow(
                        icon: "square.grid.3x2",
                        color: .purple,
                        title: L10n.t(zh: "三指上划 · 下划 · 轻点", en: "Three-Finger Up · Down · Tap"),
                        detail: L10n.t(
                            zh: "上划任务视图（Win+Tab）· 下划显示桌面（Win+D）· 轻点发鼠标中键",
                            en: "Swipe up for Task View (Win+Tab) · Swipe down for Desktop (Win+D) · Tap for Middle Click"
                        )
                    )
                }

                Section(L10n.t(zh: "物理键盘与组合键", en: "Physical Keyboard & Modifiers", ja: "キーボードと修飾キー", ko: "키보드 및 보조 키")) {
                    guideRow(
                        icon: "rectangle.and.hand.point.up.left",
                        color: .teal,
                        title: L10n.t(zh: "底栏与右上角双路径切换", en: "Bottom Bar & Top-Right Switch"),
                        detail: L10n.t(
                            zh: "轻点底部正中或顶栏右上角按钮在 100% 键盘与纯触控板间切换；也可一键切换 1:1 iPhone 极简键盘与经典笔记本皮肤",
                            en: "Tap the bottom center or top-right button to flip between full keyboard and trackpad; switch compact iPhone keyboard or classic laptop themes anytime"
                        )
                    )
                    guideRow(
                        icon: "lock.fill",
                        color: .orange,
                        title: L10n.t(zh: "修饰键轻点粘滞 · 重按即时按住 · 长按落锁", en: "Modifier Sticky Tap · Firm Press · Long-Press Lock"),
                        detail: L10n.t(
                            zh: "轻点 Fn/Shift/Ctrl/Alt 单次组合；重按面积突增即刻进入按住态（松手即放）；轻按不动 0.36 秒咔哒落锁（再点解锁）；按住 Ctrl/Shift 时可直接点上屏多选",
                            en: "Tap for one-shot sticky; firm press engages immediate hold (releases on lift); steady 0.36s hold locks the key (tap to unlock); hold Ctrl/Shift while tapping the upper screen to multi-select"
                        )
                    )
                    guideRow(
                        icon: "hand.draw",
                        color: .mint,
                        title: L10n.t(zh: "键盘态顺手滑鼠与双手组合", en: "Glide-on-Keyboard & Two-Hand Combos"),
                        detail: L10n.t(
                            zh: "键盘界面单指滑动或双指滚动可临时移动光标/翻页，松手秒回亮键盘；左手按住修饰键同时右手按键松手即放",
                            en: "Glide or two-finger scroll directly over keys for instant cursor/scroll, snapping back on lift; hold a modifier with one hand and tap keys with the other"
                        )
                    )
                    guideRow(
                        icon: "character.textbox",
                        color: .secondary,
                        title: L10n.t(zh: "远端中英文切换", en: "Remote IME Switching"),
                        detail: L10n.t(
                            zh: "按键直接发送物理硬件扫描码，连点两次 Shift（或按远端系统快捷键）直接切换远端电脑输入法",
                            en: "All keys send real hardware scan codes; double-tap Shift (or use your remote OS shortcut) to switch remote IME"
                        )
                    )
                }

                Section(L10n.t(zh: "剪贴板与防误触", en: "Clipboard & Edge Protection", ja: "クリップボードと誤操作防止", ko: "클립보드 및 오작동 방지")) {
                    guideRow(
                        icon: "doc.on.clipboard",
                        color: .cyan,
                        title: L10n.t(zh: "双向零弹窗剪贴板", en: "Zero-Popup Bidirectional Clipboard"),
                        detail: L10n.t(
                            zh: "远端复制文本自动写入手机；手机有新文本时顶栏最左自动浮现青蓝「粘贴」按钮，一点直接粘贴到远端光标",
                            en: "Remote copied text syncs silently to your iPhone; when new phone text is detected, a native Paste button appears in the top bar to paste directly to the remote cursor"
                        )
                    )
                    guideRow(
                        icon: "iphone.gen3.landscape",
                        color: .gray,
                        title: L10n.t(zh: "游戏级边缘防误触", en: "Game-Grade Edge Gesture Deferral"),
                        detail: L10n.t(
                            zh: "远控全屏已开启系统边缘手势延迟，从底部上划两次才会回到主屏幕",
                            en: "Full-screen sessions defer system edge gestures, requiring a deliberate double-swipe from the bottom edge to exit"
                        )
                    )
                }
            }
            .navigationTitle(L10n.t(zh: "键鼠与手势指南", en: "Keyboard & Trackpad Guide", ja: "操作ガイド", ko: "키보드 및 트랙패드 가이드"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t(zh: "完成", en: "Done", ja: "完了", ko: "완료")) { dismiss() }
                }
            }
        }
    }

    private func guideRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}
