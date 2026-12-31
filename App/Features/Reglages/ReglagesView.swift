import SwiftUI
import SwiftData
import UserNotifications

private struct ExportFile: Identifiable {
    let url: URL
    var id: String { return url.path }
}

/// Réglages (section 49). Poussé depuis Accueil. Prototype : design/prototype/src/screens/90_reglages.html.
struct ReglagesView: View {
    @Environment(GeofenceService.self) private var geofence
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context

    @Query private var places: [Place]
    @State private var sessionCount: Int = 0

    @AppStorage(PlannedConfirmation.enabledKey) private var confirmsPlanned: Bool = true
    @AppStorage(ShortExitSetting.key) private var breakMinutes: Int = ShortExitSetting.defaultMinutes
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    @State private var capabilities: CapabilityService = CapabilityService()
    @State private var permissions: PermissionRequester = PermissionRequester()
    @State private var showBaseInfo: Bool = false
    @State private var showDeleteAll: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var export: ExportFile? = nil
    @State private var dataError: String? = nil
    @AppStorage(SecurityKeys.lockOn) private var isLocked: Bool = false

    var body: some View {
        PLTHeroScreen(title: "Réglages", hero: {
            locationHero
        }, content: {
            toolsSection
            detectionSection
            NotificationsCard(onChange: { capabilities.refresh() })
            privacySection
            appearanceSection
            preferencesSection
            dataSection
            aboutSection
        })
        .onAppear {
            capabilities.refresh()
            countSessions()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { capabilities.refresh() }
        }
        .sheet(item: $export) { (file: ExportFile) in
            PLTShareSheet(url: file.url).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showBaseInfo) {
            BaseCalculSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showDeleteAll) {
            SuppressionTotaleSheet(placeCount: places.count, sessionCount: sessionCount) {
                deleteEverything()
            }
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Remettre les réglages d'origine ?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Réinitialiser les réglages", role: .destructive) { resetSettings() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tes lieux et tes sessions ne bougent pas.")
        }
    }

    // MARK: Localisation

    /// Le réglage qui fait marcher la détection, avec sa correction quand il n'est pas sur « Toujours ».
    @ViewBuilder
    private var locationHero: some View {
        let level: LocationAccessLevel = permissions.location
        ReponseHero(label: "Localisation", value: level.etat, note: level.consequence)
        if level == .notDetermined {
            Button("Autoriser la localisation") { askLocation() }
                .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
        } else if level != .always {
            Button("Réglages de l'iPhone") { permissions.openSystemSettings() }
                .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
        }
    }

    private func askLocation() {
        Task { @MainActor in
            await permissions.requestLocationAccess()
            capabilities.refresh()
            // Les lieux déjà créés sont surveillés tout de suite.
            geofence.refreshMonitoredPlaces()
        }
    }

    // MARK: Détection

