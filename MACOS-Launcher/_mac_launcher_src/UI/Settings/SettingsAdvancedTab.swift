import SwiftUI

// MARK: - Zakladka Ustawienia -> Zaawansowane

extension InlineOptionsView {
    private struct RuleEntryItem: Identifiable {
        let id: String
        let pattern: String
        let isDeleteRule: Bool
        let isDefault: Bool
        let clientBinaryBadge: String?
        let descriptionText: String
    }

    private var combinedUserRules: [RuleEntryItem] {
        var list: [RuleEntryItem] = []
        for pat in protectionDraft.doNotModify {
            let desc = ProtectionRuleSet.defaultDescription(for: pat)
                ?? "Własna reguła — plik/folder nie będzie nadpisywany ani usuwany podczas aktualizacji"
            list.append(RuleEntryItem(
                id: "mod:\(pat)",
                pattern: pat,
                isDeleteRule: false,
                isDefault: ProtectionRuleSet.isDefaultPattern(pat),
                clientBinaryBadge: ProtectionRuleSet.clientBinaryBadge(for: pat),
                descriptionText: desc
            ))
        }
        for pat in protectionDraft.doNotDelete {
            let desc = ProtectionRuleSet.defaultDescription(for: pat)
                ?? "Własna reguła — chroniony przed usunięciem (może otrzymać aktualizacje z serwera)"
            list.append(RuleEntryItem(
                id: "del:\(pat)",
                pattern: pat,
                isDeleteRule: true,
                isDefault: ProtectionRuleSet.isDefaultPattern(pat),
                clientBinaryBadge: ProtectionRuleSet.clientBinaryBadge(for: pat),
                descriptionText: desc
            ))
        }
        // Wyróżnij i przypnij reguły plików wykonywalnych klienta (.app / .exe) na górze listy
        let binaryRules = list.filter { $0.clientBinaryBadge != nil }
        let otherRules = list.filter { $0.clientBinaryBadge == nil }
        return binaryRules + otherRules
    }

