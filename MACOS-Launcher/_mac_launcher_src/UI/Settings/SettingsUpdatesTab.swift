import SwiftUI
import AppKit

// MARK: - Zakladka Ustawienia -> Aktualizacje

extension InlineOptionsView {
    func updatesTabContent(animOn: Bool) -> some View {
        // Zakladka AKTUALIZACJE: 2 kolumny — Launcher i Klient gry (.app) | BarbelMods (nakładka)
        HStack(alignment: .top, spacing: 12) {
            sectionCard(icon: "arrow.triangle.2.circlepath", title: "LAUNCHER I KLIENT GRY", badge: "v\(launcherAppVersion)") {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsOptionRow(
                        isOn: $draft.autoCheckLauncherUpdates,
                        title: "Automatyczne aktualizacje launchera",
                        subtitle: "Sprawdza nowe wersje launchera przy uruchomieniu i po kliknięciu Odśwież.",
                        accentColor: accentColor,
                        animOn: animOn
                    ) { EmptyView() }

                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Naprawa i weryfikacja klienta")
                            .font(.system(size: 10.6, weight: .bold))
                            .foregroundColor(.white.opacity(0.90))
                        Text("Odtwarza paczkę \(repairServerTitle) (.app) z szablonu, podpisuje ad-hoc i zachowuje Twoje ustawienia oraz chronione mody.")
                            .font(.system(size: 9.4))
                            .foregroundColor(.white.opacity(0.58))
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.cyan)
                            Text("Napraw .app (\(repairServerShortName))")
                                .font(.system(size: 10.8, weight: .bold))
                                .foregroundColor(.white.opacity(0.94))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Color.cyan.opacity(canRepairApp ? 0.14 : 0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.cyan.opacity(canRepairApp ? 0.48 : 0.16), lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                        .cornerRadius(6)
                        .opacity(canRepairApp ? 1.0 : 0.44)
                        .overlay(
                            NativeClickOverlay(isEnabled: canRepairApp) {
                                onRepairApp()
                            }
                        )
                        .launcherHover(.cyan, enabled: canRepairApp)
                        .help(repairHelpText)
                    }

                    Spacer(minLength: 4)

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(accentColor.opacity(0.86))
                            .padding(.top, 1)
                        Text("Oficjalny klient Naroxx aktualizuje się różnicowo (HTTP Range + SHA-256) i nie usuwa plików chronionych w zakładce Zaawansowane.")
                            .font(.system(size: 9.2))
                            .foregroundColor(.white.opacity(0.58))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(0.09), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .cornerRadius(6)
                }
            }

            let barbelHeaderBadge: String = {
                if draft.enableBarbelModsLong && draft.enableBarbelModsUltra { return "Long + ULTRA" }
                if draft.enableBarbelModsLong { return "Tylko Long" }
                if draft.enableBarbelModsUltra { return "Tylko ULTRA" }
                return "Wyłączone"
            }()
            let pendingDisabledNames: [String] = {
                var list: [String] = []
                if savedOptions.enableBarbelModsLong && !draft.enableBarbelModsLong { list.append("XXXOTS Long") }
                if savedOptions.enableBarbelModsUltra && !draft.enableBarbelModsUltra { list.append("XXXOTS ULTRA") }
                return list
            }()

            sectionCard(icon: "puzzlepiece.extension.fill", title: "BARBELMODS (NAKŁADKA)", badge: barbelHeaderBadge) {
                VStack(alignment: .leading, spacing: 7.5) {
                    SettingsOptionRow(
                        isOn: $draft.enableBarbelModsLong,
                        title: "XXXOTS Long — BarbelMods",
                        subtitle: "Domyślnie włączone. Automatycznie pobiera i aktualizuje nakładkę (SHA-256) dla Long.",
                        accentColor: Color(red: 0.94, green: 0.72, blue: 0.28),
                        animOn: animOn
                    ) {
                        Text(barbelModsLongInstalledVersion.map { "v\($0)" } ?? "brak")
                            .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                            .foregroundColor(barbelModsLongInstalledVersion != nil ? Color(red: 0.98, green: 0.82, blue: 0.42) : .white.opacity(0.45))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.white.opacity(0.06))
                            .cornerRadius(4)
                    }

                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                    SettingsOptionRow(
                        isOn: $draft.enableBarbelModsUltra,
                        title: "XXXOTS ULTRA — BarbelMods",
                        subtitle: "Domyślnie wyłączone. Opcjonalne — część modów może nie działać na ULTRA.",
                        accentColor: Color(red: 0.49, green: 0.94, blue: 0.25),
                        animOn: animOn
                    ) {
                        Text(barbelModsUltraInstalledVersion.map { "v\($0)" } ?? "brak")
                            .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                            .foregroundColor(barbelModsUltraInstalledVersion != nil ? Color(red: 0.56, green: 0.96, blue: 0.42) : .white.opacity(0.45))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.white.opacity(0.06))
                            .cornerRadius(4)
                    }

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.30))
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Kompatybilność Long / ULTRA")
                                .font(.system(size: 9.4, weight: .bold))
                                .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.45))
                            Text("BarbelMods powstaje głównie pod XXXOTS Long — na ULTRA niektóre moduły mogą nie działać lub być niepożądane.")
                                .font(.system(size: 8.9))
                                .foregroundColor(.white.opacity(0.70))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.96, green: 0.68, blue: 0.16).opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(red: 0.98, green: 0.72, blue: 0.24).opacity(0.38), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .cornerRadius(6)

                    if !pendingDisabledNames.isEmpty {
                        Text("Po kliknięciu Zapisz zapytamy, czy usunąć pozostałości BarbelMods dla: \(pendingDisabledNames.joined(separator: " i ")).")
                            .font(.system(size: 8.9, weight: .semibold))
                            .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.45))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 2)

                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Text("Dostępna:")
                                .font(.system(size: 9.4))
                                .foregroundColor(.white.opacity(0.55))
                            Text(barbelModsRemoteVersion.map { "v\($0)" } ?? (barbelModsError != nil ? "błąd sieci" : "—"))
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundColor(barbelModsRemoteVersion != nil ? accentColor : .white.opacity(0.55))
                            if let wiki = barbelModsWikiDate, !wiki.isEmpty {
                                Text("· Wiki \(wiki)")
                                    .font(.system(size: 8.8, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.46))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        Button {
                            if let url = URL(string: Tuning.barbelModsRepoURL) {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 9.8, weight: .semibold))
                                Text("GitHub")
                                    .font(.system(size: 9.8, weight: .bold))
                            }
                            .foregroundColor(.white.opacity(0.90))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Color.white.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
                            )
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .launcherHover(accentColor)
                        .help("Otwórz repozytorium BarbelMods na GitHubie")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(0.09), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .cornerRadius(6)
                }
            }
        }
        .transition(animOn ? .opacity.combined(with: .offset(x: 6)) : .identity)
    }
}
