import SwiftUI
import SwiftData

/// Module job_hunt : où en sont tes candidatures, qui relancer, et l'entretien à ne pas rater.
struct CTJobHuntView: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.modelContext) private var context
    @State private var data: JobHuntData = JobHuntData.load()
    @State private var name: String = ""
    @State private var edited: JobHuntData.Application?
    @FocusState private var isTyping: Bool

    var body: some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let list: [JobHuntData.Application] = JobHunt.ordered(data, now: now, calendar: calendar)
        return PLTHeroScreen(title: "Mes candidatures") {
            hero(list, now: now, calendar: calendar)
        } content: {
            adder
            if !list.isEmpty {
                PLTListGroup {
                    ForEach(list) { (one: JobHuntData.Application) in
                        row(one, now: now, calendar: calendar, isLast: one.id == list.last?.id)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            if list.contains(where: { $0.state == .yes }) { nextSteps }
        }
        .onChange(of: data) { (_: JobHuntData, value: JobHuntData) in
            value.save()
            plan(value)
            Task { await ModuleReminderSync.jobHunt() }
        }
        .sheet(item: $edited) { (one: JobHuntData.Application) in
            JobHuntSheet(application: one) { (changed: JobHuntData.Application) in change(changed.id) { $0 = changed } }
        }
        .sensoryFeedback(.selection, trigger: data)
    }

    // MARK: - La piste

    @ViewBuilder
    private func hero(_ list: [JobHuntData.Application], now: Date, calendar: Calendar) -> some View {
        let waiting: Int = list.filter { JobHunt.isWaiting($0) }.count
        let due: Int = list.filter { JobHunt.isDue($0, now: now, calendar: calendar) }.count
        JobRunway(planes: list.filter { $0.state != .no }.map { JobRunway.Plane(id: $0.id, progress: JobHunt.progress($0, now: now, calendar: calendar),
                                                                              isDue: JobHunt.isDue($0, now: now, calendar: calendar)) })
        if waiting > 0 {
            PLTHeroFigure("\(waiting)", suffix: "en attente")
            if due > 0 { PLTHeroCaption("\(due) à relancer") }
        } else if list.contains(where: { $0.state == .yes }) {
            ToolHeadline("C'est oui")
        } else {
            ToolHeadline("Où as-tu postulé ?")
        }
    }

    private var adder: some View {
        HStack(spacing: Theme.Spacing.s) {
            PLTTextField("Boulangerie Martin", text: $name)
                .textFieldStyle(.plt)
                .focused($isTyping)
                .submitLabel(.done)
                .onSubmit(add)
                .accessibilityLabel("Nouvelle candidature")
            Button(action: add) {
                Image(systemName: "paperplane.fill")
                    .font(.headline)
                    .foregroundStyle(palette.accentOn)
                    .frame(width: 48, height: 48)
                    .background(palette.accent, in: Circle())
            }
            .buttonStyle(.pltTap)
            .disabled(trimmed.isEmpty)
            .opacity(trimmed.isEmpty ? 0.4 : 1)
            .accessibilityLabel("Ajouter la candidature")
        }
    }

    // MARK: - Une candidature

    private func row(_ one: JobHuntData.Application, now: Date, calendar: Calendar, isLast: Bool) -> some View {
        let isDue: Bool = JobHunt.isDue(one, now: now, calendar: calendar)
        return HStack(spacing: Theme.Spacing.s) {
            Button { edited = one } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(one.name).font(.body.weight(.medium)).foregroundStyle(one.state == .no ? palette.textSecondary : palette.textPrimary)
                    Text(JobHunt.status(one, now: now, calendar: calendar))
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Modifier")
            Menu {
                if one.state == .sent {
                    ShareLink("Écrire la relance", item: JobHunt.message(one, calendar: calendar))
                    if one.followedUp == nil { Button("Relancée") { change(one.id) { $0.followedUp = Date() } } }
                    Divider()
                }
                Button("Entretien") { edited = CTJobHuntView.withInterview(one, now: now, calendar: calendar) }
                Button("C'est oui") { accept(one) }
                Button("Refus") { change(one.id) { $0.state = .no } }
                Divider()
                Button("Supprimer", role: .destructive) { remove(one) }
            } label: {
                Text(isDue ? "Relancer" : one.state.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint(one, isDue: isDue))
                    .padding(.horizontal, Theme.Spacing.m)
                    .frame(minHeight: 44)
                    .background(palette.fill, in: Capsule())
            }
            .accessibilityLabel("\(one.name), \(isDue ? "à relancer" : one.state.title)")
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(one) }])
    }

    private func tint(_ one: JobHuntData.Application, isDue: Bool) -> Color {
        if isDue { return palette.warning }
        switch one.state {
        case .yes: return palette.success
        case .interview: return palette.work
        case .sent, .no: return palette.textSecondary
        }
    }

    /// Le contrat arrive : le comparer, le lire, puis l'enregistrer.
    private var nextSteps: some View {
        PLTListGroup {
            NavigationLink {
                ModuleScreenHost(moduleID: "job_duel").modifier(ToolOpening(id: "job_duel"))
            } label: {
                PLTRow(symbol: "arrow.triangle.branch", title: "Comparer avec mon job", showsChevron: true)
            }
            .buttonStyle(.pltRow)
            NavigationLink {
                ModuleScreenHost(moduleID: "contract_check").modifier(ToolOpening(id: "contract_check"))
            } label: {
                PLTRow(symbol: "signature", title: "Avant de signer", showsChevron: true)
            }
            .buttonStyle(.pltRow)
            NavigationLink {
                EmploiView()
            } label: {
                PLTRow(symbol: "briefcase.fill", title: "Ajouter mon contrat", showsChevron: true, showsSeparator: false)
            }
            .buttonStyle(.pltRow)
        }
        .transition(.opacity)
    }

    // MARK: - Actions

    /// Le planning suit : un entretien déplacé, refusé ou supprimé y change aussi.
    private func plan(_ data: JobHuntData) {
        let now: Date = Date()
        let source: String = JobHunt.shiftSource
        var wanted: Set<JobHunt.Slot> = JobHunt.slots(data, now: now)
        let known: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.sourceRaw == source && $0.start > now }))) ?? []
        var hasChanged: Bool = false
        for shift in known where wanted.remove(JobHunt.Slot(start: shift.start, note: shift.note)) == nil {
            context.delete(shift)
            hasChanged = true
        }
        for slot in wanted {
            context.insert(PlannedShift(start: slot.start, end: slot.start.addingTimeInterval(3600), activity: .personal, source: source, note: slot.note))
            hasChanged = true
        }
        if hasChanged { context.saveOrReport() }
    }

    private var trimmed: String { return name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        if trimmed.isEmpty { return }
        ModulePermissions.use("job_hunt")
        let one: JobHuntData.Application = JobHuntData.Application(name: trimmed, sent: Date())
        withAnimation(.snappy) { data.applications.append(one) }
        name = ""
        // Le champ reste ouvert : on postule rarement à un seul endroit.
        isTyping = true
    }

    /// Le oui avance l'avion jusqu'au bout, et ça se fête.
    private func accept(_ one: JobHuntData.Application) {
        withAnimation(.smooth(duration: 0.9)) { edit(one.id) { $0.state = .yes } }
        NotificationCenter.default.post(name: .pltRain, object: nil)
    }

    private func change(_ id: String, _ edit: (inout JobHuntData.Application) -> Void) {
        withAnimation(.smooth(duration: 0.6)) { self.edit(id, edit) }
    }

    private func edit(_ id: String, _ edit: (inout JobHuntData.Application) -> Void) {
        guard let index = data.applications.firstIndex(where: { $0.id == id }) else { return }
        edit(&data.applications[index])
    }

    private func remove(_ one: JobHuntData.Application) {
        guard let index = data.applications.firstIndex(where: { $0.id == one.id }) else { return }
        withAnimation(.snappy) { _ = data.applications.remove(at: index) }
        undoCenter?.register(message: "Candidature supprimée") {
            $data.undo { $0.applications.insert(one, at: min(index, $0.applications.count)) }
        }
    }

    /// Demain à 14 h proposé quand aucune date n'est connue.
    static func withInterview(_ one: JobHuntData.Application, now: Date, calendar: Calendar) -> JobHuntData.Application {
        var next: JobHuntData.Application = one
        next.state = .interview
        if next.interview == nil {
            let day: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            next.interview = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: day)
        }
        return next
    }
}

