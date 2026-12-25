import SwiftUI

// Module price_tag : un prix, retourné en heures de taf, puis payé créneau après créneau sur ton planning.

struct ArgentPriceView: View {
    /// Prix déjà tapé dans la recherche.
    var typed: Int? = nil

    var body: some View {
        ArgentScreen(title: "Le prix en heures") { (ctx: ArgentContext) in
            ArgentPriceBody(ctx: ctx, typed: typed)
        }
    }
}

private struct ArgentPriceBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage("plt.price_tag.last") private var lastCents: Int = 5_000
    let ctx: ArgentContext

    @State private var text: String
    /// Faux : le prix. Vrai : ses heures.
    @State private var showsHours: Bool = false
    @State private var swings: Int = 0
    @State private var savedName: String? = nil

    init(ctx: ArgentContext, typed: Int?) {
        self.ctx = ctx
        _text = State(initialValue: typed.map { ArgentParse.text(cents: $0) } ?? "")
    }

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    private var cents: Int { return ArgentParse.cents(text).flatMap { $0 > 0 ? $0 : nil } ?? lastCents }

    private var netHourlyCents: Int {
        return PriceInHours.netHourlyCents(job: ctx.job, config: ctx.config, now: ctx.now, calendar: ctx.calendar)
    }

    private func price(_ cents: Int) -> String {
        let amount: Double = PayMath.units(fromCents: cents)
        return cents % 100 == 0 ? settings.roughMoney(amount) : settings.formatMoney(amount)
    }

    /// Ce que tu économises déjà : leur vrai reste à payer, à un toucher.
    private var goals: [ArgentGoal] { return Array(ArgentSavingsData.load().goals.filter { !$0.isReached }.prefix(3)) }

    var body: some View {
        let plan: PriceInHours.Plan? = PriceInHours.plan(cents: cents, netHourlyCents: netHourlyCents, shifts: ctx.job.shifts, now: ctx.now)
        let minutes: Int = plan?.minutes ?? 0
        let usual: Int? = PriceInHours.usualMinutes(facts: ctx.facts, now: ctx.now, calendar: ctx.calendar)
        FonctionPage(title: "Le prix en heures", hero: {
            PriceTagView(price: price(cents), hours: Formatting.duration(minutes: minutes), turn: showsHours ? 180 : 0, swings: isStill ? 0 : swings)
                .onTapGesture { flip(to: !showsHours) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(price(cents)), \(Formatting.duration(minutes: minutes)) de taf")
            if let days = PriceInHours.inShifts(minutes: minutes, usual: usual) { PLTHeroCaption(days).frame(maxWidth: .infinity, alignment: .center) }
        }, content: {
            PLTCard {
                ArgentField(label: "Prix", text: $text, placeholder: ArgentParse.text(cents: lastCents))
                DOFlowLayout {
                    ForEach(PriceInHours.amounts, id: \.self) { (amount: Int) in
                        DOPill(title: price(amount), isOn: cents == amount) { choose(amount) }
                    }
                    ForEach(goals) { (goal: ArgentGoal) in
                        DOPill(title: goal.name, isOn: cents == goal.remainingCents) { choose(goal.remainingCents) }
                            .accessibilityLabel("\(goal.name), reste \(price(goal.remainingCents))")
                    }
                }
            }
            if let plan = plan { payment(plan) }
            Button(savedName ?? "En faire un objectif d'épargne") { save() }
                .buttonStyle(.pltSecondary)
                .disabled(savedName != nil)
            ArgentNote("Estimation au net, sans les majorations.")
        })
        .task(id: cents) {
            // Le prix d'abord, puis l'étiquette se retourne. À chaque lettre tapée, l'attente repart.
            if showsHours && !isStill { withAnimation(.easeInOut(duration: 0.2)) { showsHours = false } }
            savedName = nil
            if !isStill { try? await Task.sleep(nanoseconds: 750_000_000) }
            if Task.isCancelled { return }
            lastCents = cents
            flip(to: true)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: swings)
    }

    private func choose(_ amount: Int) {
        text = ArgentParse.text(cents: amount)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func flip(to hours: Bool) {
        if isStill {
            showsHours = hours
        } else {
            withAnimation(.spring(duration: 0.55, bounce: 0.25)) { showsHours = hours }
        }
        swings += 1
    }

    /// Le planning paie, créneau après créneau.
    private func payment(_ plan: PriceInHours.Plan) -> some View {
        let shown: [PriceInHours.Slice] = Array(plan.slices.prefix(6))
        let more: Int = plan.slices.count - shown.count
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let date = plan.paidAt {
                PLTSectionHeader(title: "Payé \(DonneesText.dayTitle(date, calendar: ctx.calendar)) à \(Formatting.clock(date, calendar: ctx.calendar))")
            } else if plan.slices.isEmpty {
                PLTSectionHeader(title: "Aucun créneau à venir")
            } else {
                PLTSectionHeader(title: "Encore \(Formatting.duration(minutes: plan.missingMinutes)) après ton planning")
            }
            if !shown.isEmpty {
                PLTCard {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { (index: Int, slice: PriceInHours.Slice) in
                        PriceSliceRow(title: DonneesText.capitalized(DonneesText.dayTitle(slice.shift.start, calendar: ctx.calendar)),
                                      time: Formatting.clock(slice.shift.start, calendar: ctx.calendar), amount: price(slice.cents), part: slice.part, order: index)
                    }
                    if more > 0 { ArgentNote("Et \(DonneesText.plural(more, "autre créneau", "autres créneaux"))") }
                }
                .id(cents)
            }
        }
    }

    private func save() {
        var data: ArgentSavingsData = ArgentSavingsData.load()
        let goal: ArgentGoal = ArgentGoal(name: "Achat à \(price(cents))", targetCents: cents)
        let store: JSONFileStore<ArgentSavingsData> = ArgentStore.file("savings")
        data.goals.append(goal)
        store.save(data)
        withAnimation(.snappy) { savedName = "Dans ton épargne" }
        undoCenter?.register(message: "Objectif ajouté") {
            var fresh: ArgentSavingsData = ArgentSavingsData.load()
            fresh.goals.removeAll { $0.id == goal.id }
            store.save(fresh)
            savedName = nil
        }
    }
}