    private var detectionSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Détection")
            PLTListGroup {
                StatusRow(symbol: "scope",
                          title: "Position exacte",
                          statusSymbol: preciseStatus.symbol,
                          statusText: preciseStatus.text,
                          level: preciseStatus.level,
                          action: preciseStatus.level == .warn ? { permissions.openSystemSettings() } : nil)
                StatusRow(symbol: "arrow.triangle.2.circlepath",
                          title: "Actualisation en arrière-plan",
                          statusSymbol: backgroundStatus.symbol,
                          statusText: backgroundStatus.text,
                          level: backgroundStatus.level,
                          showsSeparator: false,
                          action: capabilities.backgroundRefresh == .denied ? { permissions.openSystemSettings() } : nil)
            }
            PLTCard {
                Toggle("Confirmer seul quand ça suit le planning", isOn: $confirmsPlanned)
                    .frame(minHeight: 44)
                PLTStepperRow("Sortie courte comptée en pause",
                              valueText: breakMinutes == 0 ? "Jamais" : "Jusqu'à \(Formatting.duration(minutes: breakMinutes))",
                              value: $breakMinutes, in: 0...120, step: 15)
            }
        }
    }

    private var preciseStatus: StatusInfo {
        guard let precise = capabilities.hasPreciseLocation else {
            return StatusInfo(symbol: "info.circle", text: "Inconnue", level: .neutral)
        }
        if precise { return StatusInfo(symbol: "checkmark", text: "Activée", level: .ok) }
        return StatusInfo(symbol: "info.circle", text: "Approximative", level: .warn)
    }

    private var backgroundStatus: StatusInfo {
        switch capabilities.backgroundRefresh {
        case .available: return StatusInfo(symbol: "checkmark", text: "Activée", level: .ok)
        case .denied: return StatusInfo(symbol: "info.circle", text: "Désactivée", level: .warn)
        case .restricted: return StatusInfo(symbol: "exclamationmark.triangle.fill", text: "Restreinte", level: .error)
        }
    }

    // MARK: Fonctions, assistant, emploi, diagnostic

    private var toolsSection: some View {
        let counts = ModuleCatalog.counts(enabled: modules.enabledIDs)
        return PLTListGroup {
            NavigationLink {
                FonctionnalitesView()
            } label: {
                PLTRow(symbol: "square.grid.2x2",
                       title: "Fonctions",
                       value: "\(counts.active) sur \(counts.total)",
                       showsChevron: true)
            }
            .buttonStyle(.pltRow)
            .accessibilityLabel("Fonctions, \(counts.active) actives sur \(counts.total)")
            toolLink(symbol: "wand.and.stars", title: "Assistant de configuration") { SetupAssistantView() }
            if modules.isActive("employment") {
                toolLink(symbol: "briefcase.fill", title: "Emploi") { EmploiView() }
            }
            settingLink("reliability_center", symbol: "cross.case.fill", title: "Centre de fiabilité", isLast: true)
        }
    }

    private func toolLink<Destination: View>(symbol: String, title: String, isLast: Bool = false,
                                             @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            PLTLazyScreen { destination() }
        } label: {
            PLTRow(symbol: symbol, title: title, showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
        .accessibilityLabel(title)
    }

    // MARK: Confidentialité

    private var privacySection: some View {
        PLTListGroup {
            settingLink("privacy_shield", symbol: "eye.slash.fill", title: "Confidentialité et verrouillage", value: isLocked ? "Verrouillée" : nil)
            settingLink("live_activity_widgets", symbol: "rectangle.stack.fill", title: "Widgets", isLast: true)
        }
    }

    private func settingLink(_ id: String, symbol: String, title: String, value: String? = nil, isLast: Bool = false) -> some View {
        NavigationLink {
            PLTLazyScreen { ModuleScreenHost(moduleID: id) }
        } label: {
            PLTRow(symbol: symbol, title: title, value: value, showsChevron: true, showsSeparator: !isLast)
        }
        .buttonStyle(.pltRow)
    }

    // MARK: Apparence

    private var themeBinding: Binding<ThemeChoice> {
        Binding<ThemeChoice>(get: { settings.themeChoice }, set: { settings.themeChoice = $0 })
    }

    private var densityBinding: Binding<Density> {
        Binding<Density>(get: { settings.density }, set: { settings.density = $0 })
    }

    private var reduceBinding: Binding<Bool> {
        Binding<Bool>(get: { settings.reduceAnimations }, set: { settings.reduceAnimations = $0 })
    }

    private var currencyBinding: Binding<String> {
        Binding<String>(get: { settings.currencyCode }, set: { settings.currencyCode = $0 })
    }

    private var baseBinding: Binding<CalculationBase> {
        Binding<CalculationBase>(get: { settings.calculationBase }, set: { settings.calculationBase = $0 })
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Apparence")
            PLTCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Thème")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Picker("Thème", selection: themeBinding) {
                        ForEach(ThemeChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Densité")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Picker("Densité", selection: densityBinding) {
                        ForEach(Density.allCases) { d in
                            Text(d.title).tag(d)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Toggle("Réduire les animations", isOn: reduceBinding)
                    .font(.body)
                    .frame(minHeight: 44)
            }
            if AppIconSwitcher.shared.isSupported {
                let appIcon: AppIconChoice = AppIconSwitcher.shared.current
                PLTListGroup {
                    NavigationLink {
                        IconeAppView()
                    } label: {
                        PLTRow(appIcon: appIcon.previewName, title: "Icône de l'app", value: appIcon.title,
                               showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    /// L'icône fait partie de l'apparence : elle revient aussi à celle d'origine.
    private func resetSettings() {
        settings.resetToDefaults()
        Task { @MainActor in try? await AppIconSwitcher.shared.apply(.origine) }
    }

    // MARK: Préférences

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Préférences")
            PLTCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Prénom")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityHidden(true)
                    PLTTextField(FirstName.shown(typed: "", planning: planningNames) ?? "Prénom", text: $firstName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .textFieldStyle(.plt)
                        .accessibilityLabel("Prénom")
                }
                PLTPickerRow("Devise", selection: currencyBinding) {
                    ForEach(Currency.all) { c in
                        Text("\(c.name) (\(c.symbol))").tag(c.code)
                    }
                }
                HStack {
                    Text("Exemple")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    Spacer(minLength: Theme.Spacing.s)
                    Text(settings.formatMoney(1234.5))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: Theme.Spacing.s) {
                    Text("Compter en")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Spacer(minLength: Theme.Spacing.s)
                    PLTIconButton(systemName: "info.circle", label: "Heures pleines ou exactes ?") { showBaseInfo = true }
                }
                Picker("Compter en", selection: baseBinding) {
                    ForEach(CalculationBase.allCases) { b in
                        Text(b.title).tag(b)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    // MARK: Données

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Tes données")
            if let message = dataError {
                PLTBanner(kind: .error, title: "Ça n'a pas marché", message: message)
            }
            PLTListGroup {
                PLTRow(symbol: "square.and.arrow.up",
                       title: "Tout exporter",
                       subtitle: exportSummary,
                       action: { shareExport() })
                settingLink("folder_backup", symbol: "externaldrive.fill", title: "Sauvegarde et import")
                PLTRow(symbol: "arrow.counterclockwise",
                       title: "Réinitialiser les réglages",
                       showsChevron: true,
                       action: { showResetConfirm = true })
                PLTRow(symbol: "trash.fill",
                       tone: .danger,
                       title: "Tout supprimer",
                       subtitle: DemoMode.shared.isOn ? "Indisponible en mode démo" : nil,
                       showsChevron: true,
                       showsSeparator: false,
                       action: { if !DemoMode.shared.isOn { showDeleteAll = true } })
            }
            Text("Le fichier exporté n'est pas chiffré.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var exportSummary: String {
        let lieux: String = DonneesText.plural(places.count, "lieu", "lieux")
        let saved: String = DonneesText.plural(sessionCount, "session", "sessions")
        return "\(lieux), \(saved)"
    }

    private func countSessions() {
        sessionCount = (try? context.fetchCount(FetchDescriptor<WorkSession>())) ?? 0
    }

    /// Le fichier s'écrit quand tu le demandes : ouvrir Réglages ne relit pas l'historique.
    private func shareExport() {
        do {
            let sessions: [WorkSession] = try context.fetch(FetchDescriptor<WorkSession>())
            export = ExportFile(url: try DataExport.writeTemporaryFile(DataExport.document(places: places, sessions: sessions)))
            dataError = nil
        } catch {
            dataError = "Je n'ai pas réussi à préparer l'export."
        }
    }

    private func deleteEverything() {
        // En mode démo, l'écran montre une base fictive : on ne touche jamais aux vraies données.
        if DemoMode.shared.isOn { return }
        do {
            try DataWipe.run(context: context)
            // Plus aucun rappel sur des données qui n'existent plus.
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            geofence.discovery.clearHistory()
            dataError = nil
            countSessions()
        } catch {
            dataError = "La suppression a échoué. Tes données sont restées comme avant."
        }
    }

    // MARK: À propos

    @State private var versionTaps: Int = 0
    @State private var freshNews: Int = 0

    private var versionText: String {
        let info: [String: Any] = Bundle.main.infoDictionary ?? [:]
        let short: String = (info["CFBundleShortVersionString"] as? String) ?? "?"
        let build: String = (info["CFBundleVersion"] as? String) ?? "?"
        return "\(short) (\(build))"
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "À propos")
            PLTListGroup {
                PLTRow(symbol: "info.circle",
                       tone: .neutral,
                       title: "Version",
                       value: versionText)
                    .onTapGesture {
                        versionTaps += 1
                        if versionTaps % 7 == 0 { NotificationCenter.default.post(name: .pltRain, object: nil) }
                    }
                NavigationLink { NewsView() } label: {
                    PLTRow(symbol: "sparkles", title: "Quoi de neuf", value: freshNews > 0 ? "\(freshNews)" : nil, showsChevron: true)
                }
                .buttonStyle(.pltRow)
                NavigationLink { LicencesView() } label: {
                    PLTRow(symbol: "doc.text", title: "Licences des icônes", showsChevron: true)
                }
                .buttonStyle(.pltRow)
                PLTRow(symbol: "lock.shield.fill",
                       title: "Sans compte ni serveur",
                       showsSeparator: false)
            }
        }
        .onAppear { freshNews = News.fresh(stored: News.stored()).count }
    }
}

/// Niveau d'un statut : ok (vert), warn (ambre), error (rouge), neutral (gris).
enum StatusLevel {
    case ok
    case warn
    case error
    case neutral
}

struct StatusInfo {
    let symbol: String
    let text: String
    let level: StatusLevel
}

/// Pastille de statut : icône + libellé court sur une ligne, comme `status--ok/warn/error` de la maquette.
struct StatusPill: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let text: String
    let level: StatusLevel

    private var color: Color {
        switch level {
        case .ok: return palette.success
        case .warn: return palette.warning
        case .error: return palette.danger
        case .neutral: return palette.textSecondary
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .fixedSize()
    }
}

/// Ligne de statut : tuile d'icône, titre, sous-titre, pastille à droite.
struct StatusRow: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol: String
    let title: String
    let subtitle: String?
    let statusSymbol: String
    let statusText: String
    let level: StatusLevel
    let showsSeparator: Bool
    /// Réparation en un toucher : toute la ligne devient un bouton.
    let action: (() -> Void)?

    init(symbol: String, title: String, subtitle: String? = nil, statusSymbol: String, statusText: String,
         level: StatusLevel, showsSeparator: Bool = true, action: (() -> Void)? = nil) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.statusSymbol = statusSymbol
        self.statusText = statusText
        self.level = level
        self.showsSeparator = showsSeparator
        self.action = action
    }

    var body: some View {
        if let action {
            Button(action: action) { line.contentShape(Rectangle()) }
                .buttonStyle(.pltRow)
                .accessibilityHint("Réparer")
        } else {
            line
        }
    }

    private var line: some View {
        HStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 36, height: 36)
                .background(palette.fill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                    Spacer(minLength: Theme.Spacing.xs)
                    if !typeSize.isAccessibilitySize {
                        StatusPill(symbol: statusSymbol, text: statusText, level: level)
                            .layoutPriority(1)
                    }
                }
                // Sous le titre et la pastille, sur toute la largeur : à côté, elle tenait en trois mots par ligne.
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(palette.textSecondary)
                }
                // En très grand texte, la pastille passe sous le titre.
                if typeSize.isAccessibilitySize {
                    StatusPill(symbol: statusSymbol, text: statusText, level: level)
                }
            }
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