/// La candidature en détail : son nom, sa date, son entretien.
private struct JobHuntSheet: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var draft: JobHuntData.Application
    let onSave: (JobHuntData.Application) -> Void

    init(application: JobHuntData.Application, onSave: @escaping (JobHuntData.Application) -> Void) {
        _draft = State(initialValue: application)
        self.onSave = onSave
    }

    private var hasInterview: Binding<Bool> {
        return Binding<Bool>(get: { return draft.state == .interview }, set: { (isOn: Bool) in
            withAnimation(.snappy) {
                if isOn { draft = CTJobHuntView.withInterview(draft, now: Date(), calendar: Calendar.current) } else { draft.state = .sent }
            }
        })
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Candidature") {
                PLTCard {
                    PLTTextField("Entreprise", text: $draft.name).textFieldStyle(.plt)
                    DatePicker("Envoyée le", selection: $draft.sent, in: ...Date(), displayedComponents: .date).frame(minHeight: 44)
                    if draft.state == .sent || draft.state == .interview {
                        Toggle("Entretien", isOn: hasInterview).frame(minHeight: 44)
                    }
                    if draft.state == .interview {
                        DatePicker("Quand", selection: Binding<Date>(get: { return draft.interview ?? Date() }, set: { draft.interview = $0 }))
                            .frame(minHeight: 44)
                        FactsReader { (facts: AppFacts) in clash(facts) }
                    }
                }
                Button("Enregistrer") {
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func clash(_ facts: AppFacts) -> some View {
        if let date = draft.interview, let shift = JobHunt.conflict(date, facts: facts) {
            Label("\(shift.activity.title) de \(Formatting.clock(shift.start, calendar: Calendar.current)) à \(Formatting.clock(shift.end, calendar: Calendar.current))",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.warning)
        }
    }
}

/// La piste : chaque candidature est un avion en papier qui avance vers le drapeau.
private struct JobRunway: View {
    struct Plane: Identifiable, Equatable {
        let id: String
        let progress: Double
        let isDue: Bool
    }

    @Environment(\.palette) private var palette
    let planes: [Plane]

    var body: some View {
        PLTGrow { (growth: Double) in
            GeometryReader { (proxy: GeometryProxy) in
                ZStack {
                    JobArc().stroke(palette.textTertiary.opacity(0.6), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 9]))
                    JobArc(flown: (planes.map { $0.progress }.max() ?? 0) * growth)
                        .stroke(palette.work, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    Image(systemName: "flag.checkered")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .position(JobArc.point(1, in: proxy.size))
                        .offset(x: 6, y: -16)
                    ForEach(Array(planes.enumerated()), id: \.element.id) { (index: Int, plane: Plane) in
                        JobPlane(progress: plane.progress * growth, lift: Double(index % 3) * 13, tint: plane.isDue ? palette.warning : palette.work, size: proxy.size)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
        .frame(height: 120)
        .accessibilityHidden(true)
    }
}

private struct JobPlane: View, Animatable {
    var progress: Double
    /// Deux avions au même point volent l'un au-dessus de l'autre.
    let lift: Double
    let tint: Color
    let size: CGSize

    var animatableData: Double {
        get { return progress }
        set { progress = newValue }
    }

    var body: some View {
        // Le dessin d'Apple pointe à 45° vers le haut.
        Image(systemName: "paperplane.fill")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(tint)
            .rotationEffect(.radians(JobArc.angle(progress, in: size) + .pi / 4))
            .position(JobArc.point(progress, in: size))
            .offset(y: -13 - lift)
    }
}

/// Un décollage : presque plat au départ, raide à la fin.
private struct JobArc: Shape {
    /// Part de la courbe dessinée, de 0 à 1.
    var flown: Double = 1

    var animatableData: Double {
        get { return flown }
        set { flown = newValue }
    }

    private static func ends(_ size: CGSize) -> (start: CGPoint, bend: CGPoint, end: CGPoint) {
        return (CGPoint(x: 14, y: size.height - 8), CGPoint(x: size.width * 0.62, y: size.height - 8), CGPoint(x: size.width - 30, y: 34))
    }

    static func point(_ t: Double, in size: CGSize) -> CGPoint {
        let e: (start: CGPoint, bend: CGPoint, end: CGPoint) = ends(size)
        let first: CGFloat = CGFloat((1 - t) * (1 - t))
        let second: CGFloat = CGFloat(2 * (1 - t) * t)
        let third: CGFloat = CGFloat(t * t)
        let x: CGFloat = first * e.start.x + second * e.bend.x + third * e.end.x
        let y: CGFloat = first * e.start.y + second * e.bend.y + third * e.end.y
        return CGPoint(x: x, y: y)
    }

    static func angle(_ t: Double, in size: CGSize) -> Double {
        let e: (start: CGPoint, bend: CGPoint, end: CGPoint) = ends(size)
        let first: CGFloat = CGFloat(1 - t)
        let second: CGFloat = CGFloat(t)
        let dx: CGFloat = first * (e.bend.x - e.start.x) + second * (e.end.x - e.bend.x)
        let dy: CGFloat = first * (e.bend.y - e.start.y) + second * (e.end.y - e.bend.y)
        return atan2(Double(dy), Double(dx))
    }

    func path(in rect: CGRect) -> Path {
        let e: (start: CGPoint, bend: CGPoint, end: CGPoint) = JobArc.ends(rect.size)
        return Path { (path: inout Path) in
            path.move(to: e.start)
            let part: CGFloat = CGFloat(flown)
            let control: CGPoint = CGPoint(x: e.start.x + (e.bend.x - e.start.x) * part, y: e.start.y + (e.bend.y - e.start.y) * part)
            path.addQuadCurve(to: JobArc.point(flown, in: rect.size), control: control)
        }
    }
}
