import SwiftUI
import SwiftData
import Observation
import UIKit

/// Un créneau lu sur la photo, en cours de relecture. Rien n'est enregistré tant que l'utilisateur n'a pas validé.
struct PlanningShiftDraft: Identifiable, Equatable {
    let id: UUID
    var day: Date
    /// Nil si la case n'a pas pu être lue : l'utilisateur saisit les heures ou retire le créneau.
    var startMinutes: Int?
    /// Peut dépasser 1440 (fin le lendemain).
    var endMinutes: Int?
    var confidence: Double
    var reason: String?
    /// "C'est bon" tapé (créneau moyen) ou créneau corrigé à la main.
    var isResolved: Bool
    var wasEdited: Bool
    /// Case qui contenait un code (« M ») sans heures connues.
    var code: String? = nil

    var level: ScheduleConfidenceLevel {
        if wasEdited { return .high }
        return ScheduleConfidence.level(confidence)
    }

    var hasTimes: Bool { return startMinutes != nil && endMinutes != nil }

    /// Reste à régler avant de pouvoir garder : heures manquantes, ou créneau pas fiable et pas encore validé.
    var needsAttention: Bool {
        if !hasTimes { return true }
        if isResolved { return false }
        return level != .high
    }

    /// Un créneau incertain ("Incertain") ne se valide pas d'un tap : il se corrige ou se retire.
    var canConfirmAsIs: Bool {
        return hasTimes && !isResolved && level == .mid
    }

    var durationMinutes: Int? {
        guard let s = startMinutes, let e = endMinutes else { return nil }
        return max(0, e - s)
    }
}

enum PlanningImportPhase: Equatable {
    case idle
    case loading
    case result
    case failed(title: String, message: String)
    /// `confirmed` : sessions déjà faites que ce planning confirme.
    /// `logged` : créneaux passés comptés comme faits.
    case saved(count: Int, skipped: Int, confirmed: Int, logged: Int)
}

@MainActor
@Observable
final class PlanningImportModel {
    var phase: PlanningImportPhase = .idle
    var progress: Double = 0
    /// Des matières et des jours : la photo est un emploi du temps, pas un planning de taf.
    private(set) var isTimetable: Bool = false
    /// La photo est une fiche de paie : elle part dans son écran.
    private(set) var payslip: PayslipReading? = nil
    /// La photo est un contrat de travail : il remplit « Ton contrat ».
    private(set) var contract: ContractReading? = nil
    var image: UIImage? = nil
    private(set) var messageWeek: Date?
    /// « Tous les samedis » : rien d'autre n'est retiré du planning.
    @ObservationIgnored private var addsOnly: Bool = false
    private(set) var skippedMessageLines: [String] = []
    /// Prénoms d'un message qui parle de plusieurs personnes, tant qu'aucun n'est le tien.
    private(set) var messagePeople: [String] = []
    /// Jours dits sans taf dans le message.
    private(set) var cancelledDays: [Date] = []
    /// Tes noms avec celui que tu viens de toucher, retenus à l'enregistrement.
    private var pickedPerson: String? = nil
    @ObservationIgnored private var rereadMessage: ((String) -> Void)? = nil
    var notice: String? = nil
    var errorMessage: String? = nil
    var drafts: [PlanningShiftDraft] = []
    private(set) var parse: ScheduleParseResult? = nil
    private(set) var forcedRow: Int? = nil
    private(set) var lineConfirmed: Bool = false
    private(set) var weekOffset: Int = 0

    /// Tes jobs quand t'en as plusieurs, sinon vide.
    var jobs: [PlanningJob] = []
    private var pickedJob: UUID? = nil
    /// Le texte lu, pour y trouver le nom d'un job.
    @ObservationIgnored private var sourceText: String = ""

    private var lines: [OCRTextLine] = []
    /// Codes dont tu viens de donner les heures, retenus à l'enregistrement.
    @ObservationIgnored private var taughtCodes: [String: [ShiftTimeRange]] = [:]
    /// Lu dans une feuille de calcul, pas sur une photo.
    private var isSheet: Bool = false
    private var names: [String] = []
    private var readTask: Task<Void, Never>? = nil

