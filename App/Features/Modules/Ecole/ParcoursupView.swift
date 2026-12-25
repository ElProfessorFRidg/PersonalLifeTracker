import SwiftUI

/// Module parcoursup : la prochaine date, tes vœux, puis le chemin jusqu'au 10 juillet.
struct ParcoursupView: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var data: ParcoursupData = ParcoursupData.load()
    @State private var name: String = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let steps: [ParcoursupStep] = Parcoursup.steps(calendar: calendar)
        let states: [ParcoursupData.State] = Parcoursup.states(now: now, calendar: calendar)
        return PLTHeroScreen(title: "Parcoursup") {
            hero(now: now, calendar: calendar)
        } content: {
            wishes(states)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Le chemin")
                PLTCard { ParcoursupPath(steps: steps, progress: Parcoursup.progress(steps, now: now), now: now) }
            }
            if let url = URL(string: Parcoursup.sourceURL) {
                Link("Dates du 10 décembre 2026, à vérifier", destination: url)
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .onChange(of: data) { (_: ParcoursupData, value: ParcoursupData) in
            value.save()
            Task { await ModuleReminderSync.parcoursup() }
        }
        .sensoryFeedback(.selection, trigger: data)
    }

    @ViewBuilder
    private func hero(now: Date, calendar: Calendar) -> some View {
        if let step = Parcoursup.next(now: now, calendar: calendar) {
            let days: Int = Parcoursup.days(to: step, now: now, calendar: calendar)
            if days == 0 {
                ToolHeadline(step.title)
                PLTHeroCaption("Aujourd'hui, jusqu'à 23:59")
            } else {
                PLTHeroFigure("\(days)", suffix: days == 1 ? "jour" : "jours")
                PLTHeroCaption("\(step.countdown), \(DonneesText.dayTitle(step.date, calendar: calendar))")
            }
        } else {
            ToolHeadline("Parcoursup est terminé")
        }
    }

    // MARK: - Les vœux

    private func wishes(_ states: [ParcoursupData.State]) -> some View {
        let normal: Int = data.wishes.filter { !$0.isApprentice }.count
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                PLTSectionHeader(title: "Mes vœux")
                Spacer(minLength: Theme.Spacing.s)
                Text("\(normal) / \(Parcoursup.limit)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(normal > Parcoursup.limit ? palette.warning : palette.textSecondary)
                    .contentTransition(.numericText())
                    .accessibilityLabel("\(normal) vœux sur \(Parcoursup.limit)")
            }
            if !data.wishes.isEmpty {
                PLTListGroup {
                    ForEach(data.wishes) { (wish: ParcoursupData.Wish) in
                        row(wish, states: states, isLast: wish.id == data.wishes.last?.id)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
            }
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("BUT GEII, Lyon", text: $name)
                    .textFieldStyle(.plt)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit(add)
                    .accessibilityLabel("Nouveau vœu")
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(palette.accentOn)
                        .frame(width: 48, height: 48)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.pltTap)
                .disabled(trimmed.isEmpty)
                .opacity(trimmed.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Ajouter le vœu")
            }
        }
    }

    private func row(_ wish: ParcoursupData.Wish, states: [ParcoursupData.State], isLast: Bool) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(wish.name).font(.body.weight(.medium)).foregroundStyle(palette.textPrimary)
                if wish.isApprentice { Text("Apprentissage").font(.footnote).foregroundStyle(palette.textSecondary) }
            }
            Spacer(minLength: Theme.Spacing.s)
            Menu {
                ForEach(states, id: \.self) { (state: ParcoursupData.State) in
                    Button(state.title) { change(wish.id) { $0.state = state } }
                }
                Divider()
                Button(wish.isApprentice ? "Vœu classique" : "En apprentissage") { change(wish.id) { $0.isApprentice.toggle() } }
                Button("Supprimer", role: .destructive) { remove(wish) }
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    if let symbol = symbol(wish.state) { Image(systemName: symbol).font(.caption.weight(.bold)) }
                    Text(wish.state.title).font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(tint(wish.state))
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: 44)
                .background(palette.fill, in: Capsule())
            }
            .accessibilityLabel("\(wish.name), \(wish.state.title)")
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { if !isLast { DODivider() } }
        .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(wish) }])
    }

    private func symbol(_ state: ParcoursupData.State) -> String? {
        switch state {
        case .confirmed, .yes: return "checkmark"
        case .no: return "xmark"
        case .waiting: return "hourglass"
        case .draft: return nil
        }
    }

    private func tint(_ state: ParcoursupData.State) -> Color {
        switch state {
        case .confirmed, .yes: return palette.success
        case .draft: return palette.warning
        case .waiting, .no: return palette.textSecondary
        }
    }

    private var trimmed: String { return name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        if trimmed.isEmpty { return }
        let wish: ParcoursupData.Wish = ParcoursupData.Wish(name: trimmed)
        withAnimation(.snappy) { data.wishes.append(wish) }
        name = ""
        // Le champ reste ouvert : dix vœux se tapent à la suite.
        isTyping = true
    }

    private func change(_ id: String, _ edit: (inout ParcoursupData.Wish) -> Void) {
        guard let index = data.wishes.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { edit(&data.wishes[index]) }
    }

    private func remove(_ wish: ParcoursupData.Wish) {
        guard let index = data.wishes.firstIndex(where: { $0.id == wish.id }) else { return }
        withAnimation(.snappy) { _ = data.wishes.remove(at: index) }
        undoCenter?.register(message: "Vœu supprimé") {
            withAnimation(.snappy) { data.wishes.insert(wish, at: min(index, data.wishes.count)) }
        }
    }
}

