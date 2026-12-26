import SwiftUI
import AppKit

// MARK: - Komponenty UI

private func barbelModsToneColor(_ tone: BarbelModsDisplayTone) -> Color {
    switch tone {
    case .warning:
        return Color(red: 1.0, green: 0.78, blue: 0.28)
    case .danger:
        return Color(red: 1.0, green: 0.44, blue: 0.44)
    case .info:
        return Color(red: 0.98, green: 0.80, blue: 0.08)
    case .muted:
        return .white.opacity(0.62)
    case .neutral:
        return .white.opacity(0.84)
    }
}

private func macGameAppStatusColor(_ kind: MacGameAppStatusKind) -> Color {
    switch kind {
    case .upToDate:
        return Color(red: 0.35, green: 0.90, blue: 0.42)
    case .updateAvailable:
        return Color(red: 0.98, green: 0.80, blue: 0.08)
    case .updating:
        return .cyan
    case .deferred, .skippedAndStopped:
        return Color(red: 1.0, green: 0.78, blue: 0.28)
    case .stopped:
        return .white.opacity(0.64)
    }
}

private struct DateTimeValueText: View {
    let raw: String
    let size: CGFloat
    var weight: Font.Weight = .bold
    var color: Color = .white

    private var splitParts: (date: String, time: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 16 else { return nil }
        let chars = Array(trimmed)
        if chars[4] == "-", chars[7] == "-", chars[10] == " ", chars[13] == ":" {
            return (String(chars[0..<10]), String(chars[11...]))
        }
        return nil
    }

    var body: some View {
        if let parts = splitParts {
            HStack(spacing: 4) {
                Text(parts.date)
                    .font(.system(size: size, weight: weight))
                    .monospacedDigit()
                    .foregroundColor(color)
                Text("·")
                    .font(.system(size: size, weight: .regular))
                    .foregroundColor(.white.opacity(0.40))
                Text(parts.time)
                    .font(.system(size: size, weight: weight))
                    .monospacedDigit()
                    .foregroundColor(color)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        } else {
            Text(raw)
                .font(.system(size: size, weight: weight))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
        }
    }
}

struct TileInfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .white
    var dotColor: Color? = nil
    var pulseGlow: Bool = false
    var badgeText: String? = nil
    var isDateTime: Bool = false

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    var body: some View {
        let shouldPulse = pulseGlow && animOn
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white.opacity(0.62))
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                if let dot = dotColor {
                    ZStack {
                        if shouldPulse {
                            // Fala radarowa 1 (ostra rozchodzaca sie obrecz)
                            Circle()
                                .stroke(dot, lineWidth: 1.5)
                                .frame(width: 7, height: 7)
                                .scaleEffect(radarWave1 ? 3.1 : 0.9)
                                .opacity(radarWave1 ? 0.0 : 0.95)

                            // Fala radarowa 2 (miekkie echo)
                            Circle()
                                .stroke(dot.opacity(0.75), lineWidth: 1.2)
                                .blur(radius: 1.2)
                                .frame(width: 7, height: 7)
                                .scaleEffect(radarWave2 ? 2.6 : 0.9)
                                .opacity(radarWave2 ? 0.0 : 0.72)

                            // Stale oddychajace jadro syreny
                            Circle()
                                .fill(dot.opacity(glowOn ? 0.72 : 0.18))
                                .frame(width: 12, height: 12)
                                .blur(radius: 2.6)
                        }
                        Circle()
                            .fill(dot)
                            .frame(width: 6.5, height: 6.5)
                            .shadow(
                                color: shouldPulse ? dot.opacity(glowOn ? 0.95 : 0.35) : .clear,
                                radius: shouldPulse ? (glowOn ? 5.5 : 2.0) : 0
                            )
                    }
                    .frame(width: 10, height: 10)
                }
                if isDateTime {
                    DateTimeValueText(raw: value, size: 12.5, weight: .bold, color: valueColor)
                } else {
                    Text(value)
                        .font(.system(size: 12.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(valueColor)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: true, vertical: false)
                        .shadow(
                            color: shouldPulse ? valueColor.opacity(glowOn ? 0.78 : 0.16) : .clear,
                            radius: shouldPulse ? (glowOn ? 7.5 : 2.0) : 0
                        )
                }
                if let badge = badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.08))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.42), lineWidth: 0.8)
                        )
                        .cornerRadius(4)
                        .lineLimit(1)
                }
            }
            .id(shouldPulse)
            .onAppear {
                guard shouldPulse else {
                    glowOn = false
                    radarWave1 = false
                    radarWave2 = false
                    return
                }
                glowOn = false
                radarWave1 = false
                radarWave2 = false
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    glowOn = true
                }
                withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                    radarWave1 = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                    guard shouldPulse else { return }
                    withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                        radarWave2 = true
                    }
                }
            }
        }
    }
}

