import SwiftUI
import AppKit

// MARK: - Szeroki pasek postepu self-updatera (styl jak na glownym ekranie, bez ramki w tle)

private struct SelfUpdateWideProgressBarView: View {
    let progress: Double
    let totalBytes: Int64
    let speedMBps: Double
    let isDownloadingStage: Bool
    let isUltra: Bool
    let width: CGFloat
    let height: CGFloat

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var sweepPhase: CGFloat = -0.35
    @State private var indeterminatePhase: CGFloat = -0.65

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
        let isDeterminate = totalBytes > 0 || !isDownloadingStage

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.055, green: 0.060, blue: 0.066),
                                Color(red: 0.11, green: 0.115, blue: 0.128)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Tryb pobierania / weryfikacji / instalacji (determinate)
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
                                    colors: [.clear, Color.white.opacity(0.36), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 88)
                            .offset(x: sweepPhase * w)
                    }
                }
                .frame(width: max(0, (w - 2) * clamped), height: h - 2)
                .clipped()
                .cornerRadius(5)
                .padding(1)
                .opacity(isDeterminate ? 1 : 0)
                .animation(animOn ? .easeOut(duration: 0.18) : nil, value: clamped)

                // Tryb przygotowania (indeterminate shimmer)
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
                            .frame(width: w * 0.56, height: h - 2)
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
                .cornerRadius(5)
                .padding(1)
                .opacity(isDeterminate ? 0 : 1)

                // Napisy % i predkosc na srodku paska
                ZStack {
                    VStack(spacing: 1.5) {
                        Text("\(percent)%")
                            .font(.system(size: 19, weight: .heavy))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        if isDownloadingStage && speedMBps > 0.05 {
                            Text(String(format: "%.1f MB/s", speedMBps))
                                .font(.system(size: 10.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundColor(Color(white: 0.92))
                        }
                    }
                    .opacity(isDeterminate ? 1 : 0)

                    HStack(spacing: 7) {
                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 14)
                            .foregroundColor(accentBright)
                        Text("Przygotowanie...")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .opacity(isDeterminate ? 0 : 1)
                }
                .shadow(color: .black.opacity(0.95), radius: 2.5, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(animOn ? .easeOut(duration: 0.14) : nil, value: isDeterminate)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isUltra ? accentMain.opacity(0.68) : accentMain.opacity(0.58),
                    lineWidth: 1.3
                )
        )
        .shadow(color: accentMain.opacity(0.28), radius: 14, y: 3)
        .shadow(color: .black.opacity(0.55), radius: 8, y: 4)
        .id(animOn)
        .onAppear {
            guard animOn else { return }
            sweepPhase = -0.35
            indeterminatePhase = -0.65
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                sweepPhase = 1.35
            }
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                indeterminatePhase = 1.08
            }
        }
    }
}

// MARK: - Pelnoekranowy widok startowy i delta self-updater launchera

struct LauncherSelfUpdateOverlayView: View {
    let phase: LauncherStartupPhase
    let isUltraTheme: Bool
    let celebrationVersion: String
    let updateInfo: LauncherUpdateInfo?
    let canWriteBaseDir: Bool
    let progress: Double
    let bytesDone: Int64
    let bytesTotal: Int64
    let speedMBps: Double
    let restartCountdown: Int
    let statusText: String
    let errorMessage: String?
    let isServerUnreachable: Bool
    let isCancelLocked: Bool
    let onContinueOffline: () -> Void
    let onRetryOnline: () -> Void
    let onStartUpdate: () -> Void
    let onCancelUpdate: () -> Void
    let onSkipUpdate: () -> Void
    let onOpenReleases: () -> Void
    let onOpenChangelog: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var isPressed = false
    @State private var bounceKick = false
    @State private var isStartingTransition = false
    @State private var impactFlashOpacity: Double = 0
    @State private var isCancelHovered = false
    @State private var isCancelPressed = false
    @State private var idleGlow = false
    @State private var checkPulse = false
    @State private var shineOffset: CGFloat = -220
    @State private var hoverSweepOffset: CGFloat = -220
    @State private var completedShineOffset: CGFloat = -240
    @State private var completedCheckPop = false
    @State private var countdownPop = false
    @State private var wave1Expand: CGFloat = 0
    @State private var wave1Opacity: Double = 0
    @State private var wave2Expand: CGFloat = 0
    @State private var wave2Opacity: Double = 0
    @State private var waveIsSuccess = false
    @State private var celebScale: CGFloat = 0.84
    @State private var celebRingExpand: CGFloat = 0
    @State private var celebRingOpacity: Double = 0

