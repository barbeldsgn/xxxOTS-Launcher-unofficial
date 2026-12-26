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
                            .font(.system(size: 19, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        if isDownloadingStage && speedMBps > 0.05 {
                            Text(String(format: "%.1f MB/s", speedMBps))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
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
    @State private var celebRing2Expand: CGFloat = 0
    @State private var celebRing2Opacity: Double = 0
    @State private var heroLogoScale: CGFloat = 1.0
    @State private var heroRing1Expand: CGFloat = 0
    @State private var heroRing1Opacity: Double = 0
    @State private var heroRing2Expand: CGFloat = 0
    @State private var heroRing2Opacity: Double = 0
    @State private var heroRingIsSuccess = false
    private static let shineTimer = Timer.publish(every: 4.8, on: .main, in: .common).autoconnect()

    private let actionWidth: CGFloat = 312
    private let actionHeight: CGFloat = 60
    private let heroLogoSize: CGFloat = 216
    private let celebrationLogoSize: CGFloat = 210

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
        let lower = statusText.lowercased()
        return lower.contains("weryfikacja") || lower.contains("instalowanie") || lower.contains("restart")
    }

    private var isDownloadingStage: Bool {
        phase == .updating && !isCompletedStage && !isVerifyingOrInstalling
    }

    private var activeDividerColor: Color {
        isCompletedStage ? completedColor : accentColor
    }

    private func triggerShine() {
        guard animOn, phase == .updateAvailable, !isStartingTransition else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { shineOffset = -220 }
        withAnimation(.easeInOut(duration: 0.95)) { shineOffset = 250 }
        triggerHeroLogoBurst(successStyle: false, withPop: false)
    }

    private func triggerHoverSweep() {
        guard animOn, phase == .updateAvailable, canWriteBaseDir, !isStartingTransition else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { hoverSweepOffset = -220 }
        withAnimation(.easeOut(duration: 0.48)) { hoverSweepOffset = 250 }
    }

    private func triggerHeroLogoBurst(successStyle: Bool, withPop: Bool) {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            heroRingIsSuccess = successStyle
            heroRing1Expand = 0
            heroRing1Opacity = successStyle ? 0.96 : 0.95
            heroRing2Expand = 0
            heroRing2Opacity = 0.0
            if withPop {
                heroLogoScale = 0.82
            }
        }
        if withPop {
            withAnimation(.spring(response: 0.52, dampingFraction: 0.64)) {
                heroLogoScale = 1.0
            }
        }
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 1.05)) {
            heroRing1Expand = successStyle ? 64 : 58
            heroRing1Opacity = 0.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                heroRing2Expand = 0
                heroRing2Opacity = successStyle ? 0.72 : 0.64
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.92)) {
                heroRing2Expand = successStyle ? 46 : 42
                heroRing2Opacity = 0.0
            }
        }
    }

    private func triggerCompletedCelebration() {
        guard animOn else { return }
        fireShockwave(successStyle: true)
        triggerHeroLogoBurst(successStyle: true, withPop: true)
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
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) {
                    celebScale = 0.82
                    celebRingExpand = 0
                    celebRingOpacity = 0.95
                    celebRing2Expand = 0
                    celebRing2Opacity = 0.0
                }
                withAnimation(.spring(response: 0.52, dampingFraction: 0.64)) {
                    celebScale = 1.0
                }
                withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 1.05)) {
                    celebRingExpand = 64
                    celebRingOpacity = 0.0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    guard self.animOn, self.phase == .celebration else { return }
                    var instant2 = Transaction()
                    instant2.disablesAnimations = true
                    withTransaction(instant2) {
                        celebRing2Expand = 0
                        celebRing2Opacity = 0.64
                    }
                    withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.92)) {
                        celebRing2Expand = 44
                        celebRing2Opacity = 0.0
                    }
                }
            } else if phase == .updateAvailable {
                triggerHeroLogoBurst(successStyle: false, withPop: true)
            } else {
                heroLogoScale = 1.0
                if !isCompletedStage {
                    heroRing1Opacity = 0.0
                    heroRing2Opacity = 0.0
                }
            }
        } else {
            idleGlow = false
            checkPulse = false
            celebScale = 1.0
            celebRingOpacity = 0.0
            celebRing2Opacity = 0.0
            heroLogoScale = 1.0
            heroRing1Opacity = 0.0
            heroRing2Opacity = 0.0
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
            // Tlo domyslnego serwera + przyciemnienie / rozmycie
            if let bg = FastAssetCache.shared.image(isUltraTheme ? "background_ultra.jpg" : "background.jpg", maxPixel: 1760) {
                Image(nsImage: bg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 880, height: 520)
                    .clipped()
                    .blur(radius: animOn ? (phase == .checking || phase == .offline ? 7 : 3.5) : 0)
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

            // Tresc poszczegolnych faz
            Group {
                switch phase {
                case .celebration:
                    VStack(spacing: 14) {
                        ZStack {
                            if animOn && celebRingOpacity > 0.005 {
                                Circle()
                                    .stroke(accentWarmGlow.opacity(celebRingOpacity), lineWidth: 2.6)
                                    .frame(width: celebrationLogoSize + celebRingExpand * 2, height: celebrationLogoSize + celebRingExpand * 2)
                                    .blur(radius: 0.6)
                                    .allowsHitTesting(false)
                            }
                            if animOn && celebRing2Opacity > 0.005 {
                                Circle()
                                    .stroke(accentColor.opacity(celebRing2Opacity), lineWidth: 1.8)
                                    .frame(width: celebrationLogoSize + celebRing2Expand * 2, height: celebrationLogoSize + celebRing2Expand * 2)
                                    .blur(radius: 0.4)
                                    .allowsHitTesting(false)
                            }
                            launcherIconView(size: celebrationLogoSize, dimmed: false, glowing: true)
                                .scaleEffect(celebScale)
                        }
                        .frame(width: celebrationLogoSize, height: celebrationLogoSize)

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

                case .checking:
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
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.50))
                        }
                    }

                case .offline:
                    VStack(spacing: 15) {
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
                            Text("Brak połączenia z internetem")
                                .font(.system(size: 19, weight: .black))
                                .foregroundColor(.white)
                            Text("Oczekiwanie na powrót połączenia...")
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
                        .tint(isUltraTheme ? .green : .orange)
                        .controlSize(.regular)
                        .launcherHover(accentColor)
                    }

                case .updateAvailable, .updating:
                    let info = updateInfo
                    let isUpdating = (phase == .updating)
                    let isCompleted = isCompletedStage
                    let isInteractive = (!isUpdating && canWriteBaseDir && !isStartingTransition)
                    let showError = (!isUpdating && (errorMessage != nil || !canWriteBaseDir))
                    let effectiveError: String? = errorMessage ?? (!canWriteBaseDir
                        ? "Brak praw zapisu w katalogu launchera. Przenieś aplikację (np. do Applications) lub pobierz nową wersję ręcznie."
                        : nil)

                    let plateScale: CGFloat = {
                        guard animOn else { return 1.0 }
                        if isPressed && isInteractive { return 0.93 }
                        if bounceKick { return 1.065 }
                        if isHovered && isInteractive { return 1.035 }
                        return 1.0
                    }()

                    let plateYOffset: CGFloat = {
                        guard animOn else { return 0 }
                        if isPressed && isInteractive { return 2.5 }
                        if isHovered && isInteractive { return -1.5 }
                        return 0
                    }()

                    VStack(spacing: 0) {
                        // Duze logo launchera 216x216 ze stala ramka (fale nigdy nie przesuwaja ukladu)
                        let heroRingPrimary = heroRingIsSuccess ? completedBorderColor : accentWarmGlow
                        let heroRingSecondary = heroRingIsSuccess ? completedColor : accentColor
                        ZStack {
                            if animOn && heroRing1Opacity > 0.005 {
                                Circle()
                                    .stroke(heroRingPrimary.opacity(heroRing1Opacity), lineWidth: heroRingIsSuccess ? 2.8 : 2.6)
                                    .frame(width: heroLogoSize + heroRing1Expand * 2, height: heroLogoSize + heroRing1Expand * 2)
                                    .blur(radius: 0.6)
                                    .allowsHitTesting(false)
                            }
                            if animOn && heroRing2Opacity > 0.005 {
                                Circle()
                                    .stroke(heroRingSecondary.opacity(heroRing2Opacity), lineWidth: 1.8)
                                    .frame(width: heroLogoSize + heroRing2Expand * 2, height: heroLogoSize + heroRing2Expand * 2)
                                    .blur(radius: 0.4)
                                    .allowsHitTesting(false)
                            }
                            launcherIconView(size: heroLogoSize, dimmed: false, glowing: true)
                                .scaleEffect(heroLogoScale)
                        }
                        .frame(width: heroLogoSize, height: heroLogoSize)
                        .padding(.bottom, 14)

                        // Wspolny slot 312x60 (stala pozycja Y: przycisk <-> pasek postepu <-> ZAKTUALIZOWANO)
                        ZStack {
                            // 1) Przycisk "Aktualizuj launcher"
                            let normalAsset = isUltraTheme ? "button_update_ultra.png" : "button_update.png"
                            let hoverAsset = isUltraTheme ? "button_hover_update_ultra.png" : "button_hover_update.png"

                            ZStack {
                                if let img = FastAssetCache.shared.image(isHovered && isInteractive ? hoverAsset : normalAsset) {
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
                                        .scaleEffect(isHovered && isInteractive && animOn ? 1.12 : 1.0)
                                        .shadow(
                                            color: isHovered && isInteractive && animOn ? accentWarmGlow.opacity(0.85) : .black.opacity(0.65),
                                            radius: isHovered && isInteractive && animOn ? 6 : 2
                                        )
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
                                    .stroke(
                                        accentColor.opacity(isHovered && isInteractive ? 0.96 : (idleGlow ? 0.72 : 0.44)),
                                        lineWidth: isHovered && isInteractive ? 1.9 : 1.3
                                    )
                            )
                            .brightness(isPressed && isInteractive ? -0.06 : (isHovered && isInteractive ? 0.06 : 0.0))
                            .shadow(
                                color: accentWarmGlow.opacity(animOn ? (isHovered && isInteractive ? 0.62 : (idleGlow ? 0.46 : 0.24)) : 0.28),
                                radius: isHovered && isInteractive ? 20 : 12,
                                y: isHovered && isInteractive ? 3 : 2
                            )
                            .scaleEffect(isUpdating ? 0.96 : plateScale)
                            .offset(y: isUpdating ? 0 : plateYOffset)
                            .opacity(isUpdating ? 0 : (canWriteBaseDir ? 1 : 0.56))
                            .animation(
                                animOn
                                    ? (isPressed
                                        ? .easeOut(duration: 0.065)
                                        : (bounceKick
                                            ? .spring(response: 0.18, dampingFraction: 0.44)
                                            : .spring(response: 0.26, dampingFraction: 0.62)))
                                    : nil,
                                value: isPressed
                            )
                            .animation(animOn ? .spring(response: 0.24, dampingFraction: 0.50) : nil, value: bounceKick)
                            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.64) : nil, value: isHovered)
                            .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: isUpdating)
                            .allowsHitTesting(false)

                            // 2) Szeroki pasek postepu (bez tla / kafelka)
                            SelfUpdateWideProgressBarView(
                                progress: progress,
                                totalBytes: bytesTotal,
                                speedMBps: speedMBps,
                                isDownloadingStage: isDownloadingStage,
                                isUltra: isUltraTheme,
                                width: actionWidth,
                                height: actionHeight
                            )
                            .opacity(isUpdating && !isCompleted ? 1 : 0)
                            .scaleEffect(isUpdating && !isCompleted ? 1.0 : 0.96)
                            .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.78) : nil, value: isUpdating)
                            .animation(animOn ? .easeInOut(duration: 0.30) : nil, value: isCompleted)
                            .allowsHitTesting(false)

                            // 3) Zielony przycisk "ZAKTUALIZOWANO" z ptaszkiem po ukonczeniu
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

                            // Podwojna fala uderzeniowa (klikniecie / sukces)
                            let waveColor = waveIsSuccess ? completedBorderColor : accentWarmGlow
                            let waveSecondary = waveIsSuccess ? completedColor : accentColor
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

                            // Natywna warstwa klikniecia (taktilny press/release bez opoznien SwiftUI)
                            if !isUpdating {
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
                                .frame(width: actionWidth, height: actionHeight)
                            }
                        }
                        .frame(width: actionWidth, height: actionHeight)

                        // Stala strefa podpisow 72pt pod przyciskiem / paskiem (0px skoku miedzy stanami)
                        VStack(spacing: 5) {
                            if isCompleted {
                                HStack(spacing: 5) {
                                    Text("Restart launchera za")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(completedBorderColor)
                                    Text("\(restartCountdown)...")
                                        .font(.system(size: 16, weight: .black, design: .rounded))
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
                                    .lineLimit(1)
                            } else if isUpdating {
                                Group {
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
                            } else if let info = info {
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
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                                    .shadow(color: .black.opacity(0.92), radius: 3, y: 1)
                                    .lineLimit(1)

                                if info.downloadBytes > 0 {
                                    Text("Do pobrania: \(formatBytes(info.downloadBytes))")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.76))
                                        .shadow(color: .black.opacity(0.92), radius: 2, y: 1)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .frame(width: 340, height: 72, alignment: .top)
                        .padding(.top, 12)
                        .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: isUpdating)
                        .animation(animOn ? .easeInOut(duration: 0.28) : nil, value: isCompleted)

                        // Staly slot akcji: blad LUB [Co nowego? | Pomiń / Anuluj] na identycznej wysokosci
                        if showError, let errMsg = effectiveError {
                            VStack(spacing: 8) {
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
                                        .tint(isUltraTheme ? .green : .orange)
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
                        } else {
                            VStack(spacing: 10) {
                                HStack(spacing: 8) {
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

                                    if isUpdating {
                                        Button(action: onCancelUpdate) {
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
                                                            colors: isCancelHovered && !isVerifyingOrInstalling
                                                                ? [Color(red: 0.96, green: 0.24, blue: 0.24), Color(red: 0.76, green: 0.12, blue: 0.14)]
                                                                : [Color(red: 0.82, green: 0.18, blue: 0.18), Color(red: 0.62, green: 0.10, blue: 0.12)],
                                                            startPoint: .top,
                                                            endPoint: .bottom
                                                        )
                                                    )
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .stroke(
                                                        Color(red: 1.0, green: 0.48, blue: 0.48)
                                                            .opacity(isCancelHovered && !isVerifyingOrInstalling ? 0.88 : 0.44),
                                                        lineWidth: 0.9
                                                    )
                                            )
                                            .opacity(isVerifyingOrInstalling ? 0.45 : 1.0)
                                            .scaleEffect(isCancelPressed && !isVerifyingOrInstalling && animOn ? 0.94 : (isCancelHovered && !isVerifyingOrInstalling && animOn ? 1.045 : 1.0))
                                            .shadow(
                                                color: Color.red.opacity(isCancelHovered && !isVerifyingOrInstalling ? (animOn ? 0.58 : 0.28) : 0.20),
                                                radius: isCancelHovered && !isVerifyingOrInstalling ? 7 : 3
                                            )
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
                                    } else {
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
                                .frame(height: 28)
                                .opacity(isCompleted ? 0 : 1)
                                .allowsHitTesting(!isCompleted)
                                .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isCompleted)

                                Text("Powiadomienie pojawi się ponownie przy kolejnym uruchomieniu launchera. Na stałe możesz je wyłączyć w Ustawieniach.")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.white.opacity(0.50))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 420, height: 32, alignment: .top)
                                    .opacity(phase == .updateAvailable ? 1 : 0)
                                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: phase)
                            }
                            .padding(.top, 12)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 26)
                    .padding(.horizontal, 24)
                    .frame(width: 880, height: 520, alignment: .top)

                case .ready:
                    EmptyView()
                }
            }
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
        .onReceive(Self.shineTimer) { _ in triggerShine() }
    }
}