struct ServerTileButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isHovered: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed {
                return isSelected ? 0.994 : 0.970
            }
            return isSelected ? 1.022 : (isHovered ? 1.004 : 0.988)
        }()

        configuration.label
            .brightness(pressed ? 0.04 : 0.0)
            .scaleEffect(targetScale)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.075)
                        : .spring(response: 0.34, dampingFraction: 0.62))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.36, dampingFraction: 0.62) : nil, value: isSelected)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isHovered)
    }
}

struct OnlinePlayersBadgeView: View {
    let count: Int?
    let isCapsule: Bool

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    private var statusColor: Color {
        guard let c = count else { return Color.white.opacity(0.50) }
        if c > 0 {
            return Color(red: 0.35, green: 0.90, blue: 0.42)
        }
        return Color(red: 1.0, green: 0.30, blue: 0.30)
    }

    private var labelText: String {
        if let c = count {
            return "Online: \(c)"
        }
        return "Online: —"
    }

    private var helpText: String {
        guard let c = count else { return "Nie udało się pobrać liczby graczy online" }
        if c == 0 { return "Aktualnie 0 graczy online (lub serwer offline)" }
        return "Aktualnie online: \(c) graczy"
    }

    private func syncPulse(_ shouldPulse: Bool) {
        guard shouldPulse else {
            glowOn = false
            radarWave1 = false
            radarWave2 = false
            return
        }
        glowOn = false
        radarWave1 = false
        radarWave2 = false
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
            glowOn = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
            radarWave1 = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).delay(0.42).repeatForever(autoreverses: false)) {
            radarWave2 = true
        }
    }

    var body: some View {
        let isKnown = (count != nil)
        let shouldPulse = isKnown && animOn
        let dotSize: CGFloat = isCapsule ? 6.5 : 5.8
        let content = HStack(spacing: isCapsule ? 6 : 5) {
            ZStack {
                if shouldPulse {
                    Circle()
                        .stroke(statusColor, lineWidth: 1.35)
                        .frame(width: dotSize, height: dotSize)
                        .scaleEffect(radarWave1 ? 3.0 : 0.9)
                        .opacity(radarWave1 ? 0.0 : 0.92)

                    Circle()
                        .stroke(statusColor.opacity(0.70), lineWidth: 1.0)
                        .blur(radius: 1.0)
                        .frame(width: dotSize, height: dotSize)
                        .scaleEffect(radarWave2 ? 2.5 : 0.9)
                        .opacity(radarWave2 ? 0.0 : 0.68)

                    Circle()
                        .fill(statusColor.opacity(glowOn ? 0.68 : 0.18))
                        .frame(width: dotSize + 5, height: dotSize + 5)
                        .blur(radius: 2.2)
                }
                Circle()
                    .fill(statusColor)
                    .frame(width: dotSize, height: dotSize)
                    .shadow(
                        color: shouldPulse ? statusColor.opacity(glowOn ? 0.92 : 0.32) : .clear,
                        radius: shouldPulse ? (glowOn ? 5.0 : 1.8) : 0
                    )
            }
            .frame(width: isCapsule ? 10 : 9, height: isCapsule ? 10 : 9)

            Image(systemName: "person.2.fill")
                .font(.system(size: isCapsule ? 11 : 10, weight: .semibold))
                .foregroundColor(statusColor)
                .shadow(color: isKnown ? statusColor.opacity(0.55) : .clear, radius: 3)

            Text(labelText)
                .font(.system(size: isCapsule ? 11.5 : 10.8, weight: .bold))
                .monospacedDigit()
                .foregroundColor(statusColor)
                .shadow(
                    color: shouldPulse ? statusColor.opacity(glowOn ? 0.72 : 0.18) : .clear,
                    radius: shouldPulse ? (glowOn ? 6.5 : 1.8) : 0
                )
        }
        .id(shouldPulse)
        .onAppear { syncPulse(shouldPulse) }
        .onChange(of: shouldPulse) { _, newVal in syncPulse(newVal) }
        .help(helpText)

        if isCapsule {
            content
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.56))
                )
                .overlay(
                    Capsule()
                        .stroke(statusColor.opacity(isKnown ? 0.34 : 0.16), lineWidth: 1)
                )
                .shadow(color: isKnown ? statusColor.opacity(0.18) : Color.black.opacity(0.35), radius: 9)
        } else {
            content
                .padding(.top, 1)
        }
    }
}

