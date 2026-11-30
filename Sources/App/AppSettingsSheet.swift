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
                                // Mini laptop deck color swatch preview
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(preset.deckBackground.swiftUIColor)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(Color.secondary.opacity(0.32), lineWidth: 0.8)
                                        )
                                    VStack(spacing: 3) {
                                        HStack(spacing: 2.5) {
                                            RoundedRectangle(cornerRadius: 2).fill(preset.charKeyFill.swiftUIColor).frame(width: 11, height: 8)
                                            RoundedRectangle(cornerRadius: 2).fill(preset.charKeyFill.swiftUIColor).frame(width: 11, height: 8)
                                            RoundedRectangle(cornerRadius: 2).fill(preset.specialKeyFill.swiftUIColor).frame(width: 11, height: 8)
                                        }
                                        HStack(spacing: 2.5) {
                                            RoundedRectangle(cornerRadius: 2).fill(preset.mouseKeyIdleTop.swiftUIColor).frame(width: 17, height: 6)
                                            RoundedRectangle(cornerRadius: 2).fill(preset.mouseKeyIdleTop.swiftUIColor).frame(width: 17, height: 6)
                                        }
                                    }
                                    if preset.showsTrackPointNub {
                                        Circle()
                                            .fill(Color(red: 0.89, green: 0.14, blue: 0.10))
                                            .frame(width: 5, height: 5)
                                            .offset(y: -3)
                                    }
                                }
                                .frame(width: 48, height: 32)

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
}
