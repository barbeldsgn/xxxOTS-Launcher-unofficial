import SwiftUI
import AppKit

// MARK: - Cache zasobow graficznych

final class FastAssetCache {
    static let shared = FastAssetCache()

    private struct CacheKey: Hashable {
        let name: String
        let maxPixel: Int
    }

    private let lock = NSLock()
    private var cache: [CacheKey: NSImage] = [:]

    func image(_ name: String, maxPixel: CGFloat? = nil) -> NSImage? {
        let key = CacheKey(name: name, maxPixel: maxPixel.map { Int($0) } ?? 0)
        lock.lock()
        if let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let raw = bundleImage(name) else { return nil }
        let out = maxPixel.map { Self.resized(raw, maxPixel: $0) } ?? raw
        lock.lock()
        cache[key] = out
        lock.unlock()
        return out
    }

    func prewarm() {
        _ = image("background.jpg", maxPixel: 1760)
        _ = image("background_ultra.jpg", maxPixel: 1760)
        _ = image("logo_long.png", maxPixel: 480) ?? image("logo.png", maxPixel: 480)
        _ = image("icon_ultra.png", maxPixel: 480) ?? image("logo_ultra.png", maxPixel: 480)
        _ = image("logo_long.png", maxPixel: 260) ?? image("logo.png", maxPixel: 260) ?? image("logo_tile.png", maxPixel: 260)
        _ = image("icon_ultra.png", maxPixel: 260) ?? image("logo_ultra.png", maxPixel: 260)
        for name in [
            "button_play.png", "button_hover_play.png",
            "button_update.png", "button_hover_update.png",
            "button_play_ultra.png", "button_hover_play_ultra.png",
            "button_update_ultra.png", "button_hover_update_ultra.png",
            "bg_button_update.png", "bg_button_update_ultra.png",
            "icon_play.png", "icon_update.png", "logo_company.png"
        ] {
            _ = image(name)
        }
    }

    private static func resized(_ img: NSImage, maxPixel: CGFloat) -> NSImage {
        let srcSize = img.size
        guard srcSize.width > 0 && srcSize.height > 0 else { return img }
        let repW = img.representations.first.map { CGFloat($0.pixelsWide) } ?? srcSize.width
        let repH = img.representations.first.map { CGFloat($0.pixelsHigh) } ?? srcSize.height
        let baseW = repW > 0 ? repW : srcSize.width
        let baseH = repH > 0 ? repH : srcSize.height
        let longest = max(baseW, baseH)
        guard longest > maxPixel else { return img }

        let scale = maxPixel / longest
        let dstW = max(1, Int((baseW * scale).rounded()))
        let dstH = max(1, Int((baseH * scale).rounded()))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: dstW,
            pixelsHigh: dstH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return img }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            ctx.imageInterpolation = .high
            NSGraphicsContext.current = ctx
            img.draw(
                in: NSRect(x: 0, y: 0, width: dstW, height: dstH),
                from: NSRect(origin: .zero, size: srcSize),
                operation: .copy,
                fraction: 1.0
            )
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: NSSize(width: dstW, height: dstH))
        out.addRepresentation(rep)
        return out
    }
}

// MARK: - Srodowisko animacji, modyfikatory, spinner i okno

struct LauncherAnimationsEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var launcherAnimationsEnabled: Bool {
        get { self[LauncherAnimationsEnabledKey.self] }
        set { self[LauncherAnimationsEnabledKey.self] = newValue }
    }
}

struct LauncherButtonHoverModifier: ViewModifier {
    let glowColor: Color
    let isEnabled: Bool
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let active = isHovered && isEnabled
        content
            .scaleEffect(active && animOn ? 1.045 : 1.0)
            .brightness(active ? 0.08 : 0.0)
            .shadow(
                color: active ? glowColor.opacity(animOn ? 0.50 : 0.18) : .clear,
                radius: active ? 7 : 0,
                y: active ? 1 : 0
            )
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: active)
            .onHover { isHovered = $0 }
    }
}

extension View {
    func launcherHover(_ glowColor: Color = .white, enabled: Bool = true) -> some View {
        modifier(LauncherButtonHoverModifier(glowColor: glowColor, isEnabled: enabled))
    }
}

