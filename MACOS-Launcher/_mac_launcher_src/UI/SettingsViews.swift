import SwiftUI
import AppKit

// MARK: - Kontrolki i ekran ustawien

struct SettingsOptionRow<ExtraContent: View>: View {
    @Binding var isOn: Bool
    let title: String
    let subtitle: String
    let accentColor: Color
    let animOn: Bool
    var disabled: Bool = false
    var isSubOption: Bool = false
    @ViewBuilder let extra: () -> ExtraContent

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(LauncherToggleStyle(accentColor: accentColor, animOn: animOn))
                .disabled(disabled)
                .padding(.top, 1.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: isSubOption ? 11.0 : 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(disabled ? 0.44 : (isSubOption ? 0.88 : 0.94)))
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 9.8))
                    .foregroundColor(.white.opacity(disabled ? 0.32 : 0.56))
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !disabled else { return }
            if animOn {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    isOn.toggle()
                }
            } else {
                isOn.toggle()
            }
        }
    }
}

struct PulsingUnsavedBadgeView: View {
    let color: Color
    var isActive: Bool = true
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    var body: some View {
        let shouldAnimate = animOn && isActive
        HStack(spacing: 7) {
            ZStack {
                if shouldAnimate {
                    Circle()
                        .stroke(color, lineWidth: 1.5)
                        .frame(width: 7, height: 7)
                        .scaleEffect(radarWave1 ? 3.1 : 0.9)
                        .opacity(radarWave1 ? 0.0 : 0.95)

                    Circle()
                        .stroke(color.opacity(0.75), lineWidth: 1.2)
                        .blur(radius: 1.2)
                        .frame(width: 7, height: 7)
                        .scaleEffect(radarWave2 ? 2.6 : 0.9)
                        .opacity(radarWave2 ? 0.0 : 0.72)

                    Circle()
                        .fill(color.opacity(glowOn ? 0.74 : 0.18))
                        .frame(width: 12, height: 12)
                        .blur(radius: 2.6)
                }
                Circle()
                    .fill(color)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(
                        color: shouldAnimate ? color.opacity(glowOn ? 0.95 : 0.35) : .clear,
                        radius: shouldAnimate ? (glowOn ? 5.5 : 2.0) : 0
                    )
            }
            .frame(width: 12, height: 12)

            Text("Niezapisane zmiany")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(color)
                .shadow(
                    color: shouldAnimate ? color.opacity(glowOn ? 0.80 : 0.18) : .clear,
                    radius: shouldAnimate ? (glowOn ? 7.5 : 2.0) : 0
                )
        }
        .id(shouldAnimate)
        .task(id: shouldAnimate) {
            guard shouldAnimate else {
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
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled, shouldAnimate else { return }
            withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                radarWave2 = true
            }
        }
    }
}

struct SaveHeroButtonStyle: ButtonStyle {
    let isHovered: Bool
    let bounceKick: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed { return 0.94 }
            if bounceKick { return 1.06 }
            if isHovered { return 1.035 }
            return 1.0
        }()
        let targetYOffset: CGFloat = {
            guard animOn else { return 0 }
            if pressed { return 1.5 }
            if isHovered { return -1.0 }
            return 0
        }()

        configuration.label
            .brightness(pressed ? -0.04 : (isHovered ? 0.08 : 0.0))
            .scaleEffect(targetScale)
            .offset(y: targetYOffset)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.065)
                        : .spring(response: 0.24, dampingFraction: 0.56))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.24, dampingFraction: 0.48) : nil, value: bounceKick)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.64) : nil, value: isHovered)
    }
}

struct SaveHeroButtonView: View {
    let isVisible: Bool
    let isSavedPhase: Bool
    let isUltraAccent: Bool
    let accentColor: Color
    let onTap: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var bounceKick = false
    @State private var pulseGlow = false
    @State private var savedFlashRing = false
    @State private var savedCheckPop = false
    @State private var shineX: CGFloat = -190

    private var shouldPulseGlow: Bool {
        animOn && isVisible && !isSavedPhase
    }

