import SwiftUI

// MARK: - Zakladka Ustawienia -> Log

extension InlineOptionsView {
    private func logLineColor(_ text: String) -> Color {
        if text.contains("BŁĄD") || text.contains("BLAD") {
            return Color(red: 1.0, green: 0.56, blue: 0.56)
        }
        if text.contains("OSTRZEŻENIE") {
            return Color(red: 1.0, green: 0.82, blue: 0.42)
        }
        if text.contains("SUKCES") || text.contains("OK:") {
            return Color(red: 0.50, green: 0.94, blue: 0.58)
        }
        if text.contains("clean / PPM") {
            return Color(red: 0.82, green: 0.95, blue: 1.0)
        }
        return .white.opacity(0.88)
    }

    func logTabContent(animOn: Bool) -> some View {
        // Zakladka LOG: Pelny widok logow launchera
        sectionCard(
            icon: "terminal",
            title: "LOG LAUNCHERA",
            badge: "\(logs.count) wpisów"
        ) {
            Group {
                if logs.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "terminal")
                            .font(.system(size: 18))
                            .foregroundColor(accentColor.opacity(0.55))
                        Text("Brak wpisów w logu")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.74))
                        Text("Tutaj pojawią się komunikaty z aktualizacji, uruchamiania klienta (LPM/PPM) i zmian ustawień.")
                            .font(.system(size: 9.6))
                            .foregroundColor(.white.opacity(0.48))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(alignment: .leading, spacing: 2.5) {
                                ForEach(logs) { line in
                                    Text(line.text)
                                        .font(.system(size: 10.4, design: .monospaced))
                                        .foregroundColor(logLineColor(line.text))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .id(line.id)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .onAppear {
                            if let last = logs.last {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                        .onChange(of: logs.last?.id) { _, newId in
                            if let lastId = newId {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.36))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .cornerRadius(6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(animOn ? .opacity.combined(with: .offset(x: 10)) : .identity)
    }
}
