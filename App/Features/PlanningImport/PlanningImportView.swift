import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct PlanningImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var knownShifts: [PlannedShift]
    @AppStorage("plt.planning.profileNames") private var profileNames = ""
    @State private var model = PlanningImportModel()
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var isDone: Bool = false
    @State private var showsTimetable: Bool = false
    @State private var showsPayslip: Bool = false
    @State private var showsContract: Bool = false
    /// Anciens créneaux gardés malgré le nouveau planning.
    @State private var keptOld: Set<UUID> = []
    @AppStorage(LatePlanningReminderStore.onKey) private var isLatePlanningOn: Bool = false
    @State private var queue: [PlanningImportSource] = []
    @State private var isLoadingSource = false
    @State private var showsFiles = false
    @State private var showsScanner = false
    @State private var editingID: UUID?
    @State private var startText = ""
    @State private var endText = ""
    @State private var editError: String?
    @State private var message = ""
    /// Texte venu de la recherche : lu dès l'ouverture, une seule fois.
    @State private var readsMessage: Bool
    @State private var messageWeek: Date
    /// La semaine a été choisie : elle n'est plus déduite du message.
    @State private var hasPickedWeek: Bool
    @State private var acceptedSkippedLines = false

    /// Pages reçues d'une autre app, lues dès l'ouverture. Une seule fois.
    @State private var received: [UIImage]
    @State private var receivedSheets: [SpreadsheetSheet]
    /// Fichier de calendrier ou liste : il se relit dans son écran.
    @State private var fileText: String = ""
    @State private var showsFileText: Bool = false
    @State private var isUnreadable: Bool

    init(week: Date = Date(), pages: [UIImage] = [], sheets: [SpreadsheetSheet]? = nil, message: String = "") {
        _message = State(initialValue: message)
        _readsMessage = State(initialValue: !message.isEmpty)
        _messageWeek = State(initialValue: week)
        // Ouvert depuis une autre semaine du planning : c'est celle-là.
        _hasPickedWeek = State(initialValue: !Calendar.current.isDate(week, equalTo: Date(), toGranularity: .weekOfYear))
        _received = State(initialValue: pages)
        _receivedSheets = State(initialValue: sheets ?? [])
        // Classeur sans aucune feuille lisible : ça se dit tout de suite.
        _isUnreadable = State(initialValue: sheets?.isEmpty == true)
    }

    var body: some View {
        PLTScreen(title: "Importer un planning") {
            switch model.phase {
            case .idle:
                importSources
            case .loading:
                loading
            case .failed(let title, let message):
                recognized
                if !model.isTimetable && model.payslip == nil && model.contract == nil {
                    PLTBanner(kind: .error, title: title, message: message)
                }
                if model.image != nil { rotatePhotoButton }
                if !queue.isEmpty { nextPhotoButton.buttonStyle(.pltSecondary) }
                importSources
            case .result:
                review
            case .saved(let count, let skipped, let confirmed, let logged):
                saved(count: count, skipped: skipped, confirmed: confirmed, logged: logged)
                PlanningTeamCard(model: model)
                if queue.isEmpty { FactsReader { facts in LatePlanningCard(facts: facts) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .closesScreen(when: isDone)
        .onAppear {
            if isUnreadable {
                isUnreadable = false
                failSheet()
            } else if !receivedSheets.isEmpty {
                open(receivedSheets)
                receivedSheets = []
            } else if !received.isEmpty {
                enqueue(received.map { PlanningImportSource.image($0) })
                received = []
            } else if readsMessage {
                readsMessage = false
                readMessage(isTyped: true)
            }
            if let facts = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase) {
                model.jobs = PlanningJobs.of(facts, now: Date(), calendar: PlanningSupport.calendar)
            }
        }
        .onChange(of: startText) { (_: String, _: String) in recheckEdit() }
        .onChange(of: endText) { (_: String, _: String) in recheckEdit() }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: PlanningImportFile.types) { result in
            do {
                let url = try result.get()
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                let data: Data = try Data(contentsOf: url, options: .mappedIfSafe)
                switch PlanningImportFile.read(data, fileExtension: url.pathExtension) {
                case .pages(let pages): enqueue(pages.map { PlanningImportSource.image($0) })
                case .sheets(let sheets): open(sheets)
                case .text(let text):
                    fileText = text
                    showsFileText = true
                }
            } catch {
                failImage()
            }
        }
        .navigationDestination(isPresented: $showsFileText) { EchShareImportView(received: fileText) }
        .onChange(of: model.isTimetable) { (_: Bool, isTimetable: Bool) in
            if isTimetable { showsTimetable = true }
        }
        .navigationDestination(isPresented: $showsTimetable) {
            TimetablePhotoView(received: [model.image].compactMap { $0 })
        }
        .onChange(of: model.payslip) { (_: PayslipReading?, slip: PayslipReading?) in
            if slip != nil { showsPayslip = true }
        }
        .navigationDestination(isPresented: $showsPayslip) { ArgentPayslipView(received: model.payslip) }
        .onChange(of: model.contract) { (_: ContractReading?, paper: ContractReading?) in
            if paper != nil { showsContract = true }
        }
        .sheet(isPresented: $showsContract) { PremierContratSheet(employer: nil, paper: model.contract) }
        .fullScreenCover(isPresented: $showsScanner) {
            DocumentScannerView { (pages: [UIImage]) in
                showsScanner = false
                enqueue(pages.map { PlanningImportSource.image($0) })
            } onCancel: {
                showsScanner = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: selectedPhotos) { (_: [PhotosPickerItem], items: [PhotosPickerItem]) in
            if items.isEmpty { return }
            selectedPhotos = []
            enqueue(items.map { PlanningImportSource.photo($0) })
        }
    }

    // MARK: Lecture et résultat

    private var loading: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTHeroFigure("\(Int((model.progress * 100).rounded())) %")
                .foregroundStyle(palette.textPrimary)
            ProgressView("Lecture du planning…", value: model.progress)
            Button("Annuler") {
                queue = []
                model.cancelReading()
            }
                .buttonStyle(.pltSecondary)
        }
    }

    private func saved(count: Int, skipped: Int, confirmed: Int, logged: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label("Planning enregistré", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(palette.success)
            if count > 0 {
                PLTHeroFigure("\(count)", suffix: count > 1 ? "créneaux ajoutés" : "créneau ajouté")
                    .foregroundStyle(palette.textPrimary)
            }
            if logged > 0 {
                Text(logged > 1 ? "\(logged) déjà passés, comptés comme faits" : "1 déjà passé, compté comme fait")
                    .foregroundStyle(palette.textPrimary)
            }
            if confirmed > 0 {
                Text(confirmed > 1 ? "\(confirmed) sessions passées confirmées" : "1 session passée confirmée")
                    .foregroundStyle(palette.textPrimary)
            }
            if skipped > 0 {
                Text("\(PlanningImportFormat.shiftCount(skipped)) déjà dans ton planning")
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    /// L'action principale de chaque étape, sous le pouce. Rien pendant la lecture.
    @ViewBuilder
    private var bottomBar: some View {
        switch model.phase {
        case .idle, .failed:
            PLTActionBar {
                if hasMessage {
                    Button("Lire les horaires") { readMessage() }
                    .buttonStyle(.pltPrimary)
                    .disabled(message.count > 12_000 && !message.contains("BEGIN:VCALENDAR"))
                } else {
                    photoPicker("Choisir une photo").buttonStyle(.pltPrimary)
                }
            }
        case .loading:
            EmptyView()
        case .result where model.needsLineSelection || model.needsPerson:
            EmptyView()
        case .result:
            PLTActionBar {
                Button(keepTitle) { keep() }
                    .buttonStyle(.pltPrimary)
                    .disabled(!canKeep)
            }
        case .saved:
            PLTActionBar {
                if queue.isEmpty {
                    Button("Terminé") { isDone = true }
                        .buttonStyle(.pltPrimary)
                } else {
                    nextPhotoButton.buttonStyle(.pltPrimary)
                }
            }
        }
    }

    private var hasMessage: Bool {
        return !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Un calendrier ou une liste collés comme un message : ils se lisent ligne par ligne, avec le choix taf ou cours.
    private var isPastedFile: Bool {
        if message.contains("BEGIN:VCALENDAR") { return true }
        let calendar: Calendar = PlanningSupport.calendar
        let names: [String] = PlanningImportModel.parseNames(profileNames)
        let rows: Int = EchCSVReader.read(message, calendar: calendar, names: names).events.count
        if rows == 0 { return false }
        let sentence: PlanningMessageParser.Result = PlanningMessageParser.read(message, week: messageWeek, calendar: calendar, guessesWeek: !hasPickedWeek, names: names,
                                                                                known: PlanningImportModel.knownHours(in: context, planned: knownShifts))
        return rows > sentence.entries.reduce(0) { $0 + $1.ranges.count }
    }

    private func readMessage(isTyped: Bool = false) {
        if isPastedFile {
            fileText = message
            showsFileText = true
            return
        }
        acceptedSkippedLines = false
        model.readMessage(String(message.prefix(12_000)), week: messageWeek, guessesWeek: !hasPickedWeek,
                          names: PlanningImportModel.parseNames(profileNames),
                          known: PlanningImportModel.knownHours(in: context, planned: knownShifts), isTyped: isTyped)
    }

    private func keep() {
        model.keep(in: context, keptOld: keptOld, undo: undoCenter)
        if case .saved = model.phase, let learned = model.learnedProfile { profileNames = learned }
    }

    private var canKeep: Bool {
        if model.drafts.isEmpty && changes.isEmpty { return false }
        return model.canKeep && editingID == nil && (model.skippedMessageLines.isEmpty || acceptedSkippedLines)
    }

    /// Ce que cette lecture change au planning déjà noté.
    private var changes: [PlanningReplacement] {
        return model.needsLineSelection ? [] : model.replacements(knownShifts)
    }

    private var keepTitle: String {
        if model.drafts.isEmpty { return "Mettre à jour le planning" }
        let blocked: Int = model.drafts.filter { $0.needsAttention && !$0.canConfirmAsIs }.count
        if blocked > 0 { return "\(DonneesText.plural(blocked, "créneau", "créneaux")) à corriger" }
        let fresh: Int = model.drafts.filter { !isKnown($0) }.count
        return fresh == 0 && !model.drafts.isEmpty ? "Continuer" : "Enregistrer \(DonneesText.plural(fresh, "créneau", "créneaux"))"
    }

    /// Même créneau de taf déjà au planning : l'enregistrement l'ignore.
    private func isKnown(_ draft: PlanningShiftDraft) -> Bool {
        guard let s = draft.startMinutes, let e = draft.endMinutes else { return false }
        let start: Date = ScheduleTextParser.date(day: draft.day, minutes: s, calendar: PlanningSupport.calendar)
        let end: Date = ScheduleTextParser.date(day: draft.day, minutes: e, calendar: PlanningSupport.calendar)
        return knownShifts.contains(where: { $0.start == start && $0.end == end && $0.activity == .work })
    }

    // MARK: Sources

    private func photoPicker(_ title: String) -> some View {
        PhotosPicker(selection: $selectedPhotos, maxSelectionCount: PlanningImportQueue.limit, matching: .images) {
            Label(title, systemImage: "photo")
        }
        .disabled(isLoadingSource)
    }

    private var canScan: Bool {
        let purpose: String = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String ?? ""
        return DocumentScannerView.isAvailable && !purpose.isEmpty
    }

    @ViewBuilder
    private var importSources: some View {
        PLTCard {
            Text("Ton nom sur le planning")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            PLTTextField("Prénom, nom, initiales", text: $profileNames)
                .textFieldStyle(.plt)
            if hasMessage {
                photoPicker("Choisir dans Photos").buttonStyle(.pltText)
            }
        }
        PLTListGroup {
            if canScan {
                PLTRow(symbol: "doc.viewfinder", title: "Scanner le planning", showsChevron: true) { showsScanner = true }
            }
            NavigationLink { CalendarPlanningView() } label: {
                PLTRow(symbol: "calendar", title: "Calendrier de l'iPhone", showsChevron: true)
            }
            .buttonStyle(.pltRow)
            pasteImageRow
            PLTRow(symbol: "folder", title: "Choisir dans Fichiers", showsChevron: true, showsSeparator: false) { showsFiles = true }
        }
        .disabled(isLoadingSource)
        pasteCard
        SavedCodesSection()
        if isLatePlanningOn { FactsReader { facts in LatePlanningCard(facts: facts) } }
    }

    /// Capture copiée : le bouton d'iOS ne demande pas d'autorisation et reste grisé s'il n'y a rien à coller.
    private var pasteImageRow: some View {
        PLTRow(symbol: "doc.on.clipboard", title: "Capture copiée")
            .overlay(alignment: .trailing) {
                PasteButton(supportedContentTypes: [.image]) { (providers: [NSItemProvider]) in paste(providers) }
                    .buttonBorderShape(.capsule)
                    .padding(.trailing, Theme.Spacing.m)
            }
    }

    private func paste(_ providers: [NSItemProvider]) {
        Task { @MainActor in
            var images: [UIImage] = []
            for provider in providers.prefix(PlanningImportQueue.limit) {
                let data: Data? = await withCheckedContinuation { (done: CheckedContinuation<Data?, Never>) in
                    _ = provider.loadDataRepresentation(for: .image) { (data: Data?, _: (any Error)?) in done.resume(returning: data) }
                }
                if let image = data.flatMap({ UIImage(data: $0) }) { images.append(image) }
            }
            enqueue(images.map { PlanningImportSource.image($0) })
        }
    }

    private var pasteCard: some View {
        PLTCard {
            Label("Coller un message", systemImage: "doc.on.clipboard")
                .font(.system(.title3, design: .rounded).weight(.bold))
            PLTDateRow("Semaine", date: $messageWeek)
                .frame(minHeight: 44)
                .onChange(of: messageWeek) { (_: Date, _: Date) in hasPickedWeek = true }
            TextEditor(text: $message)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 112)
                .padding(Theme.Spacing.s)
                .background(palette.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .accessibilityLabel("Texte du planning")
                .overlay(alignment: .topLeading) {
                    if message.isEmpty {
                        Text("Tu bosses samedi 10h-18h\net dimanche 9h-13h")
                            .foregroundStyle(palette.textSecondary)
                            .padding(Theme.Spacing.m)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            if message.count > 12_000 && !message.contains("BEGIN:VCALENDAR") {
                Text("Colle une seule semaine par import.")
                    .font(.footnote)
                    .foregroundStyle(palette.danger)
            }
        }
    }

    private var rotatePhotoButton: some View {
        Button {
            editingID = nil
            model.rotatePhoto()
        } label: {
            Label("Pivoter la photo", systemImage: "rotate.right")
        }
        .buttonStyle(.pltSecondary)
    }

    // MARK: Relecture

    @ViewBuilder
    private var review: some View {
        reviewHead
        if model.needsLineSelection, let names = model.parse?.rowNames { personPicker(names) }
        MessagePeoplePicker(people: model.messagePeople, showsTitle: !model.needsPerson) { (name: String) in
            editingID = nil
            model.choosePerson(name)
        }
        if model.jobs.count > 1 && !model.needsLineSelection && !model.needsPerson { jobPicker }
        if let image = model.image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: 260)
                .accessibilityLabel("Photo du planning d’origine")
        }
        if !model.needsLineSelection { readingCard } else if model.image != nil { rotatePhotoButton }
        if !model.skippedMessageLines.isEmpty { skippedCard }
        reviewDrafts
    }

    /// Deux jobs : à qui sont ces horaires. Deviné quand le nom est écrit ou que les heures le disent.
    @ViewBuilder
    private var jobPicker: some View {
        if let own = model.job {
            PLTCard {
                PLTPickerRow("Job", selection: Binding<UUID>(get: { own.id }, set: { model.chooseJob($0) })) {
                    ForEach(model.jobs) { (one: PlanningJob) in Text(one.name).tag(one.id) }
                }
            }
        } else {
            PLTSectionHeader(title: "C'est pour quel job ?")
            PLTListGroup {
                ForEach(model.jobs) { (one: PlanningJob) in
                    Button { model.chooseJob(one.id) } label: {
                        PLTRow(symbol: "building.2", title: one.name, showsChevron: true, showsSeparator: one.id != model.jobs.last?.id)
                    }
                    .buttonStyle(.pltRow)
                }
            }
        }
    }

    private var reviewHead: some View {
        let pending: Int = model.pendingCount
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if model.needsLineSelection || model.needsPerson {
                PLTHeroFigure("Tu es qui ?").foregroundStyle(palette.textPrimary)
            } else if model.drafts.isEmpty && !changes.isEmpty {
                PLTHeroFigure("\(changes.count)", suffix: changes.count > 1 ? "créneaux en moins" : "créneau en moins")
                    .foregroundStyle(palette.textPrimary)
            } else {
                PLTHeroFigure("\(model.drafts.count)", suffix: model.drafts.count > 1 ? "créneaux" : "créneau")
                    .foregroundStyle(palette.textPrimary)
            }
            if pending > 0 {
                Text("\(pending) à relire")
                    .font(.headline)
                    .foregroundStyle(palette.warning)
            }
            if let week = model.messageWeek {
                Text(messagePeriod(week))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// « Tous les samedis » couvre plusieurs semaines.
    private func messagePeriod(_ week: Date) -> String {
        let end: Date = PlanningRules.shiftWeek(week, by: 1, calendar: PlanningSupport.calendar)
        guard let first = model.drafts.map({ $0.day }).min(), let last = model.drafts.map({ $0.day }).max(), last >= end else {
            return "Semaine du \(PlanningImportFormat.shortDay(week))"
        }
        return "Du \(PlanningImportFormat.shortDay(first)) au \(PlanningImportFormat.shortDay(last))"
    }

    /// La photo n'est pas un planning de taf : le bon écran, en un toucher.
    @ViewBuilder
    private var recognized: some View {
        if model.payslip != nil {
            PLTBanner(kind: .info, title: "Fiche de paie reconnue", actionTitle: "Comparer", action: { showsPayslip = true })
        }
        if model.contract != nil {
            PLTBanner(kind: .info, title: "Contrat reconnu", actionTitle: "Remplir ton contrat", action: { showsContract = true })
        }
        if model.isTimetable {
            PLTBanner(kind: .info, title: "Emploi du temps reconnu", actionTitle: "Lire les cours", action: { showsTimetable = true })
        }
    }

    /// Ce que la lecture a compris : ligne, semaine, alertes.
    @ViewBuilder
    private var readingCard: some View {
        recognized
        if let parse = model.parse {
            PLTCard {
                if !parse.rowNames.isEmpty && parse.rowNames != [""] { rowMenu(parse.rowNames) }
                if let weekStart = parse.weekStart, !parse.datesGuessed {
                    Text("Semaine du \(PlanningImportFormat.shortDay(weekStart))")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                } else if let weekStart = parse.weekStart {
                    DOPeriodNav(title: "Semaine du \(PlanningImportFormat.shortDay(weekStart))", previousLabel: "Semaine précédente",
                                nextLabel: "Semaine suivante") { (delta: Int) in
                        changeWeek(by: delta)
                    }
                }
                if model.drafts.contains(where: { $0.wasEdited }) {
                    DOMention(text: "Changer de semaine ou de ligne efface tes corrections.")
                }
                ForEach(parse.warnings, id: \.self) { (warning: String) in
                    Text(warning)
                        .font(.subheadline)
                        .foregroundStyle(palette.warning)
                }
                if let notice = model.notice {
                    Text(notice)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                if model.image != nil { rotatePhotoButton }
            }
        }
    }

    /// Une personne par ligne du planning. Le choix est retenu à l'enregistrement.
    private func personPicker(_ names: [String]) -> some View {
        PLTListGroup {
            ForEach(names.indices, id: \.self) { (index: Int) in
                Button {
                    editingID = nil
                    model.chooseRow(index)
                } label: {
                    PLTRow(symbol: "person", title: names[index], showsChevron: true, showsSeparator: index != names.count - 1)
                }
                .buttonStyle(.pltRow)
            }
        }
    }

    @ViewBuilder
    private func rowMenu(_ names: [String]) -> some View {
        Menu {
            ForEach(names.indices, id: \.self) { (index: Int) in
                Button(names[index]) {
                    editingID = nil
                    model.chooseRow(index)
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Text("Ma ligne").foregroundStyle(palette.textSecondary)
                Spacer(minLength: Theme.Spacing.s)
                Text(model.chosenRowName ?? "Choisir ma ligne").fontWeight(.semibold)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).accessibilityHidden(true)
            }
            .foregroundStyle(palette.textPrimary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        if !model.lineConfirmed && !model.needsLineSelection {
            Button("C’est bien ma ligne") { model.confirmLine() }
                .buttonStyle(.pltText)
        }
    }

    private var skippedCard: some View {
        PLTCard {
            Text("Lignes à relire")
                .font(.headline)
            ForEach(Array(model.skippedMessageLines.enumerated()), id: \.offset) { item in
                Text(item.element)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            if !model.drafts.isEmpty {
                Toggle("Importer les lignes reconnues", isOn: $acceptedSkippedLines)
                    .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var reviewDrafts: some View {
        if model.needsLineSelection || model.needsPerson {
            EmptyView()
        } else if model.drafts.isEmpty {
            if changes.isEmpty {
                Text("Aucun créneau lisible sur cette ligne.")
                    .foregroundStyle(palette.textSecondary)
            }
        } else {
            PLTSectionHeader(title: "Créneaux à vérifier")
            PLTListGroup {
                ForEach(model.drafts) { (draft: PlanningShiftDraft) in
                    draftRow(draft)
                    if draft.id != model.drafts.last?.id { DODivider() }
                }
            }
        }
        PlanningReplacementsList(changes: changes, keptOld: $keptOld)
        if let error = model.errorMessage {
            PLTBanner(kind: .error, title: "Créneaux non enregistrés", message: error)
        }
        if !queue.isEmpty { nextPhotoButton.buttonStyle(.pltSecondary) }
        Button(model.messageWeek == nil ? "Choisir une autre photo" : "Modifier le message") {
            editingID = nil
            queue = []
            model.reset()
        }
        .buttonStyle(.pltSecondary)
    }

    @ViewBuilder
    private func draftRow(_ draft: PlanningShiftDraft) -> some View {
        if editingID == draft.id {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(PlanningImportFormat.dayLabel(draft.day)).font(.headline)
                PlanningShiftEditor(startText: $startText, endText: $endText, error: editError,
                                    onSave: { saveEdit(draft.id) }, onCancel: { editingID = nil })
            }
            .padding(.horizontal, 20)
            .padding(.vertical, Theme.Spacing.m)
        } else {
            PlanningDraftRow(draft: draft, isKnown: isKnown(draft), onConfirmAsIs: { model.markOK(draft.id) },
                             onEdit: { edit(draft) }, onRemove: { remove(draft) })
        }
    }

    private func remove(_ draft: PlanningShiftDraft) {
        guard let index = model.drafts.firstIndex(where: { $0.id == draft.id }) else { return }
        let source: PlanningImportModel = model
        source.remove(draft.id)
        undoCenter?.register(message: "Créneau retiré") {
            // Une autre lecture a pu commencer entre-temps.
            if source.phase == .result { source.drafts.insert(draft, at: min(index, source.drafts.count)) }
        }
    }

    /// Une erreur affichée se met à jour à chaque frappe.
    private func recheckEdit() {
        if editError != nil { editError = PlanningImportModel.editIssue(startText: startText, endText: endText) }
    }

    private func edit(_ draft: PlanningShiftDraft) {
        startText = draft.startMinutes.map { Formatting.clock(minutesFromMidnight: $0 % 1440) } ?? ""
        endText = draft.endMinutes.map { Formatting.clock(minutesFromMidnight: $0 % 1440) } ?? ""
        editError = nil
        editingID = draft.id
    }

    private func saveEdit(_ id: UUID) {
        editError = model.applyEdit(id: id, startText: startText, endText: endText)
        if editError == nil { editingID = nil }
    }

    private func changeWeek(by offset: Int) {
        editingID = nil
        model.shiftWeek(by: offset)
    }

    private var nextPhotoButton: some View {
        Button(queue.count > 1 ? "\(nextTitle) (\(queue.count) restantes)" : nextTitle) { readNext() }
            .disabled(isLoadingSource)
    }

    private var nextTitle: String {
        if case .sheet = queue.first { return "Feuille suivante" }
        return "Photo suivante"
    }

    /// Un classeur garde souvent des mois de plannings : seules les feuilles à venir sont proposées, dans l'ordre.
    private func open(_ sheets: [SpreadsheetSheet]) {
        if isLoadingSource { return }
        isLoadingSource = true
        let names: [String] = PlanningImportModel.parseNames(profileNames)
        let calendar: Calendar = PlanningSupport.calendar
        Task { @MainActor in
            let found: [SpreadsheetSheet] = await Task.detached(priority: .userInitiated) {
                return SpreadsheetPlanning.useful(sheets, names: names, now: Date(), calendar: calendar)
            }.value
            isLoadingSource = false
            if found.isEmpty { failSheet() } else { enqueue(found.map { PlanningImportSource.sheet($0) }) }
        }
    }

    private func enqueue(_ sources: [PlanningImportSource]) {
        queue = Array(sources.prefix(PlanningImportQueue.limit))
        if queue.isEmpty { failImage() } else { readNext() }
    }

    private func readNext() {
        if queue.isEmpty || isLoadingSource { return }
        editingID = nil
        let source: PlanningImportSource = queue.removeFirst()
        if case .sheet(let sheet) = source {
            model.start(sheet: sheet, names: PlanningImportModel.parseNames(profileNames))
            return
        }
        isLoadingSource = true
        Task { @MainActor in
            let image: UIImage? = await source.load()
            isLoadingSource = false
            if let image {
                model.start(image: image, names: PlanningImportModel.parseNames(profileNames))
            } else {
                failImage()
            }
        }
    }

    private func failSheet() {
        model.failWith(title: "Aucun planning dans ce fichier", message: "Rien n'a été enregistré.")
    }

    private func failImage() {
        model.failWith(title: "Photo illisible", message: "Essaie avec une photo nette du planning, prise de face.")
    }
}