struct SingleServerTelemetryDockView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let running: RunningClientBreakdown
    let enableBarbelMods: Bool
    let autoUpdateGameApp: Bool
    let gameAppUpdateStage: GameAppUpdateStage

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var statusInfo: (text: String, color: Color) {
        if state.isChecking { return ("Sprawdzanie...", Color.cyan) }
        if let err = state.errorText { return (err, .red) }
        if !state.hasClientFiles { return ("Do pobrania", Color.orange) }
        if state.needsUpdate { return ("Aktualizacja", Color.yellow) }
        if running.total > 0 {
            let cleanOnly = (running.clean > 0 && running.modded == 0)
            return ("W grze (\(running.total) MC)", cleanOnly ? .white : accentColor)
        }
        return ("Aktualny", Color(red: 0.35, green: 0.90, blue: 0.42))
    }

    private var clientSizeText: String {
        if let mb = state.remoteConfig?.sizeMb {
            return "~\(mb) MB"
        }
        return "—"
    }

    private var showPatchDelta: Bool {
        state.deltaFilesCount > 0 && state.hasClientFiles
    }

    private func syncPulse() {
        guard animOn else {
            glowOn = false
            radarWave1 = false
            radarWave2 = false
            return
        }
        glowOn = false
        radarWave1 = false
        radarWave2 = false
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
            glowOn = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
            radarWave1 = true
        }
        withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).delay(0.42).repeatForever(autoreverses: false)) {
            radarWave2 = true
        }
    }

    private func dockDivider(height: CGFloat = 28) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: 1, height: height)
    }

    var body: some View {
        let mcHelp: String = running.total > 0
            ? "Aktywne okna: \(formatWindowsCount(running.total)) (BarbelMods: \(running.modded), Czysty klient: \(running.clean))"
            : profile.appName
        let barbelDisplay = resolveBarbelModsDisplay(state: state, enableBarbelMods: enableBarbelMods)
        let appDisplay = resolveMacGameAppDisplay(
            appName: profile.appName,
            state: state,
            autoUpdateGameApp: autoUpdateGameApp,
            gameAppUpdateStage: gameAppUpdateStage
        )
        let showTier2 = barbelDisplay.visible || appDisplay.visible
        let tier1Height: CGFloat = showTier2 ? 50 : 56

        VStack(spacing: 0) {
        HStack(spacing: 0) {
            // 1. Status
            VStack(spacing: 3) {
                Text("Status")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.60))
                HStack(spacing: 6) {
                    ZStack {
                        if animOn {
                            Circle()
                                .stroke(statusInfo.color, lineWidth: 1.35)
                                .frame(width: 6.5, height: 6.5)
                                .scaleEffect(radarWave1 ? 2.9 : 0.9)
                                .opacity(radarWave1 ? 0.0 : 0.92)
                            Circle()
                                .stroke(statusInfo.color.opacity(0.70), lineWidth: 1.0)
                                .blur(radius: 1.0)
                                .frame(width: 6.5, height: 6.5)
                                .scaleEffect(radarWave2 ? 2.4 : 0.9)
                                .opacity(radarWave2 ? 0.0 : 0.68)
                            Circle()
                                .fill(statusColorFill)
                                .frame(width: 11, height: 11)
                                .blur(radius: 2.2)
                        }
                        Circle()
                            .fill(statusInfo.color)
                            .frame(width: 6.2, height: 6.2)
                    }
                    .frame(width: 9, height: 9)

                    Text(statusInfo.text)
                        .font(.system(size: 12.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(statusInfo.color)
                        .lineLimit(1)
                        .shadow(
                            color: animOn ? statusInfo.color.opacity(glowOn ? 0.72 : 0.18) : .clear,
                            radius: animOn ? (glowOn ? 6.5 : 1.8) : 0
                        )
                }
                .id(animOn)
                .onAppear { syncPulse() }
                .onChange(of: animOn) { _, _ in syncPulse() }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .help(mcHelp)

            dockDivider(height: showTier2 ? 26 : 30)

            // 2. Wersja
            VStack(spacing: 2.5) {
                Text("Wersja")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.60))
                Text(state.remoteConfig?.version ?? "—")
                    .font(.system(size: 12.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            .frame(width: 118)
            .padding(.horizontal, 6)

            dockDivider(height: showTier2 ? 26 : 30)

            // 3. Rozmiar klienta / Patch
            VStack(spacing: 2) {
                Text(showPatchDelta ? "Rozmiar / Patch" : "Rozmiar klienta")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.60))
                HStack(spacing: 5) {
                    Text(clientSizeText)
                        .font(.system(size: 12.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if showPatchDelta {
                        Text(formatBytes(state.deltaDownloadBytes))
                            .font(.system(size: 10.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(Color(red: 0.98, green: 0.80, blue: 0.08))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color(red: 0.98, green: 0.80, blue: 0.08).opacity(0.42), lineWidth: 0.8)
                            )
                            .cornerRadius(4)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)

            dockDivider(height: showTier2 ? 26 : 30)

            // 4. Ostatni update
            VStack(spacing: 2.5) {
                Text("Ostatni update")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.60))
                DateTimeValueText(raw: state.lastUpdatedText, size: 12.5, weight: .bold, color: .white)
            }
            .frame(width: 162)
            .padding(.horizontal, 6)

            dockDivider(height: showTier2 ? 26 : 30)

            // 5. Klient (.app)
            VStack(spacing: 2.5) {
                Text("Klient")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.60))
                HStack(spacing: 5) {
                    Image(systemName: state.hasAppBundle ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 11.5))
                        .foregroundColor(state.hasAppBundle ? Color(red: 0.29, green: 0.87, blue: 0.50) : Color.orange)
                    Text(profile.appName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(width: 210)
            .padding(.horizontal, 6)
            .help(mcHelp)
        }
        .frame(height: tier1Height)
        .padding(.horizontal, 8)

        if showTier2 {
            Rectangle()
                .fill(Color.white.opacity(0.11))
                .frame(height: 1)

            HStack(spacing: 12) {
                if barbelDisplay.visible {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text("BarbelMods:")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.62))
                                .lineLimit(1)
                            Text(barbelDisplay.versionText)
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }

                        dockDivider(height: 13)

                        HStack(spacing: 4) {
                            Text("Ostatni update:")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.62))
                                .lineLimit(1)
                            DateTimeValueText(raw: barbelDisplay.lastUpdatedText, size: 11.5, weight: .bold, color: .white)
                        }

                        if let statusText = barbelDisplay.statusText {
                            dockDivider(height: 13)
                            Text(statusText)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(barbelModsToneColor(barbelDisplay.tone))
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: appDisplay.visible ? .leading : .center)
                    .help(barbelDisplay.tooltip)
                }

                if barbelDisplay.visible && appDisplay.visible {
                    dockDivider(height: 16)
                }

                if appDisplay.visible {
                    HStack(spacing: 7) {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(macGameAppStatusColor(appDisplay.kind))
                            Text("\(profile.appName):")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.66))
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                            Text(appDisplay.versionText)
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }

                        dockDivider(height: 13)

                        DateTimeValueText(raw: appDisplay.lastUpdatedText, size: 11, weight: .bold, color: .white)

                        dockDivider(height: 13)

                        Text(appDisplay.statusText)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(macGameAppStatusColor(appDisplay.kind))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: barbelDisplay.visible ? .trailing : .center)
                    .help(appDisplay.tooltip)
                }
            }
            .frame(height: 31)
            .padding(.horizontal, 14)
        }
        }
        .frame(width: 832)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.62))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(accentColor.opacity(0.64), lineWidth: 1.2)
        )
        .shadow(color: accentColor.opacity(0.28), radius: 14)
    }

    private var statusColorFill: Color {
        statusInfo.color.opacity(glowOn ? 0.68 : 0.18)
    }
}

