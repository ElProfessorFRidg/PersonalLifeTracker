import SwiftUI
import SwiftData

/// Module grades : une note tapée, la moyenne se recalcule, et chaque matière dit ce qu'il faut au prochain contrôle.
struct GradesView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in GradesBody(facts: facts) }
    }
}

private struct GradesBody: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts

    @State private var data: GradesData = GradesData.load()
    @State private var classes: [ClassSlot] = []
    @State private var homework: [Homework] = []
    @State private var line: String = ""
    @State private var subject: String? = nil
    @State private var weight: Int? = nil
    @State private var opened: String? = nil
    @FocusState private var isTyping: Bool

    private static let weights: [Int] = [50, 100, 150, 200, 300, 400, 500]

    var body: some View {
        let items: [Grade] = Grades.current(data)
        let average: Double? = Grades.overall(items, weights: data.weights)
        PLTHeroScreen(title: "Mes moyennes", tone: .study) {
            GradeBoard(average: average, path: Grades.overallPath(items, weights: data.weights),
                       note: items.last.map { Grades.comment($0) } ?? "Ta première note ?")
            if let change = Grades.change(items, weights: data.weights) {
                PLTHeroCaption(Grades.changeText(change))
                    .contentTransition(.numericText())
                    .padding(.top, Theme.Spacing.xs)
            }
        } content: {
            entry
            if !items.isEmpty {
                PLTListGroup {
                    let list: [Grades.Subject] = Grades.subjects(items)
                    ForEach(list) { (one: Grades.Subject) in row(one, isLast: one.id == list.last?.id) }
                }
            }
            if !data.items.isEmpty { terms }
        }
        .onAppear {
            classes = ClassDayReader.classes(facts: facts, from: Date(), days: Homeworks.horizonDays, calendar: Calendar.current)
            data = GradesData.load()
            homework = Homeworks.open(HomeworkData.load())
        }
        .onChange(of: data) { (_: GradesData, value: GradesData) in value.save() }
        .sheet(isPresented: Binding<Bool>(get: { opened != nil }, set: { if !$0 { opened = nil } })) {
            if let name = opened { GradeSubjectSheet(name: name, data: $data) }
        }
        .sensoryFeedback(.success, trigger: data.items.count) { (old: Int, new: Int) in new > old }
    }

    // MARK: Ajouter

    private var subjects: [String] {
        var names: [String] = Grades.subjects(data.items).map { $0.name }
        for name in Homeworks.subjects(classes: classes, items: HomeworkData.load().items) where !names.contains(name) { names.append(name) }
        return names
    }

    private var entry: some View {
        let own: [String] = subjects
        let reading: Grades.Reading? = Grades.read(line, subjects: own + QuickWish.usualSubjects)
        let name: String? = subject ?? reading?.subject
        let many: [Grades.Reading]? = Grades.readMany(line, subjects: own + QuickWish.usualSubjects)
        let canAdd: Bool = many != nil || reading != nil && name != nil
        return PLTCard {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("14 en maths", text: $line)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { add(reading, name, many) }
                    .accessibilityLabel("Nouvelle note")
                Button { add(reading, name, many) } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(!canAdd)
                .opacity(canAdd ? 1 : 0.4)
                .accessibilityLabel(many == nil ? "Ajouter la note" : "Ajouter les notes")
            }
            if let many = many {
                DOFlowLayout {
                    ForEach(Array(many.enumerated()), id: \.offset) { (_: Int, one: Grades.Reading) in
                        choice("\(Grades.text(grade(one, one.subject ?? ""))) en \(one.subject ?? "")", "checkmark", isKnown: true)
                    }
                }
                .transition(.opacity)
            } else if let reading = reading {
                DOFlowLayout {
                    Menu {
                        ForEach((own + QuickWish.usualSubjects.filter { !own.contains($0) }).prefix(30), id: \.self) { (one: String) in Button(one) { subject = one } }
                    } label: { choice(name ?? "Matière", "book.closed.fill", isKnown: name != nil) }
                    Menu {
                        ForEach(GradesBody.weights, id: \.self) { (one: Int) in Button("Coef \(Grades.text(Double(one) / 100))") { weight = one } }
                    } label: { choice("Coef \(Grades.text(Double(weight ?? reading.weight) / 100))", "scalemass.fill", isKnown: true) }
                }
                .buttonStyle(.pltTap)
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.2), value: reading == nil)
        .animation(.snappy(duration: 0.2), value: name)
        .animation(.snappy(duration: 0.2), value: many?.count)
    }

    private func choice(_ title: String, _ symbol: String, isKnown: Bool) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: symbol).font(.caption.weight(.bold)).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).contentTransition(.interpolate)
        }
        .foregroundStyle(isKnown ? palette.textPrimary : palette.textSecondary)
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: 44)
        .background(palette.fill, in: Capsule())
        .contentShape(Capsule())
    }

    private func grade(_ reading: Grades.Reading, _ name: String) -> Grade {
        return Grade(subject: name, value: reading.value, outOf: reading.outOf, weight: weight ?? reading.weight, date: Date(), term: data.term)
    }

    private func add(_ reading: Grades.Reading?, _ name: String?, _ many: [Grades.Reading]?) {
        var grades: [Grade] = []
        if let many = many {
            grades = many.map { grade($0, $0.subject ?? "") }
        } else if let reading = reading, let name = name {
            grades = [grade(reading, name)]
        }
        if grades.isEmpty { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { data.items += grades }
        line = ""
        subject = nil
        weight = nil
    }

    // MARK: Matières

    private func row(_ one: Grades.Subject, isLast: Bool) -> some View {
        let target: Int = data.targets[one.name] ?? Grades.usualTarget(one.average)
        let when: String? = Grades.nextTest(one.name, homework: homework, now: Date(), calendar: Calendar.current).flatMap { Grades.shortDay($0.due, now: Date(), calendar: Calendar.current) }
        return Button { opened = one.name } label: {
            HStack(spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(one.name).font(.body.weight(.semibold)).foregroundStyle(palette.textPrimary)
                    Text(Grades.needText(Grades.need(one.items, target: target), target: target, isShort: true, when: when))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Theme.Spacing.s)
                if one.items.count > 1 {
                    GradeSpark(values: Grades.path(one.items))
                        .stroke(palette.study, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 44, height: 22)
                        .accessibilityHidden(true)
                }
                Text(Grades.text(one.average))
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(palette.textSecondary).accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltRow)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
    }

    // MARK: Trimestres

    private var terms: some View {
        let last: Int = max(data.term, data.items.map { $0.term }.max() ?? 1)
        return DOFlowLayout {
            ForEach(1...last, id: \.self) { (term: Int) in
                DOPill(title: "\(data.termName) \(term)", isOn: data.term == term) { withAnimation(.snappy) { data.term = term } }
            }
            if data.items.contains(where: { $0.term == last }) {
                DOPill(title: "\(data.termName) \(last + 1)", isOn: false) {
                    let before: Int = data.term
                    withAnimation(.snappy) { data.term = last + 1 }
                    undoCenter?.register(message: "\(data.termName) \(last + 1)") { $data.undo { $0.term = before } }
                }
            }
            DOPill(title: data.isSemester ? "Passer en trimestres" : "Passer en semestres") { withAnimation(.snappy) { data.isSemester.toggle() } }
        }
    }
}

