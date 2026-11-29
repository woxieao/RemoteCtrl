import SwiftUI

/// Concise, visual quick-reference sheet explaining trackpad multi-touch gestures,
/// physical keyboard modifier lock, and zero-popup clipboard sync.
public struct InputGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("精密触控板手势") {
                    guideRow(
                        icon: "hand.tap",
                        color: .blue,
                        title: "单指轻点 / 双击 / 双击按住拖",
                        detail: "左键单击、双击与 MacBook 风格拖拽，也可按住底栏「左键」跨面拖拽"
                    )
                    guideRow(
                        icon: "hand.point.up.left.and.text",
                        color: .cyan,
                        title: "双指轻点 · 双指滑动 · 双指捏合",
                        detail: "右键点击 · 上下/左右自然滚动 · 捏合缩放远端网页或编辑器（Ctrl+滚轮）"
                    )
                    guideRow(
                        icon: "rectangle.stack",
                        color: .indigo,
                        title: "三指左右划（交互式切窗口）",
                        detail: "呼出 Alt+Tab / Cmd+Tab 窗口列表，三指继续左右滑动挑窗，松手即切入"
                    )
                    guideRow(
                        icon: "square.grid.3x2",
                        color: .purple,
                        title: "三指上划 · 下划 · 轻点",
                        detail: "上划任务视图（Win+Tab）· 下划显示桌面（Win+D）· 轻点发鼠标中键"
                    )
                }

                Section("物理键盘与组合键") {
                    guideRow(
                        icon: "rectangle.and.hand.point.up.left",
                        color: .teal,
                        title: "底栏正中一键切换",
                        detail: "轻点「左键 | 触控板/键盘 | 右键」正中按钮在 100% 键盘与大触控板间盲切"
                    )
                    guideRow(
                        icon: "lock.fill",
                        color: .orange,
                        title: "修饰键轻点粘滞 · 长按咔哒落锁",
                        detail: "轻点 Fn/Shift/Ctrl/Alt 单次组合；长按 0.36 秒触发落锁震动并亮白锁图标，松手可连按（如锁定 Fn+Shift 连选 Home/End），再点解锁"
                    )
                    guideRow(
                        icon: "hand.draw",
                        color: .mint,
                        title: "键盘态顺手滑鼠与双手组合",
                        detail: "键盘界面单指滑动或双指滚动可临时移动光标/翻页，松手秒回亮键盘；左手按住修饰键同时右手按键松手即放"
                    )
                    guideRow(
                        icon: "globe",
                        color: .secondary,
                        title: "中英文输入切换",
                        detail: "连点两次 Shift 切换 Windows 中/英；点顶栏地球图标唤起 iOS 原生或第三方中文输入法"
                    )
                }

                Section("剪贴板与防误触") {
                    guideRow(
                        icon: "doc.on.clipboard",
                        color: .cyan,
                        title: "双向零弹窗剪贴板",
                        detail: "远端复制文本自动写入手机；手机有新文本时顶栏最左自动浮现青蓝「粘贴」按钮，一点直接粘贴到远端光标"
                    )
                    guideRow(
                        icon: "iphone.gen3.landscape",
                        color: .gray,
                        title: "游戏级边缘防误触",
                        detail: "远控全屏已开启系统边缘手势延迟，从底部上划两次才会回到主屏幕"
                    )
                }
            }
            .navigationTitle("键鼠与手势指南")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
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
