import SwiftUI

/// Module tips : les pourboires du service, posés pièce par pièce.
struct TipsView: View {
    var body: some View {
        ArgentScreen(title: "Pourboires", needsRate: false) { (ctx: ArgentContext) in TipsBody(ctx: ctx) }
    }
}

private struct TipsBody: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: TipsData = TipsData.load()
    @State private var drops: [TipGlass.Drop] = []
    @State private var nextID: Int = 0
    /// Le service choisi à la main.
    @State private var pickedID: UUID? = nil
    @State private var toDelete: Tip? = nil

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var month: DateInterval { return FactPeriods.month(ctx.now, calendar: ctx.calendar) }
    private var sum: Int { return drops.reduce(0) { $0 + $1.piece } }

    var body: some View {
        let shifts: [Tips.Shift] = Tips.shifts(data.tips, facts: ctx.facts, now: ctx.now)
        let total: Int = Tips.total(data.tips, in: month)
        FonctionPage(title: "Pourboires", hero: {
            ReponseHero(label: DonneesText.capitalized(DonneesText.months[ctx.calendar.component(.month, from: ctx.now) - 1]), value: money.text(total),
                        note: Tips.perHour(shifts).flatMap { $0 > 0 ? money.about($0) + " de plus par heure" : nil })
        }, content: {
            glass
            weekdays(shifts)
            if data.tips.contains(where: { $0.cents > 0 }) { history }
        })
        .sensoryFeedback(trigger: drops.count) { (old: Int, new: Int) -> SensoryFeedback? in
            new > old ? .impact(weight: Tips.isNote(drops.last?.piece ?? 0) ? .light : .medium, intensity: 0.8) : nil
        }
        .sensoryFeedback(.success, trigger: data.tips.count) { (old: Int, new: Int) in new > old }
    }

    // MARK: Le verre

    private var glass: some View {
        PLTCard {
            VStack(spacing: Theme.Spacing.m) {
                Button { takeBack() } label: { TipGlass(drops: drops) }
                    .buttonStyle(.plain)
                    .disabled(drops.isEmpty)
                    .accessibilityLabel("Verre à pourboires, \(settings.formatMoney(PayMath.units(fromCents: sum)))")
                    .accessibilityHint("Retire la dernière pièce")
                Text(settings.formatMoney(PayMath.units(fromCents: sum)))
                    .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: Double(sum)))
                    .foregroundStyle(sum == 0 ? palette.textSecondary : palette.textPrimary)
                    .minimumScaleFactor(0.6)
                    .accessibilityHidden(true)
                tray
                service
                Button("Garder") { keep() }
                    .buttonStyle(.pltPrimary)
                    .disabled(sum == 0)
                if sum == 0, let session = chosen, session.end != nil, !data.tips.contains(where: { $0.sessionID == session.id }) {
                    Button("Rien cette fois") { keep(nothingFor: session) }.buttonStyle(.pltText)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var tray: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.xs) { pieces }
            DOFlowLayout { pieces }
        }
    }

    private var pieces: some View {
        ForEach(Tips.pieces, id: \.self) { (piece: Int) in
            Button { drop(piece) } label: {
                TipPiece(piece: piece)
                    .scaleEffect(Tips.isNote(piece) ? 0.56 : 1.25)
                    .frame(width: 42, height: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Ajouter \(Tips.pieceText(piece))")
        }
    }

    private var chosen: SessionFact? {
        return ctx.facts.sessions.first { $0.id == pickedID } ?? Tips.session(for: ctx.now, facts: ctx.facts, now: ctx.now, calendar: ctx.calendar)
    }

    private var service: some View {
        let recent: [SessionFact] = Array(ctx.facts.sessions.filter { $0.activity == .work }.sorted { $0.start > $1.start }.prefix(8))
        return Menu {
            ForEach(recent) { (session: SessionFact) in Button(text(session)) { pickedID = session.id } }
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(chosen.map { text($0) } ?? "Aujourd'hui").lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.8)
                if !recent.isEmpty { Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: 44)
            .background(palette.fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pltTap)
        .disabled(recent.isEmpty)
        .accessibilityLabel("Service")
        .accessibilityValue(chosen.map { text($0) } ?? "Aujourd'hui")
    }

    private func text(_ session: SessionFact) -> String {
        let day: String = DonneesText.capitalized(DonneesText.nearDay(session.start, calendar: ctx.calendar))
        let hours: String = session.end.map { PlanningSupport.range(start: session.start, end: $0) } ?? "en cours"
        return "\(day), \(hours)"
    }

    private func drop(_ piece: Int) {
        let same: Int = drops.filter { Tips.isNote($0.piece) == Tips.isNote(piece) }.count
        // Verre plein : la somme se garde, puis un autre se remplit.
        guard same < (Tips.isNote(piece) ? Tips.mostNotes : Tips.mostCoins) else { return }
        nextID += 1
        withAnimation(.snappy) { drops.append(TipGlass.Drop(id: nextID, piece: piece)) }
    }

    private func takeBack() {
        if drops.isEmpty { return }
        withAnimation(.snappy) { _ = drops.removeLast() }
    }

    /// Zéro noté : la question ne revient pas pour ce service.
    private func keep(nothingFor session: SessionFact) {
        guard SessionControls.acceptsTap() else { return }
        let tip: Tip = Tip(date: min(session.end ?? ctx.now, ctx.now), cents: 0, sessionID: session.id)
        withAnimation(.snappy) {
            data.tips.append(tip)
            pickedID = nil
        }
        data.save()
        undoCenter?.register(message: "C'est noté") {
            withAnimation(.snappy) { data.tips.removeAll { $0.id == tip.id } }
            data.save()
        }
    }

    private func keep() {
        guard sum > 0, SessionControls.acceptsTap() else { return }
        let session: SessionFact? = chosen
        let old: [TipGlass.Drop] = drops
        let tip: Tip = Tip(date: session.map { min($0.end ?? ctx.now, ctx.now) } ?? ctx.now, cents: sum, sessionID: session?.id)
        let past: [Int] = Tips.shifts(data.tips, facts: ctx.facts, now: ctx.now).map { $0.cents }.filter { $0 > 0 }
        withAnimation(.spring(duration: 0.5, bounce: 0.1)) {
            data.tips.append(tip)
            drops = []
            pickedID = nil
        }
        data.save()
        // Ta meilleure soirée se fête.
        if past.count >= 3, tip.cents > past.max() ?? 0 { NotificationCenter.default.post(name: .pltRain, object: nil) }
        undoCenter?.register(message: "\(money.text(tip.cents)) gardés") {
            withAnimation(.snappy) {
                data.tips.removeAll { $0.id == tip.id }
                drops = old
            }
            data.save()
        }
    }

    // MARK: Quel soir rapporte

    @ViewBuilder
    private func weekdays(_ shifts: [Tips.Shift]) -> some View {
        let days: [Int?] = Tips.byWeekday(shifts, calendar: ctx.calendar)
        if days.contains(where: { $0 != nil }) {
            let best: Int? = Tips.bestDay(days)
            PLTCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text(best.map { "Le \(name($0)) rapporte le plus" } ?? "Par heure de service").font(.headline)
                    PLTBarChart(items: days.indices.map { (index: Int) -> PLTBarItem in
                        PLTBarItem(id: index, label: String(name(index).prefix(1)).uppercased(), done: Double(days[index] ?? 0), isCurrent: index == best,
                                   summary: "\(name(index)), \(days[index].map { money.about($0) + " par heure" } ?? "pas assez de services")")
                    }, selectedID: best)
                    if let best = best, let cents = days[best] {
                        ArgentNote("\(money.about(cents)) par heure")
                    }
                }
            }
        }
    }

    /// Lundi en premier.
    private func name(_ index: Int) -> String { return DonneesText.weekdays[(index + 1) % 7] }

    // MARK: Avant

    private var history: some View {
        let recent: [Tip] = Array(data.tips.filter { $0.cents > 0 }.sorted { $0.date > $1.date }.prefix(12))
        return PLTListGroup {
            ForEach(recent) { (tip: Tip) in
                HStack(spacing: 0) {
                    PLTRow(title: DonneesText.capitalized(DonneesText.nearDay(tip.date, calendar: ctx.calendar)), value: money.text(tip.cents), showsSeparator: tip.id != recent.last?.id)
                    CTRowMenu("Pourboires") { Button("Supprimer", role: .destructive) { toDelete = tip } }
                }
            }
        }
        .confirmationDialog("Supprimer ces pourboires ?", isPresented: Binding<Bool>(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                withAnimation(.snappy) { data.tips.removeAll { $0.id == toDelete?.id } }
                toDelete = nil
                data.save()
            }
        }
    }
}
