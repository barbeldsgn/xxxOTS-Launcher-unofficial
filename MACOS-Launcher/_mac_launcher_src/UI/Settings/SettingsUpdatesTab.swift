import SwiftUI
import AppKit

// MARK: - Zakladka Ustawienia -> Aktualizacje

extension InlineOptionsView {
    func updatesTabContent(animOn: Bool) -> some View {
        // Zakladka AKTUALIZACJE: 2 kolumny — Launcher i Klient gry (.app) | BarbelMods (nakładka)
        HStack(alignment: .top, spacing: 12) {
            sectionCard(icon: "arrow.triangle.2.circlepath", title: "LAUNCHER I KLIENT GRY", badge: "v\(launcherAppVersion)") {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        SettingsOptionRow(
                            isOn: $draft.autoCheckLauncherUpdates,
                            title: "Automatyczne aktualizacje launchera",
                            subtitle: "Sprawdza nowe wersje launchera przy uruchomieniu i po kliknięciu Odśwież.",
                            accentColor: accentColor,
                            animOn: animOn
                        ) { EmptyView() }

                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9.2, weight: .bold))
                                    .foregroundColor(accentColor.opacity(0.90))
                                Text(availableLauncherVersion.map { "Nowa: v\($0)" } ?? "Wersja: v\(launcherAppVersion)")
                                    .font(.system(size: 9.0, weight: .bold, design: .monospaced))
                                    .foregroundColor(availableLauncherVersion != nil ? accentColor : .white.opacity(0.74))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            changelogCompactButton(label: "Zmiany", symbol: "doc.text.fill", accent: accentColor) {
                                onOpenChangelog(.launcher, availableLauncherVersion ?? launcherAppVersion)
                            }
                            fullChangelogWebButton(accent: accentColor) {
                                onOpenFullChangelogWeb(.launcher)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.30))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.white.opacity(0.09), lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                        .cornerRadius(6)

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        SettingsOptionRow(
                            isOn: $draft.autoUpdateGameApp,
                            title: "Automatyczne aktualizacje klienta (.app)",
                            subtitle: "Pobiera i podmienia silnik game.app z kanału game-release (SHA-256). Wyłącz, aby nie dotykać lokalnych paczek .app.",
                            accentColor: accentColor,
                            animOn: animOn
                        ) { EmptyView() }

                        gameAppEngineStatusCard(animOn: animOn)