    private let actionWidth: CGFloat = 312
    private let actionHeight: CGFloat = 60

    private var accentColor: Color {
        isUltraTheme ? Color(red: 0.545, green: 0.890, blue: 0.227) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var accentWarmGlow: Color {
        isUltraTheme ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.98, green: 0.62, blue: 0.16)
    }

    private var completedColor: Color {
        Color(red: 0.13, green: 0.77, blue: 0.37)
    }

    private var completedBorderColor: Color {
        Color(red: 0.53, green: 0.94, blue: 0.67)
    }

    private var isCompletedStage: Bool {
        phase == .updating && restartCountdown > 0
    }

    private var isVerifyingOrInstalling: Bool {
        isCancelLocked
    }

    private var isDownloadingStage: Bool {
        phase == .updating && !isCompletedStage && !isVerifyingOrInstalling
    }

    private var activeDividerColor: Color {
        isCompletedStage ? completedColor : accentColor
    }

    private var shineLoopActive: Bool {
        animOn && phase == .updateAvailable && !isStartingTransition
    }

    private func triggerShine() {
        guard animOn, phase == .updateAvailable, !isStartingTransition else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { shineOffset = -220 }
        withAnimation(.easeInOut(duration: 0.95)) { shineOffset = 250 }
    }

    private func triggerHoverSweep() {
        guard animOn, phase == .updateAvailable, canWriteBaseDir, !isStartingTransition else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { hoverSweepOffset = -220 }
        withAnimation(.easeOut(duration: 0.48)) { hoverSweepOffset = 250 }
    }