/// Une ligne du planning qui se remplit, chacune après la précédente.
private struct PriceSliceRow: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let time: String
    let amount: String
    let part: Double
    let order: Int

    @State private var filled: Double = 0

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        let isLarge: Bool = typeSize.isAccessibilitySize
        let line: AnyLayout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            line {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(palette.textPrimary)
                Text(time).font(.subheadline.monospacedDigit()).foregroundStyle(palette.textSecondary)
                if !isLarge { Spacer(minLength: Theme.Spacing.s) }
                Text(amount).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(palette.textPrimary)
            }
            Capsule().fill(palette.fill)
                .overlay(alignment: .leading) {
                    GeometryReader { (proxy: GeometryProxy) in
                        Capsule().fill(palette.work).frame(width: max(8, proxy.size.width * filled))
                            .animation(isStill ? nil : .easeOut(duration: 0.45).delay(0.9 + Double(order) * 0.32), value: filled)
                    }
                }
                .clipShape(Capsule())
                .frame(height: 10)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
        .onAppear {
            filled = part
        }
    }
}

/// L'étiquette pendue à son fil : le prix devant, les heures derrière.
private struct PriceTagView: View {
    let price: String
    let hours: String
    let turn: Double
    /// Change pour la faire se balancer.
    let swings: Int

    var body: some View {
        PriceTagFace(price: price, hours: hours, turn: turn)
            .frame(width: 236, height: 168)
            .keyframeAnimator(initialValue: 0.0, trigger: swings) { tag, angle in
                tag.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 0))
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(7, duration: 0.22)
                    CubicKeyframe(-5, duration: 0.32)
                    CubicKeyframe(3, duration: 0.3)
                    CubicKeyframe(-1, duration: 0.26)
                    CubicKeyframe(0, duration: 0.24)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
    }
}

private struct PriceTagFace: View, Animatable {
    @Environment(\.palette) private var palette
    let price: String
    let hours: String
    var turn: Double

    var animatableData: Double {
        get { return turn }
        set { turn = newValue }
    }

    var body: some View {
        let isBack: Bool = turn > 90
        ZStack(alignment: .bottom) {
            // Le fil passe dans l'œillet et sort par le haut.
            Path { (path: inout Path) in
                path.move(to: CGPoint(x: 118, y: 50))
                path.addQuadCurve(to: CGPoint(x: 112, y: 0), control: CGPoint(x: 100, y: 24))
                path.move(to: CGPoint(x: 118, y: 50))
                path.addQuadCurve(to: CGPoint(x: 124, y: 0), control: CGPoint(x: 136, y: 24))
            }
            .stroke(palette.textSecondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            ZStack {
                PriceTagShape().fill(isBack ? palette.accent : palette.surfaceRaised, style: FillStyle(eoFill: true))
                PriceTagShape().stroke(isBack ? palette.accent : palette.textPrimary, lineWidth: 2)
                VStack(spacing: 2) {
                    Text(isBack ? hours : price)
                        .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if isBack { Text("de taf").font(.system(size: 16, weight: .semibold, design: .rounded)) }
                }
                .foregroundStyle(isBack ? palette.accentOn : palette.textPrimary)
                .padding(.top, 34)
                .padding(.horizontal, 22)
                .scaleEffect(x: isBack ? -1 : 1)
            }
            .frame(height: 132)
            .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        }
    }
}

/// Un rectangle aux coins du haut coupés, percé d'un œillet.
private struct PriceTagShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cut: CGFloat = 34
        let round: CGFloat = 16
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX + cut + 6, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX - cut, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + cut), radius: round)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY + cut), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: round)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: round)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY + cut), radius: round)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY + cut), tangent2End: CGPoint(x: rect.minX + cut, y: rect.minY), radius: round)
        path.addArc(tangent1End: CGPoint(x: rect.minX + cut, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: round)
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: rect.midX - 7, y: rect.minY + 12, width: 14, height: 14))
        return path
    }
}
