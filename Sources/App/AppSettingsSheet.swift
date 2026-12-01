import SwiftUI

/// Prominent Settings sheet accessible directly from the Home screen.
/// Features a top-level multilingual Language selector using each language's native word and endonym,
/// plus a visual-swatch DeckTheme classic laptop skin selector.
public struct AppSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var langStore = AppLanguageStore.shared
    @State private var themeStore = DeckThemeStore.shared
    @State private var showInputGuide = false
    @State private var showLogViewer = false

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                // Prominent multilingual Language switcher (native word + native endonyms)
                Section {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            langStore.selection = lang
                            HapticFeedback.modeSwitch()
                        } label: {
                            HStack(spacing: 12) {
                                Text(lang.shortCode)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(langStore.selection == lang ? .white : .accentColor)
                                    .frame(width: 46, height: 26)
                                    .background(
                                        langStore.selection == lang
                                            ? Color.accentColor
                                            : Color.accentColor.opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lang.nativeName)
                                        .font(.body.weight(langStore.selection == lang ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                    if lang == .system {
                                        Text("\(L10n.t(zh: "当前系统", en: "System", ja: "現在", ko: "현재")): \(AppLanguage.resolveSystemLanguage().nativeName)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(lang.nativeLanguageWord)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                if langStore.selection == lang {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .font(.title3)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Label("语言 · Language · 言語 · 언어", systemImage: "globe")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .textCase(nil)
                } footer: {
                    Text(L10n.t(
                        zh: "默认跟随 iOS 系统语言，可随时在此即时切换。",
                        en: "Follows your iOS system language by default; switch anytime with instant effect.",
                        ja: "デフォルトでは iOS のシステム言語に従います。いつでも即時切り替えできます。",
                        ko: "기본적으로 iOS 시스템 언어를 따르며 언제든 즉시 전환할 수 있습니다."
                    ))
                }

                Section {
                    ForEach(DeckThemeID.allCases) { themeID in
                        let preset = DeckTheme.preset(for: themeID)
                        let selected = (themeStore.selectedID == themeID)
                        Button {
                            themeStore.selectedID = themeID
                            HapticFeedback.modeSwitch()
                        } label: {
                            HStack(spacing: 12) {
                                // Distinct miniature hardware deck preview
                                deckThemePreviewBadge(preset: preset)
                                    .frame(width: 58, height: 40)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(themeID.displayName)
                                        .font(.subheadline.weight(selected ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                    Text(themeID.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                Spacer()

                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .font(.title3)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Label(
                        L10n.t(zh: "经典笔记本皮肤", en: "Classic Laptop Skins", ja: "クラシックノートPCスキン", ko: "클래식 노트북 스킨"),
                        systemImage: "paintpalette.fill"
                    )
                }

                Section(L10n.t(zh: "帮助与诊断", en: "Help & Diagnostics", ja: "ヘルプと診断", ko: "도움말 및 진단")) {
                    Button {
                        showInputGuide = true
                    } label: {
                        Label(
                            L10n.t(zh: "键鼠与手势指南", en: "Keyboard & Trackpad Guide", ja: "キーボード＆トラックパッドガイド", ko: "키보드 및 트랙패드 가이드"),
                            systemImage: "questionmark.circle"
                        )
                    }

                    Button {
                        showLogViewer = true
                    } label: {
                        Label(
                            L10n.t(zh: "持久化诊断日志", en: "Session Diagnostics Log", ja: "診断ログ", ko: "진단 로그"),
                            systemImage: "doc.text.magnifyingglass"
                        )
                    }
                }

                Section {
                    HStack {
                        Text(L10n.t(zh: "版本", en: "Version", ja: "バージョン", ko: "버전"))
                        Spacer()
                        Text("Decktop \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"))")
                            .foregroundStyle(.secondary)
                            .font(.subheadline.monospaced())
                    }
                }
            }
            .navigationTitle(L10n.t(zh: "设置", en: "Settings", ja: "設定", ko: "설정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t(zh: "完成", en: "Done", ja: "完了", ko: "완료")) {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showInputGuide) {
                InputGuideSheet()
            }
            .sheet(isPresented: $showLogViewer) {
                SessionLogViewerSheet()
            }
        }
    }

    @ViewBuilder
    private func deckThemePreviewBadge(preset: DeckTheme) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(preset.deckBackground.swiftUIColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 0.8)
                )

            VStack(spacing: 2.5) {
                // Iconic top bezel strip per machine
                switch preset.chassisOrnament {
                case .suborFamicom:
                    ZStack(alignment: .bottom) {
                        HStack(spacing: 2) {
                            Rectangle().fill(Color(red: 0.84, green: 0.12, blue: 0.10)).frame(width: 7, height: 2.5)
                            Spacer()
                            Circle().fill(Color.red).frame(width: 3, height: 3)
                        }
                        .padding(.horizontal, 3)

                        // Dark 60-pin slot + bright ORANGE-YELLOW protruding cartridge
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(Color.black.opacity(0.85))
                                .frame(width: 26, height: 3.5)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 1.0, green: 0.74, blue: 0.14), Color(red: 0.96, green: 0.54, blue: 0.04)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 1)
                                        .fill(Color(red: 0.08, green: 0.36, blue: 0.80))
                                        .frame(width: 11, height: 4)
                                )
                                .frame(width: 22, height: 7.5)
                                .offset(y: -1.5)
                        }
                    }
                    .frame(height: 8)

                case .ibmModelM:
                    HStack(spacing: 2) {
                        Rectangle().fill(Color(red: 0.06, green: 0.34, blue: 0.70)).frame(width: 9, height: 3)
                        Spacer()
                        HStack(spacing: 1.5) {
                            Circle().fill(Color.green).frame(width: 2.5, height: 2.5)
                            Circle().fill(Color.green.opacity(0.35)).frame(width: 2.5, height: 2.5)
                            Circle().fill(Color.green.opacity(0.35)).frame(width: 2.5, height: 2.5)
                        }
                        .padding(.horizontal, 2.5)
                        .padding(.vertical, 1)
                        .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 1.5))
                    }
                    .padding(.horizontal, 4)

                case .macintosh1984:
                    HStack(spacing: 3) {
                        VStack(spacing: 0) {
                            Color.green
                            Color.yellow
                            Color.orange
                            Color.red
                            Color.purple
                            Color.blue
                        }
                        .frame(width: 5, height: 6)
                        .clipShape(RoundedRectangle(cornerRadius: 1))
                        Rectangle().fill(Color.black.opacity(0.20)).frame(height: 1)
                    }
                    .padding(.horizontal, 4)

                case .thinkPadBezel:
                    HStack(spacing: 2) {
                        Circle().fill(Color.green).frame(width: 2.5, height: 2.5)
                        Rectangle().fill(Color(red: 0.88, green: 0.13, blue: 0.10).opacity(0.75)).frame(height: 1)
                        Circle().fill(Color.red).frame(width: 3, height: 3)
                    }
                    .padding(.horizontal, 4)

                case .macBookAluminum:
                    HStack(spacing: 1.5) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle().fill(Color.black.opacity(0.45)).frame(width: 1.4, height: 1.4)
                        }
                        Spacer()
                        ForEach(0..<3, id: \.self) { _ in
                            Circle().fill(Color.black.opacity(0.45)).frame(width: 1.4, height: 1.4)
                        }
                    }
                    .padding(.horizontal, 5)

                case .cncAnodized:
                    Capsule().fill(Color.cyan.opacity(0.45)).frame(width: 20, height: 1.5)
                }

                // Miniature recessed keywell + keycaps
                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill(preset.charKeyFill.swiftUIColor)
                        .frame(width: 11, height: 9)
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill(preset.charKeyFill.swiftUIColor)
                        .frame(width: 11, height: 9)
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill((preset.accentKeyFill ?? preset.specialKeyFill).swiftUIColor)
                        .frame(width: 16, height: 9)
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .background(preset.keywellFill.swiftUIColor, in: RoundedRectangle(cornerRadius: 3))

                // Miniature hardware mouse bar
                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(preset.mouseKeyIdleTop.swiftUIColor)
                        .overlay(alignment: .top) {
                            if preset.mouseBarStyle == .thinkPadTriBar {
                                Rectangle().fill(Color.red).frame(height: 1.5)
                            }
                        }
                        .frame(width: 16, height: 6)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(preset.mouseBarStyle == .thinkPadTriBar ? Color.blue : preset.mouseBarBase.swiftUIColor)
                        .frame(width: 7, height: 6)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(preset.mouseKeyIdleTop.swiftUIColor)
                        .overlay(alignment: .top) {
                            if preset.mouseBarStyle == .thinkPadTriBar {
                                Rectangle().fill(Color.red).frame(height: 1.5)
                            }
                        }
                        .frame(width: 16, height: 6)
                }
            }

            if preset.showsTrackPointNub {
                Circle()
                    .fill(Color(red: 0.92, green: 0.13, blue: 0.10))
                    .frame(width: 6.5, height: 6.5)
                    .overlay(Circle().stroke(Color.black.opacity(0.75), lineWidth: 0.9))
                    .offset(x: -7, y: 1)
            }
        }
    }
}