    private func triggerCompletedCelebration() {
        guard animOn else { return }
        fireShockwave(successStyle: true)
        completedCheckPop = true
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { completedShineOffset = -240 }
        withAnimation(.easeOut(duration: 0.72)) { completedShineOffset = 260 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.66)) {
                completedCheckPop = false
            }
        }
    }

    private func triggerCountdownPop() {
        guard animOn else { return }
        countdownPop = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
                countdownPop = false
            }
        }
    }

    private func fireShockwave(successStyle: Bool = false) {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            waveIsSuccess = successStyle
            wave1Expand = 0
            wave1Opacity = successStyle ? 0.96 : 0.92
            wave2Expand = 0
            wave2Opacity = 0.0
        }
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: successStyle ? 0.92 : 0.78)) {
            wave1Expand = successStyle ? 34 : 28
            wave1Opacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                wave2Expand = 0
                wave2Opacity = successStyle ? 0.76 : 0.66
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: successStyle ? 0.86 : 0.72)) {
                wave2Expand = successStyle ? 24 : 18
                wave2Opacity = 0
            }
        }
    }

    private func handleStartUpdateTap() {
        guard phase == .updateAvailable, canWriteBaseDir, !isStartingTransition else { return }
        isStartingTransition = true
        isPressed = false
        if animOn {
            bounceKick = true
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { impactFlashOpacity = 0.42 }
            withAnimation(.easeOut(duration: 0.34)) { impactFlashOpacity = 0 }
            fireShockwave(successStyle: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                bounceKick = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                isStartingTransition = false
                onStartUpdate()
            }
        } else {
            isStartingTransition = false
            onStartUpdate()
        }
    }

    private func syncPhaseAnimations() {
        if phase != .updateAvailable {
            isStartingTransition = false
            isPressed = false
        }
        if animOn {
            idleGlow = false
            checkPulse = false
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                idleGlow = true
            }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                checkPulse = true
            }
            if phase == .celebration {
                celebScale = 0.82
                celebRingExpand = 0
                celebRingOpacity = 0.95
                withAnimation(.spring(response: 0.52, dampingFraction: 0.64)) {
                    celebScale = 1.0
                }
                withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 1.05)) {
                    celebRingExpand = 64
                    celebRingOpacity = 0.0
                }
            }
        } else {
            idleGlow = false
            checkPulse = false
            celebScale = 1.0
            celebRingOpacity = 0.0
        }
    }

    private func launcherIconView(size: CGFloat, dimmed: Bool = false, glowing: Bool = true) -> some View {
        ZStack {
            if glowing {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (isCompletedStage ? completedColor : accentWarmGlow)
                                    .opacity(animOn ? (idleGlow ? 0.38 : 0.20) : 0.26),
                                (isCompletedStage ? completedColor : accentWarmGlow).opacity(0.0)
                            ],
                            center: .center,
                            startRadius: size * 0.12,
                            endRadius: size * 0.86
                        )
                    )
                    .frame(width: size * 1.65, height: size * 1.65)
                    .animation(animOn ? .easeInOut(duration: 0.42) : nil, value: isCompletedStage)
            }

            if let icon = FastAssetCache.shared.image("icon_launcher.png", maxPixel: 512) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
                    .saturation(dimmed ? 0.25 : 1.0)
                    .opacity(dimmed ? 0.62 : 1.0)
                    .shadow(color: .black.opacity(0.72), radius: 18, y: 8)
                    .shadow(
                        color: glowing
                            ? (isCompletedStage ? completedColor : accentWarmGlow).opacity(0.28)
                            : .clear,
                        radius: 16
                    )
            } else {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: size * 0.55, weight: .bold))
                    .foregroundColor(dimmed ? .gray : accentColor)
                    .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
    }

    var body: some View {
        ZStack {
            backgroundLayer
            phaseContentLayer
        }
        .frame(width: 880, height: 520)
        .clipped()
        .onAppear {
            syncPhaseAnimations()
            if isCompletedStage {
                triggerCompletedCelebration()
                triggerCountdownPop()
            }
        }
        .onChange(of: phase) { _, _ in syncPhaseAnimations() }
        .onChange(of: animOn) { _, _ in syncPhaseAnimations() }
        .onChange(of: isCompletedStage) { _, newVal in
            if newVal {
                triggerCompletedCelebration()
            }
        }
        .onChange(of: restartCountdown) { _, newVal in
            if newVal > 0 {
                triggerCountdownPop()
            }
        }
        .task(id: shineLoopActive) {
            guard shineLoopActive else { return }
            while !Task.isCancelled && shineLoopActive {
                try? await Task.sleep(for: .seconds(4.8))
                guard !Task.isCancelled && shineLoopActive else { break }
                triggerShine()
            }
        }
    }

    // MARK: - Warstwy glowne

    @ViewBuilder
    private var backgroundLayer: some View {
        // Tlo domyslnego serwera + przyciemnienie / rozmycie
        if let bg = FastAssetCache.shared.image(isUltraTheme ? "background_ultra.jpg" : "background.jpg", maxPixel: 1760) {
            let blurRadius: CGFloat = animOn ? (phase == .checking || phase == .offline ? 7 : 3.5) : 0
            Image(nsImage: bg)
                .resizable()
                .scaledToFill()
                .frame(width: 880, height: 520)
                .clipped()
                .blur(radius: blurRadius)
                .scaleEffect(1.04)
        } else {
            Color.black
        }

        RadialGradient(
            colors: [
                Color.black.opacity(phase == .offline ? 0.58 : 0.42),
                Color.black.opacity(0.84)
            ],
            center: .center,
            startRadius: 80,
            endRadius: 520
        )
    }

    @ViewBuilder
    private var phaseContentLayer: some View {
        // Tresc poszczegolnych faz
        Group {
            switch phase {
            case .celebration:
                celebrationPhaseView
            case .checking:
                checkingPhaseView
            case .offline:
                offlinePhaseView
            case .updateAvailable, .updating:
                updatePhaseView
            case .ready:
                EmptyView()
            }
        }
    }

    // MARK: - Widoki faz startowych

    private var celebrationPhaseView: some View {
        VStack(spacing: 14) {
            ZStack {
                if animOn && celebRingOpacity > 0.005 {
                    let ringDiameter: CGFloat = 132 + celebRingExpand * 2
                    Circle()
                        .stroke(accentWarmGlow.opacity(celebRingOpacity), lineWidth: 2.5)
                        .frame(width: ringDiameter, height: ringDiameter)
                        .blur(radius: 0.6)
                }
                launcherIconView(size: 132, dimmed: false, glowing: true)
                    .scaleEffect(celebScale)
            }

            Text("AKTUALIZACJA ZAKOŃCZONA")
                .font(.system(size: 10.5, weight: .black))
                .tracking(1.6)
                .foregroundColor(accentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(accentColor.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(accentColor.opacity(0.45), lineWidth: 1)
                )
                .cornerRadius(4)

            Text("Zaktualizowano do v\(celebrationVersion)!")
                .font(.system(size: 24, weight: .black))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.75), radius: 6, y: 2)

            Text("Uruchamianie launchera...")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.68))
        }
    }

    private var checkingPhaseView: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.22), lineWidth: 2)
                    .frame(width: 144, height: 144)
                if animOn {
                    Circle()
                        .trim(from: 0.0, to: 0.34)
                        .stroke(accentWarmGlow, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                        .frame(width: 144, height: 144)
                        .rotationEffect(.degrees(checkPulse ? 360 : 0))
                        .animation(.linear(duration: 1.25).repeatForever(autoreverses: false), value: checkPulse)
                }
                launcherIconView(size: 116, dimmed: false, glowing: true)
                    .scaleEffect(animOn && checkPulse ? 1.03 : 0.99)
            }

            VStack(spacing: 5) {
                Text("Sprawdzanie połączenia i aktualizacji...")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white.opacity(0.94))
                Text("XXXOTS Launcher • v\(Tuning.currentLauncherVersion)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.50))
            }
        }
    }

    private var offlinePhaseView: some View {
        let retryTint: Color = isUltraTheme ? .green : .orange

        return VStack(spacing: 15) {
            ZStack(alignment: .bottomTrailing) {
                launcherIconView(size: 112, dimmed: true, glowing: false)
                Image(systemName: "wifi.slash")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.42))
                    .padding(7)
                    .background(Color(red: 0.14, green: 0.08, blue: 0.08).opacity(0.95))
                    .overlay(Circle().stroke(Color(red: 1.0, green: 0.42, blue: 0.40).opacity(0.75), lineWidth: 1.2))
                    .clipShape(Circle())
                    .offset(x: 6, y: 6)
            }

            VStack(spacing: 5) {
                Text(isServerUnreachable ? "Serwer aktualizacji nie odpowiada" : "Brak połączenia z internetem")
                    .font(.system(size: 19, weight: .black))
                    .foregroundColor(.white)
                Text("Ponawiam próbę co kilka sekund. Możesz też wejść bez sprawdzania aktualizacji.")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.68))
            }

            Button {
                onRetryOnline()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .bold))
                    Text("Sprawdź teraz")
                        .font(.system(size: 12.5, weight: .bold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(retryTint)
            .controlSize(.regular)
            .launcherHover(accentColor)

            Button("Kontynuuj mimo to") {
                onContinueOffline()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .launcherHover(.white)
        }
    }

    // MARK: - Widok aktualizacji (updateAvailable / updating)

    private var updatePhaseView: some View {
        let isUpdating = (phase == .updating)
        let isCompleted = isCompletedStage
        let isInteractive = (!isUpdating && canWriteBaseDir && !isStartingTransition)
        let showError = (!isUpdating && (errorMessage != nil || !canWriteBaseDir))
        let effectiveError: String? = errorMessage ?? (!canWriteBaseDir
            ? "Brak praw zapisu w katalogu launchera. Przenieś aplikację (np. do Applications) lub pobierz nową wersję ręcznie."
            : nil)

        return VStack(spacing: 0) {
            // Duze logo launchera 180x180 (rosnie w gore; dolna krawedz stala 16pt nad slotem 312x60)
            launcherIconView(size: 180, dimmed: false, glowing: true)
                .padding(.bottom, 16)

            // Wspolny slot 312x60 (stala pozycja Y: przycisk <-> pasek postepu <-> ZAKTUALIZOWANO)
            updateActionSlotView(
                isUpdating: isUpdating,
                isCompleted: isCompleted,
                isInteractive: isInteractive
            )

            // Stala strefa podpisow 72pt pod przyciskiem / paskiem (0px skoku miedzy stanami)
            updateCaptionZoneView(isUpdating: isUpdating, isCompleted: isCompleted)

            // Staly slot akcji: blad LUB [Co nowego? | Pomiń / Anuluj] na identycznej wysokosci
            if showError, let errMsg = effectiveError {
                updateErrorBoxView(errMsg: errMsg)
            } else {
                updateSecondaryActionsView(isUpdating: isUpdating, isCompleted: isCompleted)
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 46)
        .padding(.horizontal, 24)
        .frame(width: 880, height: 520, alignment: .top)
    }

    private func updateActionSlotView(isUpdating: Bool, isCompleted: Bool, isInteractive: Bool) -> some View {
        ZStack {
            // 1) Przycisk "Aktualizuj launcher"
            updateButtonPlateView(isUpdating: isUpdating, isInteractive: isInteractive)

            // 2) Szeroki pasek postepu (bez tla / kafelka)
            updateProgressBarLayer(isUpdating: isUpdating, isCompleted: isCompleted)

            // 3) Zielony przycisk "ZAKTUALIZOWANO" z ptaszkiem po ukonczeniu
            completedPlateView(isCompleted: isCompleted)

            // Podwojna fala uderzeniowa (klikniecie / sukces)
            shockwaveLayers

            // Natywna warstwa klikniecia (taktilny press/release bez opoznien SwiftUI)
            if !isUpdating {
                nativeClickLayer(isInteractive: isInteractive)
            }
        }
        .frame(width: actionWidth, height: actionHeight)
    }

    private func updateButtonPlateView(isUpdating: Bool, isInteractive: Bool) -> some View {
        let activeHover = isHovered && isInteractive
        let activeHoverAnim = activeHover && animOn
        let activePress = isPressed && isInteractive

        let plateScale: CGFloat
        if !animOn {
            plateScale = 1.0
        } else if activePress {
            plateScale = 0.93
        } else if bounceKick {
            plateScale = 1.065
        } else if activeHover {
            plateScale = 1.035
        } else {
            plateScale = 1.0
        }

        let plateYOffset: CGFloat
        if !animOn {
            plateYOffset = 0
        } else if activePress {
            plateYOffset = 2.5
        } else if activeHover {
            plateYOffset = -1.5
        } else {
            plateYOffset = 0
        }

        let normalAsset = isUltraTheme ? "button_update_ultra.png" : "button_update.png"
        let hoverAsset = isUltraTheme ? "button_hover_update_ultra.png" : "button_hover_update.png"
        let borderOpacity: Double = activeHover ? 0.96 : (idleGlow ? 0.72 : 0.44)
        let borderWidth: CGFloat = activeHover ? 1.9 : 1.3
        let plateBrightness: Double = activePress ? -0.06 : (activeHover ? 0.06 : 0.0)
        let glowOpacity: Double = animOn ? (activeHover ? 0.62 : (idleGlow ? 0.46 : 0.24)) : 0.28
        let glowRadius: CGFloat = activeHover ? 20 : 12
        let glowY: CGFloat = activeHover ? 3 : 2
        let iconShadowColor: Color = activeHoverAnim ? accentWarmGlow.opacity(0.85) : Color.black.opacity(0.65)
        let iconShadowRadius: CGFloat = activeHoverAnim ? 6 : 2

        let pressAnimation: Animation?
        if !animOn {
            pressAnimation = nil
        } else if isPressed {
            pressAnimation = .easeOut(duration: 0.065)
        } else if bounceKick {
            pressAnimation = .spring(response: 0.18, dampingFraction: 0.44)
        } else {
            pressAnimation = .spring(response: 0.26, dampingFraction: 0.62)
        }

        return ZStack {
            if let img = FastAssetCache.shared.image(activeHover ? hoverAsset : normalAsset) {
                Image(nsImage: img)
                    .resizable()
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(red: 0.14, green: 0.14, blue: 0.15))
            }

            if animOn && !isUpdating && canWriteBaseDir {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.06), Color.white.opacity(0.26), Color.white.opacity(0.06), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 72, height: 128)
                    .rotationEffect(.degrees(22))
                    .offset(x: shineOffset)
                    .allowsHitTesting(false)

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.08), Color.white.opacity(0.34), Color.white.opacity(0.08), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 56, height: 128)
                    .rotationEffect(.degrees(22))
                    .offset(x: hoverSweepOffset)
                    .allowsHitTesting(false)
            }

            Color.white
                .opacity(impactFlashOpacity)
                .allowsHitTesting(false)

            HStack(spacing: 9) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(accentColor)
                    .scaleEffect(activeHoverAnim ? 1.12 : 1.0)
                    .shadow(color: iconShadowColor, radius: iconShadowRadius)
                    .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.64) : nil, value: isHovered)

                Text("Aktualizuj launcher")
                    .font(.system(size: 16.5, weight: .black))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.88), radius: 3, y: 1)
            }
            .allowsHitTesting(false)
        }
        .frame(width: actionWidth, height: actionHeight)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(accentColor.opacity(borderOpacity), lineWidth: borderWidth)
        )
        .brightness(plateBrightness)
        .shadow(color: accentWarmGlow.opacity(glowOpacity), radius: glowRadius, y: glowY)
        .scaleEffect(isUpdating ? 0.96 : plateScale)
        .offset(y: isUpdating ? 0 : plateYOffset)
        .opacity(isUpdating ? 0 : (canWriteBaseDir ? 1 : 0.56))
        .animation(pressAnimation, value: isPressed)
        .animation(animOn ? .spring(response: 0.24, dampingFraction: 0.50) : nil, value: bounceKick)
        .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.64) : nil, value: isHovered)
        .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: isUpdating)
        .allowsHitTesting(false)
    }

    private func updateProgressBarLayer(isUpdating: Bool, isCompleted: Bool) -> some View {
        let visible = isUpdating && !isCompleted

        return SelfUpdateWideProgressBarView(
            progress: progress,
            totalBytes: bytesTotal,
            speedMBps: speedMBps,
            isDownloadingStage: isDownloadingStage,
            isUltra: isUltraTheme,
            width: actionWidth,
            height: actionHeight
        )
        .opacity(visible ? 1 : 0)
        .scaleEffect(visible ? 1.0 : 0.96)
        .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.78) : nil, value: isUpdating)
        .animation(animOn ? .easeInOut(duration: 0.30) : nil, value: isCompleted)
        .allowsHitTesting(false)
    }

    private func completedPlateView(isCompleted: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    completedColor,
                    Color(red: 0.08, green: 0.50, blue: 0.24)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(height: actionHeight * 0.42)
                Spacer(minLength: 0)
            }

            if animOn {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.18), Color.white.opacity(0.60), Color.white.opacity(0.18), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 72, height: 128)
                    .rotationEffect(.degrees(22))
                    .offset(x: completedShineOffset)
                    .allowsHitTesting(false)
            }

            HStack(spacing: 9) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .bold))
                    .scaleEffect(completedCheckPop ? 1.28 : 1.0)
                Text("ZAKTUALIZOWANO")
                    .font(.system(size: 16.5, weight: .black))
                    .tracking(0.8)
            }
            .foregroundColor(.white)
            .shadow(color: .black.opacity(0.50), radius: 3, y: 1)
            .scaleEffect(isCompleted ? 1.0 : 0.80)
        }
        .frame(width: actionWidth, height: actionHeight)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(completedBorderColor.opacity(0.96), lineWidth: 1.9)
        )
        .shadow(color: completedColor.opacity(0.72), radius: 20, y: 2)
        .opacity(isCompleted ? 1 : 0)
        .scaleEffect(isCompleted ? 1.0 : 0.94)
        .animation(animOn ? .spring(response: 0.34, dampingFraction: 0.72) : nil, value: isCompleted)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var shockwaveLayers: some View {
        let waveColor: Color = waveIsSuccess ? completedBorderColor : accentWarmGlow
        let waveSecondary: Color = waveIsSuccess ? completedColor : accentColor

        if animOn && wave1Opacity > 0.005 {
            RoundedRectangle(cornerRadius: 8)
                .stroke(waveColor.opacity(wave1Opacity), lineWidth: waveIsSuccess ? 2.6 : 2.2)
                .frame(width: actionWidth + wave1Expand * 2, height: actionHeight + wave1Expand * 1.35)
                .blur(radius: 0.8)
                .allowsHitTesting(false)
        }
        if animOn && wave2Opacity > 0.005 {
            RoundedRectangle(cornerRadius: 8)
                .stroke(waveSecondary.opacity(wave2Opacity), lineWidth: 1.6)
                .frame(width: actionWidth + wave2Expand * 2, height: actionHeight + wave2Expand * 1.35)
                .blur(radius: 0.5)
                .allowsHitTesting(false)
        }
    }

    private func nativeClickLayer(isInteractive: Bool) -> some View {
        NativeClickOverlay(
            isEnabled: isInteractive,
            onClick: {
                handleStartUpdateTap()
            },
            onRightClick: nil,
            onHoverChange: { hovering in
                isHovered = hovering
                if hovering {
                    triggerHoverSweep()
                }
            },
            onPressChange: { pressed in
                isPressed = pressed
            }
        )
        .accessibilityName("Aktualizuj launcher")
        .frame(width: actionWidth, height: actionHeight)
    }

    // MARK: - Strefa podpisow i statusu

    private func updateCaptionZoneView(isUpdating: Bool, isCompleted: Bool) -> some View {
        VStack(spacing: 5) {
            if isCompleted {
                completedCaptionContent
            } else if isUpdating {
                updatingCaptionContent
            } else if let info = updateInfo {
                availableCaptionContent(info: info)
            }
        }
        .frame(width: 340, height: 72, alignment: .center)
        .padding(.top, 12)
        .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: isUpdating)
        .animation(animOn ? .easeInOut(duration: 0.28) : nil, value: isCompleted)
    }

    @ViewBuilder
    private var completedCaptionContent: some View {
        HStack(spacing: 5) {
            Text("Restart launchera za")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundColor(completedBorderColor)
            Text("\(restartCountdown)...")
                .font(.system(size: 16, weight: .black))
                .monospacedDigit()
                .foregroundColor(.white)
                .scaleEffect(countdownPop && animOn ? 1.28 : 1.0)
                .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.55) : nil, value: countdownPop)
        }
        .shadow(color: .black.opacity(0.92), radius: 3, y: 1)
        .shadow(color: completedColor.opacity(0.45), radius: 8)

        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, activeDividerColor.opacity(0.55), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 248, height: 1)

        Text("Za chwilę uruchomi się nowa wersja launchera")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.white.opacity(0.76))
            .shadow(color: .black.opacity(0.92), radius: 2, y: 1)
    }

    @ViewBuilder
    private var updatingCaptionContent: some View {
        updatingStatusLabel
            .font(.system(size: 13.5, weight: .bold))
            .foregroundColor(Color(white: 0.90))
            .shadow(color: .black.opacity(0.95), radius: 3, y: 1)
            .lineLimit(1)

        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, activeDividerColor.opacity(0.50), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 248, height: 1)

        HStack(spacing: 6) {
            Circle()
                .fill(accentColor)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: accentColor, radius: 4)

            if bytesTotal > 0 {
                HStack(spacing: 3.5) {
                    Text(formatBytes(bytesDone))
                        .foregroundColor(.white.opacity(0.98))
                    Text("/")
                        .foregroundColor(.white.opacity(0.45))
                    Text(formatBytes(bytesTotal))
                        .foregroundColor(.white.opacity(0.76))
                }
                .font(.system(size: 12, weight: .bold))
                .monospacedDigit()
                .shadow(color: .black.opacity(0.95), radius: 2, y: 1)
            } else {
                Text("Proszę nie zamykać okna...")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.80))
                    .shadow(color: .black.opacity(0.95), radius: 2, y: 1)
            }
        }
    }

    @ViewBuilder
    private var updatingStatusLabel: some View {
        if isDownloadingStage {
            if animOn {
                TimelineView(.periodic(from: .now, by: 0.36)) { ctx in
                    let step = (Int(floor(ctx.date.timeIntervalSinceReferenceDate / 0.36)) % 3) + 1
                    HStack(spacing: 0) {
                        Text("Pobieranie zmian")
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
                Text("Pobieranie zmian...")
            }
        } else {
            Text(statusText.isEmpty ? "Przygotowanie..." : statusText)
        }
    }

    @ViewBuilder
    private func availableCaptionContent(info: LauncherUpdateInfo) -> some View {
        Text("WYKRYTO AKTUALIZACJĘ")
            .font(.system(size: 9.5, weight: .black))
            .tracking(1.3)
            .foregroundColor(accentColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 2.5)
            .background(accentColor.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(accentColor.opacity(0.45), lineWidth: 1)
            )
            .cornerRadius(4)

        Text("v\(info.currentVersion)  →  v\(info.version)")
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(.white)
            .shadow(color: .black.opacity(0.92), radius: 3, y: 1)

        if info.downloadBytes > 0 {
            Text("Do pobrania: \(formatBytes(info.downloadBytes))")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.76))
                .shadow(color: .black.opacity(0.92), radius: 2, y: 1)
        }
    }

    // MARK: - Dolny slot akcji (bledy i przyciski pomocnicze)

    private func updateErrorBoxView(errMsg: String) -> some View {
        let retryTint: Color = isUltraTheme ? .green : .orange

        return VStack(spacing: 8) {
            Text(errMsg)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color(red: 1.0, green: 0.64, blue: 0.56))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            HStack(spacing: 8) {
                if canWriteBaseDir {
                    Button("Spróbuj ponownie") {
                        handleStartUpdateTap()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(retryTint)
                    .controlSize(.small)
                }
                Button("Co nowego?") {
                    onOpenChangelog()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Pobierz ręcznie (GitHub)") {
                    onOpenReleases()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Pomiń") {
                    onSkipUpdate()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(red: 0.16, green: 0.05, blue: 0.05).opacity(0.88))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(Color(red: 1.0, green: 0.38, blue: 0.34).opacity(0.55), lineWidth: 1)
        )
        .cornerRadius(7)
        .padding(.top, 12)
    }

    private func updateSecondaryActionsView(isUpdating: Bool, isCompleted: Bool) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                changelogActionButton

                if isUpdating {
                    cancelUpdateButton(isCompleted: isCompleted)
                } else {
                    skipUpdateButton
                }
            }
            .frame(height: 28)
            .opacity(isCompleted ? 0 : 1)
            .allowsHitTesting(!isCompleted)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isCompleted)

            Text("Powiadomienie pojawi się ponownie przy kolejnym uruchomieniu launchera. Na stałe możesz je wyłączyć w Ustawieniach.")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.50))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420, minHeight: 32, alignment: .top)
                .opacity(phase == .updateAvailable ? 1 : 0)
                .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: phase)
        }
        .padding(.top, 12)
    }

    private var changelogActionButton: some View {
        Button {
            onOpenChangelog()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(accentColor)
                Text("Co nowego?")
                    .font(.system(size: 11.2, weight: .bold))
                    .foregroundColor(.white.opacity(0.95))
            }
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Color.white.opacity(0.11))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(accentColor.opacity(0.48), lineWidth: 1)
            )
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .launcherHover(accentColor)
    }

    private func cancelUpdateButton(isCompleted: Bool) -> some View {
        let canCancel = !isVerifyingOrInstalling
        let hoverActive = isCancelHovered && canCancel
        let pressActive = isCancelPressed && canCancel
        let fillColors: [Color] = hoverActive
            ? [Color(red: 0.96, green: 0.24, blue: 0.24), Color(red: 0.76, green: 0.12, blue: 0.14)]
            : [Color(red: 0.82, green: 0.18, blue: 0.18), Color(red: 0.62, green: 0.10, blue: 0.12)]
        let strokeOpacity: Double = hoverActive ? 0.88 : 0.44
        let scaleValue: CGFloat = (pressActive && animOn) ? 0.94 : ((hoverActive && animOn) ? 1.045 : 1.0)
        let shadowOpacity: Double = hoverActive ? (animOn ? 0.58 : 0.28) : 0.20
        let shadowRadius: CGFloat = hoverActive ? 7 : 3

        return Button(action: onCancelUpdate) {
            HStack(spacing: 5) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.2, weight: .heavy))
                Text("Anuluj")
                    .font(.system(size: 11.2, weight: .bold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(minWidth: 84, minHeight: 28, maxHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        LinearGradient(
                            colors: fillColors,
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(red: 1.0, green: 0.48, blue: 0.48).opacity(strokeOpacity), lineWidth: 0.9)
            )
            .opacity(isVerifyingOrInstalling ? 0.45 : 1.0)
            .scaleEffect(scaleValue)
            .shadow(color: Color.red.opacity(shadowOpacity), radius: shadowRadius)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: isCancelHovered)
            .animation(animOn ? .easeOut(duration: 0.08) : nil, value: isCancelPressed)
        }
        .buttonStyle(.plain)
        .disabled(isVerifyingOrInstalling || isCompleted)
        .onHover { hovering in
            isCancelHovered = hovering
            if hovering && !isVerifyingOrInstalling && !isCompleted {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !isVerifyingOrInstalling && !isCompleted { isCancelPressed = true } }
                .onEnded { _ in isCancelPressed = false }
        )
    }

    private var skipUpdateButton: some View {
        Button {
            onSkipUpdate()
        } label: {
            Text("Pomiń")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.88))
                .padding(.horizontal, 18)
                .frame(minWidth: 84, minHeight: 28, maxHeight: 28)
                .background(Color.white.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .launcherHover(.white)
    }
}
