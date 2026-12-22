import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Emploi du temps scolaire (section 143) : les prochains cours, puis la semaine type.
struct SchoolTimetableView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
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
        PLTScreen(title: "Emploi du temps") {
            if let text = message {
                PLTBanner(kind: .info, title: text)
            }
            upcomingSection
            weekSection
            alternanceSection
            actionsSection
        }
        .sheet(isPresented: $showAdd) {
            SchoolCourseSheet { (course: SchoolCourse) in
                store.update { (t: inout SchoolTimetable) in t.courses.append(course) }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [UTType(filenameExtension: "ics") ?? UTType.data]) { result in
            importICS(result)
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

    @ViewBuilder
    private var upcomingSection: some View {
        let list: [CourseOccurrence] = Array(occurrences(days: 14).filter { $0.end > Date() }.prefix(6))
        if store.timetable.courses.isEmpty {
            PLTEmptyState(symbol: "book", title: "Pas encore de cours",
                          message: "Ajoute tes cours une fois, je les répète chaque semaine hors vacances.",
                          actionTitle: "Ajouter un cours", action: { showAdd = true })
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Prochains cours")
                if list.isEmpty {
                    Text("Aucun cours dans les 14 prochains jours (vacances ou jours fériés).")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    PLTListGroup {
                        ForEach(list) { (o: CourseOccurrence) in
                            occurrenceRow(o)
                        }
                    }
                    Text("Touche un cours pour le marquer annulé, ou le rétablir.")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
                if list.contains(where: { $0.isCancelled }) && modules.isActive("study_slots") {
                    NavigationLink {
                        CreneauxRevisionView()
                    } label: {
                        PLTRow(symbol: "book.fill", tone: .study, title: "Un créneau s'est libéré",
                               subtitle: "Voir les créneaux pour réviser ou souffler", showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func occurrenceRow(_ o: CourseOccurrence) -> some View {
        let when: String = "\(Formatting.dayTitle(o.start, calendar: calendar)), \(Formatting.clock(o.start, calendar: calendar)) à \(Formatting.clock(o.end, calendar: calendar))"
        return PLTRow(symbol: o.isCancelled ? "xmark.circle" : "book.fill",
                      tone: o.isCancelled ? .neutral : .study,
                      title: o.isCancelled ? "\(o.subject) (annulé)" : o.subject,
                      subtitle: when,
                      action: { toggleCancel(o) })
    }

    private var weekSection: some View {
        let sorted: [SchoolCourse] = store.timetable.courses.sorted { (a: SchoolCourse, b: SchoolCourse) -> Bool in
            return a.weekday != b.weekday ? a.weekday < b.weekday : a.startMinutes < b.startMinutes
        }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !sorted.isEmpty {
                PLTSectionHeader(title: "Semaine type")
                PLTListGroup {
                    ForEach(sorted) { (c: SchoolCourse) in
                        PLTRow(title: c.subject, subtitle: describe(c), showsSeparator: true,
                               action: { pendingDelete = c })
                    }
                    PLTRow(symbol: "plus", title: "Ajouter un cours", showsSeparator: false, action: { showAdd = true })
                }
                Text("Touche un cours pour le supprimer.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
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
            PLTSectionHeader(title: "Cette semaine est")
            Picker("Semaine en cours", selection: alternanceBinding) {
                Text("Pas d'alternance").tag("none")
                Text("A").tag("A")
                Text("B").tag("B")
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            Text("L'alternance compte les semaines du calendrier, vacances comprises. Si ton lycée compte autrement, corrige ici à la rentrée.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !store.timetable.courses.isEmpty {
                Button("Ajouter les 2 prochaines semaines au planning") { sendToPlanning() }
                    .buttonStyle(.pltSecondary)
            }
            Button("Importer un fichier .ics") { showFiles = true }
                .buttonStyle(.pltSecondary)
            Text("Les événements répétés d'un .ics ne sont pas repris. Photo et PDF : pas encore.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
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
            try? context.save()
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
        finish(added, label: "cours ajoutés au planning")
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
        finish(added, label: "cours importés (\(parsed.skipped) ignorés)")
    }

    private func finish(_ added: [PlannedShift], label: String) {
        do {
            try context.save()
        } catch {
            message = "Enregistrement impossible, réessaie."
            return
        }
        message = "\(added.count) \(label)."
        if added.isEmpty { return }
        let ctx: ModelContext = context
        undoCenter?.register(message: "Cours ajoutés") {
            for s in added { ctx.delete(s) }
            try? ctx.save()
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
        NavigationStack {
            Form {
                TextField("Matière", text: $subject)
                    .frame(minHeight: 44)
                Picker("Jour", selection: $weekday) {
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
                Picker("Semaine", selection: $week) {
                    Text("Toutes").tag("all")
                    Text("A").tag("A")
                    Text("B").tag("B")
                }
                Picker("Lieu", selection: $placeUID) {
                    Text("Aucun").tag(Optional<UUID>.none)
                    ForEach(places) { (p: Place) in
                        Text(p.name).tag(Optional<UUID>.some(p.uid))
                    }
                }
            }
            .navigationTitle("Nouveau cours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        onSave(SchoolCourse(subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                                            weekday: weekday, startMinutes: minutes(start), endMinutes: minutes(end),
                                            week: week, placeUID: placeUID))
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}
