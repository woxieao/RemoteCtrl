import SwiftUI

/// Shared "More" menu used by both the collapsed floating session pill and the docked deck toolbar.
public struct SessionMoreMenu<LabelContent: View>: View {
    public let session: RemoteSessionController
    public var includesDeckAppearance: Bool = true
    @Binding public var showInputGuide: Bool
    public let onDisconnect: () -> Void
    @ViewBuilder public let label: () -> LabelContent

    @State private var themeStore = DeckThemeStore.shared

    public init(
        session: RemoteSessionController,
        includesDeckAppearance: Bool = true,
        showInputGuide: Binding<Bool>,
        onDisconnect: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> LabelContent
    ) {
        self.session = session
        self.includesDeckAppearance = includesDeckAppearance
        self._showInputGuide = showInputGuide
        self.onDisconnect = onDisconnect
        self.label = label
    }

    public var body: some View {
        Menu {
            if session.isGraphical {
                if !session.layoutProfile.isConsoleDocked {
                    Picker(
                        L10n.t(zh: "视口操作方式", en: "Viewport Mode", ja: "ビューポート操作", ko: "뷰포트 모드"),
                        selection: Binding(
                            get: { session.pointerMode },
                            set: { session.setPointerMode($0) }
                        )
                    ) {
                        ForEach(PointerInputMode.allCases) { mode in
                            Label(mode.displayTitle, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                }

                Button {
                    session.resetViewport()
                } label: {
                    Label(
                        L10n.t(zh: "还原 100% 完整画面", en: "Reset 100% View", ja: "100% 表示に戻す", ko: "100% 화면으로 복원"),
                        systemImage: "arrow.up.left.and.down.right.magnifyingglass"
                    )
                }
            }

            if includesDeckAppearance {
                Menu(L10n.t(
                    zh: "笔记本皮肤 (\(themeStore.selectedID.displayName))",
                    en: "Deck Skin (\(themeStore.selectedID.displayName))"
                )) {
                    ForEach(DeckThemeID.allCases) { themeID in
                        Button {
                            themeStore.selectedID = themeID
                            HapticFeedback.modeSwitch()
                        } label: {
                            if themeStore.selectedID == themeID {
                                Label(themeID.displayName, systemImage: "checkmark")
                            } else {
                                Text(themeID.displayName)
                            }
                        }
                    }
                }

                Menu(L10n.t(
                    zh: "键盘样式 (\(session.keyboardDensityMode == .full65 ? "65% 物理" : "iPhone 极简"))",
                    en: "Keyboard (\(session.keyboardDensityMode == .full65 ? "65% Full" : "iPhone Compact"))"
                )) {
                    Button {
                        session.setKeyboardDensityMode(.full65)
                    } label: {
                        if session.keyboardDensityMode == .full65 {
                            Label(L10n.t(zh: "65% 全功能物理键盘", en: "65% Full Physical Keyboard"), systemImage: "checkmark")
                        } else {
                            Text(L10n.t(zh: "65% 全功能物理键盘", en: "65% Full Physical Keyboard"))
                        }
                    }
                    Button {
                        session.setKeyboardDensityMode(.compactPhone)
                    } label: {
                        if session.keyboardDensityMode == .compactPhone {
                            Label(L10n.t(zh: "iPhone 极简键盘（1:1 复刻）", en: "iPhone Compact Keyboard (1:1)"), systemImage: "checkmark")
                        } else {
                            Text(L10n.t(zh: "iPhone 极简键盘（1:1 复刻）", en: "iPhone Compact Keyboard (1:1)"))
                        }
                    }
                }
            }

            Menu("\(L10n.t(zh: "键盘系统映射", en: "Keyboard OS", ja: "キーボード配列", ko: "키보드 OS")) (\(session.keyboardOS.displayTitle))") {
                ForEach(RemoteKeyboardOS.allCases) { os in
                    Button {
                        session.setKeyboardOS(os)
                    } label: {
                        if session.keyboardOS == os {
                            Label(os.displayTitle, systemImage: "checkmark")
                        } else {
                            Text(os.displayTitle)
                        }
                    }
                }
            }

            Button {
                showInputGuide = true
            } label: {
                Label(
                    L10n.t(zh: "键鼠与手势指南", en: "Keyboard & Trackpad Guide", ja: "操作ガイド", ko: "키보드 및 트랙패드 가이드"),
                    systemImage: "questionmark.circle"
                )
            }

            Button {
                session.showDebugHUD.toggle()
            } label: {
                Label(
                    session.showDebugHUD
                        ? L10n.t(zh: "隐藏诊断面板", en: "Hide Diagnostics", ja: "診断パネルを隠す", ko: "진단 패널 숨기기")
                        : L10n.t(zh: "显示诊断面板", en: "Show Diagnostics", ja: "診断パネルを表示", ko: "진단 패널 표시"),
                    systemImage: "ladybug"
                )
            }

            Divider()

            Button(role: .destructive, action: onDisconnect) {
                Label(
                    L10n.t(zh: "断开连接", en: "Disconnect", ja: "切断", ko: "연결 끊기"),
                    systemImage: "xmark.circle"
                )
            }
        } label: {
            label()
        }
    }
}
