import SwiftUI
import AppKit

// MARK: - Wbudowany modal podgladu zmian (Changelog)

struct ChangelogModalView: View {
    let request: ChangelogModalRequest
    let activeSource: ChangelogSource
    let loadState: ChangelogLoadState
    let animOn: Bool
    let onSelectTab: (ChangelogSource) -> Void
    let onRetry: () -> Void
    let onOpenGitHub: (ChangelogSource) -> Void
    let onClose: () -> Void

    private var accentColor: Color {
        if request.isUltraAccent {
            return Color(red: 0.49, green: 0.94, blue: 0.25)
        }
        switch activeSource {
        case .gameEngine:
            return Color(red: 0.30, green: 0.84, blue: 0.96)
        case .barbelMods, .launcher:
            return Color(red: 0.96, green: 0.72, blue: 0.24)
        }
    }

    private var activeTab: ChangelogTabItem {
        request.tabs.first(where: { $0.source == activeSource }) ?? request.tabs[0]
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture {
                    onClose()
                }

            VStack(spacing: 0) {
                headerView
                Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)
                bodyContentView
                Rectangle().fill(Color.white.opacity(0.09)).frame(height: 1)
                footerView
            }
            .frame(width: 600, height: 390)
            .background(
                LinearGradient(
                    colors: request.isUltraAccent
                        ? [
                            Color(red: 0.06, green: 0.09, blue: 0.065).opacity(0.985),
                            Color(red: 0.045, green: 0.055, blue: 0.048).opacity(0.992)
                        ]
                        : [
                            Color(red: 0.10, green: 0.08, blue: 0.07).opacity(0.98),
                            Color(red: 0.06, green: 0.05, blue: 0.05).opacity(0.99)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(accentColor.opacity(0.42), lineWidth: 1.1)
                    .allowsHitTesting(false)
            )
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.75), radius: 24, y: 10)
            .transition(animOn ? .opacity.combined(with: .scale(scale: 0.97)) : .identity)
        }
        .onExitCommand {
            onClose()
        }
    }

    private var headerView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(accentColor.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(accentColor.opacity(0.45), lineWidth: 1)
                        )
                    Image(systemName: activeSource.sfSymbol)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(accentColor)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(activeSource.modalTitle)
                        .font(.system(size: 13.5, weight: .heavy))
                        .foregroundColor(.white.opacity(0.96))

                    HStack(spacing: 6) {
                        if case .loaded(let section) = loadState {
                            Text("v\(section.version)")
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundColor(accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(accentColor.opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(accentColor.opacity(0.38), lineWidth: 0.8)
                                )
                                .cornerRadius(4)

                            if let date = section.date, !date.isEmpty {
                                Text(date)
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.56))
                            }

                            if let badge = section.platformBadge, !badge.isEmpty {
                                Text("· \(badge)")
                                    .font(.system(size: 9.2, weight: .medium))
                                    .foregroundColor(.white.opacity(0.48))
                            }
                        } else if let target = ChangelogMarkdownParser.normalizeVersion(activeTab.targetVersion) {
                            Text("v\(target)")
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundColor(accentColor)
                        } else {
                            Text("Najnowsza wersja")
                                .font(.system(size: 9.5))
                                .foregroundColor(.white.opacity(0.54))
                        }
                    }
                }

                Spacer(minLength: 8)

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.70))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.07))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        )
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .launcherHover(.white)
                .help("Zamknij (ESC)")
            }

            if request.tabs.count > 1 {
                HStack(spacing: 6) {
                    ForEach(request.tabs) { tab in
                        let isSelected = (tab.source == activeSource)
                        let tabAccent: Color = request.isUltraAccent
                            ? Color(red: 0.49, green: 0.94, blue: 0.25)
                            : (tab.source == .gameEngine
                               ? Color(red: 0.30, green: 0.84, blue: 0.96)
                               : Color(red: 0.96, green: 0.72, blue: 0.24))
                        let verSuffix = ChangelogMarkdownParser.normalizeVersion(tab.targetVersion).map { " v\($0)" } ?? ""

                        Button {
                            onSelectTab(tab.source)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tab.source.sfSymbol)
                                    .font(.system(size: 9.8, weight: .bold))
                                Text("\(tab.source.tabLabel)\(verSuffix)")
                                    .font(.system(size: 10.2, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundColor(isSelected ? .white : .white.opacity(0.62))
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .background(isSelected ? tabAccent.opacity(0.20) : Color.white.opacity(0.05))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isSelected ? tabAccent.opacity(0.65) : Color.white.opacity(0.10), lineWidth: 1)
                            )
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .launcherHover(tabAccent)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.26))
    }

    @ViewBuilder
    private var bodyContentView: some View {
        switch loadState {
        case .idle, .loading:
            VStack(spacing: 10) {
                if animOn {
                    SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 20)
                        .foregroundColor(accentColor)
                } else {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(accentColor)
                }
                Text("Pobieranie listy zmian...")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.78))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .error(let message):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.54, blue: 0.48))
                Text(message)
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundColor(.white.opacity(0.80))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                Button {
                    onRetry()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Spróbuj ponownie")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(accentColor.opacity(0.22))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(accentColor.opacity(0.55), lineWidth: 1)
                    )
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .launcherHover(accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .loaded(let section):
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 7) {
                    if section.blocks.isEmpty {
                        Text("Brak szczegółowego opisu dla tej wersji.")
                            .font(.system(size: 11.2))
                            .foregroundColor(.white.opacity(0.60))
                    } else {
                        ForEach(section.blocks) { block in
                            renderBlock(block)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func renderBlock(_ block: ChangelogBlock) -> some View {
        switch block {
        case .sectionHeading(_, let text):
            Text(text)
                .font(.system(size: 12.0, weight: .heavy))
                .foregroundColor(accentColor)
                .padding(.top, 5)
                .padding(.bottom, 1)

        case .subHeading(_, let text):
            Text(text)
                .font(.system(size: 11.0, weight: .bold))
                .foregroundColor(.white.opacity(0.92))
                .padding(.top, 3)

        case .bullet(_, let spans):
            HStack(alignment: .top, spacing: 7) {
                Circle()
                    .fill(accentColor.opacity(0.85))
                    .frame(width: 4.5, height: 4.5)
                    .padding(.top, 5.5)
                renderedSpans(spans, baseSize: 11.0, baseColor: .white.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .subBullet(_, let spans):
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.38))
                    .frame(width: 4.5, height: 1.5)
                    .padding(.top, 6.8)
                renderedSpans(spans, baseSize: 10.5, baseColor: .white.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 14)

        case .paragraph(_, let spans):
            renderedSpans(spans, baseSize: 10.8, baseColor: .white.opacity(0.76))
                .fixedSize(horizontal: false, vertical: true)

        case .divider:
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private func renderedSpans(_ spans: [ChangelogInlineSpan], baseSize: CGFloat, baseColor: Color) -> Text {
        spans.reduce(Text("")) { acc, span in
            switch span {
            case .text(let s):
                return acc + Text(s)
                    .font(.system(size: baseSize))
                    .foregroundColor(baseColor)
            case .bold(let s):
                return acc + Text(s)
                    .font(.system(size: baseSize, weight: .bold))
                    .foregroundColor(.white.opacity(0.96))
            case .code(let s):
                return acc + Text(s)
                    .font(.system(size: baseSize - 0.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(accentColor.opacity(0.95))
            }
        }
    }

    private var footerView: some View {
        HStack(spacing: 10) {
            Button {
                onOpenGitHub(activeSource)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Pełny changelog na GitHub")
                        .font(.system(size: 10.8, weight: .bold))
                }
                .foregroundColor(.white.opacity(0.90))
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(Color.white.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .launcherHover(accentColor)
            .help("Otwórz pełny plik CHANGELOG.md na GitHubie")

            Spacer()

            Button {
                onClose()
            } label: {
                Text("Zamknij")
                    .font(.system(size: 11.0, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .frame(height: 28)
                    .background(accentColor)
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .launcherHover(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.28))
    }
}
