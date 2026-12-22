import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Emploi du temps scolaire (section 143) : les prochains cours, puis la semaine type.
struct SchoolTimetableView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var shifts: [PlannedShift]

    private let store: SchoolTimetableStore = SchoolTimetableStore.shared

    @State private var showAdd: Bool = false
    @State private var showFiles: Bool = false
    @State private var pendingDelete: SchoolCourse? = nil
    @State private var message: String? = nil

    private var calendar: Calendar { return Calendar.current }
    private static let dayNames: [String] = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"]

    var body: some View {
        let hasCourses: Bool = !store.timetable.courses.isEmpty
        let next: [CourseOccurrence] = Array(occurrences(days: 14).filter { $0.end > Date() }.prefix(6))
        return PLTHeroScreen(title: "Emploi du temps") {
            hero(next, hasCourses: hasCourses)
        } content: {
            if let text = message { ToolNote(text) }
            upcomingSection(next)
            weekSection
            if hasCourses {
                Button("Mettre 2 semaines au planning") { sendToPlanning() }
                    .buttonStyle(.pltSecondary)
            }
        } bar: {
            DOAddButton(title: "Ajouter un cours") { showAdd = true }
        }
        .toolSettings {
            alternanceSection
            Button("Importer un fichier .ics") { showFiles = true }
                .buttonStyle(.pltSecondary)
                .fileImporter(isPresented: $showFiles, allowedContentTypes: [UTType(filenameExtension: "ics") ?? UTType.data]) { result in
                    importICS(result)
                }
            DOMention(text: "Les cours répétés d'un .ics ne sont pas repris.")
            if let text = message { ToolNote(text) }
        }
        .sheet(isPresented: $showAdd) {
            SchoolCourseSheet { (course: SchoolCourse) in
                store.update { (t: inout SchoolTimetable) in t.courses.append(course) }
            }
        }
        .confirmationDialog("Supprimer ce cours de la semaine type ?", isPresented: Binding<Bool>(
            get: { return pendingDelete != nil },
            set: { (shown: Bool) in if !shown { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { deletePending() }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        }
    }

    private func occurrences(days: Int) -> [CourseOccurrence] {
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let active: Set<String> = ecoleActiveIDs(modules)
        let cal: Calendar = calendar
        return SchoolTimetableRules.occurrences(
            store.timetable, from: Date(), days: days,
            isOff: { (d: Date) -> Bool in return EcoleClasses.isOff(d, snapshot: snapshot, active: active, calendar: cal) },
            calendar: cal)
    }

    /// Le prochain cours qui a vraiment lieu.
    @ViewBuilder
    private func hero(_ next: [CourseOccurrence], hasCourses: Bool) -> some View {
        if let course = next.first(where: { !$0.isCancelled }) {
            PLTHeroCaption(DonneesText.dayTitle(course.start, calendar: calendar))
            PLTHeroFigure(Formatting.clock(course.start, calendar: calendar))
            PLTHeroCaption("\(course.subject), jusqu'à \(Formatting.clock(course.end, calendar: calendar))")
        } else {
            ToolHeadline(hasCourses ? "Aucun cours dans les 14 jours" : "Pas encore de cours")
        }
    }

    @ViewBuilder
    private func upcomingSection(_ list: [CourseOccurrence]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Prochains cours")
                PLTListGroup {
                    ForEach(list) { (o: CourseOccurrence) in
                        occurrenceRow(o)
                    }
                }
                if list.contains(where: { $0.isCancelled }) && modules.isActive("study_slots") {
                    NavigationLink {
                        CreneauxRevisionView()
                    } label: {
                        Text("Créneaux de révision")
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
        }
    }

    private func occurrenceRow(_ o: CourseOccurrence) -> some View {
        let when: String = "\(DonneesText.dayTitle(o.start, calendar: calendar)), \(Formatting.clock(o.start, calendar: calendar)) à \(Formatting.clock(o.end, calendar: calendar))"
        return DOMenuRow(title: o.isCancelled ? "\(o.subject) (annulé)" : o.subject, subtitle: when) {
            Button(o.isCancelled ? "Rétablir" : "Cours annulé") { toggleCancel(o) }
        }
    }

    @ViewBuilder
    private var weekSection: some View {
        let sorted: [SchoolCourse] = store.timetable.courses.sorted { (a: SchoolCourse, b: SchoolCourse) -> Bool in
            return a.weekday != b.weekday ? a.weekday < b.weekday : a.startMinutes < b.startMinutes
        }
        if !sorted.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Semaine type")
                PLTCard { HorMiniWeek(slots: sorted.map { slot($0) }) }
                PLTListGroup {
                    ForEach(sorted) { (c: SchoolCourse) in
                        DOMenuRow(title: c.subject, subtitle: describe(c)) {
                            Button("Supprimer", role: .destructive) { pendingDelete = c }
                        }
                    }
                }
            }
        }
    }

    private func slot(_ c: SchoolCourse) -> HorSlot {
        return HorSlot(day: max(0, min(6, c.weekday - 1)), startMinutes: c.startMinutes, endMinutes: c.endMinutes,
                       activity: ActivityType.education.rawValue)
    }

    private func describe(_ c: SchoolCourse) -> String {
        let day: String = SchoolTimetableView.dayNames[max(0, min(6, c.weekday - 1))]
        let week: String = c.week == "all" ? "" : ", semaine \(c.week)"
        return "\(day), \(Formatting.clock(minutesFromMidnight: c.startMinutes)) à \(Formatting.clock(minutesFromMidnight: c.endMinutes))\(week)"
    }

    private var alternanceBinding: Binding<String> {
        return Binding<String>(
            get: {
                return SchoolTimetableRules.weekLetter(on: Date(), referenceWeekA: store.timetable.referenceWeekA,
                                                       calendar: Calendar.current) ?? "none"
            },
            set: { (value: String) in
                let cal: Calendar = Calendar.current
                var reference: String? = nil
                if value == "A" {
                    reference = SchoolCalendarRules.dayText(Date(), calendar: cal)
                } else if value == "B", let last = cal.date(byAdding: .day, value: -7, to: Date()) {
                    reference = SchoolCalendarRules.dayText(last, calendar: cal)
                }
                store.update { (t: inout SchoolTimetable) in t.referenceWeekA = reference }
            }
        )
    }

    private var alternanceSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Semaine A ou B")
            Picker("Semaine en cours", selection: alternanceBinding) {
                Text("Sans").tag("none")
                Text("A").tag("A")
                Text("B").tag("B")
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            if store.timetable.referenceWeekA != nil {
                DOMention(text: "Les semaines de vacances comptent dans l'alternance.")
            }
        }
    }

    private func toggleCancel(_ o: CourseOccurrence) {
        let key: String = SchoolTimetableRules.cancelKey(courseID: o.courseID, day: o.start, calendar: calendar)
        store.update { (t: inout SchoolTimetable) in
            if let index = t.cancelled.firstIndex(of: key) {
                t.cancelled.remove(at: index)
            } else {
                t.cancelled.append(key)
            }
        }
        if !o.isCancelled {
            for s in shifts where s.sourceRaw == "timetable" && s.start == o.start && s.end == o.end {
                context.delete(s)
            }
            context.saveOrReport()
        }
    }

    private func deletePending() {
        guard let course = pendingDelete else { return }
        pendingDelete = nil
        store.update { (t: inout SchoolTimetable) in t.courses.removeAll(where: { $0.id == course.id }) }
        let timetables: SchoolTimetableStore = store
        undoCenter?.register(message: "Cours supprimé") {
            timetables.update { (t: inout SchoolTimetable) in t.courses.append(course) }
        }
    }

    private func sendToPlanning() {
        var added: [PlannedShift] = []
        for o in occurrences(days: 14) where !o.isCancelled && o.start > Date() {
            if shifts.contains(where: { $0.start == o.start && $0.end == o.end }) { continue }
            let shift: PlannedShift = PlannedShift(start: o.start, end: o.end, activity: .education,
                                                   placeUID: o.placeUID, source: "timetable", note: o.subject)
            context.insert(shift)
            added.append(shift)
        }
        finish(added, text: DonneesText.plural(added.count, "cours ajouté au planning", "cours ajoutés au planning"))
    }

    private func importICS(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else {
            message = "Je n'ai pas pu ouvrir ce fichier."
            return
        }
        let scoped: Bool = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            message = "Je n'ai pas pu lire ce fichier."
            return
        }
        let parsed: ICSParseResult = ICSTimetableParser.parse(text, calendar: calendar)
        var added: [PlannedShift] = []
        for e in parsed.events where e.start > Date() {
            if shifts.contains(where: { $0.start == e.start && $0.end == e.end }) { continue }
            let shift: PlannedShift = PlannedShift(start: e.start, end: e.end, activity: .education,
                                                   source: "ics", note: e.title)
            context.insert(shift)
            added.append(shift)
        }
        let ignored: String = parsed.skipped > 0 ? ", \(DonneesText.plural(parsed.skipped, "ignoré", "ignorés"))" : ""
        finish(added, text: DonneesText.plural(added.count, "cours importé", "cours importés") + ignored)
    }

    private func finish(_ added: [PlannedShift], text: String) {
        do {
            try context.save()
        } catch {
            message = "Enregistrement impossible, réessaie."
            return
        }
        message = text
        if added.isEmpty { return }
        let ctx: ModelContext = context
        undoCenter?.register(message: "Cours ajoutés") {
            for s in added { ctx.delete(s) }
            ctx.saveOrReport()
        }
    }
}

