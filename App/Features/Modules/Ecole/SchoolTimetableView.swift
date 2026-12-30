import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Emploi du temps scolaire (section 143) : les prochains cours, puis la semaine type.
struct SchoolTimetableView: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    /// Les cours s'ajoutent à partir de maintenant : seuls les créneaux à venir servent à éviter les doublons.
    @Query(FetchDescriptor<PlannedShift>.since(Calendar.current.startOfDay(for: Date()))) private var shifts: [PlannedShift]
    @Query private var places: [Place]

    private let store: SchoolTimetableStore = SchoolTimetableStore.shared
    @State private var addsSchool: Bool = false

    @State private var editing: CourseDraft? = nil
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
            if usesAlternance { alternanceSection }
            if hasCourses && !places.contains(where: { $0.type == .cours }) {
                PLTBanner(kind: .info, title: "Où as-tu cours ?", actionTitle: "Ajouter le lieu", action: { addsSchool = true })
            }
            seenClasses
            if !hasCourses { otherSources }
            upcomingSection(next)
            weekSection
            if hasCourses { SmartStrip(spot: .study) }
            if hasCourses {
                Button("Mettre 2 semaines au planning") { sendToPlanning() }
                    .buttonStyle(.pltSecondary)
                ToolGroup(spot: .timetable)
            }
        } bar: {
            if hasCourses {
                DOAddButton(title: "Ajouter un cours") { addCourse() }
            } else {
                NavigationLink { TimetablePhotoView() } label: { Label("Lire une photo", systemImage: "photo") }
                    .buttonStyle(.pltPrimary)
            }
        }
        .toolSettings {
            if !usesAlternance { alternanceSection }
            if hasCourses {
                NavigationLink("Lire une photo") { TimetablePhotoView() }
                    .buttonStyle(.pltSecondary)
            }
            NavigationLink("Calendrier de l'iPhone") { CalendarPlanningView() }
                .buttonStyle(.pltSecondary)
        }
        .sheet(isPresented: $addsSchool) { LieuAjoutView(initialType: .cours) }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [UTType(filenameExtension: "ics") ?? UTType.data]) { result in
            importICS(result)
        }
        .sheet(item: $editing) { (draft: CourseDraft) in
            SchoolCourseSheet(draft: draft) { (course: SchoolCourse) in
                save(course)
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

    /// Les cours déjà suivis : l'heure, le jour et le lieu sont remplis, il ne manque que la matière.
    private var seenClasses: some View {
        FactsReader { (facts: AppFacts) in
            let found: [SchoolCourse] = Starters.classes(facts: facts, known: store.timetable.courses, now: Date(), calendar: calendar)
            if !found.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    PLTSectionHeader(title: "Cours déjà suivis", actionTitle: found.count > 1 ? "Tout ajouter" : nil, action: { addAll(found, facts: facts) })
                    PLTListGroup {
                        ForEach(found.indices, id: \.self) { (index: Int) in
                            let course: SchoolCourse = found[index]
                            PLTRow(symbol: "plus", tone: .study,
                                   title: "\(SchoolTimetableView.dayNames[max(0, min(6, course.weekday - 1))]), \(describe(course))",
                                   subtitle: facts.place(course.placeUID)?.name, showsSeparator: index < found.count - 1,
                                   action: { editing = CourseDraft(course: course, isNew: true) })
                        }
                    }
                }
            }
        }
    }

    private var otherSources: some View {
        PLTListGroup {
            PLTRow(symbol: "plus", title: "Ajouter un cours à la main", showsChevron: true) { addCourse() }
            NavigationLink { CalendarPlanningView() } label: {
                PLTRow(symbol: "calendar", title: "Calendrier de l'iPhone", showsChevron: true)
            }
            .buttonStyle(.pltRow)
            PLTRow(symbol: "folder", title: "Fichier .ics", showsChevron: true, showsSeparator: false) { showFiles = true }
        }
    }

    /// Des cours d'une semaine précise ou une semaine de référence : le cycle vient à l'écran.
    private var usesAlternance: Bool {
        return store.timetable.referenceWeekA != nil || store.timetable.courses.contains { $0.week != "all" }
    }

    private func addCourse() {
        let courses: [SchoolCourse] = store.timetable.courses
        let today: Int = (calendar.component(.weekday, from: Date()) + 5) % 7 + 1
        let day: Int = courses.last?.weekday ?? (today > 5 ? 1 : today)
        let slot = SchoolTimetableRules.suggestedSlot(courses, weekday: day)
        editing = CourseDraft(course: SchoolCourse(subject: "", weekday: day, startMinutes: slot.start, endMinutes: slot.end), isNew: true)
    }

    private func duplicate(_ course: SchoolCourse) {
        var copy: SchoolCourse = course
        copy.id = UUID()
        editing = CourseDraft(course: copy, isNew: true)
    }

    private func save(_ course: SchoolCourse) {
        change { (t: inout SchoolTimetable) in
            if let index = t.courses.firstIndex(where: { $0.id == course.id }) {
                t.courses[index] = course
            } else {
                t.courses.append(course)
            }
        }
    }

    /// Toute modification suit dans le planning, si des cours y ont déjà été mis.
    private func change(_ mutate: (inout SchoolTimetable) -> Void) {
        TimetableSync.apply(store: store, modules: modules, context: context, mutate)
    }

    private func copyDay(_ from: Int, to: Int) {
        let copies: [SchoolCourse] = SchoolTimetableRules.copies(of: store.timetable.courses, from: from, to: to)
        let name: String = SchoolTimetableView.dayNames[to - 1].lowercased()
        if copies.isEmpty {
            message = "Rien à copier : le \(name) a déjà ces cours."
            return
        }
        add(copies, undoMessage: "Cours copiés")
        message = "\(DonneesText.plural(copies.count, "cours copié", "cours copiés")) sur le \(name)."
    }

    /// La matière se choisit après, en touchant le cours : le lieu en attendant.
    private func addAll(_ found: [SchoolCourse], facts: AppFacts) {
        let named: [SchoolCourse] = found.map { (course: SchoolCourse) -> SchoolCourse in
            var copy: SchoolCourse = course
            copy.subject = facts.place(course.placeUID)?.name ?? "Cours"
            return copy
        }
        withAnimation { add(named, undoMessage: DonneesText.plural(named.count, "cours ajouté", "cours ajoutés")) }
    }

    private func add(_ courses: [SchoolCourse], undoMessage: String) {
        change { (t: inout SchoolTimetable) in t.courses += courses }
        let ids: Set<UUID> = Set(courses.map { $0.id })
        let timetables: SchoolTimetableStore = store
        let moduleStore: ModuleStore = modules
        let ctx: ModelContext = context
        undoCenter?.register(message: undoMessage) {
            TimetableSync.apply(store: timetables, modules: moduleStore, context: ctx) { (t: inout SchoolTimetable) in
                t.courses.removeAll { ids.contains($0.id) }
            }
        }
    }

    private func occurrences(days: Int) -> [CourseOccurrence] {
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let active: Set<String> = ecoleActiveIDs(modules)
        let cal: Calendar = calendar
        return SchoolTimetableRules.occurrences(
            store.timetable, from: Date(), days: days,
            isOff: EcoleClasses.offTest(snapshot: snapshot, active: active, calendar: cal),
            calendar: cal)
    }

    /// Le prochain cours qui a vraiment lieu.
    @ViewBuilder
    private func hero(_ next: [CourseOccurrence], hasCourses: Bool) -> some View {
        if let course = next.first(where: { !$0.isCancelled }) {
            PLTHeroCaption(DonneesText.capitalized(DonneesText.nearDay(course.start, calendar: calendar)))
            PLTHeroFigure(Formatting.clock(course.start, calendar: calendar))
            PLTHeroCaption("\(course.subject)\(course.room.map { ", " + $0 } ?? ""), jusqu'à \(Formatting.clock(course.end, calendar: calendar))")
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
                if list.contains(where: { $0.isCancelled }) {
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
        let when: String = "\(DonneesText.dayTitle(o.start, calendar: calendar)), \(Formatting.clock(o.start, calendar: calendar)) à \(Formatting.clock(o.end, calendar: calendar))\(o.room.map { ", " + $0 } ?? "")"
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
            let days: [Int] = Array(Set(sorted.map { $0.weekday })).sorted()
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Semaine type")
                PLTCard { HorMiniWeek(slots: Array(Set(sorted.map { slot($0) }))) }
                ForEach(days, id: \.self) { (day: Int) in
                    daySection(day, courses: sorted.filter { $0.weekday == day })
                }
            }
        }
    }

    private func daySection(_ day: Int, courses: [SchoolCourse]) -> some View {
        let name: String = SchoolTimetableView.dayNames[max(0, min(6, day - 1))]
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                Text(name)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                Menu {
                    ForEach(1..<8, id: \.self) { (target: Int) in
                        if target != day {
                            Button(SchoolTimetableView.dayNames[target - 1]) { copyDay(day, to: target) }
                        }
                    }
                } label: {
                    Label("Copier la journée", systemImage: "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .foregroundStyle(palette.accent)
                .accessibilityLabel("Copier les cours du \(name.lowercased())")
            }
            PLTListGroup {
                ForEach(courses) { (c: SchoolCourse) in
                    courseRow(c, isLast: c.id == courses.last?.id)
                }
            }
        }
    }

    private func courseRow(_ c: SchoolCourse, isLast: Bool) -> some View {
        return HStack(spacing: 0) {
            PLTRow(title: c.subject, subtitle: describe(c), showsSeparator: !isLast,
                   action: { editing = CourseDraft(course: c, isNew: false) })
            CTRowMenu(c.subject) {
                Button("Modifier") { editing = CourseDraft(course: c, isNew: false) }
                Button("Dupliquer") { duplicate(c) }
                Button("Supprimer", role: .destructive) { pendingDelete = c }
            }
        }
    }

    private func slot(_ c: SchoolCourse) -> HorSlot {
        return HorSlot(day: max(0, min(6, c.weekday - 1)), startMinutes: c.startMinutes, endMinutes: c.endMinutes,
                       activity: ActivityType.education.rawValue)
    }

    private func describe(_ c: SchoolCourse) -> String {
        let week: String = c.week == "all" ? "" : ", semaine \(c.week)"
        return "\(Formatting.clock(minutesFromMidnight: c.startMinutes)) à \(Formatting.clock(minutesFromMidnight: c.endMinutes))\(c.room.map { ", " + $0 } ?? "")\(week)"
    }

    /// Jour sans cours, pour savoir si une semaine est vide.
    private func isOffRule() -> (Date) -> Bool {
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let active: Set<String> = ecoleActiveIDs(modules)
        let cal: Calendar = calendar
        return EcoleClasses.offTest(snapshot: snapshot, active: active, calendar: cal)
    }

    private var alternanceSection: some View {
        let timetable: SchoolTimetable = store.timetable
        let order: [Int] = SchoolTimetableRules.sequence(timetable)
        let isOff: (Date) -> Bool = isOffRule()
        let cal: Calendar = calendar
        let current: Int? = SchoolTimetableRules.position(timetable, on: Date(), isOff: isOff, calendar: cal)
        let monday: Date = PlanningRules.weekStart(for: Date(), calendar: cal)
        var lines: [String] = []
        if current != nil {
            for offset in 1...6 {
                let week: Date = PlanningRules.shiftWeek(monday, by: offset, calendar: cal)
                // Une semaine sautée n'a pas de lettre.
                if timetable.skipsHolidays == true && SchoolTimetableRules.isEmptyWeek(week, isOff: isOff, calendar: cal) { continue }
                if let position = SchoolTimetableRules.position(timetable, on: week, isOff: isOff, calendar: cal) {
                    lines.append(WeekCycleRules.line(week, letter: order[position], calendar: cal))
                }
            }
        }
        let missing: [String] = SchoolTimetableRules.missingLetters(timetable)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ordre des semaines")
            PLTCard {
                WeekCycleEditor(order: order, letterCount: SchoolTimetableRules.letters.count, current: current,
                                onOrder: { (next: [Int]) in reorder(next) },
                                onCurrent: { (position: Int) in setCurrent(position) },
                                onNone: { change { (t: inout SchoolTimetable) in t.referenceWeekA = nil } })
                WeekCycleUpcoming(lines: lines)
                Toggle("Sauter les vacances", isOn: skipBinding)
                    .frame(minHeight: 44)
                if timetable.skipsHolidays == true && SchoolCalendarStore().zone == nil {
                    NavigationLink("Choisir ta zone de vacances") { HolidaysView(page: .school) }
                        .frame(minHeight: 44)
                }
            }
            if !missing.isEmpty {
                ToolNote("Cours en semaine \(missing.joined(separator: " et ")) absents de l'ordre.")
            }
        }
    }

    private func reorder(_ order: [Int]) {
        let isOff: (Date) -> Bool = isOffRule()
        let cal: Calendar = calendar
        change { (t: inout SchoolTimetable) in
            t = SchoolTimetableRules.keepingPosition(t, on: Date(), isOff: isOff, calendar: cal) { (next: inout SchoolTimetable) in
                next.order = order
            }
        }
    }

    private func setCurrent(_ position: Int) {
        let isOff: (Date) -> Bool = isOffRule()
        let cal: Calendar = calendar
        change { (t: inout SchoolTimetable) in
            t = SchoolTimetableRules.anchoring(t, position: position, on: Date(), isOff: isOff, calendar: cal)
        }
    }

    private var skipBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { return store.timetable.skipsHolidays == true },
            set: { (on: Bool) in
                // Les vacances viennent du calendrier scolaire : sans lui, l'option ne ferait rien.
                if on { modules.setEnabled("school_calendar", true) }
                let isOff: (Date) -> Bool = isOffRule()
                let cal: Calendar = calendar
                change { (t: inout SchoolTimetable) in
                    t = SchoolTimetableRules.keepingPosition(t, on: Date(), isOff: isOff, calendar: cal) { (next: inout SchoolTimetable) in
                        next.skipsHolidays = on ? true : nil
                    }
                }
            }
        )
    }

    private func toggleCancel(_ o: CourseOccurrence) {
        let key: String = SchoolTimetableRules.cancelKey(courseID: o.courseID, day: o.start, calendar: calendar)
        change { (t: inout SchoolTimetable) in
            if let index = t.cancelled.firstIndex(of: key) {
                t.cancelled.remove(at: index)
            } else {
                t.cancelled.append(key)
            }
        }
    }

    private func deletePending() {
        guard let course = pendingDelete else { return }
        pendingDelete = nil
        change { (t: inout SchoolTimetable) in t.courses.removeAll(where: { $0.id == course.id }) }
        let timetables: SchoolTimetableStore = store
        let moduleStore: ModuleStore = modules
        let ctx: ModelContext = context
        undoCenter?.register(message: "Cours supprimé") {
            TimetableSync.apply(store: timetables, modules: moduleStore, context: ctx) { (t: inout SchoolTimetable) in
                t.courses.append(course)
            }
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

/// Reporte dans le planning les changements de la semaine type, quand des cours y ont déjà été mis.
@MainActor
enum TimetableSync {
    static func apply(store: SchoolTimetableStore, modules: ModuleStore, context: ModelContext,
                      _ mutate: (inout SchoolTimetable) -> Void) {
        let before: [CourseOccurrence] = occurrences(store, modules: modules)
        store.update(mutate)
        let after: [CourseOccurrence] = occurrences(store, modules: modules)
        let now: Date = Date()
        let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        if !all.contains(where: { $0.sourceRaw == "timetable" && $0.end > now }) { return }
        let diff = SchoolTimetableRules.changes(before: before, after: after, now: now)
        var kept: [PlannedShift] = []
        for shift in all {
            let gone: Bool = shift.sourceRaw == "timetable"
                && diff.removed.contains { $0.start == shift.start && $0.end == shift.end && $0.subject == shift.note }
            if gone { context.delete(shift) } else { kept.append(shift) }
        }
        for o in diff.added where !kept.contains(where: { $0.start == o.start && $0.end == o.end }) {
            context.insert(PlannedShift(start: o.start, end: o.end, activity: .education,
                                        placeUID: o.placeUID, source: "timetable", note: o.subject))
        }
        context.saveOrReport()
    }

    private static func occurrences(_ store: SchoolTimetableStore, modules: ModuleStore) -> [CourseOccurrence] {
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let active: Set<String> = ecoleActiveIDs(modules)
        let calendar: Calendar = Calendar.current
        return SchoolTimetableRules.occurrences(
            store.timetable, from: Date(), days: 14,
            isOff: EcoleClasses.offTest(snapshot: snapshot, active: active, calendar: calendar),
            calendar: calendar)
    }
}

struct CourseDraft: Identifiable {
    let id: UUID = UUID()
    let course: SchoolCourse
    let isNew: Bool
}

/// Saisie d'un cours de la semaine type : nouveau, copie ou modification.
struct SchoolCourseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Place.name) private var places: [Place]

    private let isNew: Bool
    private let onSave: (SchoolCourse) -> Void

    @State private var courseID: UUID
    @State private var subject: String
    @State private var weekday: Int
    @State private var start: Date
    @State private var end: Date
    @State private var week: String
    @State private var placeUID: UUID?
    @State private var room: String
    @State private var added: String? = nil

    init(draft: CourseDraft, onSave: @escaping (SchoolCourse) -> Void) {
        self.isNew = draft.isNew
        self.onSave = onSave
        let c: SchoolCourse = draft.course
        _courseID = State(initialValue: c.id)
        _subject = State(initialValue: c.subject)
        _weekday = State(initialValue: c.weekday)
        _start = State(initialValue: SchoolCourseSheet.date(c.startMinutes))
        _end = State(initialValue: SchoolCourseSheet.date(c.endMinutes))
        _week = State(initialValue: c.week)
        _placeUID = State(initialValue: c.placeUID)
        _room = State(initialValue: c.room ?? "")
    }

    private static func date(_ minutes: Int) -> Date {
        return Calendar.current.date(bySettingHour: min(23, minutes / 60), minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private func minutes(_ date: Date) -> Int {
        let c: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private var isValid: Bool {
        return SchoolTimetableRules.isValid(subject: subject, startMinutes: minutes(start), endMinutes: minutes(end))
    }

    private var courses: [SchoolCourse] { return SchoolTimetableStore.shared.timetable.courses }

    /// Salles déjà saisies, celles de la matière d'abord.
    private var rooms: [String] {
        let last: [SchoolCourse] = courses.reversed()
        return (last.filter { FieldHints.isSame($0.subject, subject) } + last).compactMap { $0.room }
    }

    /// Changer le début garde la durée.
    private var startBinding: Binding<Date> {
        return Binding<Date>(get: { start }, set: { (value: Date) in
            end = end.addingTimeInterval(value.timeIntervalSince(start))
            start = value
        })
    }

    /// Pour un nouveau cours, changer de jour le place à la suite des cours de ce jour.
    private var dayBinding: Binding<Int> {
        return Binding<Int>(get: { weekday }, set: { (value: Int) in
            weekday = value
            let taken: Bool = courses.contains { $0.weekday == value && $0.startMinutes < minutes(end) && $0.endMinutes > minutes(start) }
            if isNew && taken {
                let slot = SchoolTimetableRules.suggestedSlot(courses, weekday: value)
                start = SchoolCourseSheet.date(slot.start)
                end = SchoolCourseSheet.date(slot.end)
            }
        })
    }

    var body: some View {
        ToolSheet(isNew ? "Nouveau cours" : "Modifier le cours", close: added == nil ? "Annuler" : "Terminé") {
            PLTTextField("Matière", text: $subject)
                .textFieldStyle(.plt)
            PLTHints(text: $subject, known: courses.reversed().map { $0.subject }, pick: { (name: String) in pick(name) })
            PLTTextField("Salle", text: $room)
                .textFieldStyle(.plt)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            PLTHints(text: $room, known: rooms)
            fields
            if minutes(end) <= minutes(start) {
                ToolNote("La fin doit être après le début.")
            }
            Button("Enregistrer") {
                commit()
                dismiss()
            }
            .buttonStyle(.pltPrimary)
            .disabled(!isValid)
            if isNew {
                Button("Enregistrer et ajouter le suivant") { commitAndContinue() }
                    .buttonStyle(.pltSecondary)
                    .disabled(!isValid)
            }
            if let added = added { ToolNote(added) }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { fillPlace() }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTCard {
                PLTPickerRow("Jour", selection: dayBinding) {
                    Text("Lundi").tag(1)
                    Text("Mardi").tag(2)
                    Text("Mercredi").tag(3)
                    Text("Jeudi").tag(4)
                    Text("Vendredi").tag(5)
                    Text("Samedi").tag(6)
                    Text("Dimanche").tag(7)
                }
                DatePicker("Début", selection: startBinding, displayedComponents: [.hourAndMinute])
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
                ForEach(SchoolTimetableRules.courseWeeks(SchoolTimetableStore.shared.timetable, current: week), id: \.self) { (name: String) in
                    Text(name).tag(name)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func pick(_ name: String) {
        subject = name
        guard let last = courses.last(where: { $0.subject == name }) else { return }
        if let known = last.placeUID { placeUID = known }
        if room.isEmpty { room = last.room ?? "" }
    }

    /// Lieu déjà connu : celui du dernier cours, sinon le seul lieu de cours.
    private func fillPlace() {
        guard isNew, placeUID == nil else { return }
        if let known = courses.last?.placeUID {
            placeUID = known
            return
        }
        let schools: [Place] = places.filter { $0.type == .cours }
        if schools.count == 1 { placeUID = schools.first?.uid }
    }

    private func commit() {
        let clean: String = room.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(SchoolCourse(id: courseID, subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                            weekday: weekday, startMinutes: minutes(start), endMinutes: minutes(end),
                            week: week, placeUID: placeUID, room: clean.isEmpty ? nil : clean))
    }

    private func commitAndContinue() {
        commit()
        added = "\(subject) ajouté."
        let length: TimeInterval = end.timeIntervalSince(start)
        start = end
        end = end.addingTimeInterval(length)
        subject = ""
        room = ""
        courseID = UUID()
    }
}
