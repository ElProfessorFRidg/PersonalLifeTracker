import PhotosUI
import SwiftData
import SwiftUI

/// Emploi du temps depuis une photo ou une capture : on choisit, on vérifie, on ajoute.
struct TimetablePhotoView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]

    private let store: SchoolTimetableStore = SchoolTimetableStore.shared
    /// Images déjà choisies ailleurs (partage, import de planning).
    var received: [UIImage] = []

    @State private var picked: [PhotosPickerItem] = []
    @State private var found: [TimetablePhotoCourse] = []
    @State private var ignored: Set<UUID> = []
    @State private var editing: CourseDraft? = nil
    @State private var showsFiles: Bool = false
    @State private var showsScanner: Bool = false
    @State private var isReading: Bool = false
    @State private var hasFailed: Bool = false
    @State private var hasStarted: Bool = false

    private static let dayNames: [String] = ["Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi", "Dimanche"]

    private var kept: [SchoolCourse] { return found.map { $0.course }.filter { !ignored.contains($0.id) } }

    var body: some View {
        PLTHeroScreen(title: "Emploi du temps en photo") {
            hero
        } content: {
            if found.isEmpty {
                if !isReading { sources }
            } else {
                ForEach(Array(Set(found.map { $0.course.weekday })).sorted(), id: \.self) { (day: Int) in
                    daySection(day)
                }
                photoPicker("Ajouter une photo").buttonStyle(.pltText)
            }
        } bar: {
            if !found.isEmpty {
                Button(kept.count > 1 ? "Ajouter les \(kept.count) cours" : "Ajouter le cours") { add() }
                    .buttonStyle(.pltPrimary)
                    .disabled(kept.isEmpty || isReading)
            } else if !isReading {
                photoPicker("Choisir une photo").buttonStyle(.pltPrimary)
            }
        }
        .sheet(item: $editing) { (draft: CourseDraft) in
            SchoolCourseSheet(draft: draft) { (course: SchoolCourse) in replace(course) }
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.image, .pdf]) { (result: Result<URL, Error>) in
            guard case .success(let url) = result else { return }
            let isScoped: Bool = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let images: [UIImage] = (try? Data(contentsOf: url)).map { PlanningImportQueue.images(from: $0) } ?? []
            load { images }
        }
        .fullScreenCover(isPresented: $showsScanner) {
            DocumentScannerView { (pages: [UIImage]) in
                showsScanner = false
                load { pages }
            } onCancel: {
                showsScanner = false
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { (_: [PhotosPickerItem], items: [PhotosPickerItem]) in
            if items.isEmpty { return }
            picked = []
            load {
                var images: [UIImage] = []
                for item in items {
                    if let image = await PlanningImportSource.photo(item).load() { images.append(image) }
                }
                return images
            }
        }
        .onAppear {
            if hasStarted || received.isEmpty { return }
            hasStarted = true
            load { received }
        }
    }

    @ViewBuilder
    private var hero: some View {
        if isReading {
            ToolHeadline("Lecture en cours")
            ProgressView().frame(minHeight: 44)
        } else if found.isEmpty {
            ToolHeadline(hasFailed ? "Aucun cours lu" : "Pronote, EcoleDirecte ou papier")
            if hasFailed { PLTHeroCaption("Il faut voir les jours et les heures.") }
        } else {
            let unsure: Int = found.filter { !$0.isSure && !ignored.contains($0.id) }.count
            PLTHeroFigure("\(kept.count)", suffix: kept.count > 1 ? "cours lus" : "cours lu")
            if unsure > 0 { PLTHeroCaption(DonneesText.plural(unsure, "horaire à vérifier", "horaires à vérifier")) }
        }
    }

    private var canScan: Bool {
        let purpose: String = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String ?? ""
        return DocumentScannerView.isAvailable && !purpose.isEmpty
    }

    private var sources: some View {
        PLTListGroup {
            if canScan {
                PLTRow(symbol: "doc.viewfinder", title: "Scanner la feuille", showsChevron: true) { showsScanner = true }
            }
            PLTRow(symbol: "folder", title: "Choisir dans Fichiers", showsChevron: true, showsSeparator: false) { showsFiles = true }
        }
    }

    private func photoPicker(_ title: String) -> some View {
        PhotosPicker(selection: $picked, maxSelectionCount: 4, matching: .images) {
            Label(title, systemImage: "photo")
        }
        .disabled(isReading)
    }

    private func daySection(_ day: Int) -> some View {
        let list: [TimetablePhotoCourse] = found.filter { $0.course.weekday == day }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: TimetablePhotoView.dayNames[max(0, min(6, day - 1))])
            PLTListGroup {
                ForEach(list) { (item: TimetablePhotoCourse) in
                    row(item, isLast: item.id == list.last?.id)
                }
            }
        }
    }

    private func row(_ item: TimetablePhotoCourse, isLast: Bool) -> some View {
        let c: SchoolCourse = item.course
        let isOn: Bool = !ignored.contains(c.id)
        let week: String = c.week == "all" ? "" : ", semaine \(c.week)"
        let hours: String = "\(Formatting.clock(minutesFromMidnight: c.startMinutes)) à \(Formatting.clock(minutesFromMidnight: c.endMinutes))\(c.room.map { ", " + $0 } ?? "")\(week)"
        return HStack(spacing: 0) {
            Button {
                if isOn { ignored.insert(c.id) } else { ignored.remove(c.id) }
            } label: {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? palette.textPrimary : palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Garder \(c.subject), \(hours)")
            .accessibilityAddTraits(isOn ? .isSelected : [])
            PLTRow(title: c.subject, subtitle: item.isSure ? hours : hours + ", à vérifier", showsChevron: true,
                   showsSeparator: !isLast, action: { editing = CourseDraft(course: c, isNew: false) })
                .opacity(isOn ? 1 : 0.45)
        }
    }

    private func replace(_ course: SchoolCourse) {
        guard let index = found.firstIndex(where: { $0.course.id == course.id }) else { return }
        found[index] = TimetablePhotoCourse(course: course, isSure: true)
        ignored.remove(course.id)
    }

    private func load(_ source: @escaping @MainActor () async -> [UIImage]) {
        isReading = true
        hasFailed = false
        Task { @MainActor in
            let school: [Place] = places.filter { $0.type == .cours }
            for image in await source() {
                for item in await TimetablePhotoService.read(image) {
                    var next: TimetablePhotoCourse = item
                    // Un seul lieu de cours : c'est là. Deux semaines sur deux photos : chacune garde sa lettre.
                    next.course.placeUID = school.count == 1 ? school.first?.uid : nil
                    if !found.contains(where: { isSame($0.course, next.course) }) { found.append(next) }
                }
            }
            hasFailed = found.isEmpty
            isReading = false
        }
    }

    private func isSame(_ a: SchoolCourse, _ b: SchoolCourse) -> Bool {
        return a.weekday == b.weekday && a.startMinutes == b.startMinutes && a.endMinutes == b.endMinutes && a.subject == b.subject && a.week == b.week
    }

    private func add() {
        let new: [SchoolCourse] = kept.filter { (c: SchoolCourse) -> Bool in !store.timetable.courses.contains(where: { isSame($0, c) }) }
        let ids: Set<UUID> = Set(new.map { $0.id })
        modules.setEnabled("school_timetable", true)
        let all: [SchoolCourse] = kept
        TimetableSync.apply(store: store, modules: modules, context: context) { (t: inout SchoolTimetable) in
            // Cours déjà là sans salle : celle de la photo le complète.
            for i in t.courses.indices where t.courses[i].room == nil { t.courses[i].room = all.first { isSame($0, t.courses[i]) }?.room }
            t.courses += new
        }
        let timetables: SchoolTimetableStore = store
        let moduleStore: ModuleStore = modules
        let ctx: ModelContext = context
        if !new.isEmpty {
            undoCenter?.register(message: DonneesText.plural(new.count, "cours ajouté", "cours ajoutés")) {
                TimetableSync.apply(store: timetables, modules: moduleStore, context: ctx) { (t: inout SchoolTimetable) in
                    t.courses.removeAll { ids.contains($0.id) }
                }
            }
        }
        dismiss()
    }
}