/// La frise : la ligne se remplit jusqu'à aujourd'hui, là où bat le point.
private struct ParcoursupPath: View {
    @Environment(\.palette) private var palette
    let steps: [ParcoursupStep]
    let progress: [Double]
    let now: Date

    var body: some View {
        PLTGrow { (growth: Double) in
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { (index: Int, step: ParcoursupStep) in
                    row(step, part: progress[index] * growth, isLast: index == steps.count - 1)
                }
            }
        }
    }

    /// Entre deux ronds, jamais dessus.
    private func between(_ part: Double) -> Double { return 0.5 + (part - 0.5) * 0.3 }

    private func row(_ step: ParcoursupStep, part: Double, isLast: Bool) -> some View {
        let isPast: Bool = step.date <= now
        let isHere: Bool = part > 0 && part < 1
        return HStack(alignment: .top, spacing: Theme.Spacing.m) {
            ZStack(alignment: .top) {
                if !isLast {
                    GeometryReader { (proxy: GeometryProxy) in
                        let length: CGFloat = proxy.size.height
                        ZStack(alignment: .top) {
                            Capsule().fill(palette.fill).frame(width: 5, height: length)
                            Capsule().fill(palette.study).frame(width: 5, height: length * (isHere ? between(part) : part))
                            if isHere { ParcoursupDot().offset(y: length * between(part) - 9) }
                        }
                        .frame(width: 24)
                    }
                    .offset(y: 12)
                }
                Circle()
                    .fill(isPast ? palette.study : palette.surfaceRaised)
                    .overlay { Circle().strokeBorder(isPast ? palette.study : (step.isDeadline ? palette.warning : palette.separator), lineWidth: 3) }
                    .overlay {
                        if isPast { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(palette.background) }
                    }
                    .frame(width: 24, height: 24)
            }
            .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.body.weight(step.isDeadline ? .semibold : .medium))
                    .foregroundStyle(isPast ? palette.textSecondary : palette.textPrimary)
                Text(DonneesText.capitalized(DonneesText.dayTitle(step.date, calendar: Calendar.current)) + (step.isDeadline ? ", 23:59" : ""))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(step.isDeadline && !isPast ? palette.warning : palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, isLast ? 0 : Theme.Spacing.l)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isPast ? "Passé" : "À venir")
    }
}

/// Aujourd'hui sur la frise.
private struct ParcoursupDot: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isWide: Bool = false

    var body: some View {
        Circle()
            .fill(palette.study)
            .overlay { Circle().strokeBorder(palette.surface, lineWidth: 3) }
            .frame(width: 18, height: 18)
            .background {
                Circle().fill(palette.study.opacity(isWide ? 0 : 0.45)).scaleEffect(isWide ? 2.4 : 1)
                    .animation(.easeOut(duration: 1.6).repeatCount(3, autoreverses: false), value: isWide)
            }
            .onAppear { isWide = !reducesMotion && !reducesAnimations }
            .accessibilityHidden(true)
    }
}