struct SingleServerMainView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let running: RunningClientBreakdown
    let isBusy: Bool
    let isRecentlyCompleted: Bool
    let progressValue: Double
    let downloadedBytes: Int64
    let totalBytes: Int64
    let speedMBps: Double
    let statusText: String
    let isAnyBusy: Bool
    let isAnyChecking: Bool
    let isInstalled: Bool
    let canUninstall: Bool
    let enableBarbelMods: Bool
    let autoUpdateGameApp: Bool
    let gameAppUpdateStage: GameAppUpdateStage
    let transitionPhase: Int
    let transitionDirection: String?
    let enterReady: Bool
    let onTapMain: () -> Void
    let onRightTapMain: () -> Void
    let onOpenUpdateChangelog: () -> Void
    let onCancelUpdate: () -> Void
    let onRefresh: () -> Void
    let onOpenFolder: () -> Void
    let onRequestUninstall: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var auraPulse = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var isSwitchDirection: Bool {
        transitionDirection == "switchToUltra" || transitionDirection == "switchToLong"
    }

    /// -1 when switching Long -> Ultra (exits left, enters from right), +1 when Ultra -> Long (exits right, enters from left)
    private var switchExitSign: CGFloat {
        transitionDirection == "switchToUltra" ? -1.0 : 1.0
    }

    private var exitingSingle: Bool {
        animOn && (transitionDirection == "toDual" || isSwitchDirection) && transitionPhase == 2
    }

    private var enteringSinglePre: Bool {
        animOn && (transitionDirection == "toSingle" || isSwitchDirection) && transitionPhase == 3 && !enterReady
    }

    private var singleAnimKey: Int {
        if exitingSingle { return 1 }
        if enteringSinglePre { return 2 }
        return 0
    }

    private func singleElementAnim(inDur: Double, inDelay: Double, outDur: Double) -> Animation? {
        guard animOn else { return nil }
        if enteringSinglePre { return nil }
        if exitingSingle {
            return .timingCurve(0.4, 0.0, 0.2, 1.0, duration: outDur)
        }
        return .timingCurve(0.16, 1.0, 0.30, 1.0, duration: inDur).delay(inDelay)
    }

    private func elemOffsetX(mag: CGFloat) -> CGFloat {
        guard isSwitchDirection else { return 0 }
        if exitingSingle { return switchExitSign * mag }
        if enteringSinglePre { return -switchExitSign * (mag + 6) }
        return 0
    }

    private func elemOffsetY(exitY: CGFloat, enterY: CGFloat) -> CGFloat {
        guard !isSwitchDirection else { return 0 }
        if exitingSingle { return exitY }
        if enteringSinglePre { return enterY }
        return 0
    }

    var body: some View {
        let isUltra = profile.isUltra
        let runCnt = running.total

        ZStack {
            RadialGradient(
                colors: [Color.black.opacity(0.32), Color.black.opacity(0.08), Color.black.opacity(0.26)],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 20,
                endRadius: 420
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // Top Centered Hero (slightly larger emblem for balanced upper presence)
                VStack(spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [accentColor.opacity(0.36), accentColor.opacity(0.10), .clear],
                                    center: .center,
                                    startRadius: 4,
                                    endRadius: 62
                                )
                            )
                            .frame(width: 116, height: 116)
                            .blur(radius: 10)
                            .scaleEffect(animOn ? (auraPulse ? 1.07 : 0.94) : 1.0)
                            .opacity(animOn ? (auraPulse ? 0.92 : 0.56) : 0.72)

                        if let img = isUltra
                            ? (FastAssetCache.shared.image("icon_ultra.png", maxPixel: 480) ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 480))
                            : (FastAssetCache.shared.image("logo_long.png", maxPixel: 480) ?? FastAssetCache.shared.image("logo.png", maxPixel: 480)) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 94)
                                .scaleEffect(isUltra ? 1.14 : 1.03)
                                .shadow(color: .black.opacity(0.72), radius: 10, y: 4)
                                .shadow(color: accentColor.opacity(0.28), radius: 10)
                        }
                    }
                    .frame(width: 120, height: 94)
                    .allowsHitTesting(false)

                    Text(profile.title)
                        .font(.system(size: 21, weight: .heavy))
                        .tracking(0.4)
                        .foregroundColor(accentColor)
                        .shadow(color: .black.opacity(0.75), radius: 8, y: 2)
                        .shadow(color: accentColor.opacity(0.32), radius: 10)
                        .padding(.top, 1)

                    Text(profile.subtitleLine1)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.88))
                        .padding(.top, 1)

                    OnlinePlayersBadgeView(count: state.onlinePlayers, isCapsule: true)
                        .padding(.top, 5)
                }
                .scaleEffect(exitingSingle ? 0.92 : (enteringSinglePre ? 0.90 : 1.0))
                .offset(x: elemOffsetX(mag: 40), y: elemOffsetY(exitY: -14, enterY: -16))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.52, inDelay: 0.0, outDur: 0.30), value: singleAnimKey)
                .onAppear {
                    if animOn {
                        withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                            auraPulse = true
                        }
                    }
                }

                // Snug fixed gap between Online badge and MainActionButton (no empty void)
                MainActionButtonView(
                    profile: profile,
                    state: state,
                    isBusy: isBusy,
                    isRecentlyCompleted: isRecentlyCompleted,
                    progressValue: progressValue,
                    downloadedBytes: downloadedBytes,
                    totalBytes: totalBytes,
                    speedMBps: speedMBps,
                    statusText: statusText,
                    onCancel: onCancelUpdate,
                    runningCount: runCnt,
                    enableBarbelMods: enableBarbelMods,
                    onTap: onTapMain,
                    onRightTap: onRightTapMain,
                    onOpenUpdateChangelog: onOpenUpdateChangelog
                )
                .padding(.top, 10)
                .zIndex(2)
                .scaleEffect(exitingSingle ? 0.90 : (enteringSinglePre ? 0.88 : 1.0))
                .offset(x: elemOffsetX(mag: 32), y: elemOffsetY(exitY: 10, enterY: 14))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.52, inDelay: 0.045, outDur: 0.32), value: singleAnimKey)

                // Equal Spacers keep utility buttons dynamically dead-center between MainActionButton & Bottom Dock (even when drawer expands!)
                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    Button(action: onRefresh) {
                        HStack(spacing: 5) {
                            if isAnyChecking {
                                SpinningSymbolView(systemName: "arrow.clockwise", size: 11.5)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .bold))
                            }
                            Text("Odśwież")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .frame(minWidth: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isUltra ? .green : .orange)
                    .controlSize(.small)
                    .disabled(isAnyBusy || isAnyChecking)
                    .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange, enabled: !(isAnyBusy || isAnyChecking))

                    Button(action: onOpenFolder) {
                        Label("Folder", systemImage: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(minWidth: 76)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .launcherHover(.white)

                    if isInstalled {
                        Button(action: onRequestUninstall) {
                            Label("Odinstaluj", systemImage: "trash")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(canUninstall ? Color(red: 1.0, green: 0.48, blue: 0.48) : .secondary)
                                .frame(minWidth: 86)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!canUninstall)
                        .launcherHover(.red, enabled: canUninstall)
                        .help(
                            runCnt > 0
                                ? "Zamknij uruchomione okna \(profile.title), aby odinstalować klienta"
                                : "Odinstaluj \(profile.title) (usuwa pliki gry i \(profile.appName))"
                        )
                    }
                }
                .zIndex(1)
                .scaleEffect(exitingSingle ? 0.93 : (enteringSinglePre ? 0.92 : 1.0))
                .offset(x: elemOffsetX(mag: 24), y: elemOffsetY(exitY: 14, enterY: 18))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.48, inDelay: 0.09, outDur: 0.30), value: singleAnimKey)

                Spacer(minLength: 6)

                // Bottom Wide Glass Telemetry Dock (2-tier when BarbelMods or .app installed)
                SingleServerTelemetryDockView(
                    profile: profile,
                    state: state,
                    running: running,
                    enableBarbelMods: enableBarbelMods,
                    autoUpdateGameApp: autoUpdateGameApp,
                    gameAppUpdateStage: gameAppUpdateStage
                )
                .scaleEffect(exitingSingle ? 0.94 : (enteringSinglePre ? 0.94 : 1.0))
                .offset(x: elemOffsetX(mag: 34), y: elemOffsetY(exitY: 18, enterY: 22))
                .opacity((exitingSingle || enteringSinglePre) ? 0.0 : 1.0)
                .animation(singleElementAnim(inDur: 0.54, inDelay: 0.065, outDur: 0.32), value: singleAnimKey)
            }
            .padding(.horizontal, 22)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
    }
}

