import SwiftUI
import AppKit

// MARK: - Zakladka Ustawienia -> Ogolne

extension InlineOptionsView {
    func generalTabContent(animOn: Bool) -> some View {
        // Zakladka OGOLNE: 2 kolumny — Klient gry (.app) | Launcher i zachowanie
        HStack(alignment: .top, spacing: 12) {
            sectionCard(icon: "gamecontroller.fill", title: "KLIENT GRY (.app)", badge: "mac_options.cfg") {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5.5) {
                        SettingsOptionRow(
                            isOn: $draft.fixMouseScaling,
                            title: "Skalowanie myszki (Retina / HiDPI)",
                            subtitle: "Dopasowuje precyzję kursora i rozdzielczość OpenGL na ekranach Retina.",
                            accentColor: accentColor,
                            animOn: animOn
                        ) { EmptyView() }

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        SettingsOptionRow(
                            isOn: $draft.customMcForceExit,
                            title: "Menu MC (⌃⇧N), X-Log (⌃⇧⌘Q) i blokada ⌘Q",
                            subtitle: "Szybkie Multi-Client / Force Exit z paska oraz ochrona przed przypadkowym ⌘Q.",
                            accentColor: accentColor,
                            animOn: animOn
                        ) { EmptyView() }

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        VStack(alignment: .leading, spacing: 6.5) {
                            SettingsOptionRow(
                                isOn: $draft.swapCtrlCmd,
                                title: "Zamiana Control ↔ Command w grze",
                                subtitle: "Zamienia Control i Command miejscami (m.in. tibijskie Ctrl + PPM); wyłącz podopcje dla czystej zamiany 1:1.",
                                accentColor: accentColor,
                                animOn: animOn
                            ) { EmptyView() }

                            if draft.swapCtrlCmd {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "arrow.turn.down.right")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundColor(accentColor.opacity(0.85))
                                            .padding(.top, 3.5)

                                        SettingsOptionRow(
                                            isOn: $draft.rotateCtrlOnly,
                                            title: "Obracanie postaci tylko pod Control",
                                            subtitle: "Fizyczny Control + Strzałki/WASD obraca postać; blokuje przypadkowy obrót pod Command.",
                                            accentColor: accentColor,
                                            animOn: animOn,
                                            isSubOption: true
                                        ) { EmptyView() }
                                    }

                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "arrow.turn.down.right")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundColor(accentColor.opacity(0.85))
                                            .padding(.top, 3.5)

                                        SettingsOptionRow(
                                            isOn: $draft.separateHotkeyMods,
                                            title: "Rozdziel Control i Command w hotkeyach",
                                            subtitle: "Osobne bindy Control+klawisz i Command+klawisz (z zachowaniem Ctrl + PPM).",
                                            accentColor: accentColor,
                                            animOn: animOn,
                                            isSubOption: true
                                        ) { EmptyView() }
                                    }
                                }
                                .padding(.leading, 14)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.swapCtrlCmd)

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        VStack(alignment: .leading, spacing: 6.5) {
                            SettingsOptionRow(
                                isOn: $draft.keepCmdTextShortcuts,
                                title: "Natywne skróty tekstowe (⌘ + A, C, V, X, Z)",
                                subtitle: "Zaznaczanie, kopiowanie, wklejanie, wycinanie i cofanie w czacie oraz na ekranie logowania.",
                                accentColor: accentColor,
                                animOn: animOn
                            ) { EmptyView() }

                            if draft.keepCmdTextShortcuts {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(accentColor.opacity(0.85))
                                        .padding(.top, 3.5)

                                    SettingsOptionRow(
                                        isOn: $draft.allowCtrlTextShortcuts,
                                        title: "Działaj też z Control (⌃ + A, C, V, X, Z)",
                                        subtitle: "Pozwala używać również skrótów z Control; gdy OFF = 100% natywnie tylko Command.",
                                        accentColor: accentColor,
                                        animOn: animOn,
                                        isSubOption: true
                                    ) { EmptyView() }
                                }
                                .padding(.leading, 14)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.keepCmdTextShortcuts)

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        SettingsOptionRow(
                            isOn: $draft.blockCtrlArrows,
                            title: "Blokada Control + Strzałki w grze (0 ms, MC-safe)",
                            subtitle: "Wbudowany silnik blokuje przełączanie biurek macOS nawet po zamknięciu launchera.",
                            accentColor: accentColor,
                            animOn: animOn
                        ) {
                            HStack(spacing: 8) {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 5.5, height: 5.5)
                                    Text("SkyLight + opcj. PRO")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundColor(Color(red: 0.45, green: 0.92, blue: 0.50))
                                }
                                Spacer(minLength: 4)
                                Button("Dostępność (PRO)") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .launcherHover(.green)
                            }
                            .padding(.top, 2)
                        }
                    }
                }
            }

            sectionCard(icon: "macwindow", title: "LAUNCHER I ZACHOWANIE", badge: "macOS") {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7.5) {
                        SettingsOptionRow(
                            isOn: $draft.enableAnimations,
                            title: "Animacje i efekty wizualne launchera",
                            subtitle: "Pulsujące poświaty, efekt shine na przycisku, płynne przejścia i animacje hover.",
                            accentColor: accentColor,
                            animOn: animOn
                        ) { EmptyView() }

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        SettingsOptionRow(
                            isOn: $draft.reactivateOnClientsClosed,
                            title: "Aktywuj launcher po zamknięciu ostatniego klienta",
                            subtitle: draft.autoCloseOnPlay
                                ? "Działa, gdy launcher pozostaje otwarty w tle (wyłącz auto-zamykanie poniżej)."
                                : "Gdy zamkniesz wszystkie okna gry, launcher wraca na wierzch i centruje się pod kursorem.",
                            accentColor: accentColor,
                            animOn: animOn,
                            disabled: draft.autoCloseOnPlay
                        ) { EmptyView() }

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        VStack(alignment: .leading, spacing: 7.5) {
                            SettingsOptionRow(
                                isOn: $draft.autoCloseOnPlay,
                                title: "Zamykaj launcher automatycznie po kliknięciu Graj",
                                subtitle: "Gra pilnuje opcji samodzielnie — zamyka launcher w tle (zostaw OFF pod szybkie MC).",
                                accentColor: accentColor,
                                animOn: animOn
                            ) { EmptyView() }

                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(draft.autoCloseOnPlay ? accentColor.opacity(0.88) : .white.opacity(0.24))
                                    .padding(.top, 4)

                                SettingsOptionRow(
                                    isOn: $draft.relaunchOnClientsClosed,
                                    title: "Uruchom launcher ponownie po zamknięciu ostatniego klienta",
                                    subtitle: "Lekki obserwator w tle automatycznie otworzy launcher na nowo po wyjściu ze wszystkich okien gry.",
                                    accentColor: accentColor,
                                    animOn: animOn,
                                    disabled: !draft.autoCloseOnPlay,
                                    isSubOption: true
                                ) { EmptyView() }
                            }
                            .padding(.leading, 14)
                            .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.autoCloseOnPlay)
                        }
                    }
                }
            }
        }
        .transition(animOn ? .opacity.combined(with: .offset(x: -10)) : .identity)
    }
}