struct SpinningSymbolView: View {
    let systemName: String
    let size: CGFloat
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var angle: Double = 0

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .bold))
            .rotationEffect(.degrees(animOn ? angle : 0))
            .id(animOn)
            .onAppear {
                guard animOn else { angle = 0; return }
                angle = 0
                withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

struct SpinningAssetView: View {
    let image: NSImage
    let size: CGFloat
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var angle: Double = 0

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .rotationEffect(.degrees(animOn ? angle : 0))
            .id(animOn)
            .onAppear {
                guard animOn else { angle = 0; return }
                angle = 0
                withAnimation(.linear(duration: 0.95).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

final class PassThroughTitleField: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct WindowConfigurator: NSViewRepresentable {
    let onVisibilityChange: (Bool) -> Void

    final class Coordinator {
        var onVisibilityChange: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?
        private let closeGuard = WindowCloseGuard()

        init(onVisibilityChange: @escaping (Bool) -> Void) {
            self.onVisibilityChange = onVisibilityChange
        }

        func attach(to win: NSWindow) {
            closeGuard.install(on: win)
            if observedWindow === win { return }
            detach()
            observedWindow = win
            let nc = NotificationCenter.default
            let reportVisibility: () -> Void = { [weak self, weak win] in
                guard let self = self, let win = win else { return }
                let visible = win.occlusionState.contains(.visible) && !win.isMiniaturized
                DispatchQueue.main.async {
                    self.onVisibilityChange(visible)
                }
            }
            let names: [Notification.Name] = [
                NSWindow.didChangeOcclusionStateNotification,
                NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification
            ]
            for name in names {
                let tok = nc.addObserver(forName: name, object: win, queue: .main) { _ in
                    reportVisibility()
                }
                tokens.append(tok)
            }
            reportVisibility()
        }

        func detach() {
            let nc = NotificationCenter.default
            for tok in tokens {
                nc.removeObserver(tok)
            }
            tokens.removeAll()
            observedWindow = nil
        }

        deinit {
            detach()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onVisibilityChange: onVisibilityChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            guard let win = view.window else { return }
            Self.configureWindow(win)
            coordinator.attach(to: win)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                Self.centerOnMouseScreen(win)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onVisibilityChange = onVisibilityChange
        if let win = nsView.window {
            context.coordinator.attach(to: win)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private static func configureWindow(_ win: NSWindow) {
        let titleText = "XXXOTS Launcher for MacOS"
        win.title = titleText
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = false
        win.styleMask.remove(.fullSizeContentView)
        win.isMovableByWindowBackground = true
        win.backgroundColor = .black
        win.appearance = NSAppearance(named: .darkAqua)
        win.isRestorable = false
        win.setFrameAutosaveName("")

        if let closeBtn = win.standardWindowButton(.closeButton),
           let titlebarView = closeBtn.superview {
            if titlebarView.subviews.first(where: { $0 is PassThroughTitleField }) == nil {
                let lbl = PassThroughTitleField(labelWithString: titleText)
                lbl.translatesAutoresizingMaskIntoConstraints = false
                lbl.alignment = .center
                lbl.lineBreakMode = .byTruncatingMiddle
                lbl.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
                lbl.textColor = NSColor.white.withAlphaComponent(0.88)
                titlebarView.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.centerXAnchor.constraint(equalTo: titlebarView.centerXAnchor),
                    lbl.centerYAnchor.constraint(equalTo: titlebarView.centerYAnchor),
                    lbl.leadingAnchor.constraint(greaterThanOrEqualTo: titlebarView.leadingAnchor, constant: 76),
                    lbl.trailingAnchor.constraint(lessThanOrEqualTo: titlebarView.trailingAnchor, constant: -76)
                ])
            }
        }
        centerOnMouseScreen(win)
    }

    static func centerOnMouseScreen(_ win: NSWindow) {
        let mouseLoc = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? win.screen
            ?? NSScreen.main
        guard let screen = targetScreen else { return }
        let vis = screen.visibleFrame
        let size = win.frame.size
        let x = floor(vis.origin.x + (vis.size.width - size.width) * 0.5)
        let y = floor(vis.origin.y + (vis.size.height - size.height) * 0.5)
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

// MARK: - Natywna obsluga klikniec LPM/PPM

final class NonDraggableClickNSView: NSView {
    var isEnabled: Bool = true {
        didSet {
            if oldValue != isEnabled {
                if !isEnabled {
                    if isTrackingPress || isTrackingRightPress {
                        let wasRight = isTrackingRightPress
                        isTrackingPress = false
                        isTrackingRightPress = false
                        onPressChange?(false)
                        if wasRight {
                            onRightPressChange?(false)
                        }
                    }
                    onHoverChange?(false)
                }
                window?.invalidateCursorRects(for: self)
            }
        }
    }
    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onHoverChange: ((Bool) -> Void)?
    var onPressChange: ((Bool) -> Void)?
    var onRightPressChange: ((Bool) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isTrackingPress = false
    private var isTrackingRightPress = false

    override var mouseDownCanMoveWindow: Bool { false }
    override var isFlipped: Bool { true }

    // Obsługa klawiatury (Tab + Spacja/Enter) przy włączonej nawigacji klawiaturą w systemie
    override var acceptsFirstResponder: Bool { isEnabled && NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    override func keyDown(with event: NSEvent) {
        let isActivationKey = event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76
        guard isEnabled, isActivationKey, !event.isARepeat else {
            super.keyDown(with: event)
            return
        }
        onClick?()
    }

    var accessibilityText: String?
    override func isAccessibilityElement() -> Bool { accessibilityText != nil }
    override func accessibilityLabel() -> String? { accessibilityText }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityEnabled() -> Bool { isEnabled }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onClick?()
        return true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled else { return nil }
        return super.hitTest(point)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        return nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea {
            removeTrackingArea(ta)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, !isTrackingRightPress else { return }
        isTrackingPress = true
        onPressChange?(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingPress else { return }
        let pt = convert(event.locationInWindow, from: nil)
        onPressChange?(bounds.contains(pt))
    }

    override func mouseUp(with event: NSEvent) {
        guard isTrackingPress else { return }
        isTrackingPress = false
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        onPressChange?(false)
        if inside && isEnabled {
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard isEnabled, !isTrackingPress, onRightClick != nil else { return }
        isTrackingRightPress = true
        onPressChange?(true)
        onRightPressChange?(true)
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard isTrackingRightPress else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        onPressChange?(inside)
        onRightPressChange?(inside)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard isTrackingRightPress else { return }
        isTrackingRightPress = false
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        onPressChange?(false)
        onRightPressChange?(false)
        if inside && isEnabled {
            onRightClick?()
        }
    }
}

struct NativeClickOverlay: NSViewRepresentable {
    var isEnabled: Bool = true
    let onClick: () -> Void
    var onRightClick: (() -> Void)? = nil
    var onHoverChange: ((Bool) -> Void)? = nil
    var onPressChange: ((Bool) -> Void)? = nil
    var onRightPressChange: ((Bool) -> Void)? = nil
    private var accessibilityText: String? = nil

    /// Nazwa przycisku dla VoiceOver.
    func accessibilityName(_ text: String) -> NativeClickOverlay {
        var copy = self
        copy.accessibilityText = text
        return copy
    }

    init(
        isEnabled: Bool = true,
        onClick: @escaping () -> Void,
        onHoverChange: ((Bool) -> Void)? = nil,
        onPressChange: ((Bool) -> Void)? = nil
    ) {
        self.isEnabled = isEnabled
        self.onClick = onClick
        self.onRightClick = nil
        self.onHoverChange = onHoverChange
        self.onPressChange = onPressChange
        self.onRightPressChange = nil
    }

    init(
        isEnabled: Bool = true,
        onClick: @escaping () -> Void,
        onRightClick: (() -> Void)?,
        onHoverChange: ((Bool) -> Void)? = nil,
        onPressChange: ((Bool) -> Void)? = nil,
        onRightPressChange: ((Bool) -> Void)? = nil
    ) {
        self.isEnabled = isEnabled
        self.onClick = onClick
        self.onRightClick = onRightClick
        self.onHoverChange = onHoverChange
        self.onPressChange = onPressChange
        self.onRightPressChange = onRightPressChange
    }

    func makeNSView(context: Context) -> NonDraggableClickNSView {
        let view = NonDraggableClickNSView()
        view.isEnabled = isEnabled
        view.onClick = onClick
        view.onRightClick = onRightClick
        view.onHoverChange = onHoverChange
        view.onPressChange = onPressChange
        view.onRightPressChange = onRightPressChange
        view.accessibilityText = accessibilityText
        return view
    }

    func updateNSView(_ nsView: NonDraggableClickNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onClick = onClick
        nsView.onRightClick = onRightClick
        nsView.onHoverChange = onHoverChange
        nsView.onPressChange = onPressChange
        nsView.onRightPressChange = onRightPressChange
        nsView.accessibilityText = accessibilityText
    }
}

// MARK: - Styl przelacznika

struct LauncherToggleStyle: ToggleStyle {
    let accentColor: Color
    let animOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button {
            if animOn {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    configuration.isOn.toggle()
                }
            } else {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? accentColor.opacity(0.92) : Color.white.opacity(0.14))
                    .overlay(
                        Capsule()
                            .stroke(on ? accentColor.opacity(0.95) : Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .shadow(color: on && isEnabled ? accentColor.opacity(0.45) : .clear, radius: 5)

                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                    .padding(2)
            }
            .frame(width: 34, height: 19)
            .opacity(isEnabled ? 1.0 : 0.42)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}