/// La moyenne de la matière, note après note.
private struct GradeSpark: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        guard values.count > 1, let low = values.min(), let high = values.max() else { return path }
        let span: Double = max(2, high - low)
        let middle: Double = (high + low) / 2
        path.addLines(values.indices.map { (index: Int) -> CGPoint in
            let x: CGFloat = rect.minX + rect.width * CGFloat(index) / CGFloat(values.count - 1)
            return CGPoint(x: x, y: rect.midY - rect.height * CGFloat((values[index] - middle) / span))
        })
        return path
    }
}

/// Une matière : ses notes, la moyenne visée, son coefficient.
private struct GradeSubjectSheet: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let name: String
    @Binding var data: GradesData
    @State private var edited: Grade? = nil
    @State private var typed: String = ""

    private static let day: DateFormatter = Formatting.formatter("d MMMM", calendar: Calendar.current)

    var body: some View {
        let items: [Grade] = Grades.current(data).filter { $0.subject == name }
        let average: Double = Grades.average(items) ?? 0
        let target: Int = data.targets[name] ?? Grades.usualTarget(average)
        let need: Grades.Need = Grades.need(items, target: target)
        return NavigationStack {
            PLTScreen(title: name) {
                PLTCard {
                    PLTStepperRow("Moyenne visée", valueText: Grades.text(Double(target) / 100),
                                  value: Binding<Int>(get: { target }, set: { (new: Int) in withAnimation(.snappy) { data.targets[name] = new } }), in: 500...2000, step: 50, isKnown: data.targets[name] == nil)
                    Text(DonneesText.capitalized(Grades.needText(need, target: target)))
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                PLTListGroup {
                    ForEach(items.reversed()) { (item: Grade) in row(item, isLast: item.id == items.first?.id) }
                }
                PLTCard {
                    PLTStepperRow("Coef dans la moyenne générale", valueText: "\(data.weights[name] ?? 1)",
                                  value: Binding<Int>(get: { data.weights[name] ?? 1 }, set: { (new: Int) in data.weights[name] = new }), in: 0...20, isKnown: data.weights[name] == nil)
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .alert("Note", isPresented: Binding<Bool>(get: { edited != nil }, set: { (isOn: Bool) in if !isOn { edited = nil } })) {
                TextField("14/20", text: $typed).keyboardType(.numbersAndPunctuation)
                Button("Enregistrer") { save() }
                Button("Supprimer", role: .destructive) { if let item = edited { remove(item) } }
                Button("Annuler", role: .cancel) {}
            }
            .onChange(of: items.isEmpty) { (_: Bool, isEmpty: Bool) in if isEmpty { dismiss() } }
        }
    }

    private func row(_ item: Grade, isLast: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(DonneesText.ordinal(GradeSubjectSheet.day.string(from: item.date))).font(.body).foregroundStyle(palette.textPrimary)
                if item.weight != 100 { Text("Coef \(Grades.text(Double(item.weight) / 100))").font(.subheadline).foregroundStyle(palette.textSecondary) }
            }
            Spacer(minLength: Theme.Spacing.s)
            Text(Grades.text(item)).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(palette.textPrimary)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minHeight: 52)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .contentShape(Rectangle())
        .onTapGesture { edit(item) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(item) }])
    }

    private func edit(_ item: Grade) {
        typed = Grades.text(item)
        edited = item
    }

    /// Une saisie illisible laisse la note d'avant. Le coefficient ne bouge pas.
    private func save() {
        guard let item = edited, let read = Grades.read(typed, subjects: [name]), let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) {
            data.items[index].value = read.value
            data.items[index].outOf = read.outOf
        }
    }

    private func remove(_ item: Grade) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.snappy) { _ = data.items.remove(at: index) }
        undoCenter?.register(message: "Note supprimée") {
            $data.undo { $0.items.insert(item, at: min(index, $0.items.count)) }
        }
    }
}
