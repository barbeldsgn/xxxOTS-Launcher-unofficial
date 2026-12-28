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
                        windowGeometrySection(animOn: animOn)

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        mapPreloadSection(animOn: animOn)

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                        backgroundFpsRow

                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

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

                        SettingsOptionRow(
                            isOn: $draft.dynamicWindowTitle,
                            title: "Dynamiczny tytuł okna (Świat • Nick Level Profesja)",
                            subtitle: "Pokazuje aktywną postać na pasku okna gry (np. XXXOTS Long • Barbel 450 EK) i chroni tytuł przed nadpisaniem.",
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
                                    onOpenAccessibilitySettings()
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

    private var matchedConfiguredDisplay: ConnectedDisplayInfo? {
        guard draft.windowMonitorMode == "display" else { return nil }
        if draft.windowMonitorId != 0,
           let byId = connectedScreens.first(where: { $0.displayId == draft.windowMonitorId }) {
            return byId
        }
        let savedName = draft.windowMonitorName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !savedName.isEmpty,
           let byName = connectedScreens.first(where: {
               $0.localizedName.caseInsensitiveCompare(savedName) == .orderedSame
           }) {
            return byName
        }
        return nil
    }

    private var isSavedDisplayDisconnected: Bool {
        connectedScreens.count >= 2 && draft.windowMonitorMode == "display" && matchedConfiguredDisplay == nil
    }

    private var resolvedTargetScreenForHint: ConnectedDisplayInfo? {
        if connectedScreens.count <= 1 {
            return connectedScreens.first
        }
        switch draft.windowMonitorMode {
        case "auto", "mouse":
            return nil
        case "display":
            return matchedConfiguredDisplay
                ?? connectedScreens.first(where: { $0.isPrimary })
                ?? connectedScreens.first
        default:
            return connectedScreens.first(where: { $0.isPrimary }) ?? connectedScreens.first
        }
    }

    private var resolutionCapHint: String? {
        guard let dims = WindowGeometryPresets.dimensions(for: draft.windowResolutionPreset) else {
            return nil
        }
        if let target = resolvedTargetScreenForHint {
            if dims.width > target.visibleWidth || dims.height > target.visibleHeight {
                let clampedW = min(dims.width, target.visibleWidth)
                let clampedH = min(dims.height, target.visibleHeight)
                return "Na tym ekranie okno dopasuje się do \(clampedW)×\(clampedH) pt."
            }
            return nil
        }
        if (draft.windowMonitorMode == "mouse" || draft.windowMonitorMode == "auto") && !connectedScreens.isEmpty {
            let exceedsAll = connectedScreens.allSatisfy {
                dims.width > $0.visibleWidth || dims.height > $0.visibleHeight
            }
            if exceedsAll {
                return "Preset przekracza obszar roboczy wykrytych ekranów — okno dopasuje się do monitora (pt)."
            }
        }
        return nil
    }

    private var screenCountBadgeText: String {
        let count = max(connectedScreens.count, 1)
        if count == 1 { return "1 ekran" }
        if count >= 2 && count <= 4 { return "\(count) ekrany" }
        return "\(count) ekranów"
    }

    private var monitorSelectionBinding: Binding<String> {
        Binding<String>(
            get: {
                switch draft.windowMonitorMode {
                case "auto":
                    return "auto"
                case "primary":
                    return "primary"
                case "mouse":
                    return "mouse"
                case "display":
                    if let matched = matchedConfiguredDisplay {
                        return "display:\(matched.displayId)"
                    }
                    return "disconnected"
                default:
                    return "auto"
                }
            },
            set: { newValue in
                if newValue == "auto" {
                    draft.windowMonitorMode = "auto"
                    draft.windowMonitorId = 0
                    draft.windowMonitorName = ""
                } else if newValue == "primary" {
                    draft.windowMonitorMode = "primary"
                    draft.windowMonitorId = 0
                    draft.windowMonitorName = ""
                } else if newValue == "mouse" {
                    draft.windowMonitorMode = "mouse"
                    draft.windowMonitorId = 0
                    draft.windowMonitorName = ""
                } else if newValue.hasPrefix("display:"),
                          let idValue = UInt32(newValue.dropFirst("display:".count)),
                          let screen = connectedScreens.first(where: { $0.displayId == idValue }) {
                    draft.windowMonitorMode = "display"
                    draft.windowMonitorId = screen.displayId
                    draft.windowMonitorName = WindowGeometryPresets.sanitizeMonitorName(screen.localizedName)
                }
            }
        )
    }

    private func windowPositionPill(
        option: WindowGeometryPresets.PositionOption,
        enabled: Bool,
        animOn: Bool
    ) -> some View {
        let selected = (draft.windowPositionMode == option.id)
        return Text(option.label)
            .font(.system(size: 10.3, weight: selected ? .bold : .medium))
            .foregroundColor(
                !enabled
                    ? .white.opacity(selected ? 0.45 : 0.28)
                    : (selected ? accentColor : .white.opacity(0.68))
            )
            .frame(maxWidth: .infinity)
            .frame(height: 23)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(
                        selected
                            ? accentColor.opacity(enabled ? 0.22 : 0.08)
                            : Color.white.opacity(enabled ? 0.045 : 0.02)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(
                        selected
                            ? accentColor.opacity(enabled ? 0.88 : 0.28)
                            : Color.white.opacity(enabled ? 0.11 : 0.06),
                        lineWidth: selected ? 1.15 : 0.9
                    )
                    .allowsHitTesting(false)
            )
            .overlay(
                NativeClickOverlay(isEnabled: enabled) {
                    if animOn {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                            draft.windowPositionMode = option.id
                        }
                    } else {
                        draft.windowPositionMode = option.id
                    }
                }
                .accessibilityName(option.label)
            )
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func windowGeometrySection(animOn: Bool) -> some View {
        let hasMultiMonitor = connectedScreens.count >= 2
        let showLiveApplyBar = anyClientRunning && (hasUnsavedWindowGeometryChanges || hasPendingGeometryApply || geometryAppliedFeedback)

        VStack(alignment: .leading, spacing: 6) {
            // Naglowek podsekcji OKNO GRY
            HStack(spacing: 6) {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(accentColor.opacity(0.92))
                Text("OKNO GRY")
                    .font(.system(size: 10.2, weight: .heavy))
                    .tracking(0.55)
                    .foregroundColor(.white.opacity(0.90))
                Spacer(minLength: 4)
                Text(screenCountBadgeText)
                    .font(.system(size: 8.8, weight: .semibold))
                    .foregroundColor(accentColor.opacity(0.84))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(accentColor.opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(accentColor.opacity(0.28), lineWidth: 0.8)
                    )
                    .cornerRadius(4)
            }

            // Rozdzielczosc startowa
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("Rozdzielczość")
                        .font(.system(size: 11.0, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                    Spacer(minLength: 4)
                    Picker("", selection: $draft.windowResolutionPreset) {
                        ForEach(WindowGeometryPresets.resolutions) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 196, alignment: .trailing)
                }

                Text("Wartości w punktach logicznych macOS (pt) — na skalowanych ekranach 4K/Retina okno dopasowuje się do obszaru roboczego.")
                    .font(.system(size: 9.2))
                    .foregroundColor(.white.opacity(0.48))
                    .fixedSize(horizontal: false, vertical: true)

                if let capHint = resolutionCapHint {
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(accentColor.opacity(0.86))
                            .padding(.top, 1)
                        Text(capHint)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(accentColor.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // Monitor (1 ekran = kompaktowy podpis, 2+ ekrany = Picker)
            if !hasMultiMonitor {
                HStack(spacing: 5) {
                    Image(systemName: "display")
                        .font(.system(size: 9.8, weight: .semibold))
                        .foregroundColor(.white.opacity(0.54))
                    if let single = connectedScreens.first {
                        Text("Wykryto 1 ekran: \(single.localizedName) (\(single.visibleWidth)×\(single.visibleHeight) pt)")
                            .font(.system(size: 9.6, weight: .medium))
                            .foregroundColor(.white.opacity(0.58))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text("Wykryto 1 ekran (główny)")
                            .font(.system(size: 9.6, weight: .medium))
                            .foregroundColor(.white.opacity(0.58))
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Text("Monitor")
                        .font(.system(size: 11.0, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                    Spacer(minLength: 4)
                    Picker("", selection: monitorSelectionBinding) {
                        Text("Auto (ostatni ekran)").tag("auto")
                        Text("Główny monitor").tag("primary")
                        Text("Monitor z kursorem myszy").tag("mouse")
                        Divider()
                        ForEach(connectedScreens) { screen in
                            Text(screen.menuTitle).tag("display:\(screen.displayId)")
                        }
                        if isSavedDisplayDisconnected {
                            let labelName = draft.windowMonitorName.isEmpty ? "ID \(draft.windowMonitorId)" : draft.windowMonitorName
                            Divider()
                            Text("Odłączony: \(labelName) (fallback: Główny)").tag("disconnected")
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 214, alignment: .trailing)
                }
            }

            // Pozycja okna (Auto | Lewa | Srodek | Prawa)
            VStack(alignment: .leading, spacing: 3.5) {
                Text("Pozycja okna")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))

                HStack(spacing: 4) {
                    ForEach(WindowGeometryPresets.positions) { pos in
                        windowPositionPill(option: pos, enabled: true, animOn: animOn)
                    }
                }
                .padding(2.5)
                .background(Color.black.opacity(0.40))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.9)
                        .allowsHitTesting(false)
                )
                .cornerRadius(7)

                let posHint: String = {
                    if draft.windowPositionMode == "auto" {
                        return "Zapamiętuje ostatnią pozycję, rozmiar i stan zmaksymalizowania okna przed zamknięciem."
                    }
                    if draft.windowResolutionPreset == "auto" {
                        return "Przy rozdzielczości Auto okno wypełnia ekran — wyrównanie Lewa / Środek / Prawa działa z wybraną rozdzielczością."
                    }
                    return WindowGeometryPresets.positions.first(where: { $0.id == draft.windowPositionMode })?.shortHint ?? ""
                }()

                if !posHint.isEmpty {
                    Text(posHint)
                        .font(.system(size: 9.4))
                        .foregroundColor(.white.opacity(0.54))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Pasek natychmiastowego wymuszenia na otwartych oknach gry
            if showLiveApplyBar {
                let isDone = geometryAppliedFeedback
                let barColor = isDone ? Color(red: 0.26, green: 0.86, blue: 0.48) : accentColor
                HStack(spacing: 8) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(barColor)

                    Text(isDone ? "Zastosowano dla otwartych okien." : "Zmiany działają dla nowych okien.")
                        .font(.system(size: 9.6, weight: .semibold))
                        .foregroundColor(.white.opacity(0.86))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    Button {
                        triggerForceApplyWindowGeometry()
                    } label: {
                        Text(isDone ? "Zastosowano!" : "Wymuś na otwartych oknach (\(max(runningClientCount, 1)))")
                            .font(.system(size: 9.7, weight: .bold))
                            .foregroundColor(isDone ? .white : .black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(barColor)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .disabled(isDone)
                    .launcherHover(barColor, enabled: !isDone)
                    .help("Automatycznie zapisuje ustawienia i natychmiast ustawia wszystkie otwarte okna gry 1:1.")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(barColor.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(barColor.opacity(0.45), lineWidth: 1)
                )
                .cornerRadius(7)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(8)
        .background(Color.white.opacity(0.032))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(accentColor.opacity(0.20), lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .cornerRadius(8)
        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: showLiveApplyBar)
        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: hasMultiMonitor)
    }

    private var backgroundFpsRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Limit FPS okna w tle")
                    .font(.system(size: 11.0, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                Text("Odciąża Maca przy kilku oknach MC: widoczne, ale nieaktywne okno gry rysuje rzadziej.")
                    .font(.system(size: 9.4))
                    .foregroundColor(.white.opacity(0.54))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Picker("", selection: $draft.backgroundFpsLimit) {
                ForEach(BackgroundFpsPresets.options, id: \.self) { fps in
                    Text(BackgroundFpsPresets.label(for: fps)).tag(fps)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .frame(width: 120, alignment: .trailing)
        }
    }

    private var preloadMainRamBinding: Binding<Int> {
        Binding<Int>(
            get: { MapPreloadPresets.normalizeMainRamGb(draft.preloadRamLimitGb) },
            set: { newMain in
                let normMain = MapPreloadPresets.normalizeMainRamGb(newMain)
                draft.preloadRamLimitGb = normMain
                draft.preloadMcRamLimitGb = MapPreloadPresets.normalizeMcRamGb(draft.preloadMcRamLimitGb, mainLimitGb: normMain)
            }
        )
    }

    private var preloadMcRamBinding: Binding<Int> {
        Binding<Int>(
            get: {
                MapPreloadPresets.normalizeMcRamGb(draft.preloadMcRamLimitGb, mainLimitGb: draft.preloadRamLimitGb)
            },
            set: { newMc in
                draft.preloadMcRamLimitGb = MapPreloadPresets.normalizeMcRamGb(newMc, mainLimitGb: draft.preloadRamLimitGb)
            }
        )
    }

    private func preloadModePill(option: MapPreloadPresets.ModeOption, animOn: Bool) -> some View {
        let selected = (draft.preloadMapSprites == option.id)
        return Text(option.label)
            .font(.system(size: 10.3, weight: selected ? .bold : .medium))
            .foregroundColor(selected ? accentColor : .white.opacity(0.68))
            .frame(maxWidth: .infinity)
            .frame(height: 23)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(selected ? accentColor.opacity(0.22) : Color.white.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(
                        selected ? accentColor.opacity(0.88) : Color.white.opacity(0.11),
                        lineWidth: selected ? 1.15 : 0.9
                    )
                    .allowsHitTesting(false)
            )
            .overlay(
                NativeClickOverlay(isEnabled: true) {
                    if animOn {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                            draft.preloadMapSprites = option.id
                        }
                    } else {
                        draft.preloadMapSprites = option.id
                    }
                }
                .accessibilityName(option.label)
            )
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func mapPreloadSection(animOn: Bool) -> some View {
        let sysRamGb = MapPreloadPresets.systemPhysicalRamGb()
        let isLowRamMac = sysRamGb < 16
        let showRamControls = (draft.preloadMapSprites != "off")
        let allowedMcOptions = MapPreloadPresets.mcRamOptionsGb.filter { $0 <= draft.preloadRamLimitGb }
        let highLimitWarning = draft.preloadRamLimitGb > max(2, (sysRamGb * 3) / 4)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10.2, weight: .bold))
                    .foregroundColor(accentColor.opacity(0.92))
                Text("PRELOAD MAPY (APPLE SILICON)")
                    .font(.system(size: 10.2, weight: .heavy))
                    .tracking(0.55)
                    .foregroundColor(.white.opacity(0.90))
                Spacer(minLength: 4)
                Text("\(sysRamGb) GB RAM")
                    .font(.system(size: 8.8, weight: .semibold))
                    .foregroundColor(isLowRamMac ? Color(red: 0.98, green: 0.76, blue: 0.36) : accentColor.opacity(0.84))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background((isLowRamMac ? Color(red: 0.98, green: 0.76, blue: 0.36) : accentColor).opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke((isLowRamMac ? Color(red: 0.98, green: 0.76, blue: 0.36) : accentColor).opacity(0.28), lineWidth: 0.8)
                    )
                    .cornerRadius(4)
            }

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(spacing: 4) {
                    ForEach(MapPreloadPresets.modes) { mode in
                        preloadModePill(option: mode, animOn: animOn)
                    }
                }
                .padding(2.5)
                .background(Color.black.opacity(0.40))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.9)
                        .allowsHitTesting(false)
                )
                .cornerRadius(7)

                let modeHint: String = {
                    switch draft.preloadMapSprites {
                    case "off":
                        return "Arkusze mapy ładują się dopiero w trakcie gry (minimalne użycie RAM)."
                    case "on":
                        return "Wczytuje wszystkie arkusze już na ekranie logowania (ok. 3,5 GB RAM na okno, z zachowaniem limitu poniżej)."
                    default:
                        if isLowRamMac {
                            return "Wykryto \(sysRamGb) GB RAM (< 16 GB) — tryb Auto wyłącza preload, aby chronić przed swapem. Wybierz Włączony, aby wymusić."
                        }
                        return "Wczytuje z góry tylko przedmioty, efekty i pociski (ok. 0,7 GB RAM na okno), resztę w trakcie gry."
                    }
                }()

                Text(modeHint)
                    .font(.system(size: 9.4))
                    .foregroundColor(
                        (draft.preloadMapSprites == "auto" && isLowRamMac)
                            ? Color(red: 0.98, green: 0.78, blue: 0.40).opacity(0.92)
                            : .white.opacity(0.54)
                    )
                    .fixedSize(horizontal: false, vertical: true)
            }

            if showRamControls {
                VStack(alignment: .leading, spacing: 5.5) {
                    HStack(spacing: 8) {
                        Text("Limit RAM (główne okno)")
                            .font(.system(size: 11.0, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                        Spacer(minLength: 4)
                        Picker("", selection: preloadMainRamBinding) {
                            ForEach(MapPreloadPresets.mainRamOptionsGb, id: \.self) { gb in
                                Text(MapPreloadPresets.mainRamLabel(for: gb)).tag(gb)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .frame(width: 170, alignment: .trailing)
                    }

                    if highLimitWarning {
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9.2, weight: .semibold))
                                .foregroundColor(Color(red: 0.98, green: 0.76, blue: 0.36))
                                .padding(.top, 1)
                            Text("Wybrany limit (\(draft.preloadRamLimitGb) GB) przekracza 75% pamięci Mac (\(sysRamGb) GB) — na 2+ oknach MC zalecamy włączyć redukcję poniżej.")
                                .font(.system(size: 9.2, weight: .medium))
                                .foregroundColor(Color(red: 0.98, green: 0.78, blue: 0.42).opacity(0.90))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(accentColor.opacity(0.85))
                            .padding(.top, 3.5)

                        SettingsOptionRow(
                            isOn: $draft.preloadMcReduceRam,
                            title: "Zmniejszaj limit RAM dla kolejnych okien MC (2.+)",
                            subtitle: "Gdy wyłączone, każde okno MC używa tego samego limitu pamięci co główne.",
                            accentColor: accentColor,
                            animOn: animOn,
                            isSubOption: true
                        ) { EmptyView() }
                    }
                    .padding(.leading, 10)

                    if draft.preloadMcReduceRam {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 10.0, weight: .bold))
                                .foregroundColor(accentColor.opacity(0.75))
                            Text("Limit RAM (2.+ okno MC)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.88))
                            Spacer(minLength: 4)
                            Picker("", selection: preloadMcRamBinding) {
                                ForEach(allowedMcOptions, id: \.self) { gb in
                                    Text(MapPreloadPresets.mcRamLabel(for: gb)).tag(gb)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .controlSize(.small)
                            .frame(width: 170, alignment: .trailing)
                        }
                        .padding(.leading, 22)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Text("Zmiany trybu i limitów RAM działają od następnego uruchomienia okna gry.")
                        .font(.system(size: 9.0))
                        .foregroundColor(.white.opacity(0.44))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(8)
        .background(Color.white.opacity(0.032))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(accentColor.opacity(0.20), lineWidth: 0.9)
                .allowsHitTesting(false)
        )
        .cornerRadius(8)
        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.preloadMapSprites)
        .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.preloadMcReduceRam)
    }
}