    private var plateColors: [Color] {
        if isSavedPhase {
            return [
                Color(red: 0.13, green: 0.77, blue: 0.37),
                Color(red: 0.08, green: 0.50, blue: 0.24)
            ]
        }
        if isUltraAccent {
            return [
                Color(red: 0.42, green: 0.78, blue: 0.16),
                Color(red: 0.24, green: 0.52, blue: 0.08)
            ]
        } else {
            return [
                Color(red: 0.94, green: 0.58, blue: 0.12),
                Color(red: 0.66, green: 0.32, blue: 0.05)
            ]
        }
    }

    private var activeBorderColor: Color {
        if isSavedPhase {
            return Color(red: 0.53, green: 0.94, blue: 0.67).opacity(0.96)
        }
        return accentColor.opacity(isHovered ? 0.98 : (animOn && pulseGlow ? 0.88 : 0.56))
    }

    private var activeShadowColor: Color {
        if isSavedPhase {
            return Color(red: 0.13, green: 0.77, blue: 0.37).opacity(savedFlashRing ? 0.78 : 0.44)
        }
        return accentColor.opacity(animOn ? (isHovered ? 0.65 : (pulseGlow ? 0.52 : 0.22)) : 0.26)
    }

    private func triggerShine() {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            shineX = -190
        }
        withAnimation(.easeOut(duration: 0.62)) {
            shineX = 240
        }
    }

    private func triggerSavedCelebration() {
        guard animOn else { return }
        savedFlashRing = true
        savedCheckPop = true
        bounceKick = true
        triggerShine()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            bounceKick = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                savedCheckPop = false
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            withAnimation(.easeOut(duration: 0.55)) {
                savedFlashRing = false
            }
        }
    }

    var body: some View {
        Button {
            guard isVisible && !isSavedPhase else { return }
            if animOn {
                bounceKick = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    bounceKick = false
                }
            }
            onTap()
        } label: {
            ZStack {
                LinearGradient(colors: plateColors, startPoint: .top, endPoint: .bottom)

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.white.opacity(0.20))
                        .frame(height: 16)
                    Spacer(minLength: 0)
                }

                if animOn {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.white.opacity(isSavedPhase ? 0.18 : 0.10),
                                    Color.white.opacity(isSavedPhase ? 0.58 : 0.36),
                                    Color.white.opacity(isSavedPhase ? 0.18 : 0.10),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: isSavedPhase ? 64 : 56, height: 100)
                        .rotationEffect(.degrees(24))
                        .offset(x: shineX)
                        .allowsHitTesting(false)
                }

                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .scaleEffect(savedCheckPop && animOn ? 1.28 : 1.0)
                        .rotationEffect(.degrees(savedCheckPop && animOn ? 10 : 0))
                    Text(isSavedPhase ? "Zapisano!" : "Zapisz ustawienia")
                        .font(.system(size: 12.5, weight: .heavy))
                }
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.68), radius: 2, y: 1)
            }
            .frame(width: 214, height: 36)
            .clipped()
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(activeBorderColor, lineWidth: 1.5)
            )
            .shadow(
                color: activeShadowColor,
                radius: isSavedPhase ? (savedFlashRing ? 18 : 10) : (isHovered ? 14 : (pulseGlow ? 11 : 5)),
                y: 1
            )
        }
        .buttonStyle(SaveHeroButtonStyle(isHovered: !isSavedPhase && isHovered, bounceKick: bounceKick, animOn: animOn))
        .focusEffectDisabled()
        .opacity(isVisible ? 1.0 : 0.0)
        .scaleEffect(isVisible ? 1.0 : (animOn ? 0.85 : 1.0))
        .offset(y: isVisible ? 0 : (animOn ? 10 : 0))
        .allowsHitTesting(isVisible && !isSavedPhase)
        .animation(
            animOn
                ? (isVisible ? .spring(response: 0.34, dampingFraction: 0.74) : .easeIn(duration: 0.20))
                : nil,
            value: isVisible
        )
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isSavedPhase)
        .onHover { hovering in
            if !isSavedPhase {
                isHovered = hovering
                if hovering && isVisible {
                    triggerShine()
                }
            } else {
                isHovered = false
            }
        }
        .onChange(of: isVisible) { _, nowVisible in
            if nowVisible && animOn {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    triggerShine()
                }
            } else if !nowVisible {
                isHovered = false
            }
        }
        .onChange(of: isSavedPhase) { _, nowSaved in
            if nowSaved {
                isHovered = false
                triggerSavedCelebration()
            } else {
                savedFlashRing = false
                savedCheckPop = false
            }
        }
        .task(id: shouldPulseGlow) {
            guard shouldPulseGlow else {
                withAnimation(.linear(duration: 0.01)) {
                    pulseGlow = false
                }
                return
            }
            pulseGlow = false
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
        }
    }
}