    // MARK: - Profil

    /// "Léo, Léo Martin, LM" donne trois variantes.
    nonisolated static func parseNames(_ text: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",;\n")
        return text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func clock(_ minutes: Int) -> String { return String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60) }

    // MARK: - Job

    /// Celui que tu as choisi, sinon celui que le planning laisse deviner. Nil : on demande.
    var job: PlanningJob? {
        if jobs.count < 2 { return nil }
        if let picked = pickedJob { return jobs.first { $0.id == picked } }
        return PlanningJobs.guess(sourceText, slots: readIntervals, jobs: jobs, calendar: PlanningSupport.calendar)
    }

    var needsJob: Bool { return jobs.count > 1 && job == nil }

    func chooseJob(_ id: UUID?) { pickedJob = id }

    // MARK: - Lecture

    func start(image: UIImage, names: [String], notice: String? = nil, triesOtherOrientations: Bool = true) {
        readTask?.cancel()
        addsOnly = false
        messageWeek = nil
        skippedMessageLines = []
        messagePeople = []
        pickedPerson = nil
        pickedJob = nil
        sourceText = ""
        self.image = image
        isSheet = false
        self.names = names
        self.notice = notice
        self.errorMessage = nil
        parse = nil
        drafts = []
        forcedRow = nil
        weekOffset = 0
        lineConfirmed = false
        progress = 0
        isTimetable = false
        payslip = nil
        contract = nil
        phase = .loading
        readTask = Task { [weak self] in
            guard let cgImage = ScheduleOCR.normalizedImage(image) else {
                self?.failReading()
                return
            }
            guard let options = self?.orientationOptions else { return }
            do {
                let page: PlanningPhotoReader.Page = try await PlanningPhotoReader.page(cgImage, options: options) { value in
                    Task { @MainActor in
                        self?.progress = value
                    }
                }
                if Task.isCancelled { return }
                guard let self else { return }
                let found: [OCRTextLine] = page.lines
                self.isTimetable = TimetablePhotoReader.looksLikeTimetable(found)
                let slip: PayslipReading = PayslipReader.read(found)
                if slip.isPayslip { self.payslip = slip }
                let paper: ContractReading = ContractReader.read(found, calendar: Calendar.current)
                if !slip.isPayslip && paper.isContract { self.contract = paper }
                let isPaper: Bool = slip.isPayslip || self.contract != nil
                let initial = ScheduleReader.read(lines: found, options: self.orientationOptions)
                // Capture d'app ou semaine d'une seule personne, déjà à l'endroit.
                let isOwnSchedule: Bool = initial.rowNames == [""] && initial.shifts.count >= 2
                if triesOtherOrientations && !isOwnSchedule && !self.isTimetable && !isPaper && (initial.rowNames.count < 2 || (page.image.height > page.image.width && initial.shifts.isEmpty)) {
                    let orientations: [UIImage.Orientation] = [.left, .right]
                    var bestPage: PlanningPhotoReader.Page = page
                    var best = initial
                    for orientation in orientations {
                        if Task.isCancelled { return }
                        let rotated = UIImage(cgImage: cgImage, scale: 1, orientation: orientation)
                        guard let upright = ScheduleOCR.normalizedImage(rotated),
                              let turned = try? await PlanningPhotoReader.page(upright, options: options) else { continue }
                        let candidate = ScheduleReader.read(lines: turned.lines, options: options)
                        if self.orientationRank(candidate) > self.orientationRank(best) {
                            best = candidate
                            bestPage = turned
                        }
                        if best.shifts.count >= 2, best.unreadable.isEmpty { break }
                    }
                    if Task.isCancelled { return }
                    await self.finish(bestPage, options: options)
                } else if isPaper || self.isTimetable {
                    self.finishReading(found)
                } else {
                    await self.finish(page, options: options)
                }
            } catch {
                if Task.isCancelled { return }
                self?.failReading()
            }
        }
    }

    /// La feuille recadrée remplace la photo : c'est elle qu'on relit à côté des heures.
    private func finish(_ page: PlanningPhotoReader.Page, options: ScheduleParseOptions) async {
        let checked: PlanningPhotoReader.Page = await PlanningPhotoReader.checked(page, options: options)
        if Task.isCancelled { return }
        image = UIImage(cgImage: checked.image)
        finishReading(checked.lines)
    }

    private var orientationOptions: ScheduleParseOptions {
        ScheduleParseOptions(names: names, referenceDate: Date(), calendar: PlanningSupport.calendar)
    }

    private func orientationRank(_ result: ScheduleParseResult) -> Int {
        guard !result.rowNames.isEmpty else { return 0 }
        let matchingRow = result.chosenRowIndex == nil ? 0 : 1000
        return matchingRow + min(40, result.rowNames.count) + result.shifts.count * 100
    }

    func rotatePhoto() {
        guard let image, let normalized = ScheduleOCR.normalizedImage(image) else { return }
        let rotated = UIImage(cgImage: normalized, scale: 1, orientation: .right)
        start(image: rotated, names: names, notice: notice, triesOtherOrientations: false)
    }

    /// Ton planning, et tes heures faites les semaines où il n'y en a pas.
    static func knownHours(in context: ModelContext, planned: [PlannedShift]) -> [DateInterval] {
        if let facts = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase) {
            return LivedShifts.intervals(facts, now: Date(), calendar: PlanningSupport.calendar)
        }
        return planned.workSlots.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
    }

    /// `known` : créneaux déjà au planning, pour « mêmes horaires que la semaine dernière ».
    /// `isTyped` : quelques créneaux écrits à la main, ils ne disent rien du reste de la semaine.
    func readMessage(_ text: String, week: Date, guessesWeek: Bool, names: [String], person: String? = nil, known: [DateInterval] = [], isTyped: Bool = false) {
        reset()
        sourceText = text
        let calendar = PlanningSupport.calendar
        let mine: [String] = names + [person].compactMap { $0 }
        let result = PlanningMessageParser.read(text, week: week, calendar: calendar, guessesWeek: guessesWeek, names: mine, known: known)
        messageWeek = result.week ?? PlanningRules.weekStart(for: result.entries.first?.day ?? week, calendar: calendar)
        skippedMessageLines = result.skippedLines
        addsOnly = result.isRepeated || isTyped
        messagePeople = result.people
        cancelledDays = result.cancelled
        pickedPerson = person == nil ? nil : mine.joined(separator: ", ")
        rereadMessage = { [weak self] (name: String) in
            self?.readMessage(text, week: week, guessesWeek: guessesWeek, names: names, person: name, known: known, isTyped: isTyped)
        }
        let doubt: String = result.isLetterGuessed ? "La semaine en cours est peut-être la B. Vérifie la date." : result.isOpenEnded ? "Pas de date de fin écrite : \(PlanningEvery.defaultWeeks) semaines proposées." : result.isHabit ? "Heure de tes autres créneaux." : "« Prochain » peut dire deux semaines. Vérifie la date."
        drafts = result.entries.flatMap { entry in
            let either: String? = entry.other.map { "Ou de \(PlanningImportModel.clock($0.startMinutes)) à \(PlanningImportModel.clock($0.endMinutes)) : garde le bon." }
            return entry.ranges.map { range in
                PlanningShiftDraft(id: UUID(), day: entry.day,
                                   startMinutes: range.startMinutes, endMinutes: range.endMinutes,
                                   confidence: range.crossesMidnight ? 0.5 : (entry.isGuessed ? 0.7 : 1),
                                   reason: range.crossesMidnight ? "Cette plage finit le lendemain. Vérifie les deux heures."
                                       : (entry.isGuessed ? (either ?? doubt) : nil),
                                   isResolved: false, wasEdited: false)
            }
        }.sorted { ($0.day, $0.startMinutes ?? 0) < ($1.day, $1.startMinutes ?? 0) }
        if let empty = result.emptySource {
            let text: String = "Rien de noté la semaine du \(DonneesText.day(empty, calendar: calendar))"
            if drafts.isEmpty {
                failWith(title: "Rien à recopier", message: text + ".")
                return
            }
            skippedMessageLines.insert(text, at: 0)
        }
        lineConfirmed = true
        phase = .result
    }

    /// Feuille Excel ou tableau : le texte est déjà là, rien à reconnaître.
    func start(sheet: SpreadsheetSheet, names: [String], person: String? = nil) {
        reset()
        let calendar: Calendar = PlanningSupport.calendar
        let mine: [String] = names + [person].compactMap { $0 }
        self.names = mine
        lines = SpreadsheetPlanning.lines(sheet, now: Date(), calendar: calendar)
        sourceText = lines.map { $0.text }.joined(separator: " ")
        isSheet = true
        guard case .list(let list) = SpreadsheetPlanning.read(sheet, names: mine, now: Date(), calendar: calendar, codes: knownCodes) else {
            rebuild()
            return
        }
        messagePeople = list.people
        pickedPerson = person == nil ? nil : mine.joined(separator: ", ")
        rereadMessage = { [weak self] (name: String) in self?.start(sheet: sheet, names: names, person: name) }
        drafts = list.events.map { (event: EchImported) -> PlanningShiftDraft in
            let day: Date = calendar.startOfDay(for: event.start)
            let from: DateComponents = calendar.dateComponents([.hour, .minute], from: event.start)
            let to: DateComponents = calendar.dateComponents([.hour, .minute], from: event.end)
            let start: Int = (from.hour ?? 0) * 60 + (from.minute ?? 0)
            let end: Int = (to.hour ?? 0) * 60 + (to.minute ?? 0)
            return PlanningShiftDraft(id: UUID(), day: day, startMinutes: start, endMinutes: end > start ? end : end + 1440, confidence: 1,
                                      reason: nil, isResolved: false, wasEdited: false)
        }
        lineConfirmed = true
        phase = .result
    }

    func choosePerson(_ name: String) { rereadMessage?(name) }

    func cancelReading() {
        readTask?.cancel()
        readTask = nil
        reset()
    }

    func reset() {
        readTask?.cancel()
        readTask = nil
        image = nil
        addsOnly = false
        messageWeek = nil
        skippedMessageLines = []
        messagePeople = []
        cancelledDays = []
        pickedPerson = nil
        pickedJob = nil
        sourceText = ""
        notice = nil
        errorMessage = nil
        parse = nil
        drafts = []
        lines = []
        isSheet = false
        isTimetable = false
        payslip = nil
        contract = nil
        forcedRow = nil
        weekOffset = 0
        lineConfirmed = false
        progress = 0
        phase = .idle
    }

    private func failReading() {
        phase = .failed(title: "J'arrive pas à lire cette photo",
                        message: "Rien n'a été enregistré. Essaie une autre photo.")
    }

    private func finishReading(_ found: [OCRTextLine]) {
        lines = found
        sourceText = found.map { $0.text }.joined(separator: " ")
        rebuild()
    }

    private var readOptions: ScheduleParseOptions {
        var options = ScheduleParseOptions(names: names,
                                           referenceDate: Date(),
                                           calendar: Calendar.current,
                                           forcedRowIndex: forcedRow,
                                           guessedWeekOffset: weekOffset)
        options.codes = knownCodes
        return options
    }

    /// Les collègues du planning lu, calculés hors de l'écran : une relecture par ligne.
    func mates() async -> [ScheduleTeamReader.Mate] {
        guard let parse = parse else { return [] }
        let found: [OCRTextLine] = lines
        let options: ScheduleParseOptions = readOptions
        let names: [String] = parse.rowNames
        let mine: Int? = parse.chosenRowIndex
        return await Task.detached(priority: .userInitiated) {
            ScheduleTeamReader.mates(lines: found, options: options, rowNames: names, mine: mine)
        }.value
    }

    private func rebuild() {
        let options: ScheduleParseOptions = readOptions
        var result = ScheduleReader.read(lines: lines, options: options)
        if isSheet {
            // Un total ou un titre à côté du tableau : normal dans une feuille de calcul.
            result.warnings.removeAll { $0 == ScheduleTextParser.strayTextWarning }
            if result.failure == .noText || result.failure == .noHeader {
                failWith(title: "Aucun planning dans cette feuille", message: "Rien n'a été enregistré.")
                return
            }
        }
        parse = result
        switch result.failure {
        case .some(.noText):
            phase = .failed(title: "J'arrive pas à lire cette photo",
                            message: "Aucun texte dessus. Rien n'a été enregistré.")
            return
        case .some(.noHeader):
            phase = .failed(title: "Je ne retrouve pas le tableau",
                            message: "Cadre tout le tableau, jours compris. Rien n'a été enregistré.")
            return
        case .some(.nameNotFound), .none:
            break
        }

        var list: [PlanningShiftDraft] = []
        for shift in result.shifts {
            list.append(PlanningShiftDraft(id: UUID(),
                                           day: shift.day,
                                           startMinutes: shift.startMinutes,
                                           endMinutes: shift.endMinutes,
                                           confidence: shift.confidence,
                                           reason: shift.reason,
                                           isResolved: false,
                                           wasEdited: false))
        }
        for cell in result.unreadable {
            let code: String? = ShiftCodes.key(cell.rawText)
            list.append(PlanningShiftDraft(id: UUID(),
                                           day: cell.day,
                                           startMinutes: nil,
                                           endMinutes: nil,
                                           confidence: 0,
                                           reason: code == nil ? "Je n'ai pas réussi à lire « \(cell.rawText) ». Saisis les heures ou retire ce jour."
                                               : "Quelles heures pour « \(cell.rawText) » ?",
                                           isResolved: false,
                                           wasEdited: false,
                                           code: code))
        }
        list.sort { a, b in
            if a.day != b.day { return a.day < b.day }
            return (a.startMinutes ?? -1) < (b.startMinutes ?? -1)
        }
        drafts = list
        lineConfirmed = !result.needsLineChoice || forcedRow != nil
        phase = .result
    }

    // MARK: - Ligne et semaine

    /// Choisir sa ligne relance l'analyse : les corrections déjà faites sur l'ancienne ligne sont perdues.
    func chooseRow(_ index: Int) {
        forcedRow = index
        rebuild()
    }

    /// "C'est bien ma ligne" : garde la ligne retenue sans relancer l'analyse.
    func confirmLine() {
        lineConfirmed = true
    }

    /// Fichier illisible ou lecture impossible : l'écran d'échec explique quoi faire.
    func failWith(title: String, message: String) {
        phase = .failed(title: title, message: message)
    }

    /// Après un import enregistré : la prochaine photo trouve la bonne ligne toute seule.
    var learnedProfile: String? {
        if let picked = pickedPerson { return picked }
        guard let result = parse, let index = result.chosenRowIndex, !(chosenRowName ?? "").isEmpty else { return nil }
        return ScheduleTextParser.learnedNames(names, rowNames: result.rowNames, chosen: index).joined(separator: ", ")
    }

    func shiftWeek(by delta: Int) {
        weekOffset += delta
        rebuild()
    }

    var chosenRowName: String? {
        guard let result = parse, let index = result.chosenRowIndex, index < result.rowNames.count else { return nil }
        return result.rowNames[index]
    }

    // MARK: - Relecture

    var pendingCount: Int {
        return drafts.filter { $0.needsAttention }.count
    }

    /// Fichier de toute l'équipe : rien à montrer tant que tu n'as pas dit qui tu es.
    var needsPerson: Bool { return drafts.isEmpty && !messagePeople.isEmpty }

    var needsLineSelection: Bool {
        guard let result = parse else { return false }
        return result.chosenRowIndex == nil
    }

    var canKeep: Bool {
        if drafts.isEmpty && cancelledDays.isEmpty { return false }
        if needsLineSelection || !lineConfirmed || needsJob { return false }
        // Tu les as sous les yeux : « Enregistrer » vaut « C'est bon » pour chacun. Une heure illisible bloque toujours.
        return drafts.allSatisfy { !$0.needsAttention || $0.canConfirmAsIs }
    }

    var totalMinutes: Int {
        return drafts.reduce(0) { $0 + ($1.durationMinutes ?? 0) }
    }

    func markOK(_ id: UUID) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        if drafts[index].canConfirmAsIs {
            drafts[index].isResolved = true
        }
    }

    func remove(_ id: UUID) {
        drafts.removeAll { $0.id == id }
    }

    /// Ce qui cloche dans les heures saisies, nil si tout est bon.
    static func editIssue(startText: String, endText: String) -> String? {
        guard let start = ScheduleTextParser.typedClock(startText) else {
            return "Le début doit être une heure, par exemple 09:00."
        }
        guard let end = ScheduleTextParser.typedClock(endText) else {
            return "La fin doit être une heure, par exemple 16:00."
        }
        return start == end ? "Le début et la fin sont identiques." : nil
    }

    private var knownCodes: [String: [ShiftTimeRange]] {
        return ShiftCodes.saved().merging(taughtCodes) { (_, taught) in taught }
    }

    /// Les heures d'un code valent pour tous les jours qui portent le même.
    private func teach(_ code: String, start: Int, end: Int) {
        taughtCodes[code] = [ShiftTimeRange(startMinutes: start, endMinutes: end, crossesMidnight: end > 1440)]
        for index in drafts.indices where drafts[index].code == code && !drafts[index].hasTimes {
            drafts[index].startMinutes = start
            drafts[index].endMinutes = end
            drafts[index].confidence = 1.0
            drafts[index].reason = nil
        }
    }

    /// Applique une correction d'heures. Renvoie un message d'erreur si le texte n'est pas une heure.
    func applyEdit(id: UUID, startText: String, endText: String) -> String? {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return nil }
        if let issue = PlanningImportModel.editIssue(startText: startText, endText: endText) { return issue }
        guard let start = ScheduleTextParser.typedClock(startText),
              let end = ScheduleTextParser.typedClock(endText) else { return nil }
        let isFirstTime: Bool = !drafts[index].hasTimes
        drafts[index].startMinutes = start
        drafts[index].endMinutes = end > start ? end : end + 1440
        if isFirstTime, let code = drafts[index].code { teach(code, start: start, end: end > start ? end : end + 1440) }
        drafts[index].confidence = 1.0
        drafts[index].reason = nil
        drafts[index].isResolved = true
        drafts[index].wasEdited = true
        return nil
    }

    // MARK: - Enregistrement

    /// Créneaux de taf lus, en dates.
    private var readIntervals: [DateInterval] {
        return drafts.compactMap { (draft: PlanningShiftDraft) -> DateInterval? in
            guard let s = draft.startMinutes, let e = draft.endMinutes else { return nil }
            let start: Date = ScheduleTextParser.date(day: draft.day, minutes: s, calendar: PlanningSupport.calendar)
            let end: Date = ScheduleTextParser.date(day: draft.day, minutes: e, calendar: PlanningSupport.calendar)
            return end > start ? DateInterval(start: start, end: end) : nil
        }
    }

    /// Deux jobs : un planning ne touche jamais aux créneaux de l'autre.
    private func compared(_ existing: [PlannedShift]) -> [PlannedShift] {
        if jobs.count < 2 { return existing }
        guard let own = job else { return [] }
        return existing.filter { own.owns(employerID: $0.employerUID, placeID: $0.placeUID) }
    }

    /// Ce que ce planning change à celui déjà enregistré.
    func replacements(_ existing: [PlannedShift]) -> [PlanningReplacement] {
        let all: [PlanningReplacement] = PlanningReimportRules.changes(existing: compared(existing).workSlots, new: readIntervals, cancelled: cancelledDays, now: Date(), calendar: PlanningSupport.calendar)
        return addsOnly ? all.filter { $0.new != nil } : all
    }

    /// Crée les créneaux prévus (source "photo"). Les créneaux identiques déjà présents ne sont pas doublés.
    /// Un planning refait remplace l'ancien : le lieu, l'employeur et la note suivent. `keptOld` : anciens créneaux que tu gardes.
    func keep(in context: ModelContext, keptOld: Set<UUID> = [], undo: UndoCenter? = nil) {
        if !canKeep { return }
        let intervals: [DateInterval] = readIntervals
        let ordered: [DateInterval] = intervals.sorted { $0.start < $1.start }
        if intervals.count < drafts.count || zip(ordered, ordered.dropFirst()).contains(where: { $0.end > $1.start }) {
            errorMessage = "Deux créneaux lus se chevauchent. Vérifie les horaires avant d’enregistrer."
            return
        }
        var inserted: [PlannedShift] = []
        do {
            let existing: [PlannedShift] = try context.fetch(FetchDescriptor<PlannedShift>())
            let changes: [PlanningReplacement] = replacements(existing).filter { $0.isRequired || !keptOld.contains($0.id) }
            var skipped = 0
            for interval in intervals {
                if existing.contains(where: { $0.start == interval.start && $0.end == interval.end && $0.activity == .work }) {
                    skipped += 1
                    continue
                }
                let shift = PlannedShift(start: interval.start, end: interval.end, activity: .work,
                                         source: messageWeek == nil ? "photo" : "text")
                if let own = job {
                    shift.employerUID = own.id
                    shift.placeUID = own.places.first
                }
                if let change = changes.first(where: { $0.new == interval }), let old = existing.first(where: { $0.uid == change.id }) {
                    shift.placeUID = old.placeUID ?? shift.placeUID
                    shift.employerUID = old.employerUID ?? shift.employerUID
                    shift.note = old.note
                }
                context.insert(shift)
                inserted.append(shift)
            }
            let replaced: [PlannedShift] = existing.filter { (shift: PlannedShift) -> Bool in changes.contains(where: { $0.id == shift.uid }) }
            let restore: () -> Void = undoReplacement(of: replaced, by: inserted, context: context)
            for shift in replaced { context.delete(shift) }
            try context.save()
            errorMessage = nil
            if !taughtCodes.isEmpty { ShiftCodes.save(knownCodes) }
            taughtCodes = [:]
            let confirmed: Int = PlannedConfirmation().confirmPast(in: context, base: AppSettings().calculationBase)
            let seen: Int = SeenShifts.sync(in: context).count
            let logged: Int = seen + PastPlanning.sync(in: context, dropsOrphans: true).intersection(inserted.map { $0.uid }).count
            if inserted.contains(where: { $0.start > Date() }) { LatePlanningReminderStore.noteImport() }
            phase = .saved(count: inserted.count, skipped: skipped, confirmed: confirmed, logged: logged)
            if !replaced.isEmpty { undo?.register(message: "Planning mis à jour", undo: restore) }
        } catch {
            context.rollback()
            errorMessage = "Je n'ai pas pu enregistrer les créneaux. Réessaie dans un instant."
        }
    }

    /// Remet les anciens créneaux et retire les nouveaux.
    private func undoReplacement(of old: [PlannedShift], by new: [PlannedShift], context: ModelContext) -> () -> Void {
        struct Copy {
            let uid: UUID, start: Date, end: Date, place: UUID?, employer: UUID?, source: String, note: String, created: Date
        }
        let copies: [Copy] = old.map {
            Copy(uid: $0.uid, start: $0.start, end: $0.end, place: $0.placeUID, employer: $0.employerUID, source: $0.sourceRaw, note: $0.note, created: $0.createdAt)
        }
        let added: Set<UUID> = Set(new.map { $0.uid })
        return {
            let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
            for shift in all where added.contains(shift.uid) { context.delete(shift) }
            for copy in copies {
                let shift: PlannedShift = PlannedShift(start: copy.start, end: copy.end, activity: .work, placeUID: copy.place,
                                                       employerUID: copy.employer, source: copy.source, note: copy.note)
                shift.uid = copy.uid
                shift.createdAt = copy.created
                context.insert(shift)
            }
            context.saveOrReport()
            PastPlanning.sync(in: context, dropsOrphans: true)
        }
    }
}

extension Array where Element == PlannedShift {
    /// Créneaux de taf déjà enregistrés, pour comparer à un nouveau planning.
    var workSlots: [KnownPlanSlot] {
        return filter { $0.activity == .work }.map { KnownPlanSlot(id: $0.uid, start: $0.start, end: $0.end, isImported: $0.sourceRaw != "manual") }
    }
}