    private func addProtectionRule(pattern: Binding<String>, mode: Int, animOn: Bool) {
        let norm = normalizeProtectionPattern(pattern.wrappedValue)
        guard !norm.isEmpty else { return }
        let apply = {
            if mode == 0 {
                protectionDraft.doNotDelete.removeAll { $0.lowercased() == norm.lowercased() }
                if !protectionDraft.doNotModify.contains(where: { $0.lowercased() == norm.lowercased() }) {
                    protectionDraft.doNotModify.append(norm)
                }
            } else {
                protectionDraft.doNotModify.removeAll { $0.lowercased() == norm.lowercased() }
                if !protectionDraft.doNotDelete.contains(where: { $0.lowercased() == norm.lowercased() }) {
                    protectionDraft.doNotDelete.append(norm)
                }
            }
            pattern.wrappedValue = ""
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func toggleProtectionRuleMode(_ item: RuleEntryItem, animOn: Bool) {
        let apply = {
            if item.isDeleteRule {
                protectionDraft.doNotDelete.removeAll { $0 == item.pattern }
                if !protectionDraft.doNotModify.contains(where: { $0.lowercased() == item.pattern.lowercased() }) {
                    protectionDraft.doNotModify.append(item.pattern)
                }
            } else {
                protectionDraft.doNotModify.removeAll { $0 == item.pattern }
                if !protectionDraft.doNotDelete.contains(where: { $0.lowercased() == item.pattern.lowercased() }) {
                    protectionDraft.doNotDelete.append(item.pattern)
                }
            }
        }
        if animOn {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func removeProtectionRule(_ item: RuleEntryItem, animOn: Bool) {
        let apply = {
            if item.isDeleteRule {
                protectionDraft.doNotDelete.removeAll { $0 == item.pattern }
            } else {
                protectionDraft.doNotModify.removeAll { $0 == item.pattern }
            }
        }
        if animOn {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    func advancedTabContent(
        newRulePattern: Binding<String>,
        newRuleMode: Binding<Int>,
        animOn: Bool
    ) -> some View {
        // Zakladka ZAAWANSOWANE: 2-kolumnowy układ (lewo: dodawanie i narzędzia | prawo: czysta lista wyjątków)
        HStack(alignment: .top, spacing: 12) {
            // Lewa kolumna: Dodawanie reguly + Przegladaj + narzedzia JSON
            sectionCard(
                icon: "shield.lefthalf.filled",
                title: "DODAJ REGUŁĘ I NARZĘDZIA"
            ) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5.5) {
                        Text("Wpisz ścieżkę lub wybierz z katalogu klienta. Wszystkie reguły zapisują się w protection_rules.local.json.")
                            .font(.system(size: 9.2))
                            .foregroundColor(.white.opacity(0.64))
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(spacing: 4.5) {
                            TextField("np. mods/moj_mod/** lub data/custom.otml", text: newRulePattern)
                                .textFieldStyle(.plain)
                                .font(.system(size: 10.3))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4.5)
                                .background(Color.black.opacity(0.54))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(accentColor.opacity(0.36), lineWidth: 1)
                                )
                                .cornerRadius(6)
                                .onSubmit { addProtectionRule(pattern: newRulePattern, mode: newRuleMode.wrappedValue, animOn: animOn) }

                            HStack(spacing: 6) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 10.8, weight: .semibold))
                                Text("Przeglądaj plik / folder")
                                    .font(.system(size: 10.0, weight: .semibold))
                            }
                            .foregroundColor(.white.opacity(0.92))
                            .frame(maxWidth: .infinity)
                            .frame(height: 23)
                            .background(Color.white.opacity(0.10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.17), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(6)
                            .overlay(
                                NativeClickOverlay(isEnabled: true) {
                                    if let picked = onBrowseProtectionPath() {
                                        newRulePattern.wrappedValue = picked
                                    }
                                }
                                .accessibilityName("Przeglądaj plik lub folder")
                            )
                            .help("Otwórz folder klienta i wskaż plik lub podfolder do ochrony")
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text("Nie zmieniaj")
                                    .font(.system(size: 9.8, weight: newRuleMode.wrappedValue == 0 ? .bold : .medium))
                                    .foregroundColor(newRuleMode.wrappedValue == 0 ? accentColor : .white.opacity(0.58))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 20)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(newRuleMode.wrappedValue == 0 ? accentColor.opacity(0.24) : Color.white.opacity(0.02))
                                    )
                                    .overlay(
                                        NativeClickOverlay(isEnabled: true) {
                                            newRuleMode.wrappedValue = 0
                                        }
                                        .accessibilityName("Nowa reguła: nie zmieniaj")
                                    )

                                Text("Nie usuwaj")
                                    .font(.system(size: 9.8, weight: newRuleMode.wrappedValue == 1 ? .bold : .medium))
                                    .foregroundColor(newRuleMode.wrappedValue == 1 ? Color(red: 0.56, green: 0.84, blue: 1.0) : .white.opacity(0.58))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 20)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(newRuleMode.wrappedValue == 1 ? Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.22) : Color.white.opacity(0.02))
                                    )
                                    .overlay(
                                        NativeClickOverlay(isEnabled: true) {
                                            newRuleMode.wrappedValue = 1
                                        }
                                        .accessibilityName("Nowa reguła: nie usuwaj")
                                    )
                            }
                            .padding(2)
                            .background(Color.black.opacity(0.50))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(6)

                            Text(
                                newRuleMode.wrappedValue == 0
                                    ? "Pełna ochrona — aktualizator nigdy nie nadpisze ani nie usunie."
                                    : "Chroni przed usunięciem, ale pozwala pobrać nowszą wersję z serwera."
                            )
                            .font(.system(size: 8.8))
                            .foregroundColor(.white.opacity(0.48))
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        let canAddRule = !normalizeProtectionPattern(newRulePattern.wrappedValue).isEmpty
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 10.6, weight: .bold))
                            Text("Dodaj regułę")
                                .font(.system(size: 10.2, weight: .bold))
                        }
                        .foregroundColor(accentColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 25)
                        .background(accentColor.opacity(0.20))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(accentColor.opacity(0.65), lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                        .cornerRadius(6)
                        .opacity(canAddRule ? 1.0 : 0.42)
                        .overlay(
                            NativeClickOverlay(isEnabled: canAddRule) {
                                addProtectionRule(pattern: newRulePattern, mode: newRuleMode.wrappedValue, animOn: animOn)
                            }
                            .accessibilityName("Dodaj regułę")
                        )

                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "cursorarrow.click.2")
                                .font(.system(size: 9.8, weight: .semibold))
                                .foregroundColor(accentColor.opacity(0.86))
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Tryb uruchamiania (przycisk „Graj”)")
                                    .font(.system(size: 9.0, weight: .bold))
                                    .foregroundColor(.white.opacity(0.84))
                                Text("LPM: standardowo z BarbelMods · PPM: czysty klient bez modów (można uruchamiać równolegle).")
                                    .font(.system(size: 8.6))
                                    .foregroundColor(.white.opacity(0.56))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 4.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.04))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.white.opacity(0.09), lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                        .cornerRadius(6)

                        VStack(alignment: .leading, spacing: 5) {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                            HStack(spacing: 6) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 10.2, weight: .semibold))
                                    .foregroundColor(accentColor)
                                Text("Otwórz reguły (protection_rules.local.json)")
                                    .font(.system(size: 9.9, weight: .bold))
                                    .foregroundColor(.white.opacity(0.92))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 27)
                            .background(Color.white.opacity(0.07))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                                    .allowsHitTesting(false)
                            )
                            .cornerRadius(6)
                            .overlay(
                                NativeClickOverlay(isEnabled: true) {
                                    onOpenProtectionFile()
                                }
                                .accessibilityName("Otwórz reguły")
                            )
                            .launcherHover(accentColor)
                            .help("Otwórz protection_rules.local.json")
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            }
            .frame(width: 318)

            // Prawa kolumna: Czysta przewijana lista wyjatkow
            sectionCard(
                icon: "list.bullet.rectangle",
                title: "LISTA OCHRONY",
                subtitlePill: "\(combinedUserRules.count) reguł · \(protectionDraft.doNotModify.count) nie zmieniaj · \(protectionDraft.doNotDelete.count) nie usuwaj",
                badge: "Kliknij tryb, aby zmienić"
            ) {
                Group {
                    if combinedUserRules.isEmpty {
                        VStack(spacing: 5) {
                            Image(systemName: "shield.slash")
                                .font(.system(size: 18))
                                .foregroundColor(accentColor.opacity(0.55))
                            Text("Brak aktywnych reguł ochrony")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.74))
                            Text("Aktualizator może nadpisywać wszystkie pliki. Użyj przycisku „Przywróć domyślne” na dolnym pasku, aby odtworzyć zalecaną listę launchera.")
                                .font(.system(size: 9.6))
                                .foregroundColor(.white.opacity(0.48))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 18)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(spacing: 5) {
                                ForEach(combinedUserRules) { item in
                                    let isClientBinary = item.clientBinaryBadge != nil
                                    HStack(alignment: .center, spacing: 8) {
                                        Text(item.isDeleteRule ? "NIE USUWAJ" : "NIE ZMIENIAJ")
                                            .font(.system(size: 8.7, weight: .heavy))
                                            .foregroundColor(item.isDeleteRule ? Color(red: 0.56, green: 0.84, blue: 1.0) : (isClientBinary ? Color(red: 0.42, green: 0.94, blue: 0.62) : accentColor))
                                            .frame(width: 78, height: 21)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill((item.isDeleteRule ? Color(red: 0.35, green: 0.72, blue: 1.0) : (isClientBinary ? Color(red: 0.20, green: 0.82, blue: 0.48) : accentColor)).opacity(0.16))
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .stroke((item.isDeleteRule ? Color(red: 0.35, green: 0.72, blue: 1.0) : (isClientBinary ? Color(red: 0.28, green: 0.88, blue: 0.54) : accentColor)).opacity(0.38), lineWidth: 0.8)
                                                    .allowsHitTesting(false)
                                            )
                                            .overlay(
                                                NativeClickOverlay(isEnabled: true) {
                                                    toggleProtectionRuleMode(item, animOn: animOn)
                                                }
                                                .accessibilityName("\(item.isDeleteRule ? "Nie usuwaj" : "Nie zmieniaj"), zmień tryb reguły \(item.pattern)")
                                            )
                                            .help("Kliknij, aby przełączyć między „Nie zmieniaj” a „Nie usuwaj”")

                                        VStack(alignment: .leading, spacing: 1.5) {
                                            HStack(spacing: 5) {
                                                if isClientBinary {
                                                    Image(systemName: "checkmark.shield.fill")
                                                        .font(.system(size: 10))
                                                        .foregroundColor(Color(red: 0.42, green: 0.94, blue: 0.62))
                                                }

                                                Text(item.pattern)
                                                    .font(.system(size: 10.6, weight: .semibold))
                                                    .foregroundColor(isClientBinary ? Color(red: 0.86, green: 1.0, blue: 0.92) : .white.opacity(0.92))
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)

                                                if let binaryBadge = item.clientBinaryBadge {
                                                    Text("· \(binaryBadge)")
                                                        .font(.system(size: 8.8, weight: .bold))
                                                        .foregroundColor(Color(red: 0.42, green: 0.94, blue: 0.62))
                                                        .lineLimit(1)
                                                        .help("Chroniony plik uruchomieniowy klienta — aktualizacje nie nadpiszą tej paczki")
                                                } else if item.isDefault {
                                                    Text("· Podstawowe")
                                                        .font(.system(size: 8.8, weight: .semibold))
                                                        .foregroundColor(Color(red: 0.98, green: 0.82, blue: 0.42).opacity(0.88))
                                                        .lineLimit(1)
                                                        .help("Reguła dostarczona z launcherem — ważna dla ustawień klienta, ale możesz ją zmienić lub usunąć")
                                                }
                                            }

                                            Text(item.descriptionText)
                                                .font(.system(size: 9.2))
                                                .foregroundColor(.white.opacity(isClientBinary ? 0.64 : 0.54))
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }

                                        Spacer(minLength: 4)

                                        Image(systemName: "xmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white.opacity(0.62))
                                            .frame(width: 22, height: 22)
                                            .background(Color.white.opacity(0.06))
                                            .cornerRadius(4)
                                            .overlay(
                                                NativeClickOverlay(isEnabled: true) {
                                                    removeProtectionRule(item, animOn: animOn)
                                                }
                                                .accessibilityName("Usuń regułę \(item.pattern)")
                                            )
                                            .help("Usuń regułę")
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        isClientBinary
                                            ? Color(red: 0.16, green: 0.72, blue: 0.42).opacity(0.09)
                                            : Color.white.opacity(item.isDefault ? 0.036 : 0.052)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5)
                                            .stroke(
                                                isClientBinary
                                                    ? Color(red: 0.32, green: 0.88, blue: 0.56).opacity(0.32)
                                                    : Color.white.opacity(item.isDefault ? 0.08 : 0.12),
                                                lineWidth: 1
                                            )
                                            .allowsHitTesting(false)
                                    )
                                    .cornerRadius(5)
                                }
                            }
                            .padding(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
        .transition(animOn ? .opacity.combined(with: .offset(x: 10)) : .identity)
    }
}
