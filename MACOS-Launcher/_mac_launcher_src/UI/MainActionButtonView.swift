import SwiftUI
import AppKit

// MARK: - Czysto animowany glowny kafelek akcji (120Hz, zero nakladania tekstow i znikania ikon)

struct ExeProgressBarView: View {
    let progress: Double
    let totalBytes: Int64
    let speedMBps: Double
    let isUltra: Bool
    var barWidth: CGFloat = 184
    var barHeight: CGFloat = 54

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var sweepPhase: CGFloat = -0.45
    @State private var indeterminatePhase: CGFloat = -0.68

    private var accentBright: Color {
        isUltra
            ? Color(red: 0.72, green: 1.00, blue: 0.46)
            : Color(red: 0.965, green: 0.812, blue: 0.478)
    }

    private var accentMain: Color {
        isUltra
            ? Color(red: 0.545, green: 0.890, blue: 0.227)
            : Color(red: 0.867, green: 0.576, blue: 0.137)
    }

    private var accentDeep: Color {
        isUltra
            ? Color(red: 0.26, green: 0.48, blue: 0.12)
            : Color(red: 0.420, green: 0.278, blue: 0.067)
    }

    private var fillStops: [Gradient.Stop] {
        [
            .init(color: accentBright, location: 0.0),
            .init(color: accentMain, location: 0.42),
            .init(color: accentDeep, location: 0.88)
        ]
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let percent = Int((clamped * 100).rounded())
        let isDeterminate = totalBytes > 0

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.06, green: 0.063, blue: 0.068), Color(red: 0.11, green: 0.115, blue: 0.125)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Tryb pobierania (determinate)
                ZStack(alignment: .top) {
                    Rectangle()
                        .fill(LinearGradient(stops: fillStops, startPoint: .top, endPoint: .bottom))

                    Rectangle()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: (h - 2) * 0.42)

                    if animOn {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.clear, Color.white.opacity(0.34), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 64)
                            .offset(x: sweepPhase * w)
                    }
                }
                .frame(width: max(0, (w - 2) * clamped), height: h - 2)
                .clipped()
                .cornerRadius(3)
                .padding(1)
                .opacity(isDeterminate ? 1 : 0)
                .animation(animOn ? .easeOut(duration: 0.16) : nil, value: clamped)

                // Tryb szukania / weryfikacji (pelen pasek 100%)
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [accentMain.opacity(0.14), accentMain.opacity(0.26), accentMain.opacity(0.14)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    if animOn {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        accentMain.opacity(0.42),
                                        accentBright.opacity(0.92),
                                        accentMain.opacity(0.42),
                                        .clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: w * 0.64, height: h - 2)
                            .offset(x: indeterminatePhase * w)
                    }

                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: (h - 2) * 0.42)
                        Spacer(minLength: 0)
                    }
                }
                .frame(width: w - 2, height: h - 2, alignment: .leading)
                .clipped()
                .cornerRadius(3)
                .padding(1)
                .opacity(isDeterminate ? 0 : 1)

                // Napisy na pasku
                ZStack {
                    VStack(spacing: 1) {
                        Text("\(percent)%")
                            .font(.system(size: 16, weight: .heavy))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        if speedMBps > 0.05 {
                            Text(String(format: "%.1f MB/s", speedMBps))
                                .font(.system(size: 9.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundColor(Color(white: 0.90))
                        }
                    }
                    .opacity(isDeterminate ? 1 : 0)

                    HStack(spacing: 6) {
                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 13)
                            .foregroundColor(accentBright)
                        Text(progress >= 0.9 ? "Weryfikacja..." : "Sprawdzanie...")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .opacity(isDeterminate ? 0 : 1)
                }
                .shadow(color: .black.opacity(0.95), radius: 2, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(animOn ? .easeOut(duration: 0.14) : nil, value: isDeterminate)
            }
        }
        .frame(width: barWidth, height: barHeight)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isUltra ? accentMain.opacity(0.55) : Color(red: 0.251, green: 0.263, blue: 0.282), lineWidth: 1.2)
        )
        .id(animOn)
        .onAppear {
            guard animOn else { return }
            sweepPhase = -0.45
            indeterminatePhase = -0.68
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                sweepPhase = 1.45
            }
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                indeterminatePhase = 1.06
            }
        }
    }
}

struct MainPlatePressModifier: ViewModifier {
    let isPressed: Bool
    let isHovered: Bool
    let isInteractive: Bool
    let bounceKick: Bool
    let animOn: Bool

    func body(content: Content) -> some View {
        let pressed = isPressed && isInteractive
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed { return 0.925 }
            if bounceKick { return 1.075 }
            if isHovered && isInteractive { return 1.045 }
            return 1.0
        }()
        let targetYOffset: CGFloat = {
            guard animOn else { return 0 }
            if pressed { return 2.0 }
            if isHovered && isInteractive { return -1.5 }
            return 0
        }()