                        if showAccessibilityReminder {
                            accessibilityReminderCard()
                        }

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Naprawa i weryfikacja klienta")
                                .font(.system(size: 10.2, weight: .bold))
                                .foregroundColor(.white.opacity(0.90))
                            Text("Odtwarza paczkę \(repairServerTitle) (.app) z szablonu, podpisuje ad-hoc i zachowuje Twoje ustawienia oraz chronione mody.")
                                .font(.system(size: 9.0))
                                .foregroundColor(.white.opacity(0.56))
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 6) {
                                Image(systemName: "wrench.and.screwdriver")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.cyan)
                                Text("Napraw .app (\(repairServerShortName))")
                                    .font(.system(size: 10.4, weight: .bold))
                                    .foregroundColor(.white.opacity(0.94))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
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
                    }
                    .padding(.vertical, 1)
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
                ScrollView(.vertical, showsIndicators: false) {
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
                            changelogCompactButton(label: "Zmiany", symbol: "doc.text.fill", accent: accentColor) {
                                let target = barbelModsRemoteVersion ?? barbelModsLongInstalledVersion ?? barbelModsUltraInstalledVersion
                                onOpenChangelog(.barbelMods, target)
                            }
                            fullChangelogWebButton(accent: accentColor) {
                                onOpenFullChangelogWeb(.barbelMods)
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
                    .padding(.vertical, 1)
                }
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            }
        }
        .transition(animOn ? .opacity.combined(with: .offset(x: 6)) : .identity)
    }

    private func shortBuildDate(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.count >= 10, trimmed[trimmed.index(trimmed.startIndex, offsetBy: 4)] == "-" {
            return String(trimmed.prefix(10))
        }
        return trimmed
    }

    private func gameAppStageChip(index: Int, title: String, activeIndex: Int, isDone: Bool, animOn: Bool) -> some View {
        let completed = isDone || (activeIndex > index)
        let active = !isDone && (activeIndex == index)
        let fgColor: Color = completed
            ? Color(red: 0.45, green: 0.96, blue: 0.56)
            : (active ? accentColor : .white.opacity(0.42))
        let bgColor: Color = completed
            ? Color.green.opacity(0.14)
            : (active ? accentColor.opacity(0.16) : Color.white.opacity(0.04))
        let borderColor: Color = completed
            ? Color.green.opacity(0.45)
            : (active ? accentColor.opacity(0.65) : Color.white.opacity(0.08))

        return HStack(spacing: 3) {
            if completed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 8.2, weight: .bold))
            } else if active {
                if animOn {
                    SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 8.2)
                } else {
                    Image(systemName: "circle.dotted")
                        .font(.system(size: 8.2, weight: .bold))
                }
            } else {
                Circle()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 4.5, height: 4.5)
            }
            Text(title)
                .font(.system(size: 8.2, weight: active || completed ? .bold : .medium))
                .lineLimit(1)
        }
        .foregroundColor(fgColor)
        .padding(.horizontal, 5)
        .padding(.vertical, 2.5)
        .frame(maxWidth: .infinity)
        .background(bgColor)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(borderColor, lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .cornerRadius(4)
    }

    @ViewBuilder
    private func gameAppEngineStatusCard(animOn: Bool) -> some View {
        let localVerLabel: String = {
            if let v = localGameAppVersion, !v.isEmpty {
                if let d = shortBuildDate(localGameAppBuildDate) {
                    return "v\(v) · \(d)"
                }
                return "v\(v)"
            }
            return "lokalny szablon"
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(accentColor.opacity(0.90))
                Text("Silnik gry (game.app)")
                    .font(.system(size: 9.8, weight: .bold))
                    .foregroundColor(.white.opacity(0.90))
                Spacer(minLength: 4)
                Text(localVerLabel)
                    .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                    .foregroundColor(localGameAppVersion != nil ? accentColor : .white.opacity(0.58))
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(accentColor.opacity(localGameAppVersion != nil ? 0.34 : 0.14), lineWidth: 0.8)
                            .allowsHitTesting(false)
                    )
                    .cornerRadius(4)
            }

            if !draft.autoUpdateGameApp {
                HStack(spacing: 5) {
                    Image(systemName: "pause.circle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.46))
                    Text("Auto-aktualizacja wyłączona — kanał \(Tuning.gameReleaseTag) nie jest odpytywany.")
                        .font(.system(size: 8.8))
                        .foregroundColor(.white.opacity(0.54))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if gameAppUpdateStage.isActive || gameAppUpdateStage == .done {
                let stageIdx = gameAppUpdateStage.stageIndex
                let isDone = (gameAppUpdateStage == .done)
                let clampedProgress = min(max(gameAppUpdateProgress, 0), 1)

                VStack(alignment: .leading, spacing: 5) {
                    if gameAppUpdateStage == .checking {
                        HStack(spacing: 6) {
                            if animOn {
                                SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 10)
                                    .foregroundColor(accentColor)
                            }
                            Text(gameAppUpdateStatusText.isEmpty ? "Sprawdzanie kanału \(Tuning.gameReleaseTag)..." : gameAppUpdateStatusText)
                                .font(.system(size: 9.0, weight: .semibold))
                                .foregroundColor(.white.opacity(0.84))
                        }
                    } else {
                        HStack(spacing: 4) {
                            gameAppStageChip(index: 0, title: "Szablon", activeIndex: stageIdx, isDone: isDone, animOn: animOn)
                            gameAppStageChip(index: 1, title: "SHA-256", activeIndex: stageIdx, isDone: isDone, animOn: animOn)
                            gameAppStageChip(index: 2, title: "Podmiana", activeIndex: stageIdx, isDone: isDone, animOn: animOn)
                            gameAppStageChip(index: 3, title: "Gotowe", activeIndex: stageIdx, isDone: isDone, animOn: animOn)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 3.5)
                                    .fill(Color.white.opacity(0.10))
                                RoundedRectangle(cornerRadius: 3.5)
                                    .fill(
                                        LinearGradient(
                                            colors: isDone
                                                ? [Color(red: 0.24, green: 0.86, blue: 0.44), Color(red: 0.14, green: 0.66, blue: 0.32)]
                                                : [accentColor, accentColor.opacity(0.68)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(6, geo.size.width * CGFloat(clampedProgress)))
                                    .animation(animOn ? .easeOut(duration: 0.22) : nil, value: clampedProgress)
                            }
                        }
                        .frame(height: 6)

                        HStack(spacing: 6) {
                            Text(gameAppUpdateStatusText)
                                .font(.system(size: 8.8, weight: .semibold))
                                .foregroundColor(isDone ? Color(red: 0.50, green: 0.96, blue: 0.60) : .white.opacity(0.84))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if gameAppUpdateStage == .downloading && gameAppUpdateBytesTotal > 0 {
                                Text("\(formatBytes(gameAppUpdateBytesDone)) / \(formatBytes(gameAppUpdateBytesTotal))")
                                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundColor(.white.opacity(0.66))
                            } else {
                                Text("\(Int((clampedProgress * 100).rounded()))%")
                                    .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundColor(isDone ? Color(red: 0.50, green: 0.96, blue: 0.60) : accentColor)
                            }
                        }
                    }
                }
            } else if gameAppUpdateStage == .deferredRunning {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.30))
                        .padding(.top, 1)
                    Text(gameAppUpdateStatusText.isEmpty
                         ? "Aktualizacja game.app gotowa — zainstaluje się automatycznie po zamknięciu okien gry."
                         : gameAppUpdateStatusText)
                        .font(.system(size: 8.9, weight: .semibold))
                        .foregroundColor(Color(red: 1.0, green: 0.86, blue: 0.50))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if gameAppUpdateStage == .unavailable {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.50))
                    Text("Kanał \(Tuning.gameReleaseTag): oczekuje na pierwsze wydanie")
                        .font(.system(size: 8.8))
                        .foregroundColor(.white.opacity(0.56))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if savedOptions.autoUpdateGameApp {
                        gameAppCheckButton(label: "Sprawdź")
                    }
                }
            } else if case .failed(let errMsg) = gameAppUpdateStage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.8, weight: .bold))
                        .foregroundColor(Color(red: 1.0, green: 0.52, blue: 0.48))
                        .padding(.top, 1)
                    Text(errMsg)
                        .font(.system(size: 8.7))
                        .foregroundColor(Color(red: 1.0, green: 0.68, blue: 0.64))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if savedOptions.autoUpdateGameApp {
                        gameAppCheckButton(label: "Ponów")
                    }
                }
            } else {
                HStack(spacing: 6) {
                    if let remote = remoteGameAppManifest {
                        let dateStr = shortBuildDate(remote.buildDate).map { " · \($0)" } ?? ""
                        Text(hasGameAppUpdateAvailable
                             ? "Dostępna aktualizacja v\(remote.version)\(dateStr)"
                             : "Kanał \(Tuning.gameReleaseTag): v\(remote.version)\(dateStr)")
                            .font(.system(size: 8.8, weight: hasGameAppUpdateAvailable ? .bold : .medium, design: .monospaced))
                            .foregroundColor(hasGameAppUpdateAvailable ? Color(red: 1.0, green: 0.84, blue: 0.42) : .white.opacity(0.72))
                            .lineLimit(1)
                    } else {
                        Text("Kanał: \(Tuning.gameReleaseTag) (SHA-256)")
                            .font(.system(size: 8.8, weight: .medium))
                            .foregroundColor(.white.opacity(0.58))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if savedOptions.autoUpdateGameApp {
                        gameAppCheckButton(label: hasGameAppUpdateAvailable ? "Zaktualizuj" : "Sprawdź")
                    }
                }
            }

            HStack(spacing: 6) {
                Spacer(minLength: 0)
                changelogCompactButton(label: "Zmiany", symbol: "doc.text.fill", accent: Color(red: 0.30, green: 0.84, blue: 0.96)) {
                    onOpenChangelog(.gameEngine, remoteGameAppManifest?.version ?? localGameAppVersion)
                }
                fullChangelogWebButton(accent: Color(red: 0.30, green: 0.84, blue: 0.96)) {
                    onOpenFullChangelogWeb(.gameEngine)
                }
            }
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.34))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    gameAppUpdateStage.isActive
                        ? accentColor.opacity(0.50)
                        : Color.white.opacity(0.10),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        )
        .cornerRadius(6)
    }

    private func gameAppCheckButton(label: String) -> some View {
        Button {
            onCheckGameAppUpdate()
        } label: {
            Text(label)
                .font(.system(size: 8.8, weight: .bold))
                .foregroundColor(.white.opacity(0.90))
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Color.white.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5)
                        .stroke(accentColor.opacity(0.35), lineWidth: 0.9)
                )
                .cornerRadius(4.5)
        }
        .buttonStyle(.plain)
        .disabled(!canCheckGameAppUpdate)
        .opacity(canCheckGameAppUpdate ? 1.0 : 0.42)
        .launcherHover(accentColor, enabled: canCheckGameAppUpdate)
        .help("Sprawdź i zaktualizuj silnik game.app z kanału \(Tuning.gameReleaseTag)")
    }

    private func changelogCompactButton(label: String, symbol: String, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: symbol)
                    .font(.system(size: 8.8, weight: .bold))
                    .foregroundColor(accent)
                Text(label)
                    .font(.system(size: 9.0, weight: .bold))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(accent.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(accent.opacity(0.45), lineWidth: 0.9)
            )
            .cornerRadius(5)
        }
        .buttonStyle(.plain)
        .launcherHover(accent)
        .help("Pokaż zmiany ostatniej wersji wewnątrz launchera")
    }

    private func fullChangelogWebButton(accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 8.8, weight: .semibold))
                Text("Pełny changelog")
                    .font(.system(size: 9.0, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundColor(.white.opacity(0.88))
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Color.white.opacity(0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.white.opacity(0.16), lineWidth: 0.9)
            )
            .cornerRadius(5)
        }
        .buttonStyle(.plain)
        .launcherHover(accent)
        .help("Otwórz pełny CHANGELOG.md na GitHubie")
    }

    private func accessibilityReminderCard() -> some View {
        let appsSuffix = accessibilityReminderApps.isEmpty
            ? ""
            : " (\(accessibilityReminderApps.joined(separator: ", ")))"

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.80, blue: 0.30))
                Text("Wymagane odświeżenie: Dostępność")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundColor(Color(red: 1.0, green: 0.86, blue: 0.46))
                Spacer(minLength: 4)
                Button {
                    onDismissAccessibilityReminder()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.8, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))
                        .padding(3)
                }
                .buttonStyle(.plain)
                .help("Ukryj komunikat")
            }

            Text("Podmieniono paczkę .app\(appsSuffix) — zmienił się podpis ad-hoc (CDHash). Jeśli korzystasz z blokady Ctrl+Strzałki (CGEventTap), odznacz i zaznacz ponownie grę w: Ustawienia systemowe → Prywatność i ochrona → Dostępność.")
                .font(.system(size: 8.7))
                .foregroundColor(.white.opacity(0.80))
                .fixedSize(horizontal: false, vertical: true)

            Button {
                onOpenAccessibilitySettings()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 9.2, weight: .bold))
                    Text("Otwórz Dostępność")
                        .font(.system(size: 9.2, weight: .bold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Color(red: 1.0, green: 0.80, blue: 0.32))
                .cornerRadius(5)
            }
            .buttonStyle(.plain)
            .launcherHover(.orange)
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.96, green: 0.68, blue: 0.16).opacity(0.14))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.52), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .cornerRadius(6)
    }
}
