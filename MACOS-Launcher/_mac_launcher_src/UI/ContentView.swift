import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var model = LauncherModel()
    @State private var showUninstallConfirm = false
    @State private var showFullUninstallConfirm = false
    @State private var pendingBarbelDisableServers: [String] = []
    @State private var pendingForceGeometryApplyAfterBarbelModal = false
    @State private var settingsSaveAckToken = 0
    @State private var geometryApplyAckToken = 0
    @State private var optionsDraft = AppPatchOptions()
    @State private var protectionDraft = ProtectionRuleSet()
    @State private var settingsThemeId: String = "long"
    @State private var showDiscardOptionsAlert = false
    @State private var pendingRepairProfileAfterDiscard: ServerProfile? = nil
    @State private var pendingVerifyProfileAfterDiscard: ServerProfile? = nil
    @State private var updatePillPulse = false
    @State private var renderedSingleMode: Bool = false
    @State private var renderedSingleServerId: String = "long"
    @State private var layoutTransitionDirection: String? = nil
    /// 0 = idle, 1 = hold, 2 = dissolving, 3 = entering
    @State private var layoutTransitionPhase: Int = 0
    @State private var layoutTransitionHiddenId: String = "ultra"
    @State private var layoutTransitionStartDate: Date = Date()
    @State private var layoutEnterReady: Bool = true
    @State private var layoutTransitionWorkItems: [DispatchWorkItem] = []
    @State private var hasInitializedLayoutMode: Bool = false

    private func cancelLayoutTransitionWorkItems() {
        for item in layoutTransitionWorkItems {
            item.cancel()
        }
        layoutTransitionWorkItems.removeAll()
    }

    private func triggerLayoutTransition(direction: String, targetServerId: String, animated: Bool) {
        cancelLayoutTransitionWorkItems()
        model.clearPendingLayoutTransition()
        let normalizedTarget = (targetServerId == "ultra") ? "ultra" : "long"
        let hiddenId = (normalizedTarget == "ultra") ? "long" : "ultra"

        guard animated else {
            layoutTransitionDirection = nil
            layoutTransitionPhase = 0
            layoutEnterReady = true
            renderedSingleServerId = normalizedTarget
            renderedSingleMode = (direction == "toSingle" || direction == "switchToUltra" || direction == "switchToLong")
            return
        }

        layoutTransitionHiddenId = hiddenId
        layoutTransitionDirection = direction
        layoutEnterReady = true

        if direction == "toSingle" {
            // Clean 2-step per-element transition: dissolve outgoing dual elements -> mount single at start pose -> stagger slide+scale+opacity in
            renderedSingleMode = false
            layoutTransitionStartDate = Date()
            layoutTransitionPhase = 2

            let w1 = DispatchWorkItem {
                renderedSingleServerId = normalizedTarget
                layoutEnterReady = false
                renderedSingleMode = true
                layoutTransitionPhase = 3
            }
            let w1b = DispatchWorkItem {
                layoutEnterReady = true
            }
            let w2 = DispatchWorkItem {
                layoutTransitionDirection = nil
                layoutTransitionPhase = 0
                layoutEnterReady = true
            }
            layoutTransitionWorkItems = [w1, w1b, w2]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: w1b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.16, execute: w2)
        } else if direction == "switchToUltra" || direction == "switchToLong" {
            // Directional 1 Long <-> 1 Ultra switch: slide old server out -> cross-fade bg & swap server -> stagger slide+scale+opacity new server in
            let nextServerId = (direction == "switchToUltra") ? "ultra" : "long"
            let prevServerId = (nextServerId == "ultra") ? "long" : "ultra"
            renderedSingleMode = true
            renderedSingleServerId = prevServerId
            layoutTransitionStartDate = Date()
            layoutTransitionPhase = 2

            let w1 = DispatchWorkItem {
                layoutEnterReady = false
                renderedSingleServerId = nextServerId
                layoutTransitionPhase = 3
            }
            let w1b = DispatchWorkItem {
                layoutEnterReady = true
            }
            let w2 = DispatchWorkItem {
                layoutTransitionDirection = nil
                layoutTransitionPhase = 0
                layoutEnterReady = true
            }
            layoutTransitionWorkItems = [w1, w1b, w2]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: w1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: w1b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.04, execute: w2)
        } else {
            // Clean 2-step per-element transition: exit all single elements (incl. Graj button) -> mount dual at start pose -> stagger slide+scale+opacity in
            renderedSingleMode = true
            layoutTransitionPhase = 2

            let w1 = DispatchWorkItem {
                layoutTransitionStartDate = Date()
                layoutEnterReady = false
                renderedSingleMode = false
                layoutTransitionPhase = 3
            }
            let w1b = DispatchWorkItem {
                layoutEnterReady = true
            }
            let w2 = DispatchWorkItem {
                layoutTransitionDirection = nil
                layoutTransitionPhase = 0
                layoutEnterReady = true
            }
            layoutTransitionWorkItems = [w1, w1b, w2]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: w1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: w1b)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.15, execute: w2)
        }
    }

    private func consumeStartupLayoutTransitionIfNeeded(animated: Bool) {
        guard model.startupPhase == .ready else { return }
        guard let pending = model.pendingLayoutTransition else { return }
        let isValid = (pending == "toSingle" && model.appOptions.singleServerMode)
            || (pending == "toDual" && !model.appOptions.singleServerMode)
            || (pending == "switchToUltra" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "ultra")
            || (pending == "switchToLong" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "long")
        guard isValid else {
            model.clearPendingLayoutTransition()
            renderedSingleMode = model.appOptions.singleServerMode
            renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
            return
        }
        let targetId = model.appOptions.defaultServerId
        if !animated {
            triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: false)
            return
        }
        let w = DispatchWorkItem {
            triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: true)
        }
        layoutTransitionWorkItems.append(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    private func openOptions(animated: Bool) {
        model.refreshConnectedScreens()
        model.reloadProtectionRules()
        optionsDraft = model.appOptions
        protectionDraft = model.localProtection
        settingsThemeId = model.selectedId
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                model.showAppOptions = true
            }
        } else {
            model.showAppOptions = true
        }
    }

    @discardableResult
    private func saveSettingsDraft(postGeometryApply: Bool) -> Bool {
        var disabledServers: [String] = []
        var enabledServers: [String] = []
        if model.appOptions.enableBarbelModsLong && !optionsDraft.enableBarbelModsLong {
            disabledServers.append("long")
        } else if !model.appOptions.enableBarbelModsLong && optionsDraft.enableBarbelModsLong {
            enabledServers.append("long")
        }
        if model.appOptions.enableBarbelModsUltra && !optionsDraft.enableBarbelModsUltra {
            disabledServers.append("ultra")
        } else if !model.appOptions.enableBarbelModsUltra && optionsDraft.enableBarbelModsUltra {
            enabledServers.append("ultra")
        }
        let checkSharedRules = !optionsDraft.anyBarbelModsEnabled
        if !disabledServers.isEmpty && model.hasBarbelModsLeftovers(for: disabledServers, checkSharedRules: checkSharedRules) {
            pendingForceGeometryApplyAfterBarbelModal = postGeometryApply
            pendingBarbelDisableServers = disabledServers
            return false
        }
        // Uwzględnij zmiany zrobione w międzyczasie w zewnętrznym edytorze
        let knownRules = model.localProtection
        model.reloadProtectionRules()
        var rulesToSave = model.localProtection.applyingEdits(base: knownRules, edited: protectionDraft)
        if !enabledServers.isEmpty {
            rulesToSave = rulesToSave.ensuringBarbelModsRules()
        }
        let hadUnsavedChanges = (optionsDraft != model.appOptions) || !rulesToSave.matchesSemantically(model.localProtection)
        if hadUnsavedChanges || !postGeometryApply {
            model.applyAndSaveAppOptions(optionsDraft)
            if !rulesToSave.matchesSemantically(model.localProtection) {
                if model.hasInvalidProtectionFile() {
                    model.showProtectionFileAlert = true
                } else {
                    model.saveLocalProtectionRules(rulesToSave)
                }
            }
            protectionDraft = model.localProtection
            settingsSaveAckToken += 1
        }
        if postGeometryApply {
            model.postMacWindowGeometryApplyDarwinNotification()
        }
        if !enabledServers.isEmpty || !disabledServers.isEmpty {
            model.refreshAll(includeLauncherUpdate: false)
        }
        return true
    }

    private func closeOptionsNow(animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                model.showAppOptions = false
            }
        } else {
            model.showAppOptions = false
        }

        let targetId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
        let enableAnim = model.appOptions.enableAnimations && model.windowIsVisible

        // Resolve final effective transition against what is currently rendered (handles toggling back & forth inside Settings)
        var effectiveDir: String? = model.pendingLayoutTransition
        if renderedSingleMode != model.appOptions.singleServerMode {
            effectiveDir = model.appOptions.singleServerMode ? "toSingle" : "toDual"
        } else if renderedSingleMode && renderedSingleServerId != targetId {
            effectiveDir = (targetId == "ultra") ? "switchToUltra" : "switchToLong"
        } else if effectiveDir != nil {
            model.clearPendingLayoutTransition()
            effectiveDir = nil
        }

        if let pending = effectiveDir {
            if !enableAnim {
                triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: false)
            } else {
                let w = DispatchWorkItem {
                    triggerLayoutTransition(direction: pending, targetServerId: targetId, animated: true)
                }
                layoutTransitionWorkItems.append(w)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.31, execute: w)
            }
        }
    }

    private func attemptCloseOptions(animated: Bool) {
        pendingRepairProfileAfterDiscard = nil
        pendingVerifyProfileAfterDiscard = nil
        if optionsDraft != model.appOptions || !protectionDraft.matchesSemantically(model.localProtection) {
            showDiscardOptionsAlert = true
        } else {
            closeOptionsNow(animated: animated)
        }
    }

    var body: some View {
        let p = model.selectedProfile
        let st = model.selectedState
        let singleP = model.profiles.first(where: { $0.id == renderedSingleServerId }) ?? p
        let singleSt = model.states[singleP.id] ?? st
        let singleRunCnt = model.runningCounts[singleP.id] ?? 0
        let singleIsInstalled = singleSt.hasClientFiles || singleSt.hasAppBundle
        let singleCanUninstall = singleIsInstalled && !model.isBusy && singleRunCnt == 0
        let runCnt = model.runningCounts[p.id] ?? 0
        let isUltra = p.isUltra
        let displayIsUltra = model.showAppOptions ? (settingsThemeId == "ultra") : (renderedSingleMode ? singleP.isUltra : isUltra)
        let animOn = model.appOptions.enableAnimations && model.windowIsVisible
        let isInstalled = st.hasClientFiles || st.hasAppBundle
        let canUninstall = isInstalled && !model.isBusy && runCnt == 0
        let repairProfile = model.showAppOptions
            ? (model.profiles.first(where: { $0.id == settingsThemeId }) ?? p)
            : p
        let repairSt = model.states[repairProfile.id] ?? st
        let repairRunCnt = model.runningCounts[repairProfile.id] ?? 0
        let repairInstalled = repairSt.hasClientFiles || repairSt.hasAppBundle
        let repairServerShortName = repairProfile.isUltra ? "ULTRA" : "Long"
        let canRepairApp = repairInstalled && !model.isBusy && repairRunCnt == 0
        let repairHelpText: String = {
            if !repairInstalled {
                return "Najpierw zainstaluj \(repairProfile.title), aby móc naprawić \(repairProfile.appName)"
            }
            if repairRunCnt > 0 {
                return "Zamknij uruchomione okna \(repairProfile.title), aby naprawić \(repairProfile.appName)"
            }
            return "Odtwarza, konfiguruje i ponownie podpisuje \(repairProfile.appName) z aktywnego szablonu OTClientTemplate.app.zip"
        }()
        let anyClientRunning = model.profiles.contains { (model.runningCounts[$0.id] ?? 0) > 0 }
        let themeAccent = displayIsUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
        let isReady = (model.startupPhase == .ready)
        let defaultIsUltra = (model.appOptions.defaultServerId == "ultra")
        let launcherStatus = resolveLauncherStatusDisplay(
            autoCheckLauncherUpdates: model.appOptions.autoCheckLauncherUpdates,
            currentVersion: Tuning.currentLauncherVersion,
            availableUpdateVersion: model.availableLauncherUpdate?.version,
            skippedLauncherVersion: model.skippedLauncherVersion
        )
        let launcherStatusColor: Color = {
            switch launcherStatus.kind {
            case .upToDate:
                return Color(red: 0.35, green: 0.90, blue: 0.42)
            case .skipped, .skippedAndStopped:
                return Color(red: 1.0, green: 0.78, blue: 0.28)
            case .stopped:
                return .white.opacity(0.58)
            }
        }()

        VStack(spacing: 0) {
            ZStack {
                ZStack {
                    if let bgLong = FastAssetCache.shared.image("background.jpg", maxPixel: 1760) {
                        Image(nsImage: bgLong)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 880, height: 520)
                            .clipped()
                            .opacity(displayIsUltra ? 0.0 : 1.0)
                    }
                    if let bgUltra = FastAssetCache.shared.image("background_ultra.jpg", maxPixel: 1760) {
                        Image(nsImage: bgUltra)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 880, height: 520)
                            .clipped()
                            .opacity(displayIsUltra ? 1.0 : 0.0)
                    }
                }
                .background(Color.black)
                .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: displayIsUltra)

                LinearGradient(
                    colors: [Color.black.opacity(0.32), Color.black.opacity(0.20), Color.black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Color.black
                    .opacity(model.showAppOptions ? 0.56 : 0.0)
                    .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: model.showAppOptions)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    ZStack {
                        // Glowny widok launchera (2 serwery lub tryb 1 serwera + animacja rozpadu)
                        ZStack(alignment: .bottom) {
                            if renderedSingleMode {
                                SingleServerMainView(
                                    profile: singleP,
                                    state: singleSt,
                                    running: model.runningBreakdowns[singleP.id] ?? RunningClientBreakdown(),
                                    isBusy: model.isBusy && model.activeBusyProfileId == singleP.id,
                                    isRecentlyCompleted: model.recentlyCompletedId == singleP.id,
                                    progressValue: model.progressValue,
                                    downloadedBytes: model.downloadBytesDone,
                                    totalBytes: model.downloadBytesTotal,
                                    speedMBps: model.downloadSpeedMBps,
                                    statusText: model.progressLabel,
                                    isAnyBusy: model.isBusy,
                                    isAnyChecking: model.isAnyChecking,
                                    isInstalled: singleIsInstalled,
                                    canUninstall: singleCanUninstall,
                                    enableBarbelMods: model.appOptions.isBarbelModsEnabled(for: singleP.id),
                                    autoUpdateGameApp: model.appOptions.autoUpdateGameApp,
                                    gameAppUpdateStage: model.gameAppUpdateStage,
                                    transitionPhase: layoutTransitionPhase,
                                    transitionDirection: layoutTransitionDirection,
                                    enterReady: layoutEnterReady,
                                    onTapMain: {
                                        if singleSt.needsUpdate {
                                            if singleRunCnt == 0 {
                                                model.updateFiles(for: singleP)
                                            }
                                        } else {
                                            model.launchClient(for: singleP, cleanMode: false)
                                        }
                                    },
                                    onRightTapMain: {
                                        if !singleSt.needsUpdate {
                                            model.launchClient(for: singleP, cleanMode: true)
                                        }
                                    },
                                    onOpenUpdateChangelog: {
                                        let tabs = updateChangelogTabs(
                                            state: singleSt,
                                            enableBarbelMods: model.appOptions.isBarbelModsEnabled(for: singleP.id)
                                        )
                                        model.openCombinedChangelog(tabs: tabs, isUltraAccent: singleP.isUltra)
                                    },
                                    onCancelUpdate: { model.cancelActive() },
                                    onRefresh: { model.refreshAll() },
                                    onOpenFolder: { NSWorkspace.shared.open(model.folderURL(for: singleP)) },
                                    onRequestUninstall: { showUninstallConfirm = true }
                                )
                                .transition(.identity)
                            } else {
                                let exitingDual = animOn && (layoutTransitionDirection == "toSingle" && layoutTransitionPhase == 2)
                                let enteringDualPre = animOn && (layoutTransitionDirection == "toDual" && layoutTransitionPhase == 3 && !layoutEnterReady)
                                let dualAnimKey: Int = exitingDual ? 1 : (enteringDualPre ? 2 : 0)
                                let dualAnim: (Double, Double, Double) -> Animation? = { inDur, inDelay, outDur in
                                    guard animOn else { return nil }
                                    if exitingDual {
                                        return .timingCurve(0.4, 0.0, 0.2, 1.0, duration: outDur)
                                    }
                                    return .timingCurve(0.16, 1.0, 0.30, 1.0, duration: inDur).delay(inDelay)
                                }

                                HStack(alignment: .center, spacing: 18) {
                                    ServerTileView(
                                        profile: model.profiles[0],
                                        state: model.states["long"] ?? ServerRuntimeState(),
                                        running: model.runningBreakdowns["long"] ?? RunningClientBreakdown(),
                                        enableBarbelMods: model.appOptions.isBarbelModsEnabled(for: "long"),
                                        autoUpdateGameApp: model.appOptions.autoUpdateGameApp,
                                        gameAppUpdateStage: model.gameAppUpdateStage,
                                        isSelected: model.selectedId == "long",
                                        onSelect: { model.selectedId = "long" }
                                    )
                                    .scaleEffect(exitingDual ? 0.93 : (enteringDualPre ? 0.91 : 1.0))
                                    .offset(x: exitingDual ? -28 : (enteringDualPre ? -34 : 0), y: exitingDual ? 6 : (enteringDualPre ? 8 : 0))
                                    .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                    .animation(dualAnim(0.56, 0.0, 0.34), value: dualAnimKey)
                                    .zIndex(2)

                                    Spacer(minLength: 0)

                                    VStack(spacing: 0) {
                                        ZStack {
                                            if let longImg = FastAssetCache.shared.image("logo_long.png", maxPixel: 480)
                                                ?? FastAssetCache.shared.image("logo.png", maxPixel: 480) {
                                                Image(nsImage: longImg)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(height: 162)
                                                    .shadow(color: .black.opacity(0.65), radius: 8, y: 4)
                                                    .opacity(isUltra ? 0.0 : 1.0)
                                                    .blur(radius: (isUltra && animOn) ? 9 : 0)
                                                    .animation(animOn ? .easeOut(duration: 0.22) : nil, value: isUltra)
                                                    .scaleEffect((isUltra && animOn) ? 0.78 : 1.0)
                                                    .offset(x: (isUltra && animOn) ? -155 : 0)
                                                    .animation(animOn ? .spring(response: 0.42, dampingFraction: 0.60) : nil, value: isUltra)
                                                    .allowsHitTesting(false)
                                            }

                                            if let ultraImg = FastAssetCache.shared.image("icon_ultra.png", maxPixel: 480)
                                                ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 480) {
                                                Image(nsImage: ultraImg)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(height: 162)
                                                    .shadow(color: .black.opacity(0.65), radius: 8, y: 4)
                                                    .opacity(isUltra ? 1.0 : 0.0)
                                                    .blur(radius: (!isUltra && animOn) ? 9 : 0)
                                                    .animation(animOn ? .easeOut(duration: 0.22) : nil, value: isUltra)
                                                    .scaleEffect(isUltra ? 1.14 : (animOn ? 1.14 * 0.78 : 1.14))
                                                    .offset(x: (!isUltra && animOn) ? 155 : 0)
                                                    .animation(animOn ? .spring(response: 0.42, dampingFraction: 0.60) : nil, value: isUltra)
                                                    .allowsHitTesting(false)
                                            }
                                        }
                                        .frame(width: 280, height: 162)
                                        .mask(Rectangle().frame(width: 292, height: 260))
                                        .padding(.top, 6)
                                        .scaleEffect(exitingDual ? 0.93 : (enteringDualPre ? 0.90 : 1.0))
                                        .offset(y: exitingDual ? -12 : (enteringDualPre ? -18 : 0))
                                        .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                        .animation(dualAnim(0.50, 0.03, 0.32), value: dualAnimKey)

                                        MainActionButtonView(
                                            profile: p,
                                            state: st,
                                            isBusy: model.isBusy && model.activeBusyProfileId == p.id,
                                            isRecentlyCompleted: model.recentlyCompletedId == p.id,
                                            progressValue: model.progressValue,
                                            downloadedBytes: model.downloadBytesDone,
                                            totalBytes: model.downloadBytesTotal,
                                            speedMBps: model.downloadSpeedMBps,
                                            statusText: model.progressLabel,
                                            onCancel: { model.cancelActive() },
                                            runningCount: runCnt,
                                            enableBarbelMods: model.appOptions.isBarbelModsEnabled(for: p.id),
                                            onTap: {
                                                if st.needsUpdate {
                                                    if runCnt == 0 {
                                                        model.updateFiles(for: p)
                                                    }
                                                } else {
                                                    model.launchClient(for: p, cleanMode: false)
                                                }
                                            },
                                            onRightTap: {
                                                if !st.needsUpdate {
                                                    model.launchClient(for: p, cleanMode: true)
                                                }
                                            },
                                            onOpenUpdateChangelog: {
                                                let tabs = updateChangelogTabs(
                                                    state: st,
                                                    enableBarbelMods: model.appOptions.isBarbelModsEnabled(for: p.id)
                                                )
                                                model.openCombinedChangelog(tabs: tabs, isUltraAccent: p.isUltra)
                                            }
                                        )
                                        .padding(.top, 8)
                                        .scaleEffect(exitingDual ? 0.91 : (enteringDualPre ? 0.88 : 1.0))
                                        .offset(y: exitingDual ? 10 : (enteringDualPre ? 14 : 0))
                                        .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                        .animation(dualAnim(0.52, 0.06, 0.32), value: dualAnimKey)

                                        Spacer(minLength: 8)

                                        VStack(spacing: 7) {
                                            Button {
                                                model.refreshAll()
                                            } label: {
                                                HStack(spacing: 5) {
                                                    if model.isAnyChecking {
                                                        SpinningSymbolView(systemName: "arrow.clockwise", size: 11.5)
                                                    } else {
                                                        Image(systemName: "arrow.clockwise")
                                                            .font(.system(size: 11.5, weight: .bold))
                                                    }
                                                    Text("Odśwież")
                                                        .font(.system(size: 12, weight: .semibold))
                                                }
                                                .frame(minWidth: 102)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(isUltra ? .green : .orange)
                                            .controlSize(.regular)
                                            .disabled(model.isBusy || model.isAnyChecking)
                                            .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange, enabled: !(model.isBusy || model.isAnyChecking))

                                            HStack(spacing: 6) {
                                                Button {
                                                    NSWorkspace.shared.open(model.folderURL(for: p))
                                                } label: {
                                                    Label("Folder", systemImage: "folder")
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .frame(minWidth: isInstalled ? 74 : 102)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .launcherHover(.white)

                                                if isInstalled {
                                                    Button {
                                                        showUninstallConfirm = true
                                                    } label: {
                                                        Label("Odinstaluj", systemImage: "trash")
                                                            .font(.system(size: 11.5, weight: .medium))
                                                            .foregroundColor(canUninstall ? Color(red: 1.0, green: 0.48, blue: 0.48) : .secondary)
                                                            .frame(minWidth: 84)
                                                    }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.small)
                                                    .disabled(!canUninstall)
                                                    .launcherHover(.red, enabled: canUninstall)
                                                    .help(
                                                        runCnt > 0
                                                            ? "Zamknij uruchomione okna \(p.title), aby odinstalować klienta"
                                                            : "Odinstaluj \(p.title) (usuwa pliki gry i \(p.appName))"
                                                    )
                                                }
                                            }
                                            .animation(animOn ? .easeInOut(duration: 0.20) : nil, value: isInstalled)
                                        }
                                        .padding(.bottom, 14)
                                        .scaleEffect(exitingDual ? 0.94 : (enteringDualPre ? 0.92 : 1.0))
                                        .offset(y: exitingDual ? 12 : (enteringDualPre ? 18 : 0))
                                        .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                        .animation(dualAnim(0.48, 0.10, 0.30), value: dualAnimKey)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .zIndex(0)

                                    Spacer(minLength: 0)

                                    ServerTileView(
                                        profile: model.profiles[1],
                                        state: model.states["ultra"] ?? ServerRuntimeState(),
                                        running: model.runningBreakdowns["ultra"] ?? RunningClientBreakdown(),
                                        enableBarbelMods: model.appOptions.isBarbelModsEnabled(for: "ultra"),
                                        autoUpdateGameApp: model.appOptions.autoUpdateGameApp,
                                        gameAppUpdateStage: model.gameAppUpdateStage,
                                        isSelected: model.selectedId == "ultra",
                                        onSelect: { model.selectedId = "ultra" }
                                    )
                                    .scaleEffect(exitingDual ? 0.93 : (enteringDualPre ? 0.91 : 1.0))
                                    .offset(x: exitingDual ? 28 : (enteringDualPre ? 34 : 0), y: exitingDual ? 6 : (enteringDualPre ? 8 : 0))
                                    .opacity((exitingDual || enteringDualPre) ? 0.0 : 1.0)
                                    .animation(dualAnim(0.56, 0.0, 0.34), value: dualAnimKey)
                                    .zIndex(2)
                                }
                                .padding(.horizontal, 22)
                                .padding(.top, 16)
                                .padding(.bottom, 14)
                                .transition(.identity)
                            }

                            if animOn && ((layoutTransitionDirection == "toSingle" && (layoutTransitionPhase == 2 || layoutTransitionPhase == 3))
                                || (layoutTransitionDirection == "toDual" && layoutTransitionPhase == 3)) {
                                LayoutDissolveParticlesView(
                                    hiddenServerId: layoutTransitionHiddenId,
                                    isGather: layoutTransitionDirection == "toDual",
                                    startDate: layoutTransitionStartDate
                                )
                                .zIndex(30)
                            }

                            if animOn && (layoutTransitionDirection == "switchToUltra" || layoutTransitionDirection == "switchToLong") && (layoutTransitionPhase == 2 || layoutTransitionPhase == 3) {
                                SingleSwitchParticlesView(
                                    fromServerId: layoutTransitionDirection == "switchToUltra" ? "long" : "ultra",
                                    toServerId: layoutTransitionDirection == "switchToUltra" ? "ultra" : "long",
                                    startDate: layoutTransitionStartDate
                                )
                                .zIndex(30)
                            }

                            VStack(spacing: 6) {
                                if model.gameAppUpdateStage.isActive {
                                    HStack(spacing: 8) {
                                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 11)
                                            .foregroundColor(themeAccent)
                                        Text(model.gameAppUpdateStatusText.isEmpty ? "Aktualizacja silnika .app..." : model.gameAppUpdateStatusText)
                                            .font(.system(size: 10.6, weight: .bold))
                                            .foregroundColor(.white)
                                        if model.gameAppUpdateProgress > 0 {
                                            Text("\(Int((min(max(model.gameAppUpdateProgress, 0), 1) * 100).rounded()))%")
                                                .font(.system(size: 10.2, weight: .heavy))
                                                .foregroundColor(themeAccent)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.88))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(themeAccent.opacity(0.65), lineWidth: 1))
                                    .cornerRadius(6)
                                } else if model.gameAppUpdateStage == .deferredRunning {
                                    HStack(spacing: 6) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundColor(Color(red: 1.0, green: 0.80, blue: 0.34))
                                        Text(model.gameAppUpdateStatusText.isEmpty ? "Aktualizacja silnika .app czeka na zamknięcie okien gry" : model.gameAppUpdateStatusText)
                                            .font(.system(size: 10.4, weight: .semibold))
                                            .foregroundColor(Color(red: 1.0, green: 0.86, blue: 0.50))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.88))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange.opacity(0.65), lineWidth: 1))
                                    .cornerRadius(6)
                                }

                                if model.showAccessibilityReminder {
                                    HStack(spacing: 8) {
                                        Image(systemName: "hand.raised.fill")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(Color(red: 1.0, green: 0.80, blue: 0.32))
                                        Text("Podmieniono .app (nowy CDHash) — odznacz i zaznacz ponownie grę w Dostępności (dla Ctrl+Strzałki / CGEventTap).")
                                            .font(.system(size: 10.2, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.92))
                                            .lineLimit(2)
                                        Button {
                                            model.openAccessibilitySettings()
                                        } label: {
                                            Text("Otwórz Dostępność")
                                                .font(.system(size: 9.8, weight: .bold))
                                                .foregroundColor(.black)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3.5)
                                                .background(Color(red: 1.0, green: 0.80, blue: 0.32))
                                                .cornerRadius(5)
                                        }
                                        .buttonStyle(.plain)
                                        .launcherHover(.orange)

                                        Button {
                                            model.dismissAccessibilityReminder()
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundColor(.white.opacity(0.72))
                                                .padding(4)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Zamknij przypomnienie")
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color(red: 0.14, green: 0.10, blue: 0.04).opacity(0.94))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(red: 1.0, green: 0.76, blue: 0.24).opacity(0.72), lineWidth: 1.1))
                                    .cornerRadius(7)
                                }

                                if st.cppExeChangedWarning {
                                    Text("⚠️ Watchdog C++: Admin zaktualizował .exe dla \(p.title) — sprawdź ewentualne nowe funkcje C++!")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.yellow)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Color.black.opacity(0.88))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange, lineWidth: 1))
                                        .cornerRadius(6)
                                }
                            }
                            .padding(.horizontal, 22)
                            .padding(.bottom, renderedSingleMode ? 92 : 10)
                        }
                        .opacity(model.showAppOptions ? 0.0 : 1.0)
                        .scaleEffect(model.showAppOptions && animOn ? 0.955 : 1.0)
                        .blur(radius: model.showAppOptions && animOn ? 6 : 0)
                        .allowsHitTesting(!model.showAppOptions && isReady)
                        .environment(\.launcherAnimationsEnabled, animOn && !model.showAppOptions && isReady)

                        // Wbudowany ekran ustawien
                        if model.showAppOptions {
                            InlineOptionsView(
                                draft: $optionsDraft,
                                savedOptions: model.appOptions,
                                protectionDraft: $protectionDraft,
                                savedProtection: model.localProtection,
                                isUltraTheme: displayIsUltra,
                                anyClientRunning: anyClientRunning,
                                runningClientCount: model.totalRunningClientCount,
                                connectedScreens: model.connectedScreens,
                                logs: model.logs,
                                onClearLogs: {
                                    model.clearLogs()
                                },
                                onSelectServerTheme: { newId in
                                    if animOn {
                                        withAnimation(.easeInOut(duration: 0.24)) {
                                            settingsThemeId = newId
                                        }
                                    } else {
                                        settingsThemeId = newId
                                    }
                                },
                                onOpenProtectionFile: {
                                    model.openLocalProtectionFile(fallbackRules: protectionDraft)
                                },
                                onBrowseProtectionPath: {
                                    model.browseProtectionPath(preferredServerId: settingsThemeId)
                                },
                                canVerifyFiles: repairSt.hasClientFiles && repairSt.remoteConfig != nil && !model.isBusy && repairRunCnt == 0,
                                onVerifyFiles: {
                                    if optionsDraft != model.appOptions || !protectionDraft.matchesSemantically(model.localProtection) {
                                        pendingVerifyProfileAfterDiscard = repairProfile
                                        showDiscardOptionsAlert = true
                                    } else {
                                        closeOptionsNow(animated: animOn)
                                        model.updateFiles(for: repairProfile, verifyAllFiles: true)
                                    }
                                },
                                repairServerTitle: repairProfile.title,
                                repairServerShortName: repairServerShortName,
                                canRepairApp: canRepairApp,
                                repairHelpText: repairHelpText,
                                onRepairApp: {
                                    if optionsDraft != model.appOptions || !protectionDraft.matchesSemantically(model.localProtection) {
                                        pendingRepairProfileAfterDiscard = repairProfile
                                        showDiscardOptionsAlert = true
                                    } else {
                                        closeOptionsNow(animated: animOn)
                                        model.syncBuild(for: repairProfile)
                                    }
                                },
                                barbelModsLongInstalledVersion: model.states["long"]?.barbelModsInstalledVersion,
                                barbelModsUltraInstalledVersion: model.states["ultra"]?.barbelModsInstalledVersion,
                                barbelModsRemoteVersion: model.states["long"]?.barbelModsRemoteVersion ?? model.states["ultra"]?.barbelModsRemoteVersion,
                                barbelModsWikiDate: model.states["long"]?.barbelModsWikiDate ?? model.states["ultra"]?.barbelModsWikiDate,
                                barbelModsError: model.states["long"]?.barbelModsError ?? model.states["ultra"]?.barbelModsError,
                                localGameAppVersion: model.localGameAppVersion,
                                localGameAppBuildDate: model.localGameAppBuildDate,
                                remoteGameAppManifest: model.remoteGameAppManifest,
                                gameAppUpdateStage: model.gameAppUpdateStage,
                                gameAppUpdateProgress: model.gameAppUpdateProgress,
                                gameAppUpdateStatusText: model.gameAppUpdateStatusText,
                                gameAppUpdateBytesDone: model.gameAppUpdateBytesDone,
                                gameAppUpdateBytesTotal: model.gameAppUpdateBytesTotal,
                                canCheckGameAppUpdate: !model.isBusy && !model.gameAppUpdateStage.isActive,
                                hasGameAppUpdateAvailable: model.hasRemoteGameAppUpdateAvailable,
                                availableLauncherVersion: model.availableLauncherUpdate?.version,
                                onCheckGameAppUpdate: {
                                    model.checkAndApplyGameAppUpdateIfNeeded(forceRefresh: true, isManual: true)
                                },
                                onOpenChangelog: { source, version in
                                    model.openChangelog(source: source, targetVersion: version, isUltraAccent: displayIsUltra)
                                },
                                onOpenFullChangelogWeb: { source in
                                    model.openFullChangelogInBrowser(source: source)
                                },
                                showAccessibilityReminder: model.showAccessibilityReminder,
                                accessibilityReminderApps: model.accessibilityReminderApps,
                                onOpenAccessibilitySettings: {
                                    model.openAccessibilitySettings()
                                },
                                onDismissAccessibilityReminder: {
                                    model.dismissAccessibilityReminder()
                                },
                                saveAckToken: settingsSaveAckToken,
                                geometryApplyAckToken: geometryApplyAckToken,
                                onRequestFullUninstall: {
                                    showFullUninstallConfirm = true
                                },
                                onForceApplyWindowGeometry: {
                                    saveSettingsDraft(postGeometryApply: true)
                                },
                                onSave: {
                                    _ = saveSettingsDraft(postGeometryApply: false)
                                }
                            )
                            .transition(
                                animOn
                                    ? .asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.96)).combined(with: .offset(y: 12)),
                                        removal: .opacity.combined(with: .scale(scale: 0.97)).combined(with: .offset(y: 8))
                                    )
                                    : .identity
                            )
                            .zIndex(10)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .layoutPriority(1)
                    .animation(animOn ? .spring(response: 0.34, dampingFraction: 0.84) : nil, value: model.showAppOptions)

                    // Dolny pasek widoczny wylacznie w fazie .ready
                    ZStack {
                        if let smallLogo = FastAssetCache.shared.image("logo_company.png") {
                            Button {
                                if let url = URL(string: "https://xxxots.pl") {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Image(nsImage: smallLogo)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 28)
                                    .opacity(0.95)
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange)
                            .help("Otwórz stronę https://xxxots.pl")
                            .onHover { hovering in
                                if hovering {
                                    NSCursor.pointingHand.set()
                                } else {
                                    NSCursor.arrow.set()
                                }
                            }
                            .zIndex(1)
                        }

                        HStack {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 5) {
                                        Text("macOS Native Launcher • v\(Tuning.currentLauncherVersion)")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.76))
                                        Text("•")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white.opacity(0.32))
                                        Text(launcherStatus.label)
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(launcherStatusColor)
                                            .lineLimit(1)
                                    }
                                    .help(launcherStatus.tooltip)
                                    Text("made by @barbeldesign")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.45))
                                }

                                if launcherStatus.showUpdateButton, let upd = model.availableLauncherUpdate {
                                    Button {
                                        model.reopenLauncherUpdateScreen()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(themeAccent)
                                                .frame(width: 5.5, height: 5.5)
                                                .opacity(animOn ? (updatePillPulse ? 1.0 : 0.38) : 0.95)
                                            Text("Aktualizacja")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundColor(themeAccent)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(themeAccent.opacity(0.14))
                                        .overlay(
                                            Capsule()
                                                .stroke(themeAccent.opacity(animOn ? (updatePillPulse ? 0.82 : 0.42) : 0.65), lineWidth: 1)
                                        )
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(model.isBusy)
                                    .opacity(model.isBusy ? 0.45 : 1.0)
                                    .launcherHover(themeAccent, enabled: !model.isBusy)
                                    .help("Dostępna nowa wersja launchera v\(upd.version) — kliknij, aby zaktualizować")
                                    .onAppear {
                                        if animOn {
                                            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                                                updatePillPulse = true
                                            }
                                        }
                                    }
                                }
                            }

                            Spacer()

                            Button {
                                if model.showAppOptions {
                                    attemptCloseOptions(animated: animOn)
                                } else {
                                    openOptions(animated: animOn)
                                }
                            } label: {
                                Label(
                                    model.showAppOptions ? "Wróć" : "Ustawienia",
                                    systemImage: model.showAppOptions ? "chevron.left" : "gearshape"
                                )
                                .font(.system(size: 11, weight: model.showAppOptions ? .bold : .medium))
                                .foregroundColor(model.showAppOptions ? themeAccent : .white)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(themeAccent.opacity(model.showAppOptions ? 0.78 : 0.0), lineWidth: 1)
                            )
                            .launcherHover(themeAccent)
                        }
                    }
                    .padding(.horizontal, 22)
                    .frame(height: 46)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.62))
                }
                .opacity(isReady ? 1.0 : 0.0)
                .scaleEffect(!isReady && animOn ? 0.965 : 1.0)
                .blur(radius: !isReady && animOn ? 8 : 0)
                .allowsHitTesting(isReady)
                .animation(animOn ? .easeOut(duration: 0.34) : nil, value: isReady)

                // Modal potwierdzenia czyszczenia pozostałości po wyłączeniu BarbelMods (per serwer)
                if !pendingBarbelDisableServers.isEmpty {
                    let targetServerNames = pendingBarbelDisableServers
                        .map { $0 == "ultra" ? "XXXOTS ULTRA" : "XXXOTS Long" }
                        .joined(separator: " i ")
                    let targetClientRunning = pendingBarbelDisableServers.contains { (model.runningCounts[$0] ?? 0) > 0 }
                    let willRemoveSharedRules = !optionsDraft.anyBarbelModsEnabled

                    ZStack {
                        Color.black.opacity(0.72)
                            .ignoresSafeArea()
                            .onTapGesture {
                                pendingBarbelDisableServers = []
                                pendingForceGeometryApplyAfterBarbelModal = false
                            }

                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 9) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(red: 0.96, green: 0.68, blue: 0.16).opacity(0.20))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(Color(red: 0.98, green: 0.72, blue: 0.24).opacity(0.55), lineWidth: 1)
                                        )
                                        .frame(width: 30, height: 30)
                                    Image(systemName: "puzzlepiece.extension.fill")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(Color(red: 1.0, green: 0.80, blue: 0.34))
                                }

                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text("Usunąć pozostałości BarbelMods (\(targetServerNames))?")
                                        .font(.system(size: 12.6, weight: .heavy))
                                        .foregroundColor(.white)
                                    Text("Wyłączono automatyczne aktualizacje nakładki dla \(targetServerNames).")
                                        .font(.system(size: 10.2))
                                        .foregroundColor(.white.opacity(0.65))
                                }
                            }

                            Text(
                                willRemoveSharedRules
                                    ? "Czy chcesz usunąć pozostałości BarbelMods (\(targetServerNames): mods/barbel_mods/, mods/xxxotsrc.lua, reguły ochrony) i przywrócić podstawowy plik klienta, czy zostawić obecne pliki na dysku?\n\nPliki trafią do Kosza, razem z Twoimi własnymi bazami w barbel_wiki/custom/."
                                    : "Czy chcesz usunąć pozostałości BarbelMods dla \(targetServerNames) (mods/barbel_mods/, mods/xxxotsrc.lua) i przywrócić podstawowy plik klienta? Wspólne reguły ochrony zostaną zachowane dla drugiego serwera.\n\nPliki trafią do Kosza, razem z Twoimi własnymi bazami w barbel_wiki/custom/."
                            )
                                .font(.system(size: 10.8))
                                .foregroundColor(.white.opacity(0.84))
                                .fixedSize(horizontal: false, vertical: true)

                            if targetClientRunning {
                                HStack(spacing: 6) {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(Color(red: 1.0, green: 0.56, blue: 0.56))
                                    Text("Zamknij wszystkie uruchomione okna \(targetServerNames), aby móc usunąć pliki BarbelMods.")
                                        .font(.system(size: 10.2, weight: .semibold))
                                        .foregroundColor(Color(red: 1.0, green: 0.70, blue: 0.70))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.red.opacity(0.42), lineWidth: 1)
                                )
                                .cornerRadius(6)
                            }

                            HStack(spacing: 8) {
                                Button {
                                    pendingBarbelDisableServers = []
                                    pendingForceGeometryApplyAfterBarbelModal = false
                                } label: {
                                    Text("Anuluj")
                                        .font(.system(size: 10.8, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.86))
                                        .padding(.horizontal, 12)
                                        .frame(height: 30)
                                        .background(Color.white.opacity(0.08))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.16), lineWidth: 1))
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button {
                                    let servers = pendingBarbelDisableServers
                                    let shouldApplyGeometry = pendingForceGeometryApplyAfterBarbelModal
                                    pendingBarbelDisableServers = []
                                    pendingForceGeometryApplyAfterBarbelModal = false
                                    model.disableBarbelModsAndCleanup(
                                        for: servers,
                                        newOptions: optionsDraft,
                                        newProtection: protectionDraft,
                                        removeFiles: false
                                    ) { _ in
                                        protectionDraft = model.localProtection
                                        settingsSaveAckToken += 1
                                        if shouldApplyGeometry {
                                            model.postMacWindowGeometryApplyDarwinNotification()
                                            geometryApplyAckToken += 1
                                        }
                                    }
                                } label: {
                                    Text("Nie, zostaw pliki")
                                        .font(.system(size: 10.8, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 12)
                                        .frame(height: 30)
                                        .background(Color.white.opacity(0.14))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.28), lineWidth: 1))
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    guard !targetClientRunning else { return }
                                    let servers = pendingBarbelDisableServers
                                    let shouldApplyGeometry = pendingForceGeometryApplyAfterBarbelModal
                                    pendingBarbelDisableServers = []
                                    pendingForceGeometryApplyAfterBarbelModal = false
                                    model.disableBarbelModsAndCleanup(
                                        for: servers,
                                        newOptions: optionsDraft,
                                        newProtection: protectionDraft,
                                        removeFiles: true
                                    ) { ok in
                                        if ok {
                                            protectionDraft = model.localProtection
                                            settingsSaveAckToken += 1
                                            if shouldApplyGeometry {
                                                model.postMacWindowGeometryApplyDarwinNotification()
                                                geometryApplyAckToken += 1
                                            }
                                        }
                                    }
                                } label: {
                                    Text("Tak, usuń i przywróć")
                                        .font(.system(size: 10.8, weight: .heavy))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 13)
                                        .frame(height: 30)
                                        .background(Color(red: 0.84, green: 0.22, blue: 0.22))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(red: 1.0, green: 0.54, blue: 0.54).opacity(0.75), lineWidth: 1))
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                                .disabled(targetClientRunning)
                                .opacity(targetClientRunning ? 0.42 : 1.0)
                            }
                            .padding(.top, 2)
                        }
                        .padding(18)
                        .frame(width: 470)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.96))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(themeAccent.opacity(0.42), lineWidth: 1.2)
                        )
                        .shadow(color: .black.opacity(0.75), radius: 24, y: 10)
                    }
                    .zIndex(60)
                    .transition(animOn ? .opacity : .identity)
                }

                // Pelnoekranowa warstwa startowa / offline / delta self-updatera
                if !isReady {
                    LauncherSelfUpdateOverlayView(
                        phase: model.startupPhase,
                        isUltraTheme: defaultIsUltra,
                        celebrationVersion: model.celebrationVersion,
                        updateInfo: model.availableLauncherUpdate,
                        canWriteBaseDir: model.canWriteBaseDir,
                        progress: model.launcherUpdateProgress,
                        bytesDone: model.launcherUpdateBytesDone,
                        bytesTotal: model.launcherUpdateBytesTotal,
                        speedMBps: model.launcherUpdateSpeedMBps,
                        restartCountdown: model.launcherUpdateRestartCountdown,
                        statusText: model.launcherUpdateStage.label,
                        errorMessage: model.launcherUpdateError,
                        isServerUnreachable: model.startupServerUnreachable,
                        isCancelLocked: model.launcherUpdateStage.isPastDownload,
                        onContinueOffline: { model.continueWithoutStartupCheck() },
                        onRetryOnline: { model.runStartupCheck(isAutoRetry: false) },
                        onStartUpdate: { model.applyLauncherUpdate() },
                        onCancelUpdate: { model.cancelLauncherUpdate() },
                        onSkipUpdate: { model.skipLauncherUpdate() },
                        onOpenReleases: { model.openLauncherReleasesPage() },
                        onOpenChangelog: {
                            model.openChangelog(
                                source: .launcher,
                                targetVersion: model.availableLauncherUpdate?.version,
                                isUltraAccent: defaultIsUltra
                            )
                        }
                    )
                    .transition(animOn ? .opacity.combined(with: .scale(scale: 1.02)) : .identity)
                    .zIndex(50)
                }

                // Wspolny modal podgladu zmian (Changelog) nad wszystkimi warstwami
                if let changelogReq = model.changelogModalRequest {
                    ChangelogModalView(
                        request: changelogReq,
                        activeSource: model.activeChangelogSource,
                        loadState: model.changelogLoadState,
                        animOn: animOn,
                        onSelectTab: { src in
                            model.selectChangelogTab(src)
                        },
                        onRetry: {
                            model.reloadActiveChangelog()
                        },
                        onOpenGitHub: { src in
                            model.openFullChangelogInBrowser(source: src)
                        },
                        onClose: {
                            model.closeChangelogModal()
                        }
                    )
                    .zIndex(95)
                }
            }
            .frame(width: 880, height: 520)
            .clipped()
            .animation(animOn ? .easeInOut(duration: 0.32) : nil, value: model.startupPhase)
        }
        .frame(width: 880, height: 520, alignment: .top)
        .environment(\.launcherAnimationsEnabled, animOn)
        .background(
            WindowConfigurator { visible in
                if model.windowIsVisible != visible {
                    model.windowIsVisible = visible
                }
            }
        )
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
        .onExitCommand {
            if model.changelogModalRequest != nil {
                model.closeChangelogModal()
                return
            }
            if !pendingBarbelDisableServers.isEmpty {
                pendingBarbelDisableServers = []
                pendingForceGeometryApplyAfterBarbelModal = false
                return
            }
            guard model.showAppOptions else { return }
            attemptCloseOptions(animated: animOn)
        }
        .onAppear {
            FastAssetCache.shared.prewarm()
            if !hasInitializedLayoutMode {
                hasInitializedLayoutMode = true
                if let pending = model.pendingLayoutTransition, model.appOptions.enableAnimations {
                    let valid = (pending == "toSingle" && model.appOptions.singleServerMode)
                        || (pending == "toDual" && !model.appOptions.singleServerMode)
                        || (pending == "switchToUltra" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "ultra")
                        || (pending == "switchToLong" && model.appOptions.singleServerMode && model.appOptions.defaultServerId == "long")
                    if valid {
                        if pending == "switchToUltra" || pending == "switchToLong" {
                            renderedSingleMode = true
                            renderedSingleServerId = (pending == "switchToUltra") ? "long" : "ultra"
                        } else {
                            renderedSingleMode = (pending == "toSingle") ? false : true
                            renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
                        }
                    } else {
                        renderedSingleMode = model.appOptions.singleServerMode
                        renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
                        model.clearPendingLayoutTransition()
                    }
                } else {
                    renderedSingleMode = model.appOptions.singleServerMode
                    renderedSingleServerId = (model.appOptions.defaultServerId == "ultra") ? "ultra" : "long"
                    if model.pendingLayoutTransition != nil {
                        model.clearPendingLayoutTransition()
                    }
                }
                consumeStartupLayoutTransitionIfNeeded(animated: animOn)
            }
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .onChange(of: model.startupPhase) { _, newPhase in
            if newPhase == .ready {
                consumeStartupLayoutTransitionIfNeeded(animated: animOn)
            }
        }
        .onChange(of: model.localProtection) { oldRules, newRules in
            protectionDraft = newRules.applyingEdits(base: oldRules, edited: protectionDraft)
        }
        .onDisappear {
            cancelLayoutTransitionWorkItems()
        }
        .alert("Odinstalować \(p.title)?", isPresented: $showUninstallConfirm) {
            Button("Anuluj", role: .cancel) { }
            Button("Odinstaluj", role: .destructive) {
                model.uninstallClient(for: p)
            }
        } message: {
            Text("Przeniesie folder \(model.folderURL(for: p).lastPathComponent) do Kosza: pliki gry, \(p.appName), a także Twoje własne mody i pliki chronione regułami w tym folderze. Usunie też zapisany stan wersji. Ustawienia postaci zapisane poza tym folderem zostaną.")
        }
        .alert("Pełne odinstalowanie XXXOTS Launcher?", isPresented: $showFullUninstallConfirm) {
            Button("Anuluj", role: .cancel) { }
            Button("Usuń wszystko", role: .destructive) {
                model.fullUninstall()
            }
        } message: {
            Text("Przeniesie do Kosza oba klienty (XXXOTS Long i XXXOTS ULTRA) razem z Twoimi własnymi modami i plikami chronionymi regułami. Ustawienia, reguły ochrony i aplikację launchera usunie na stałe.")
        }
        .alert("Niezapisane zmiany", isPresented: $showDiscardOptionsAlert) {
            Button("Nie", role: .cancel) {
                pendingRepairProfileAfterDiscard = nil
                pendingVerifyProfileAfterDiscard = nil
            }
            Button("Tak", role: .destructive) {
                let repairTarget = pendingRepairProfileAfterDiscard
                let verifyTarget = pendingVerifyProfileAfterDiscard
                pendingRepairProfileAfterDiscard = nil
                pendingVerifyProfileAfterDiscard = nil
                closeOptionsNow(animated: animOn)
                if let repairTarget = repairTarget {
                    model.syncBuild(for: repairTarget)
                }
                if let verifyTarget = verifyTarget {
                    model.updateFiles(for: verifyTarget, verifyAllFiles: true)
                }
            }
        } message: {
            Text("Czy na pewno chcesz wyjść z ustawień bez zapisywania zmian?")
        }
        .alert("Nie można odczytać reguł ochrony", isPresented: $model.showProtectionFileAlert) {
            Button("Otwórz plik") {
                model.openLocalProtectionFile()
            }
            Button("Przywróć domyślne", role: .destructive) {
                model.restoreDefaultProtectionFile()
            }
            Button("Później", role: .cancel) { }
        } message: {
            Text("protection_rules.local.json: \(model.protectionFileError ?? "błąd odczytu").\n\nPlik nie został zmieniony. Aktualizacje plików gry są wstrzymane, dopóki go nie poprawisz. Przywrócenie domyślnych reguł zapisze kopię obecnego pliku.")
        }
        .alert(
            model.userNotice?.title ?? "",
            isPresented: Binding(
                get: { model.userNotice != nil },
                set: { if !$0 { model.userNotice = nil } }
            )
        ) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(model.userNotice?.message ?? "")
        }
    }
}