struct SettingsTabButton: View {
    let icon: String
    let title: String
    let badgeCount: Int?
    let isActive: Bool
    let accentColor: Color
    let animOn: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
            Text(title)
                .font(.system(size: 11.5, weight: isActive ? .bold : .medium))
            if let count = badgeCount, count > 0 {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(isActive ? accentColor.opacity(0.28) : Color.white.opacity(0.12))
                    )
                    .foregroundColor(isActive ? accentColor : .white.opacity(0.78))
            }
        }
        .foregroundColor(
            isActive
                ? accentColor
                : (isHovered ? .white.opacity(0.92) : .white.opacity(0.66))
        )
        .padding(.horizontal, 11)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    isActive
                        ? accentColor.opacity(isHovered ? 0.26 : 0.20)
                        : (isHovered ? Color.white.opacity(0.09) : Color.white.opacity(0.02))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isActive
                        ? accentColor.opacity(0.86)
                        : (isHovered ? Color.white.opacity(0.20) : Color.clear),
                    lineWidth: 1.15
                )
                .allowsHitTesting(false)
        )
        .shadow(color: isActive ? accentColor.opacity(0.26) : .clear, radius: 5)
        .scaleEffect(isPressed && animOn ? 0.97 : 1.0)
        .animation(animOn ? .easeOut(duration: 0.12) : nil, value: isHovered)
        .animation(animOn ? .easeOut(duration: 0.08) : nil, value: isPressed)
        .overlay(
            NativeClickOverlay(
                isEnabled: true,
                onClick: action,
                onHoverChange: { hovering in
                    isHovered = hovering
                },
                onPressChange: { pressed in
                    isPressed = pressed
                }
            )
            .accessibilityName(title)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct InlineOptionsView: View {
    @Binding var draft: AppPatchOptions
    let savedOptions: AppPatchOptions
    @Binding var protectionDraft: ProtectionRuleSet
    let savedProtection: ProtectionRuleSet
    let isUltraTheme: Bool
    let anyClientRunning: Bool
    let runningClientCount: Int
    let connectedScreens: [ConnectedDisplayInfo]
    let logs: [LogLine]
    let onClearLogs: () -> Void
    let onSelectServerTheme: (String) -> Void
    let onOpenProtectionFile: () -> Void
    let onBrowseProtectionPath: () -> String?
    let canVerifyFiles: Bool
    let onVerifyFiles: () -> Void
    let repairServerTitle: String
    let repairServerShortName: String
    let canRepairApp: Bool
    let repairHelpText: String
    let onRepairApp: () -> Void
    let barbelModsLongInstalledVersion: String?
    let barbelModsUltraInstalledVersion: String?
    let barbelModsRemoteVersion: String?
    let barbelModsWikiDate: String?
    let barbelModsError: String?
    let localGameAppVersion: String?
    let localGameAppBuildDate: String?
    let remoteGameAppManifest: MacClientManifestJSON?
    let gameAppUpdateStage: GameAppUpdateStage
    let gameAppUpdateProgress: Double
    let gameAppUpdateStatusText: String
    let gameAppUpdateBytesDone: Int64
    let gameAppUpdateBytesTotal: Int64
    let canCheckGameAppUpdate: Bool
    let hasGameAppUpdateAvailable: Bool
    let availableLauncherVersion: String?
    let onCheckGameAppUpdate: () -> Void
    let onOpenChangelog: (ChangelogSource, String?) -> Void
    let onOpenFullChangelogWeb: (ChangelogSource) -> Void
    let showAccessibilityReminder: Bool
    let accessibilityReminderApps: [String]
    let onOpenAccessibilitySettings: () -> Void
    let onDismissAccessibilityReminder: () -> Void
    let saveAckToken: Int
    let geometryApplyAckToken: Int
    let onRequestFullUninstall: () -> Void
    let onForceApplyWindowGeometry: () -> Bool
    let onSave: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var activeTab: Int = 0
    @State private var newRulePattern: String = ""
    @State private var newRuleMode: Int = 0
    @State private var showRestoreProtectionModal: Bool = false
    @State private var logCopiedFeedback: Bool = false
    @State var hasPendingGeometryApply: Bool = false
    @State var geometryAppliedFeedback: Bool = false
    @State var geometryFeedbackWorkItem: DispatchWorkItem? = nil
    /// 0 = idle, 1 = savedVisible ("Zapisano!"), 2 = savedHiding (fading out while staying green)
    @State private var savePhase: Int = 0
    @State private var savedDismissWorkItem: DispatchWorkItem? = nil
    @State private var savedResetWorkItem: DispatchWorkItem? = nil

    private func copyAllLogs() {
        let joined = logs.map { $0.text }.joined(separator: "\n")
        guard !joined.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(joined, forType: .string)
        logCopiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            logCopiedFeedback = false
        }
    }

    var accentColor: Color {
        isUltraTheme ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    var longColor: Color { Color(red: 0.94, green: 0.72, blue: 0.28) }
    var ultraColor: Color { Color(red: 0.49, green: 0.94, blue: 0.25) }

    private var hasUnsavedChanges: Bool {
        draft != savedOptions || !protectionDraft.matchesSemantically(savedProtection)
    }

    var hasUnsavedWindowGeometryChanges: Bool {
        !draft.hasSameWindowGeometry(as: savedOptions)
    }

    var windowGeometrySignature: String {
        "\(draft.windowResolutionPreset)|\(draft.windowMonitorMode)|\(draft.windowMonitorId)|\(draft.windowMonitorName)|\(draft.windowPositionMode)"
    }

    private func showGeometryAppliedFeedback() {
        geometryFeedbackWorkItem?.cancel()
        geometryFeedbackWorkItem = nil
        hasPendingGeometryApply = false
        if animOn {
            withAnimation(.easeInOut(duration: 0.20)) {
                geometryAppliedFeedback = true
            }
        } else {
            geometryAppliedFeedback = true
        }
        let work = DispatchWorkItem {
            geometryFeedbackWorkItem = nil
            if animOn {
                withAnimation(.easeInOut(duration: 0.24)) {
                    geometryAppliedFeedback = false
                }
            } else {
                geometryAppliedFeedback = false
            }
        }
        geometryFeedbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    func triggerForceApplyWindowGeometry() {
        if onForceApplyWindowGeometry() {
            showGeometryAppliedFeedback()
        }
    }

    private func cancelSavedTimers() {
        savedDismissWorkItem?.cancel()
        savedDismissWorkItem = nil
        savedResetWorkItem?.cancel()
        savedResetWorkItem = nil
    }

    private func showSavedCelebration() {
        cancelSavedTimers()
        if animOn {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.76)) {
                savePhase = 1
            }
        } else {
            savePhase = 1
        }
        let fadeWork = DispatchWorkItem {
            savedDismissWorkItem = nil
            if animOn {
                withAnimation(.easeIn(duration: 0.22)) {
                    savePhase = 2
                }
            } else {
                savePhase = 2
            }
            let resetWork = DispatchWorkItem {
                savedResetWorkItem = nil
                if savePhase == 2 {
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) {
                        savePhase = 0
                    }
                }
            }
            savedResetWorkItem = resetWork
            DispatchQueue.main.asyncAfter(deadline: .now() + (animOn ? 0.28 : 0.02), execute: resetWork)
        }
        savedDismissWorkItem = fadeWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: fadeWork)
    }

    private func triggerSaveInPlace() {
        onSave()
    }

    private func restoreProtectionKeepCustom() {
        let apply = {
            protectionDraft = protectionDraft.mergingMissingDefaults()
            showRestoreProtectionModal = false
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func restoreProtectionClearCustom() {
        let apply = {
            protectionDraft = ProtectionRuleSet.builtInDefaults
            showRestoreProtectionModal = false
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func defaultServerPill(id: String, title: String, iconName: String, fallbackIcon: String, pillAccent: Color) -> some View {
        let selected = (draft.defaultServerId == id)
        return HStack(spacing: 5) {
            if let img = FastAssetCache.shared.image(iconName, maxPixel: 64)
                ?? FastAssetCache.shared.image(fallbackIcon, maxPixel: 64) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
            Text(title)
                .font(.system(size: 11, weight: selected ? .bold : .medium))
                .foregroundColor(selected ? pillAccent : .white.opacity(0.62))
        }
        .padding(.horizontal, 11)
        .frame(height: 27)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(selected ? pillAccent.opacity(0.22) : Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(selected ? pillAccent.opacity(0.92) : Color.white.opacity(0.10), lineWidth: selected ? 1.3 : 1)
                .allowsHitTesting(false)
        )
        .shadow(color: selected ? pillAccent.opacity(0.32) : .clear, radius: 6)
        .overlay(
            NativeClickOverlay(isEnabled: true) {
                if animOn {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.74)) {
                        draft.defaultServerId = id
                    }
                } else {
                    draft.defaultServerId = id
                }
                onSelectServerTheme(id)
            }
            .accessibilityName(title)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func tabButton(index: Int, icon: String, title: String, badgeCount: Int? = nil) -> some View {
        SettingsTabButton(
            icon: icon,
            title: title,
            badgeCount: badgeCount,
            isActive: activeTab == index,
            accentColor: accentColor,
            animOn: animOn
        ) {
            if animOn {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                    activeTab = index
                }
            } else {
                activeTab = index
            }
        }
    }

    func sectionCard<Content: View>(
        icon: String,
        title: String,
        subtitlePill: String? = nil,
        badge: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(accentColor.opacity(0.92))
                Text(title)
                    .font(.system(size: 10.3, weight: .heavy))
                    .tracking(0.55)
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
                if let subtitlePill = subtitlePill, !subtitlePill.isEmpty {
                    Text(subtitlePill)
                        .font(.system(size: 8.8, weight: .medium))
                        .foregroundColor(.white.opacity(0.78))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(accentColor.opacity(0.28), lineWidth: 0.8)
                        )
                        .cornerRadius(4)
                }
                Spacer(minLength: 4)
                if let badge = badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9.0, weight: .medium))
                        .foregroundColor(accentColor.opacity(0.78))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(accentColor.opacity(0.26), lineWidth: 0.8)
                        )
                        .cornerRadius(4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
            .background(
                LinearGradient(
                    colors: [accentColor.opacity(0.08), Color.white.opacity(0.025)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )

            Rectangle()
                .fill(accentColor.opacity(0.20))
                .frame(height: 1)

            content()
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.64))
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(accentColor.opacity(0.26), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    var body: some View {
        VStack(spacing: 7) {
            // Wyrozniony gorny naglowek Hero + wybor domyslnego serwera
            HStack(spacing: 12) {
                HStack(spacing: 11) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(
                            LinearGradient(
                                colors: [accentColor, accentColor.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 3.5, height: 30)
                        .shadow(color: accentColor.opacity(0.75), radius: 5)

                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(accentColor.opacity(0.22))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(accentColor.opacity(0.72), lineWidth: 1.2)
                            )
                            .frame(width: 32, height: 32)
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundColor(accentColor)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("USTAWIENIA KLIENTA .APP I LAUNCHERA")
                            .font(.system(size: 13, weight: .heavy))
                            .tracking(0.5)
                            .foregroundColor(.white)
                            .shadow(color: accentColor.opacity(0.32), radius: 6)
                        Text("Zapisuje mac_options.cfg, reguły ochrony plików i weryfikuje podpis .app")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundColor(.white.opacity(0.68))
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("Domyślny serwer:")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.72))

                        HStack(spacing: 4) {
                            defaultServerPill(
                                id: "long",
                                title: "XXXOTS Long",
                                iconName: "logo_long.png",
                                fallbackIcon: "logo.png",
                                pillAccent: longColor
                            )
                            defaultServerPill(
                                id: "ultra",
                                title: "XXXOTS ULTRA",
                                iconName: "icon_ultra.png",
                                fallbackIcon: "logo_ultra.png",
                                pillAccent: ultraColor
                            )
                        }
                        .padding(2.5)
                        .background(Color.black.opacity(0.46))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(accentColor.opacity(0.28), lineWidth: 1)
                        )
                        .cornerRadius(8)
                    }

                    HStack(spacing: 7) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(draft.singleServerMode ? accentColor : .white.opacity(0.56))
                        Text("Ukryj drugi serwer")
                            .font(.system(size: 10.2, weight: .semibold))
                            .foregroundColor(draft.singleServerMode ? .white : .white.opacity(0.74))
                        Text("• tylko \(draft.defaultServerId == "ultra" ? "ULTRA" : "Long")")
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundColor(.white.opacity(0.46))

                        ZStack(alignment: draft.singleServerMode ? .trailing : .leading) {
                            Capsule()
                                .fill(draft.singleServerMode ? accentColor : Color.white.opacity(0.18))
                                .frame(width: 28, height: 15)
                                .shadow(color: draft.singleServerMode ? accentColor.opacity(0.45) : .clear, radius: 5)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 11, height: 11)
                                .padding(2)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(draft.singleServerMode ? accentColor.opacity(0.14) : Color.black.opacity(0.34))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(draft.singleServerMode ? accentColor.opacity(0.65) : Color.white.opacity(0.11), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        NativeClickOverlay(isEnabled: true) {
                            if animOn {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                                    draft.singleServerMode.toggle()
                                }
                            } else {
                                draft.singleServerMode.toggle()
                            }
                        }
                        .accessibilityName(draft.singleServerMode ? "Ukryj drugi serwer: włączone" : "Ukryj drugi serwer: wyłączone")
                    )
                    .help(
                        draft.defaultServerId == "ultra"
                            ? "Ukrywa XXXOTS Long i przełącza ekran główny w symetryczny tryb jednego serwera (tylko XXXOTS ULTRA)"
                            : "Ukrywa XXXOTS ULTRA i przełącza ekran główny w symetryczny tryb jednego serwera (tylko XXXOTS Long)"
                    )
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5.5)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.black.opacity(0.78))
                    RoundedRectangle(cornerRadius: 11)
                        .fill(
                            LinearGradient(
                                colors: [
                                    accentColor.opacity(0.25),
                                    accentColor.opacity(0.08),
                                    accentColor.opacity(0.14)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(
                        LinearGradient(
                            colors: [accentColor.opacity(0.82), accentColor.opacity(0.30), accentColor.opacity(0.64)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1.4
                    )
            )
            .shadow(color: accentColor.opacity(0.22), radius: 10, y: 2)
            .zIndex(15)

            // Zakladki: Ogolne | Aktualizacje | Zaawansowane | Log
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    tabButton(index: 0, icon: "slider.horizontal.3", title: "Ogólne")
                    tabButton(index: 1, icon: "arrow.triangle.2.circlepath", title: "Aktualizacje")
                    tabButton(
                        index: 2,
                        icon: "shield.lefthalf.filled",
                        title: "Zaawansowane",
                        badgeCount: protectionDraft.totalCount
                    )
                    tabButton(
                        index: 3,
                        icon: "terminal",
                        title: "Log",
                        badgeCount: logs.count
                    )
                }
                .padding(3)
                .background(Color.black.opacity(0.56))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(accentColor.opacity(0.28), lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .cornerRadius(8)

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10))
                        .foregroundColor(accentColor.opacity(0.72))
                    Text("ESC lub Wróć zamyka ustawienia")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.50))
                }
            }
            .zIndex(20)

            // Zawartosc aktywnej zakladki
            ZStack {
                if activeTab == 0 {
                    generalTabContent(animOn: animOn)
                } else if activeTab == 1 {
                    updatesTabContent(animOn: animOn)
                } else if activeTab == 2 {
                    advancedTabContent(
                        newRulePattern: $newRulePattern,
                        newRuleMode: $newRuleMode,
                        animOn: animOn
                    )
                } else {
                    logTabContent(animOn: animOn)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .layoutPriority(1)
            .clipped()
            .zIndex(1)
            .animation(animOn ? .spring(response: 0.28, dampingFraction: 0.80) : nil, value: activeTab)

            // Dolny pasek akcji: Kontekstowe Przywroc / Log + Pelne odinstalowanie (lewo) | Zapisz/Zapisano (srodek) | Status (prawo)
            ZStack {
                HStack(spacing: 6) {
                    if activeTab == 3 {
                        Button {
                            copyAllLogs()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: logCopiedFeedback ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(logCopiedFeedback ? "Skopiowano!" : "Kopiuj log")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundColor(logCopiedFeedback ? Color(red: 0.45, green: 0.96, blue: 0.56) : .white.opacity(0.90))
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(logs.isEmpty)
                        .opacity(logs.isEmpty ? 0.42 : 1.0)
                        .launcherHover(accentColor, enabled: !logs.isEmpty)
                        .help("Kopiuje całą zawartość logu do schowka")

                        Button {
                            onClearLogs()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark.bin")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Wyczyść")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundColor(.white.opacity(0.86))
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(logs.isEmpty)
                        .opacity(logs.isEmpty ? 0.42 : 1.0)
                        .launcherHover(.white, enabled: !logs.isEmpty)
                        .help("Czyści bieżącą listę wpisów w logu")
                    } else {
                        Button {
                            if activeTab == 0 {
                                let keepAutoUpd = draft.autoCheckLauncherUpdates
                                let keepAutoInstallUpd = draft.autoInstallLauncherUpdates
                                let keepAutoGameApp = draft.autoUpdateGameApp
                                let keepBarbelLong = draft.enableBarbelModsLong
                                let keepBarbelUltra = draft.enableBarbelModsUltra
                                var defaults = AppPatchOptions()
                                defaults.autoCheckLauncherUpdates = keepAutoUpd
                                defaults.autoInstallLauncherUpdates = keepAutoInstallUpd
                                defaults.autoUpdateGameApp = keepAutoGameApp
                                defaults.enableBarbelModsLong = keepBarbelLong
                                defaults.enableBarbelModsUltra = keepBarbelUltra
                                if animOn {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                        draft = defaults
                                    }
                                } else {
                                    draft = defaults
                                }
                                onSelectServerTheme("long")
                            } else if activeTab == 1 {
                                if animOn {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                        draft.autoCheckLauncherUpdates = true
                                        draft.autoInstallLauncherUpdates = false
                                        draft.autoUpdateGameApp = true
                                        draft.enableBarbelModsLong = true
                                        draft.enableBarbelModsUltra = false
                                    }
                                } else {
                                    draft.autoCheckLauncherUpdates = true
                                    draft.autoInstallLauncherUpdates = false
                                    draft.autoUpdateGameApp = true
                                    draft.enableBarbelModsLong = true
                                    draft.enableBarbelModsUltra = false
                                }
                            } else {
                                if animOn {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                        showRestoreProtectionModal = true
                                    }
                                } else {
                                    showRestoreProtectionModal = true
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Przywróć domyślne")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundColor(.white.opacity(0.90))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .launcherHover(.white)
                        .help(
                            activeTab == 0
                                ? "Przywraca domyślne ustawienia ogólne klienta i launchera"
                                : (activeTab == 1
                                    ? "Przywraca domyślne opcje aktualizacji (auto-aktualizacje launchera i BarbelMods włączone)"
                                    : "Przywraca domyślną listę wyjątków ochrony plików (z wyborem zachowania lub usunięcia własnych)")
                        )

                        Button {
                            onRequestFullUninstall()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Pełne odinstalowanie")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundColor(anyClientRunning ? .secondary : Color(red: 1.0, green: 0.56, blue: 0.56))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(Color.red.opacity(anyClientRunning ? 0.08 : 0.16))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.red.opacity(anyClientRunning ? 0.18 : 0.42), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(anyClientRunning)
                        .opacity(anyClientRunning ? 0.45 : 1.0)
                        .launcherHover(.red, enabled: !anyClientRunning)
                        .help(
                            anyClientRunning
                                ? "Zamknij wszystkie uruchomione okna gry przed pełnym odinstalowaniem"
                                : "Usuwa launcher, pliki klientów i ustawienia"
                        )
                    }

                    Spacer()

                    ZStack(alignment: .trailing) {
                        PulsingUnsavedBadgeView(color: accentColor, isActive: hasUnsavedChanges)
                            .opacity(hasUnsavedChanges ? 1.0 : 0.0)
                            .scaleEffect(hasUnsavedChanges ? 1.0 : (animOn ? 0.88 : 1.0))
                            .offset(x: hasUnsavedChanges ? 0 : (animOn ? 8 : 0))
                            .allowsHitTesting(false)

                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 11))
                            Text("Brak niezapisanych zmian")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(.white.opacity(0.34))
                        .opacity(hasUnsavedChanges ? 0.0 : 1.0)
                        .allowsHitTesting(false)
                    }
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: hasUnsavedChanges)
                }

                SaveHeroButtonView(
                    isVisible: hasUnsavedChanges || savePhase == 1,
                    isSavedPhase: !hasUnsavedChanges && (savePhase == 1 || savePhase == 2),
                    isUltraAccent: isUltraTheme,
                    accentColor: accentColor,
                    onTap: triggerSaveInPlace
                )
            }
            .frame(height: 34)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isUltraTheme)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onChange(of: saveAckToken) { _, newToken in
            if newToken > 0 {
                showSavedCelebration()
            }
        }
        .onChange(of: geometryApplyAckToken) { _, newToken in
            if newToken > 0 && anyClientRunning {
                showGeometryAppliedFeedback()
            }
        }
        .overlay {
            if showRestoreProtectionModal {
                ZStack {
                    Color.black.opacity(0.68)
                        .ignoresSafeArea()
                        .onTapGesture {
                            showRestoreProtectionModal = false
                        }

                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 11) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(accentColor.opacity(0.20))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(accentColor.opacity(0.65), lineWidth: 1)
                                    )
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(accentColor)
                            }
                            .frame(width: 34, height: 34)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Przywrócić domyślne wyjątki ochrony?")
                                    .font(.system(size: 13.5, weight: .heavy))
                                    .foregroundColor(.white)
                                Text("Wybierz, czy chcesz zachować swoje własne dopisane ścieżki, czy wyczyścić całą listę i wstawić czyste reguły podstawowe launchera.")
                                    .font(.system(size: 10.8))
                                    .foregroundColor(.white.opacity(0.68))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 12)

                        Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

                        VStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Przywróć domyślne i zostaw własne")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Dopisze brakujące reguły podstawowe, zachowując Twoje własne wpisy.")
                                    .font(.system(size: 9.8))
                                    .foregroundColor(.white.opacity(0.62))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(accentColor.opacity(0.20))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(accentColor.opacity(0.65), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(7)
                            .overlay(
                                NativeClickOverlay(isEnabled: true) {
                                    restoreProtectionKeepCustom()
                                }
                                .accessibilityName("Przywróć domyślne i zostaw własne")
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Przywróć domyślne i usuń własne")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.78))
                                Text("Wyczyści wszystkie własne reguły i przywróci fabryczną listę launchera.")
                                    .font(.system(size: 9.8))
                                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.78).opacity(0.72))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.red.opacity(0.16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(Color.red.opacity(0.45), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(7)
                            .overlay(
                                NativeClickOverlay(isEnabled: true) {
                                    restoreProtectionClearCustom()
                                }
                                .accessibilityName("Przywróć domyślne i usuń własne")
                            )

                            HStack {
                                Spacer()
                                Button("Anuluj") {
                                    showRestoreProtectionModal = false
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                                .keyboardShortcut(.cancelAction)
                            }
                            .padding(.top, 2)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .background(Color.black.opacity(0.28))
                    }
                    .frame(width: 440)
                    .background(Color(red: 0.08, green: 0.085, blue: 0.105))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .cornerRadius(12)
                    .shadow(color: .black.opacity(0.82), radius: 28, y: 12)
                }
                .transition(.opacity)
            }
        }
        .onChange(of: hasUnsavedChanges) { _, dirty in
            if dirty && savePhase != 0 {
                cancelSavedTimers()
                savePhase = 0
            }
        }
        .onChange(of: windowGeometrySignature) { _, _ in
            if anyClientRunning {
                geometryFeedbackWorkItem?.cancel()
                geometryFeedbackWorkItem = nil
                geometryAppliedFeedback = false
                hasPendingGeometryApply = hasUnsavedWindowGeometryChanges
            }
        }
        .onChange(of: anyClientRunning) { _, running in
            if !running {
                geometryFeedbackWorkItem?.cancel()
                geometryFeedbackWorkItem = nil
                hasPendingGeometryApply = false
                geometryAppliedFeedback = false
            }
        }
        .onDisappear {
            cancelSavedTimers()
            geometryFeedbackWorkItem?.cancel()
            geometryFeedbackWorkItem = nil
            hasPendingGeometryApply = false
            geometryAppliedFeedback = false
            savePhase = 0
            showRestoreProtectionModal = false
        }
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isUltraTheme)
    }
}
