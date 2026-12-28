import Foundation
import AppKit

// MARK: - Zamykanie launchera w trakcie operacji na plikach

/// Pilnuje, żeby launcher nie zamknął się w połowie aktualizacji bez pytania.
final class TerminationGuard {
    static let shared = TerminationGuard()
    weak var model: LauncherModel?
    /// Ustawiane przy celowym zamknięciu (samoaktualizacja, pełne odinstalowanie).
    var allowsTermination = false
    private var isWaitingForIdle = false

    private init() {}

    var needsConfirmation: Bool {
        !allowsTermination && (model?.isBusyNow() ?? false)
    }

    func reply(to app: NSApplication) -> NSApplication.TerminateReply {
        guard needsConfirmation, let model = model else { return .terminateNow }
        if isWaitingForIdle { return .terminateLater }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Launcher wciąż pracuje"
        alert.informativeText = "Trwa operacja na plikach gry. Zamknięcie teraz ją przerwie i może być potrzebna ponowna aktualizacja."
        alert.addButton(withTitle: "Zostań")
        alert.addButton(withTitle: "Przerwij i zamknij")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        guard needsConfirmation else { return .terminateNow }

        // Poczekaj, aż trwający zapis się skończy, i dopiero wtedy zamknij
        isWaitingForIdle = true
        model.cancelActive()
        DispatchQueue.global(qos: .userInitiated).async {
            let deadline = Date().addingTimeInterval(Tuning.terminationWaitLimit)
            while self.needsConfirmation && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            DispatchQueue.main.async {
                self.isWaitingForIdle = false
                app.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
}

/// Przechwytuje zamknięcie okna, a resztę wywołań przekazuje do delegata SwiftUI.
final class WindowCloseGuard: NSObject, NSWindowDelegate {
    private weak var original: NSWindowDelegate?

    func install(on window: NSWindow) {
        guard window.delegate !== self else { return }
        original = window.delegate
        window.delegate = self
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if TerminationGuard.shared.needsConfirmation {
            NSApp.terminate(nil)
            return false
        }
        return original?.windowShouldClose?(sender) ?? true
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let original = original, original.responds(to: aSelector) { return original }
        return super.forwardingTarget(for: aSelector)
    }
}