        content
            .brightness(pressed ? -0.05 : (isHovered && isInteractive ? 0.06 : 0.0))
            .scaleEffect(targetScale)
            .offset(y: targetYOffset)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.065)
                        : (bounceKick
                            ? .spring(response: 0.18, dampingFraction: 0.42)
                            : .spring(response: 0.28, dampingFraction: 0.56)))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.26, dampingFraction: 0.48) : nil, value: bounceKick)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.62) : nil, value: isHovered)
    }
}

struct MainActionButtonView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let isBusy: Bool
    let isRecentlyCompleted: Bool
    let progressValue: Double
    let downloadedBytes: Int64
    let totalBytes: Int64
    let speedMBps: Double
    let statusText: String
    let onCancel: () -> Void
    let runningCount: Int
    let enableBarbelMods: Bool
    let onTap: () -> Void
    let onRightTap: () -> Void
    let onOpenUpdateChangelog: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var isRightPressed = false
    @State private var cleanBleachActive = false
    @State private var cleanWashOpacity: Double = 0.0
    @State private var cleanResetWorkItem: DispatchWorkItem? = nil
    @State private var isCancelHovered = false
    @State private var bounceKick = false
    @State private var hoverSweepX: CGFloat = -165
    @State private var wave1Expand: CGFloat = 0
    @State private var wave1Opacity: Double = 0.0
    @State private var wave2Expand: CGFloat = 0
    @State private var wave2Opacity: Double = 0.0
    @State private var isCleanWave = false
    @State private var burstColor: Color = .yellow
    @State private var pulseGlow = false
    @State private var idleGlow = false
    @State private var shineOffset: CGFloat = -170
    @State private var completedShineX: CGFloat = -180
    @State private var completedPop = false

    private enum Mode: Equatable {
        case checking, working, completed, download, update, play
    }

    private var mode: Mode {
        if isBusy { return .working }
        if isRecentlyCompleted { return .completed }
        if state.isChecking { return .checking }
        if !state.hasClientFiles { return .download }
        if state.needsUpdate {
            return .update
        }
        return .play
    }

    private var isUpdateLockedByRunningClient: Bool {
        (mode == .update || mode == .download) && runningCount > 0
    }

    private var shineLoopActive: Bool {
        animOn && (mode == .play || mode == .download || mode == .update) && !isUpdateLockedByRunningClient
    }

    private var updateScopeText: String? {
        guard mode == .update else { return nil }
        return barbelModsUpdateScopeSummary(state: state, enableBarbelMods: enableBarbelMods)
    }

    private var updateChangelogItems: [ChangelogTabItem] {
        guard mode == .update else { return [] }
        return updateChangelogTabs(state: state, enableBarbelMods: enableBarbelMods)
    }

    private var ultraGreen: Color { Color(red: 0.545, green: 0.890, blue: 0.227) }
    private var ultraGreenBright: Color { Color(red: 0.74, green: 1.00, blue: 0.46) }
    private var longAmber: Color { Color(red: 0.910, green: 0.690, blue: 0.290) }
    private var launcherThemeColor: Color {
        profile.isUltra ? ultraGreen : Color(red: 0.98, green: 0.62, blue: 0.16)
    }
    private var completedColor: Color {
        Color(red: 0.13, green: 0.77, blue: 0.37)
    }
    private var completedBorderColor: Color {
        Color(red: 0.53, green: 0.94, blue: 0.67)
    }

    private var label: String {
        if isUpdateLockedByRunningClient {
            return "Zamknij grę"
        }
        switch mode {
        case .checking: return "Sprawdzanie..."
        case .working:
            if totalBytes > 0 { return "Pobieranie plików..." }
            return statusText.isEmpty ? "Przygotowanie..." : statusText
        case .completed: return "Zaktualizowano!"
        case .download: return "Pobierz grę"
        case .update: return resolveMainUpdateActionLabel(state: state, enableBarbelMods: enableBarbelMods)
        case .play: return runningCount > 0 ? "Graj (+ MC)" : "Graj"
        }
    }

    private var drawerBadgeText: String? {
        if isUpdateLockedByRunningClient {
            return "GRA JEST URUCHOMIONA"
        }
        switch mode {
        case .completed: return "WSZYSTKO AKTUALNE"
        default: return nil
        }
    }

    private var drawerSubText: String? {
        if isUpdateLockedByRunningClient {
            return "Zamknij otwarte okna, aby zaktualizować"
        }
        switch mode {
        case .download:
            if state.deltaDownloadBytes > 0 {
                return "Do pobrania: \(formatBytes(state.deltaDownloadBytes))"
            } else if let mb = state.remoteConfig?.sizeMb {
                return "Do pobrania: ~\(mb) MB"
            }
            return nil
        default:
            return nil
        }
    }

    private var drawerTargetHeight: CGFloat {
        if mode == .working { return 66 }
        if mode == .update && !isUpdateLockedByRunningClient {
            return updateScopeText != nil ? 58 : 38
        }
        if drawerBadgeText != nil && drawerSubText != nil { return 58 }
        if drawerBadgeText != nil { return 38 }
        if drawerSubText != nil { return 32 }
        return 0
    }

    private var accentForMode: Color {
        if isUpdateLockedByRunningClient {
            return Color(red: 0.98, green: 0.62, blue: 0.22)
        }
        switch mode {
        case .completed: return completedColor
        case .update: return profile.isUltra ? ultraGreen : .yellow
        case .download: return profile.isUltra ? ultraGreen : longAmber
        case .working: return profile.isUltra ? ultraGreen : Color(red: 0.867, green: 0.576, blue: 0.137)
        case .play: return launcherThemeColor
        default: return .white.opacity(0.18)
        }
    }

    private func triggerShine() {
        guard animOn, (mode == .play || mode == .download || mode == .update), !isUpdateLockedByRunningClient else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            shineOffset = -170
        }
        withAnimation(.easeInOut(duration: 0.95)) {
            shineOffset = 235
        }
    }

    private func triggerCompletedShine() {
        guard animOn else { return }
        completedPop = true
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            completedShineX = -180
        }
        withAnimation(.easeOut(duration: 0.68)) {
            completedShineX = 240
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                completedPop = false
            }
        }
    }

    private func triggerHoverSweep() {
        guard animOn, (mode == .play || mode == .download || mode == .update), !isUpdateLockedByRunningClient else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            hoverSweepX = -165
        }
        withAnimation(.easeOut(duration: 0.46)) {
            hoverSweepX = 220
        }
    }

    private func fireShockwave(color: Color, cleanStyle: Bool = false) {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            isCleanWave = cleanStyle
            burstColor = color
            wave1Expand = 0
            wave1Opacity = cleanStyle ? 1.0 : 0.92
            wave2Expand = 0
            wave2Opacity = 0.0
        }

        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: cleanStyle ? 0.96 : 0.88)) {
            wave1Expand = cleanStyle ? 30 : 24
            wave1Opacity = 0.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + (cleanStyle ? 0.12 : 0.15)) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                wave2Expand = 0
                wave2Opacity = cleanStyle ? 0.86 : 0.64
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: cleanStyle ? 0.90 : 0.82)) {
                wave2Expand = cleanStyle ? 22 : 16
                wave2Opacity = 0.0
            }
        }
    }

    private func triggerCleanBleachEffect() {
        cleanResetWorkItem?.cancel()
        if animOn {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                cleanBleachActive = true
                cleanWashOpacity = 0.68
            }
            withAnimation(.easeOut(duration: 0.72)) {
                cleanWashOpacity = 0.0
            }
        } else {
            cleanBleachActive = true
            cleanWashOpacity = 0.0
        }

        let work = DispatchWorkItem {
            withAnimation(animOn ? .easeInOut(duration: 0.38) : nil) {
                cleanBleachActive = false
            }
        }
        cleanResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.92, execute: work)
    }

    private func triggerBounceKick() {
        guard animOn else { return }
        bounceKick = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
            bounceKick = false
        }
    }

    private func handlePrimaryTap() {
        guard !isUpdateLockedByRunningClient else { return }
        cleanResetWorkItem?.cancel()
        cleanBleachActive = false
        cleanWashOpacity = 0.0
        if animOn {
            if mode == .download || mode == .update {
                fireShockwave(color: profile.isUltra ? ultraGreen : .yellow, cleanStyle: false)
            } else if mode == .play {
                fireShockwave(color: profile.isUltra ? ultraGreen : longAmber, cleanStyle: false)
            }
            triggerBounceKick()
        }
        onTap()
    }

    private func handleCleanTap() {
        guard mode == .play else { return }
        triggerCleanBleachEffect()
        if animOn {
            fireShockwave(color: .white, cleanStyle: true)
            triggerBounceKick()
        }
        onRightTap()
    }

    private func syncAmbientAnimations() {
        if animOn {
            pulseGlow = false
            idleGlow = false
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                idleGlow = true
            }
        } else {
            withAnimation(.linear(duration: 0.01)) {
                pulseGlow = false
                idleGlow = false
                wave1Opacity = 0
                wave2Opacity = 0
                shineOffset = -170
                hoverSweepX = -165
                completedShineX = -180
            }
        }
    }

    var body: some View {
        let isPlayPlate = (mode == .play || mode == .completed)
        let showLongPlay = !profile.isUltra && isPlayPlate
        let showLongUpd  = !profile.isUltra && !isPlayPlate
        let showUltraPlay = profile.isUltra && isPlayPlate
        let showUltraUpd  = profile.isUltra && !isPlayPlate
        let isActiveAccentMode = (mode == .update || mode == .completed || mode == .download || mode == .working)
        let isInteractive = (mode != .checking && mode != .working && mode != .completed && !isUpdateLockedByRunningClient)
        let isCleanVisual = (mode == .play) && (isRightPressed || cleanBleachActive)
        let effectiveAccent = isCleanVisual ? Color.white : (mode == .completed ? completedBorderColor : accentForMode)

        VStack(spacing: 0) {
            ZStack {
                ZStack {
                        if let img = FastAssetCache.shared.image(isHovered && showLongPlay ? "button_hover_play.png" : "button_play.png") {
                            Image(nsImage: img).resizable().opacity(showLongPlay ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showLongUpd ? "button_hover_update.png" : "button_update.png") {
                            Image(nsImage: img).resizable().opacity(showLongUpd ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showUltraPlay ? "button_hover_play_ultra.png" : "button_play_ultra.png") {
                            Image(nsImage: img).resizable().opacity(showUltraPlay ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showUltraUpd ? "button_hover_update_ultra.png" : "button_update_ultra.png") {
                            Image(nsImage: img).resizable().opacity(showUltraUpd ? 1 : 0)
                        }

                        // Rzadki szeroki shine pod katem co ~5s
                        if animOn && (mode == .play || mode == .download || mode == .update) && !isUpdateLockedByRunningClient {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.05),
                                            Color.white.opacity(0.24),
                                            Color.white.opacity(0.05),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 64, height: 120)
                                .rotationEffect(.degrees(24))
                                .offset(x: shineOffset)
                                .allowsHitTesting(false)

                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.08),
                                            Color.white.opacity(0.32),
                                            Color.white.opacity(0.08),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 48, height: 120)
                                .rotationEffect(.degrees(24))
                                .offset(x: hoverSweepX)
                                .allowsHitTesting(false)
                        }

                        // Przyciemnienie blokady, gdy okno gry jest uruchomione podczas oczekiwania na aktualizację
                        Color.black
                            .opacity(isUpdateLockedByRunningClient ? 0.45 : 0)
                            .allowsHitTesting(false)

                        // Pełna, soczysta zielona płyta celebracyjna "Zaktualizowano!" (spójna z SaveHeroButtonView "Zapisano!")
                        ZStack {
                            LinearGradient(
                                colors: [
                                    Color(red: 0.13, green: 0.77, blue: 0.37),
                                    Color(red: 0.08, green: 0.50, blue: 0.24)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )

                            VStack(spacing: 0) {
                                Rectangle()
                                    .fill(Color.white.opacity(0.20))
                                    .frame(height: 22)
                                Spacer(minLength: 0)
                            }

                            if animOn {
                                Rectangle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                .clear,
                                                Color.white.opacity(0.18),
                                                Color.white.opacity(0.58),
                                                Color.white.opacity(0.18),
                                                .clear
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: 56, height: 120)
                                    .rotationEffect(.degrees(24))
                                    .offset(x: completedShineX)
                                    .allowsHitTesting(false)
                            }

                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 19, weight: .bold))
                                    .scaleEffect(completedPop ? 1.24 : 1.0)
                                Text("Zaktualizowano!")
                                    .font(.system(size: 13.5, weight: .heavy))
                                    .tracking(0.2)
                            }
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                            .scaleEffect(mode == .completed ? 1.0 : 0.72)
                        }
                        .opacity(mode == .completed ? 1.0 : 0.0)
                        .allowsHitTesting(false)
                        .animation(animOn ? .easeInOut(duration: 0.36) : nil, value: mode == .completed)

                        // Biały/srebrny wyplowiały nalot dla trybu czystego klienta (PPM)
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isRightPressed ? 0.34 : 0.22),
                                Color(white: 0.86).opacity(isRightPressed ? 0.24 : 0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .opacity(isCleanVisual ? 1 : 0)
                        .allowsHitTesting(false)

                        // Błysk czystej bieli w momencie kliknięcia PPM
                        Color.white
                            .opacity(cleanWashOpacity)
                            .allowsHitTesting(false)

                        ZStack {
                            if let icPlay = FastAssetCache.shared.image("icon_play.png") {
                                Image(nsImage: icPlay)
                                    .resizable().scaledToFit().frame(width: 28, height: 28)
                                    .shadow(
                                        color: isCleanVisual
                                            ? Color.white.opacity(0.95)
                                            : (isHovered && isInteractive && animOn ? accentForMode.opacity(0.85) : .black.opacity(0.45)),
                                        radius: isCleanVisual ? 8 : (isHovered && isInteractive && animOn ? 6 : 2)
                                    )
                                    .opacity(mode == .play ? 1 : 0)
                                    .scaleEffect(mode == .play ? (isHovered && animOn ? 1.12 : 1.0) : 0.72)
                            }

                            if let icUpd = FastAssetCache.shared.image("icon_update.png") {
                                Image(nsImage: icUpd)
                                    .resizable().scaledToFit().frame(width: 28, height: 28)
                                    .shadow(
                                        color: isHovered && isInteractive && animOn ? accentForMode.opacity(0.85) : .black.opacity(0.45),
                                        radius: isHovered && isInteractive && animOn ? 6 : 2
                                    )
                                    .opacity((mode == .download || mode == .update) && !isUpdateLockedByRunningClient ? 1 : 0)
                                    .scaleEffect((mode == .download || mode == .update) && !isUpdateLockedByRunningClient ? (isHovered && animOn ? 1.12 : 1.0) : 0.72)
                            }

                            if isUpdateLockedByRunningClient {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.42))
                                    .shadow(color: .black.opacity(0.65), radius: 3)
                            }

                            if mode == .checking {
                                if let icUpd = FastAssetCache.shared.image("icon_update.png") {
                                    SpinningAssetView(image: icUpd, size: 28)
                                        .shadow(color: .black.opacity(0.45), radius: 2)
                                } else {
                                    SpinningSymbolView(systemName: "arrow.clockwise", size: 22)
                                        .foregroundColor(.white)
                                }
                            }
                        }
                    }
                    .frame(width: 184, height: 54)
                    .clipped()
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(
                                isCleanVisual
                                    ? Color.white.opacity(0.96)
                                    : (mode == .completed
                                        ? completedBorderColor.opacity(0.96)
                                        : effectiveAccent.opacity(isHovered && isInteractive ? (animOn ? 0.85 : 0.55) : 0)),
                                lineWidth: (isCleanVisual || mode == .completed) ? 2.0 : 1.5
                            )
                    )
                    .shadow(
                        color: isCleanVisual
                            ? Color.white.opacity(0.75)
                            : (mode == .completed
                                ? completedColor.opacity(0.76)
                                : (isHovered && isInteractive && animOn ? accentForMode.opacity(0.55) : .clear)),
                        radius: (isCleanVisual || mode == .completed) ? 14 : (isHovered && isInteractive && animOn ? 10 : 0),
                        y: isHovered && isInteractive && animOn ? 2 : 0
                    )
                    .animation(animOn ? .easeInOut(duration: 0.34) : nil, value: showLongPlay)
                    .animation(animOn ? .easeInOut(duration: 0.34) : nil, value: showUltraUpd)
                    .animation(animOn ? .easeInOut(duration: 0.36) : nil, value: mode)
                    .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.62) : nil, value: isHovered)
                .modifier(
                    MainPlatePressModifier(
                        isPressed: isPressed,
                        isHovered: isHovered,
                        isInteractive: isInteractive,
                        bounceKick: bounceKick,
                        animOn: animOn
                    )
                )
                .opacity(mode == .working ? 0 : (mode == .checking ? 0.92 : (isUpdateLockedByRunningClient ? 0.78 : 1.0)))
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)

                if mode != .working {
                    NativeClickOverlay(
                        isEnabled: isInteractive,
                        onClick: {
                            handlePrimaryTap()
                        },
                        onRightClick: mode == .play ? {
                            handleCleanTap()
                        } : nil,
                        onHoverChange: { hovering in
                            isHovered = hovering
                            if hovering {
                                triggerHoverSweep()
                            }
                        },
                        onPressChange: { pressed in
                            isPressed = pressed
                        },
                        onRightPressChange: { rightPressed in
                            withAnimation(animOn ? .easeOut(duration: 0.14) : nil) {
                                isRightPressed = rightPressed
                            }
                        }
                    )
                }

                if mode == .working {
                    ExeProgressBarView(
                        progress: progressValue,
                        totalBytes: totalBytes,
                        speedMBps: speedMBps,
                        isUltra: profile.isUltra
                    )
                    .transition(.opacity)
                }
            }
            .frame(width: 184, height: 54)
            .animation(animOn ? .easeInOut(duration: 0.20) : nil, value: mode == .working)

            // Podpis pod przyciskiem (z animowanymi kropkami dla "Pobieranie plików")
            Group {
                if mode == .working && totalBytes > 0 {
                    if animOn {
                        TimelineView(.periodic(from: .now, by: 0.36)) { ctx in
                            let step = (Int(floor(ctx.date.timeIntervalSinceReferenceDate / 0.36)) % 3) + 1
                            HStack(spacing: 0) {
                                Text("Pobieranie plików")
                                HStack(spacing: 0) {
                                    Text(".").opacity(step >= 1 ? 1 : 0)
                                    Text(".").opacity(step >= 2 ? 1 : 0)
                                    Text(".").opacity(step >= 3 ? 1 : 0)
                                }
                                .animation(.easeInOut(duration: 0.12), value: step)
                            }
                            .padding(.leading, 4)
                        }
                    } else {
                        Text("Pobieranie plików...")
                    }
                } else {
                    Text(isCleanVisual ? "Czysty klient" : (mode == .completed ? "Gotowe do gry!" : label))
                }
            }
            .font(.system(size: (mode == .working && totalBytes == 0) ? 11.5 : 13.5, weight: .bold))
            .foregroundColor(
                isCleanVisual
                    ? .white
                    : (isUpdateLockedByRunningClient
                        ? Color(red: 1.0, green: 0.78, blue: 0.42)
                        : (mode == .completed ? Color(red: 0.53, green: 0.96, blue: 0.67) : (mode == .working ? Color(white: 0.86) : .white)))
            )
            .shadow(color: isCleanVisual ? Color.white.opacity(0.75) : .black, radius: isCleanVisual ? 6 : 3)
            .lineLimit(1)
            .minimumScaleFactor(0.76)
            .frame(width: 212, height: 20)
            .padding(.top, 8)
            .animation(animOn ? .easeOut(duration: 0.20) : nil, value: label)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isCleanVisual)

            // Szufladka pod podpisem (poszerzony obszar klipowania 208pt -> zero ucinania hovera i badge)
            VStack(spacing: 5) {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, accentForMode.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 176, height: 1)
                    .padding(.top, 6)

                if mode == .working {
                    VStack(spacing: 7) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(accentForMode)
                                .frame(width: 6, height: 6)
                                .shadow(color: accentForMode, radius: 3.5)

                            if totalBytes > 0 {
                                HStack(spacing: 3) {
                                    Text(formatBytes(downloadedBytes))
                                        .foregroundColor(.white.opacity(0.98))
                                    Text("/")
                                        .foregroundColor(.white.opacity(0.45))
                                    Text(formatBytes(totalBytes))
                                        .foregroundColor(.white.opacity(0.76))
                                }
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            } else {
                                Text(progressValue >= 0.9 ? "Finalizacja..." : "Inicjalizacja...")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            }
                        }
                        .frame(maxWidth: 196)

                        Button(action: onCancel) {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .heavy))
                                Text("Anuluj")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(
                                        LinearGradient(
                                            colors: isCancelHovered
                                                ? [Color(red: 0.96, green: 0.24, blue: 0.24), Color(red: 0.76, green: 0.12, blue: 0.14)]
                                                : [Color(red: 0.82, green: 0.18, blue: 0.18), Color(red: 0.62, green: 0.10, blue: 0.12)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color(red: 1.0, green: 0.48, blue: 0.48).opacity(isCancelHovered ? 0.88 : 0.44), lineWidth: 0.9)
                            )
                            .scaleEffect(isCancelHovered && animOn ? 1.055 : 1.0)
                            .shadow(
                                color: Color.red.opacity(isCancelHovered ? (animOn ? 0.58 : 0.28) : 0.20),
                                radius: isCancelHovered ? 7 : 3
                            )
                            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: isCancelHovered)
                        }
                        .buttonStyle(.plain)
                        .onHover { isCancelHovered = $0 }
                    }
                    .frame(width: 196)
                } else if mode == .update && !isUpdateLockedByRunningClient {
                    VStack(spacing: 5) {
                        HStack(spacing: 6) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 9.2, weight: .bold))
                                Text(state.deltaDownloadBytes > 0 ? formatBytes(state.deltaDownloadBytes) : "Aktualizacja")
                                    .font(.system(size: 9.8, weight: .heavy))
                                    .lineLimit(1)
                            }
                            .foregroundColor(.black)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(profile.isUltra ? ultraGreen : Color(red: 0.98, green: 0.78, blue: 0.16))
                            .cornerRadius(5)

                            if !updateChangelogItems.isEmpty {
                                Button(action: onOpenUpdateChangelog) {
                                    HStack(spacing: 3.5) {
                                        Image(systemName: "doc.text.fill")
                                            .font(.system(size: 9.0, weight: .bold))
                                        Text("Zmiany")
                                            .font(.system(size: 9.8, weight: .bold))
                                            .lineLimit(1)
                                    }
                                    .foregroundColor(.white.opacity(0.95))
                                    .padding(.horizontal, 8)
                                    .frame(height: 22)
                                    .background(Color.white.opacity(0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke((profile.isUltra ? ultraGreen : Color(red: 0.98, green: 0.78, blue: 0.16)).opacity(0.58), lineWidth: 1)
                                    )
                                    .cornerRadius(5)
                                }
                                .buttonStyle(.plain)
                                .launcherHover(profile.isUltra ? ultraGreen : .yellow)
                                .help("Zobacz listę zmian przed aktualizacją")
                            }
                        }

                        if let scope = updateScopeText {
                            Text(scope)
                                .font(.system(size: 10.0, weight: .bold))
                                .foregroundColor(.white.opacity(0.90))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .shadow(color: .black, radius: 2)
                        }
                    }
                    .frame(width: 204)
                } else {
                    if let badge = drawerBadgeText {
                        HStack(spacing: 4) {
                            Image(systemName: isUpdateLockedByRunningClient ? "lock.fill" : (mode == .completed ? "checkmark.seal.fill" : "arrow.down.circle.fill"))
                                .font(.system(size: 9.5))
                            Text(badge)
                                .font(.system(size: 9.2, weight: .heavy))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(
                            isUpdateLockedByRunningClient
                                ? Color(red: 0.98, green: 0.65, blue: 0.24)
                                : (mode == .completed ? completedBorderColor : (profile.isUltra ? ultraGreen : Color.yellow))
                        )
                        .cornerRadius(4)
                    }

                    if let sub = drawerSubText {
                        Text(sub)
                            .font(.system(size: 10.2, weight: .semibold))
                            .foregroundColor(
                                isUpdateLockedByRunningClient
                                    ? Color(red: 1.0, green: 0.80, blue: 0.48)
                                    : accentForMode
                            )
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .shadow(color: .black, radius: 2)
                    }
                }
            }
            .frame(width: 208, height: drawerTargetHeight, alignment: .top)
            .opacity(drawerTargetHeight > 0 ? 1 : 0)
            .clipped()
            .padding(.horizontal, -12)
            .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.88) : nil, value: drawerTargetHeight)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background {
            tileBackgroundView(
                isCleanVisual: isCleanVisual,
                isActiveAccentMode: isActiveAccentMode,
                isPlayMode: mode == .play,
                accentForMode: accentForMode,
                launcherThemeColor: launcherThemeColor,
                pulseGlow: pulseGlow,
                idleGlow: idleGlow,
                animOn: animOn,
                isUltra: profile.isUltra,
                cleanWashOpacity: cleanWashOpacity
            )
        }
        .overlay {
            tileBorderOverlay(
                isCleanVisual: isCleanVisual,
                isActiveAccentMode: isActiveAccentMode,
                isPlayMode: mode == .play,
                isThickMode: mode == .update || mode == .completed || mode == .working,
                accentForMode: mode == .completed ? completedBorderColor : accentForMode,
                launcherThemeColor: launcherThemeColor,
                animOn: animOn,
                pulseGlow: pulseGlow,
                idleGlow: idleGlow
            )
        }
        .saturation(isCleanVisual ? 0.0 : 1.0)
        .brightness(isCleanVisual ? 0.07 : 0.0)
        .overlay {
            shockwaveOverlay(
                burstColor: burstColor,
                isCleanWave: isCleanWave,
                wave1Expand: wave1Expand,
                wave1Opacity: wave1Opacity,
                wave2Expand: wave2Expand,
                wave2Opacity: wave2Opacity
            )
        }
        .modifier(
            TileDualShadow(
                isCleanVisual: isCleanVisual,
                isActiveAccentMode: isActiveAccentMode,
                isPlayMode: mode == .play,
                isCompletedMode: mode == .completed,
                accentForMode: accentForMode,
                launcherThemeColor: launcherThemeColor,
                animOn: animOn,
                pulseGlow: pulseGlow,
                idleGlow: idleGlow
            )
        )
        .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.88) : nil, value: drawerTargetHeight)
        .animation(animOn ? .easeOut(duration: 0.20) : nil, value: isCleanVisual)
        .onChange(of: mode) { oldMode, newMode in
            if newMode == .working || newMode == .checking || newMode == .completed {
                isPressed = false
                isRightPressed = false
                isHovered = false
                cleanResetWorkItem?.cancel()
                cleanBleachActive = false
                cleanWashOpacity = 0.0
            }
            if newMode == .completed {
                triggerCompletedShine()
                fireShockwave(color: completedColor, cleanStyle: false)
            } else if oldMode == .completed && newMode == .play {
                fireShockwave(color: profile.isUltra ? ultraGreen : longAmber, cleanStyle: false)
            }
        }
        .onChange(of: animOn) { _, _ in
            syncAmbientAnimations()
        }
        .task(id: shineLoopActive) {
            guard shineLoopActive else { return }
            try? await Task.sleep(for: .seconds(2.0))
            while !Task.isCancelled && shineLoopActive {
                triggerShine()
                try? await Task.sleep(for: .seconds(5.2))
            }
        }
        .onAppear(perform: handleOnAppear)
    }

    private func handleOnAppear() {
        syncAmbientAnimations()
        if mode == .completed {
            triggerCompletedShine()
        }
    }

    private func tileBackgroundView(
        isCleanVisual: Bool,
        isActiveAccentMode: Bool,
        isPlayMode: Bool,
        accentForMode: Color,
        launcherThemeColor: Color,
        pulseGlow: Bool,
        idleGlow: Bool,
        animOn: Bool,
        isUltra: Bool,
        cleanWashOpacity: Double
    ) -> some View {
        let glowColor: Color = isCleanVisual ? .white : (isActiveAccentMode ? accentForMode : launcherThemeColor)
        let glowWidth: CGFloat = isCleanVisual ? 3.8 : 3.0
        let glowBlur: CGFloat
        if isCleanVisual {
            glowBlur = 12
        } else if isActiveAccentMode {
            glowBlur = pulseGlow ? 10 : 4
        } else {
            glowBlur = idleGlow ? 11 : 4
        }
        let glowOpacity: Double
        if isCleanVisual {
            glowOpacity = 0.92
        } else if !animOn {
            glowOpacity = 0
        } else if isActiveAccentMode {
            glowOpacity = pulseGlow ? 0.72 : 0.24
        } else if isPlayMode {
            glowOpacity = idleGlow ? 0.68 : 0.18
        } else {
            glowOpacity = 0
        }
        let washGradient = LinearGradient(
            colors: [Color.white.opacity(0.24), Color(white: 0.75).opacity(0.16)],
            startPoint: .top,
            endPoint: .bottom
        )

        return ZStack {
            RoundedRectangle(cornerRadius: 8)
                .stroke(glowColor, lineWidth: glowWidth)
                .blur(radius: glowBlur)
                .opacity(glowOpacity)
                .allowsHitTesting(false)

            if let fLong = FastAssetCache.shared.image("bg_button_update.png") {
                Image(nsImage: fLong).resizable().opacity(isUltra ? 0 : 0.92).cornerRadius(8)
            }
            if let fUltra = FastAssetCache.shared.image("bg_button_update_ultra.png") {
                Image(nsImage: fUltra).resizable().opacity(isUltra ? 0.92 : 0).cornerRadius(8)
            }

            RoundedRectangle(cornerRadius: 8)
                .fill(washGradient)
                .opacity(isCleanVisual ? 1 : 0)
                .allowsHitTesting(false)

            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(cleanWashOpacity * 0.55))
                .allowsHitTesting(false)
        }
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isUltra)
    }

    private func tileBorderOverlay(
        isCleanVisual: Bool,
        isActiveAccentMode: Bool,
        isPlayMode: Bool,
        isThickMode: Bool,
        accentForMode: Color,
        launcherThemeColor: Color,
        animOn: Bool,
        pulseGlow: Bool,
        idleGlow: Bool
    ) -> some View {
        let strokeColor: Color
        if isCleanVisual {
            strokeColor = Color.white.opacity(0.95)
        } else if isActiveAccentMode {
            strokeColor = accentForMode.opacity(animOn ? (pulseGlow ? 0.90 : 0.40) : 0.60)
        } else if isPlayMode {
            strokeColor = launcherThemeColor.opacity(animOn ? (idleGlow ? 0.86 : 0.34) : 0.42)
        } else {
            strokeColor = Color.white.opacity(0.18)
        }

        let width: CGFloat
        if isCleanVisual {
            width = 2.0
        } else if isThickMode {
            width = 1.6
        } else if isPlayMode {
            width = 1.5
        } else {
            width = 1.0
        }

        return RoundedRectangle(cornerRadius: 8)
            .stroke(strokeColor, lineWidth: width)
    }

    private func shockwaveOverlay(
        burstColor: Color,
        isCleanWave: Bool,
        wave1Expand: CGFloat,
        wave1Opacity: Double,
        wave2Expand: CGFloat,
        wave2Opacity: Double
    ) -> some View {
        let r1: CGFloat = 8 + wave1Expand * 0.45
        let r2: CGFloat = 8 + wave2Expand * 0.45
        let w1Base: CGFloat = isCleanWave ? 4.2 : 2.6
        let w1Outer: CGFloat = max(0.8, w1Base - wave1Expand * 0.1)
        let w1InnerBase: CGFloat = isCleanWave ? 2.6 : 1.8
        let w1Inner: CGFloat = max(0.6, w1InnerBase - wave1Expand * 0.06)
        let w2Base: CGFloat = isCleanWave ? 2.0 : 1.4
        let w2Width: CGFloat = max(0.5, w2Base - wave2Expand * 0.06)
        let w1Blur: CGFloat = isCleanWave ? 7.0 : 4.5
        let w2Blur: CGFloat = isCleanWave ? 2.2 : 1.5
        let w1OuterOpacity: Double = wave1Opacity * (isCleanWave ? 0.95 : 0.85)
        let w1InnerColor: Color = burstColor.opacity(isCleanWave ? 1.0 : 0.95)
        let w2Color: Color = isCleanWave ? Color(white: 0.90).opacity(0.92) : burstColor.opacity(0.75)

        return ZStack {
            RoundedRectangle(cornerRadius: r1)
                .stroke(burstColor, lineWidth: w1Outer)
                .blur(radius: w1Blur)
                .padding(-wave1Expand)
                .opacity(w1OuterOpacity)

            RoundedRectangle(cornerRadius: r1)
                .stroke(w1InnerColor, lineWidth: w1Inner)
                .padding(-wave1Expand)
                .opacity(wave1Opacity)

            RoundedRectangle(cornerRadius: r2)
                .stroke(w2Color, lineWidth: w2Width)
                .blur(radius: w2Blur)
                .padding(-wave2Expand)
                .opacity(wave2Opacity)
        }
        .allowsHitTesting(false)
    }

    private struct TileDualShadow: ViewModifier {
        let isCleanVisual: Bool
        let isActiveAccentMode: Bool
        let isPlayMode: Bool
        let isCompletedMode: Bool
        let accentForMode: Color
        let launcherThemeColor: Color
        let animOn: Bool
        let pulseGlow: Bool
        let idleGlow: Bool

        func body(content: Content) -> some View {
            let c1: Color
            let c2: Color
            if isCleanVisual {
                c1 = Color.white.opacity(0.62)
                c2 = Color.white.opacity(0.36)
            } else if isActiveAccentMode {
                c1 = accentForMode.opacity(animOn ? (pulseGlow ? 0.50 : 0.18) : 0.22)
                c2 = accentForMode.opacity(animOn ? (pulseGlow ? 0.30 : 0.08) : 0)
            } else if isPlayMode && animOn {
                c1 = launcherThemeColor.opacity(idleGlow ? 0.52 : 0.15)
                c2 = launcherThemeColor.opacity(idleGlow ? 0.36 : 0.07)
            } else {
                c1 = .clear
                c2 = .clear
            }

            let r1: CGFloat
            let r2: CGFloat
            if isCleanVisual {
                r1 = 18
                r2 = 32
            } else if isCompletedMode {
                r1 = 16
                r2 = 28
            } else if isPlayMode {
                r1 = idleGlow ? 14 : 5
                r2 = idleGlow ? 28 : 10
            } else {
                r1 = 12
                r2 = 22
            }

            return content
                .shadow(color: c1, radius: r1)
                .shadow(color: c2, radius: r2)
        }
    }
}