struct ServerTileView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let running: RunningClientBreakdown
    let enableBarbelMods: Bool
    let autoUpdateGameApp: Bool
    let gameAppUpdateStage: GameAppUpdateStage
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var statusInfo: (text: String, color: Color) {
        if state.isChecking { return ("Sprawdzanie...", Color.cyan) }
        if let err = state.errorText { return (err, .red) }
        if !state.hasClientFiles { return ("Do pobrania", Color.orange) }
        if state.needsUpdate {
            return ("Aktualizacja", Color.yellow)
        }
        return ("Aktualny", Color(red: 0.35, green: 0.90, blue: 0.42))
    }

    private var clientSizeText: String {
        if let mb = state.remoteConfig?.sizeMb {
            return "~\(mb) MB"
        }
        return "—"
    }

    private var showPatchDelta: Bool {
        state.deltaFilesCount > 0 && state.hasClientFiles
    }

    var body: some View {
        let barbelDisplay = resolveBarbelModsDisplay(state: state, enableBarbelMods: enableBarbelMods)
        let appDisplay = resolveMacGameAppDisplay(
            appName: profile.appName,
            state: state,
            autoUpdateGameApp: autoUpdateGameApp,
            gameAppUpdateStage: gameAppUpdateStage
        )

        Button(action: onSelect) {
            VStack(spacing: 6) {
                VStack(spacing: 3) {
                    if let img = profile.isUltra
                        ? (FastAssetCache.shared.image("icon_ultra.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 260))
                        : (FastAssetCache.shared.image("logo_long.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo_tile.png", maxPixel: 260)) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 66, height: 66)
                            .scaleEffect(profile.isUltra ? 1.15 : 1.0)
                            .shadow(color: .black.opacity(0.65), radius: 5, y: 3)
                    }

                    Text(profile.title)
                        .font(.system(size: 16.5, weight: .heavy))
                        .foregroundColor(accentColor)

                    VStack(spacing: 2) {
                        Text(profile.subtitleLine1)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.88))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        OnlinePlayersBadgeView(count: state.onlinePlayers, isCapsule: false)
                    }
                }
                .padding(.top, 2)

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1)
                    .padding(.vertical, 1)

                VStack(spacing: 6) {
                    TileInfoRow(
                        label: "Status",
                        value: statusInfo.text,
                        valueColor: statusInfo.color,
                        dotColor: statusInfo.color,
                        pulseGlow: true
                    )

                    TileInfoRow(
                        label: "Wersja",
                        value: state.remoteConfig?.version ?? "—"
                    )

                    TileInfoRow(
                        label: showPatchDelta ? "Rozmiar / Patch" : "Rozmiar klienta",
                        value: clientSizeText,
                        badgeText: showPatchDelta ? formatBytes(state.deltaDownloadBytes) : nil
                    )

                    TileInfoRow(
                        label: "Ostatni update",
                        value: state.lastUpdatedText,
                        valueColor: .white,
                        isDateTime: true
                    )

                    if running.total > 0 {
                        let isCleanOnly = (running.modded == 0 && running.clean > 0)
                        let mcColor: Color = isCleanOnly ? .white : accentColor
                        VStack(spacing: 4) {
                            TileInfoRow(
                                label: "Otwarte MC",
                                value: formatWindowsCount(running.total),
                                valueColor: mcColor,
                                dotColor: mcColor,
                                pulseGlow: true
                            )

                            HStack(spacing: 6) {
                                if running.modded > 0 {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(accentColor)
                                            .frame(width: 5, height: 5)
                                        Text(running.clean > 0 ? "Mody:" : "BarbelMods:")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundColor(.white.opacity(0.68))
                                            .lineLimit(1)
                                        Text("\(running.modded)")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundColor(accentColor)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .frame(maxWidth: .infinity)
                                    .background(accentColor.opacity(0.12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(accentColor.opacity(0.32), lineWidth: 0.8)
                                    )
                                    .cornerRadius(5)
                                }

                                if running.clean > 0 {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(Color.white)
                                            .frame(width: 5, height: 5)
                                        Text(running.modded > 0 ? "Czysty:" : "Czysty klient:")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundColor(.white.opacity(0.74))
                                            .lineLimit(1)
                                        Text("\(running.clean)")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundColor(.white)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.white.opacity(0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                                    )
                                    .cornerRadius(5)
                                }
                            }
                        }
                    }
                }

                if barbelDisplay.visible {
                    VStack(spacing: 5.5) {
                        Rectangle()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 1)
                            .padding(.bottom, 1)

                        HStack(spacing: 4) {
                            Text("BarbelMods")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.62))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(barbelDisplay.versionText)
                                .font(.system(size: 12.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }

                        HStack(spacing: 4) {
                            Text("Ostatni update")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.62))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            DateTimeValueText(raw: barbelDisplay.lastUpdatedText, size: 12.5, weight: .bold, color: .white)
                        }

                        if let statusText = barbelDisplay.statusText {
                            HStack(spacing: 4) {
                                Text("Status")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.56))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(statusText)
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(barbelModsToneColor(barbelDisplay.tone))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                        }
                    }
                    .padding(.top, 1)
                    .help(barbelDisplay.tooltip)
                }

                Spacer(minLength: 3)

                if appDisplay.visible {
                    VStack(spacing: 2.5) {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(macGameAppStatusColor(appDisplay.kind))
                            Text(profile.appName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.82))
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                            Spacer(minLength: 4)
                            Text(appDisplay.statusText)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(macGameAppStatusColor(appDisplay.kind))
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                        }

                        HStack(spacing: 4) {
                            Text(appDisplay.versionText)
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            DateTimeValueText(raw: appDisplay.lastUpdatedText, size: 10.5, weight: .bold, color: .white)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.38))
                    .cornerRadius(6)
                    .help(appDisplay.tooltip)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(.orange)
                        Text(profile.appName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.72))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.38))
                    .cornerRadius(6)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(width: 256)
            .frame(maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(isSelected ? 0.72 : (isHovered ? 0.56 : 0.48)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        isSelected ? accentColor : (isHovered ? accentColor.opacity(0.42) : Color.white.opacity(0.18)),
                        lineWidth: isSelected ? 2.2 : 1
                    )
            )
            .shadow(color: isSelected ? accentColor.opacity(0.32) : .clear, radius: 12)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isSelected)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isHovered)
        }
        .buttonStyle(ServerTileButtonStyle(isSelected: isSelected, isHovered: isHovered, animOn: animOn))
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}