/// Saisie d'un cours de la semaine type.
private struct SchoolCourseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Place.name) private var places: [Place]

    let onSave: (SchoolCourse) -> Void

    @State private var subject: String = ""
    @State private var weekday: Int = 1
    @State private var start: Date = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var end: Date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var week: String = "all"
    @State private var placeUID: UUID? = nil

    init(onSave: @escaping (SchoolCourse) -> Void) {
        self.onSave = onSave
    }

    private func minutes(_ date: Date) -> Int {
        let c: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private var isValid: Bool {
        return SchoolTimetableRules.isValid(subject: subject, startMinutes: minutes(start), endMinutes: minutes(end))
    }

    var body: some View {
        ToolSheet("Nouveau cours", close: "Annuler") {
            PLTTextField("Matière", text: $subject)
                .textFieldStyle(.plt)
            PLTCard {
                PLTPickerRow("Jour", selection: $weekday) {
                    Text("Lundi").tag(1)
                    Text("Mardi").tag(2)
                    Text("Mercredi").tag(3)
                    Text("Jeudi").tag(4)
                    Text("Vendredi").tag(5)
                    Text("Samedi").tag(6)
                    Text("Dimanche").tag(7)
                }
                DatePicker("Début", selection: $start, displayedComponents: [.hourAndMinute])
                DatePicker("Fin", selection: $end, displayedComponents: [.hourAndMinute])
                PLTPickerRow("Lieu", selection: $placeUID) {
                    Text("Aucun").tag(Optional<UUID>.none)
                    ForEach(places) { (p: Place) in
                        Text(p.name).tag(Optional<UUID>.some(p.uid))
                    }
                }
            }
            Picker("Semaine", selection: $week) {
                Text("Toutes").tag("all")
                Text("A").tag("A")
                Text("B").tag("B")
            }
            .pickerStyle(.segmented)
            Button("Enregistrer") { save() }
                .buttonStyle(.pltPrimary)
                .disabled(!isValid)
        }
    }

    private func save() {
        onSave(SchoolCourse(subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                            weekday: weekday, startMinutes: minutes(start), endMinutes: minutes(end),
                            week: week, placeUID: placeUID))
        dismiss()
    }
}
