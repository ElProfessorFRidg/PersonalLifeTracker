import SwiftUI

/// Module bac_grade : tape tes notes, chaque case vide affiche celle qu'il te faut.
struct BacGradeView: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var grades: BacGrades
    /// Ce qui est tapé, même si ce n'est pas encore une note.
    @State private var texts: [String: String]
    @FocusState private var focus: String?

    init() {
        let loaded: BacGrades = BacRules.filled(BacGrades.load(), from: ExamModeStore().period())
        _grades = State(initialValue: loaded)
        _texts = State(initialValue: loaded.notes.mapValues { BacRules.text($0) })
    }

    var body: some View {
        let lines: [BacLine] = BacRules.lines(grades, track: grades.track ?? .general)
        let result: BacRules.Result = BacRules.result(lines, notes: grades.notes, target: grades.target)
        return PLTHeroScreen(title: "Ma note au bac") {
            gauge(result)
        } content: {
            DOFlowLayout {
                ForEach(BacRules.targets, id: \.self) { (target: Int) in
                    DOPill(title: "\(BacRules.targetTitle(target)) \(BacRules.text(target))", isOn: grades.target == target) {
                        withAnimation(.snappy) { grades.target = target }
                    }
                }
            }
            Picker("Voie", selection: Binding(get: { grades.track ?? .general }, set: { (track: BacGrades.Track) in grades.track = track })) {
                ForEach(BacGrades.Track.allCases, id: \.self) { (track: BacGrades.Track) in Text(track.title).tag(track) }
            }
            .pickerStyle(.segmented)
            ForEach(BacLine.Part.allCases, id: \.self) { (part: BacLine.Part) in
                section(part, lines: lines.filter { $0.part == part }, result: result)
            }
            HStack(spacing: Theme.Spacing.s) {
                DOPill(title: "Option, 1 an") { add(weight: 2) }
                DOPill(title: "Option, 2 ans") { add(weight: 4) }
            }
            if let url = URL(string: BacRules.sourceURL) {
                Link("Coefficients 2027, à vérifier", destination: url)
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) { keyboardBar(lines, result: result) }
        }
        .onChange(of: grades) { (_: BacGrades, value: BacGrades) in value.save() }
        .sensoryFeedback(.selection, trigger: grades.target)
        .sensoryFeedback(.success, trigger: result.isComplete || result.isSecured) { (_: Bool, reached: Bool) in reached }
    }

    // MARK: - Le compteur

    /// Plein : les points déjà acquis. Pâle : le chemin jusqu'à la mention visée.
    private func gauge(_ result: BacRules.Result) -> some View {
        let secured: Double = Double(result.secured) / 100
        let goal: Double = Double(grades.target) / 100
        return VStack(spacing: Theme.Spacing.xs) {
            PLTArcGauge(done: secured, planned: max(0, goal - secured), target: 20, tone: .study, summary: spoken(result)) {
                VStack(spacing: 0) {
                    PLTHeroFigure(centre(result))
                    PLTHeroCaption(caption(result))
                }
            }
            if let average = result.average, !result.isComplete {
                PLTHeroCaption("\(BacRules.text(average)) de moyenne pour l'instant")
            }
        }
        .pltAnimation(value: result)
    }

    private func centre(_ result: BacRules.Result) -> String {
        if result.isComplete { return BacRules.text(result.average ?? 0) }
        if result.isSecured { return "Assuré" }
        return BacRules.text(result.isOutOfReach ? (result.average ?? 0) : (result.needed ?? grades.target))
    }

    private func caption(_ result: BacRules.Result) -> String {
        if result.isComplete { return BacRules.mention(result.average ?? 0) }
        if result.isSecured { return BacRules.targetTitle(grades.target) }
        if result.isOutOfReach { return "\(BacRules.text(grades.target)) n'est plus possible" }
        return result.known == 0 ? "à viser partout" : "à avoir sur le reste"
    }

    private func spoken(_ result: BacRules.Result) -> String {
        return "\(BacRules.text(result.secured)) points acquis sur 20, \(result.known) notes sur \(result.count)"
    }

    // MARK: - Les notes

    @ViewBuilder
    private func section(_ part: BacLine.Part, lines: [BacLine], result: BacRules.Result) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: part.title)
                PLTListGroup {
                    ForEach(lines) { (line: BacLine) in
                        row(line, hint: hint(result), isLast: line.id == lines.last?.id)
                    }
                }
            }
        }
    }

    /// La note à viser, en grisé dans chaque case vide.
    private func hint(_ result: BacRules.Result) -> String {
        guard let needed = result.needed, !result.isOutOfReach else { return "20" }
        return BacRules.text(max(0, needed))
    }

    private func row(_ line: BacLine, hint: String, isLast: Bool) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                title(line)
                Text("Coef \(line.weight)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: Theme.Spacing.s)
            field(line, hint: hint)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .onTapGesture { focus = line.id }
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
    }

    private func field(_ line: BacLine, hint: String) -> some View {
        let typed: String = texts[line.id] ?? ""
        let isWrong: Bool = !typed.isEmpty && BacRules.note(typed) == nil
        return TextField(line.title, text: binding(line.id), prompt: Text(hint).foregroundStyle(palette.textTertiary))
            .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
            .foregroundStyle(isWrong ? palette.danger : palette.textPrimary)
            .multilineTextAlignment(.center)
            .keyboardType(.decimalPad)
            .focused($focus, equals: line.id)
            .frame(width: 84)
            .frame(minHeight: 44)
            .background(typed.isEmpty ? palette.fill : palette.studySoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isWrong ? palette.danger : (focus == line.id ? palette.study : .clear), lineWidth: 2)
            }
            .accessibilityLabel("\(line.title), \(part(line)), coefficient \(line.weight)")
    }

    private func part(_ line: BacLine) -> String { return line.part.title }

    /// Une spécialité se nomme et une option se retire dans le menu de son titre.
    @ViewBuilder
    private func title(_ line: BacLine) -> some View {
        if line.id.hasPrefix("specialty") {
            Menu {
                ForEach(BacRules.specialties, id: \.self) { (name: String) in
                    Button(name) { grades.names[line.id] = name }
                }
            } label: {
                menuTitle(line.title)
            }
        } else if line.part == .options {
            Menu {
                Button("Retirer", role: .destructive) { remove(line.id) }
            } label: {
                menuTitle(line.title)
            }
        } else {
            Text(line.title).font(.body.weight(.medium)).foregroundStyle(palette.textPrimary)
        }
    }

    private func menuTitle(_ text: String) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(text).font(.body.weight(.medium)).multilineTextAlignment(.leading)
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).foregroundStyle(palette.textSecondary)
        }
        .foregroundStyle(palette.textPrimary)
        .contentShape(Rectangle())
    }

    // MARK: - Clavier

    /// Le résultat reste sous les yeux pendant la saisie, et on passe d'une note à l'autre sans lâcher le clavier.
    @ViewBuilder
    private func keyboardBar(_ lines: [BacLine], result: BacRules.Result) -> some View {
        let index: Int? = lines.firstIndex { $0.id == focus }
        Button { move(lines, by: -1) } label: { Image(systemName: "chevron.up") }
            .disabled((index ?? 0) == 0)
            .accessibilityLabel("Note précédente")
        Button { move(lines, by: 1) } label: { Image(systemName: "chevron.down") }
            .disabled(index.map { $0 >= lines.count - 1 } ?? true)
            .accessibilityLabel("Note suivante")
        Spacer()
        Text("\(centre(result)) \(caption(result))")
            .font(.footnote.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        Spacer()
        Button("OK") { focus = nil }.fontWeight(.semibold)
    }

    private func move(_ lines: [BacLine], by step: Int) {
        guard let index = lines.firstIndex(where: { $0.id == focus }), lines.indices.contains(index + step) else { return }
        focus = lines[index + step].id
    }

    private func binding(_ id: String) -> Binding<String> {
        return Binding(get: { texts[id] ?? "" }, set: { (value: String) in
            texts[id] = value
            let note: Int? = BacRules.note(value)
            if grades.notes[id] != note { grades.notes[id] = note }
        })
    }

    private func add(weight: Int) {
        let option: BacGrades.Option = BacGrades.Option(weight: weight)
        withAnimation(.snappy) { grades.options.append(option) }
        focus = option.id
    }

    private func remove(_ id: String) {
        guard let index = grades.options.firstIndex(where: { $0.id == id }) else { return }
        let option: BacGrades.Option = grades.options[index]
        let note: Double? = grades.notes[id]
        withAnimation(.snappy) {
            grades.options.removeAll { $0.id == id }
            grades.notes[id] = nil
            texts[id] = nil
        }
        undoCenter?.register(message: "Option retirée") {
            var fresh: BacGrades = BacGrades.load()
            fresh.options.insert(option, at: min(index, fresh.options.count))
            fresh.notes[id] = note
            fresh.save()
            withAnimation(.snappy) {
                grades = fresh
                texts[id] = note.map { BacRules.text($0) }
            }
        }
    }
}
