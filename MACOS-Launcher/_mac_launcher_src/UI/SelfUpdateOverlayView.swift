import SwiftUI
import AppKit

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
    @State private var isCancelHovered = false
    @State private var idleGlow = false
    @State private var checkPulse = false
    @State private var shineOffset: CGFloat = -170
    @State private var wave1Expand: CGFloat = 0
    @State private var wave1Opacity: Double = 0
    @State private var wave2Expand: CGFloat = 0
    @State private var wave2Opacity: Double = 0
    @State private var celebScale: CGFloat = 0.84
    @State private var celebRingExpand: CGFloat = 0
    @State private var celebRingOpacity: Double = 0
    private static let shineTimer = Timer.publish(every: 4.8, on: .main, in: .common).autoconnect()

    private var accentColor: Color {
        isUltraTheme ? Color(red: 0.545, green: 0.890, blue: 0.227) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var accentWarmGlow: Color {
        isUltraTheme ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.98, green: 0.62, blue: 0.16)
    }

    private var isRestartingStage: Bool {
        statusText.lowercased().contains("restart")
    }

    private func triggerShine() {
        guard animOn, phase == .updateAvailable else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { shineOffset = -170 }
        withAnimation(.easeInOut(duration: 0.92)) { shineOffset = 235 }
    }

    private func fireShockwave() {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            wave1Expand = 0
            wave1Opacity = 0.90
            wave2Expand = 0
            wave2Opacity = 0.0
        }
        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.82)) {
            wave1Expand = 26
            wave1Opacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                wave2Expand = 0
                wave2Opacity = 0.62
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.76)) {
                wave2Expand = 18
                wave2Opacity = 0
            }
        }
    }

    private func syncPhaseAnimations() {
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
                                accentWarmGlow.opacity(animOn ? (idleGlow ? 0.34 : 0.18) : 0.24),
                                accentWarmGlow.opacity(0.0)
                            ],
                            center: .center,
                            startRadius: size * 0.12,
                            endRadius: size * 0.86
                        )
                    )
                    .frame(width: size * 1.65, height: size * 1.65)
            }

            if let icon = FastAssetCache.shared.image("icon_launcher.png", maxPixel: 512) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
                    .saturation(dimmed ? 0.25 : 1.0)
                    .opacity(dimmed ? 0.62 : 1.0)
                    .shadow(color: .black.opacity(0.68), radius: 14, y: 6)
            } else {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: size * 0.55, weight: .bold))
                    .foregroundColor(dimmed ? .gray : accentColor)
                    .frame(width: size, height: size)
            }
        }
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
                                    .stroke(accentWarmGlow.opacity(celebRingOpacity), lineWidth: 2.5)
                                    .frame(width: 112 + celebRingExpand * 2, height: 112 + celebRingExpand * 2)
                                    .blur(radius: 0.6)
                            }
                            launcherIconView(size: 112, dimmed: false, glowing: true)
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

                case .checking:
                    VStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .stroke(accentColor.opacity(0.22), lineWidth: 2)
                                .frame(width: 124, height: 124)
                            if animOn {
                                Circle()
                                    .trim(from: 0.0, to: 0.34)
                                    .stroke(accentWarmGlow, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                                    .frame(width: 124, height: 124)
                                    .rotationEffect(.degrees(checkPulse ? 360 : 0))
                                    .animation(.linear(duration: 1.25).repeatForever(autoreverses: false), value: checkPulse)
                            }
                            launcherIconView(size: 98, dimmed: false, glowing: true)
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
                            launcherIconView(size: 96, dimmed: true, glowing: false)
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
                    let showError = (!isUpdating && (errorMessage != nil || !canWriteBaseDir))
                    let effectiveError: String? = errorMessage ?? (!canWriteBaseDir
                        ? "Brak praw zapisu w katalogu launchera. Przenieś aplikację (np. do Applications) lub pobierz nową wersję ręcznie."
                        : nil)

                    VStack(spacing: 12) {
                        launcherIconView(size: 86, dimmed: false, glowing: true)

                        // Kamienna ramka wzorowana na MainActionButtonView
                        VStack(spacing: 0) {
                            ZStack {
                                // Tekstura przycisku aktualizacji
                                let normalAsset = isUltraTheme ? "button_update_ultra.png" : "button_update.png"
                                let hoverAsset = isUltraTheme ? "button_hover_update_ultra.png" : "button_hover_update.png"
                                ZStack {
                                    if let img = FastAssetCache.shared.image(isHovered && !isUpdating && canWriteBaseDir ? hoverAsset : normalAsset) {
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
                                                    colors: [.clear, Color.white.opacity(0.06), Color.white.opacity(0.24), Color.white.opacity(0.06), .clear],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(width: 64, height: 120)
                                            .rotationEffect(.degrees(22))
                                            .offset(x: shineOffset)
                                            .allowsHitTesting(false)
                                    }
                                }
                                .frame(width: 288, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(
                                            accentColor.opacity(isUpdating ? 0.65 : (isHovered ? 0.95 : (idleGlow ? 0.72 : 0.42))),
                                            lineWidth: isHovered ? 1.8 : 1.2
                                        )
                                )
                                .shadow(color: accentWarmGlow.opacity(animOn ? (idleGlow ? 0.45 : 0.22) : 0.28), radius: isHovered ? 18 : 12, y: 2)
                                .scaleEffect(isPressed && animOn ? 0.96 : (isHovered && !isUpdating && canWriteBaseDir && animOn ? 1.02 : 1.0))
                                .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.72) : nil, value: isHovered)
                                .animation(animOn ? .easeOut(duration: 0.10) : nil, value: isPressed)

                                HStack(spacing: 8) {
                                    if isUpdating {
                                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 15)
                                            .foregroundColor(accentColor)
                                    } else {
                                        Image(systemName: "arrow.down.circle.fill")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(accentColor)
                                    }
                                    Text(isUpdating ? (statusText.isEmpty ? "Aktualizowanie..." : statusText) : "Aktualizuj launcher")
                                        .font(.system(size: 15.5, weight: .black))
                                        .foregroundColor(.white)
                                        .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                                }
                                .allowsHitTesting(false)

                                if animOn && wave1Opacity > 0.005 {
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(accentWarmGlow.opacity(wave1Opacity), lineWidth: 2.2)
                                        .frame(width: 288 + wave1Expand * 2, height: 64 + wave1Expand * 1.4)
                                        .allowsHitTesting(false)
                                }
                                if animOn && wave2Opacity > 0.005 {
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(accentColor.opacity(wave2Opacity), lineWidth: 1.5)
                                        .frame(width: 288 + wave2Expand * 2, height: 64 + wave2Expand * 1.4)
                                        .allowsHitTesting(false)
                                }
                            }
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                isHovered = hovering
                                if hovering && !isUpdating && canWriteBaseDir {
                                    NSCursor.pointingHand.set()
                                } else {
                                    NSCursor.arrow.set()
                                }
                            }
                            .onTapGesture {
                                guard !isUpdating, canWriteBaseDir else { return }
                                isPressed = true
                                fireShockwave()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                    isPressed = false
                                    onStartUpdate()
                                }
                            }

                            // Dolna szuflada w ramce (info wersji lub pasek postepu Tibia-style)
                            VStack(spacing: 6) {
                                if isUpdating {
                                    VStack(alignment: .center, spacing: 8) {
                                        ExeProgressBarView(
                                            progress: progress,
                                            totalBytes: bytesTotal,
                                            speedMBps: speedMBps,
                                            isUltra: isUltraTheme,
                                            barWidth: 260,
                                            barHeight: 48
                                        )

                                        Text(bytesTotal > 0 ? "\(formatBytes(bytesDone)) / \(formatBytes(bytesTotal))" : (statusText.isEmpty ? "Przetwarzanie..." : statusText))
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .monospacedDigit()
                                            .foregroundColor(.white.opacity(0.84))
                                            .multilineTextAlignment(.center)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .center)
                                    }
                                    .frame(width: 260)
                                } else if let info = info {
                                    Text("WYKRYTO AKTUALIZACJĘ")
                                        .font(.system(size: 9.5, weight: .black))
                                        .tracking(1.3)
                                        .foregroundColor(accentColor)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(accentColor.opacity(0.14))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(accentColor.opacity(0.45), lineWidth: 1)
                                        )
                                        .cornerRadius(4)

                                    Text("v\(info.currentVersion)  →  v\(info.version)")
                                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)

                                    if info.downloadBytes > 0 {
                                        Text("Do pobrania: \(formatBytes(info.downloadBytes))")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(.white.opacity(0.70))
                                    }
                                }
                            }
                            .padding(.top, 10)
                            .padding(.bottom, 12)
                            .padding(.horizontal, 14)
                            .frame(width: 288)
                            .background(Color.black.opacity(0.68))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )
                            .cornerRadius(6)
                            .padding(.top, 6)
                        }

                        if isUpdating {
                            Button {
                                onCancelUpdate()
                            } label: {
                                Label("Anuluj", systemImage: "xmark.circle.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(isRestartingStage ? .white.opacity(0.38) : Color(red: 1.0, green: 0.48, blue: 0.46))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.small)
                            .disabled(isRestartingStage)
                            .onHover { isCancelHovered = $0 }
                            .launcherHover(.red, enabled: !isRestartingStage)
                        } else if showError, let errMsg = effectiveError {
                            VStack(spacing: 8) {
                                Text(errMsg)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Color(red: 1.0, green: 0.64, blue: 0.56))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 460)

                                HStack(spacing: 8) {
                                    if canWriteBaseDir {
                                        Button("Spróbuj ponownie") {
                                            onStartUpdate()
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
                        } else {
                            VStack(spacing: 6) {
                                HStack(spacing: 8) {
                                    Button {
                                        onOpenChangelog()
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "doc.text.fill")
                                                .font(.system(size: 10.5, weight: .bold))
                                                .foregroundColor(accentColor)
                                            Text("Co nowego?")
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(.white.opacity(0.92))
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(minWidth: 104)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .launcherHover(accentColor)

                                    Button {
                                        onSkipUpdate()
                                    } label: {
                                        Text("Pomiń")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.80))
                                            .frame(minWidth: 84)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .launcherHover(.white)
                                }

                                Text("Powiadomienie pojawi się ponownie przy kolejnym uruchomieniu launchera. Na stałe możesz je wyłączyć w Ustawieniach.")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.white.opacity(0.48))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 420)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 24)

                case .ready:
                    EmptyView()
                }
            }
        }
        .frame(width: 880, height: 520)
        .clipped()
        .onAppear { syncPhaseAnimations() }
        .onChange(of: phase) { _, _ in syncPhaseAnimations() }
        .onChange(of: animOn) { _, _ in syncPhaseAnimations() }
        .onReceive(Self.shineTimer) { _ in triggerShine() }
    }
}
