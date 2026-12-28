import SwiftUI

/// Combien de temps à l'avance chaque créneau a été annoncé.
struct HorNoticeView: View {
    @AppStorage("plt.notice_check.days") private var days: Int = HorNoticeLaw.defaultWorkingDays
    @AppStorage("plt.notice_check.accepted") private var accepted: String = ""
    /// Ancienne date unique, encore lue pour les semaines sans date à elles.
    @AppStorage("plt.notice_check.received") private var legacyReceived: Double = 0
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var received: [String: Double] = [:]
    @State private var editing: Date? = nil
    @State private var draft: Date = Date()

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .onAppear { received = HorStores.received.load(defaultValue: [:]) }
        .toolSettings {
            PLTCard {
                PLTStepperRow("Mon repère", valueText: DonneesText.plural(days, "jour ouvré", "jours ouvrés"), value: $days, in: 1...30)
            }
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        let shifts: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start > Date() && $0.source != "rotation" }
        let weeks: [Date] = HorNoticeRules.weeks(shifts, calendar: calendar)
        let isFullTime: Bool = (facts.contract(on: Date(), calendar: calendar)?.weeklyHours ?? 0) >= HorNoticeLaw.fullTimeWeeklyHours
        return PLTHeroScreen(title: "Délai de prévenance") {
            hero(shifts)
        } content: {
            if isFullTime {
                PLTBanner(kind: .info, title: "Temps plein : ce délai vise le temps partiel, regarde ta convention.")
            }
            if weeks.isEmpty { HorImportButton() }
            let guesses: [String: Double] = guessed(weeks, shifts: shifts)
            if !guesses.isEmpty && editing == nil {
                Button(guesses.count == 1 ? "C'est la bonne date" : "Ce sont les bonnes dates") { confirm(guesses) }
                    .buttonStyle(.pltPrimary)
            }
            ForEach(weeks, id: \.self) { monday in
                weekCard(monday, shifts: shifts)
            }
            reference
        }
    }

    /// Le délai le plus court parmi les créneaux dont la réception est connue.
    @ViewBuilder
    private func hero(_ shifts: [ShiftFact]) -> some View {
        let guesses: [String: Double] = guessed(HorNoticeRules.weeks(shifts, calendar: calendar), shifts: shifts)
        let notices: [Int] = shifts.filter { !accepted.contains($0.id.uuidString) }.compactMap { (s: ShiftFact) -> Int? in
            let monday: Date = PlanningRules.weekStart(for: s.start, calendar: calendar)
            // Pas encore confirmée : le jour où le planning est entré dans l'app.
            let entered: Date? = guesses[HorNoticeRules.weekKey(monday, calendar: calendar)].map { Date(timeIntervalSince1970: $0) }
            guard let date = receivedDate(monday) ?? entered else { return nil }
            return HorNoticeRules.workingDays(received: date, shiftStart: s.start, calendar: calendar)
        }
        if shifts.isEmpty {
            ToolHeadline("Aucun créneau à venir")
        } else if let shortest = notices.min() {
            let short: Int = notices.filter { $0 < days }.count
            PLTHeroFigure("\(shortest)", suffix: shortest > 1 ? "jours ouvrés au plus court" : "jour ouvré au plus court")
            PLTHeroCaption(short == 0 ? "Tout est au-dessus de ton repère de \(days)"
                           : "\(DonneesText.plural(short, "créneau", "créneaux")) sous ton repère de \(days)")
        } else {
            ToolHeadline("Date de réception inconnue")
        }
    }

    /// Entré dans l'app ce jour-là : reçu au plus tard à cette date.
    private func guess(_ shifts: [ShiftFact]) -> Date? {
        return shifts.map { $0.createdAt }.filter { $0.timeIntervalSince1970 > 0 && $0 < Date() }.min()
    }

    /// Les semaines sans date, avec celle qui se devine. Une date effacée exprès ne revient pas.
    private func guessed(_ weeks: [Date], shifts: [ShiftFact]) -> [String: Double] {
        var result: [String: Double] = [:]
        for monday in weeks where receivedDate(monday) == nil {
            let key: String = HorNoticeRules.weekKey(monday, calendar: calendar)
            let mine: [ShiftFact] = shifts.filter { PlanningRules.weekStart(for: $0.start, calendar: calendar) == monday }
            if received[key] == nil, let date = guess(mine) { result[key] = date.timeIntervalSince1970 }
        }
        return result
    }

    private func confirm(_ guesses: [String: Double]) {
        withAnimation(.snappy) { received.merge(guesses) { (_: Double, new: Double) in new } }
        HorStores.received.save(received)
        undoCenter?.register(message: guesses.count == 1 ? "Date gardée" : "Dates gardées") {
            var fresh: [String: Double] = HorStores.received.load(defaultValue: [:])
            for key in guesses.keys { fresh[key] = nil }
            received = fresh
            HorStores.received.save(fresh)
        }
    }

    private func receivedDate(_ monday: Date) -> Date? {
        let raw: Double = received[HorNoticeRules.weekKey(monday, calendar: calendar)] ?? legacyReceived
        return raw > 0 ? Date(timeIntervalSince1970: raw) : nil
    }

    // MARK: Une semaine

    @ViewBuilder
    private func weekCard(_ monday: Date, shifts: [ShiftFact]) -> some View {
        let mine: [ShiftFact] = shifts.filter { PlanningRules.weekStart(for: $0.start, calendar: calendar) == monday }
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: HorText.week(monday))
            PLTListGroup {
                receptionRow(monday, guess: guess(mine))
                if let date = receivedDate(monday), editing != monday {
                    ForEach(mine) { shift in
                        row(shift, received: date)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func receptionRow(_ monday: Date, guess: Date?) -> some View {
        if editing == monday {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                DatePicker("Planning reçu le", selection: $draft, in: ...Date(), displayedComponents: .date)
                Button("Valider") { save(monday, value: draft.timeIntervalSince1970) }
                    .buttonStyle(.pltPrimary)
                Button("Annuler") { editing = nil }
                    .buttonStyle(.pltText)
            }
            .padding(Theme.Spacing.m)
        } else if let date = receivedDate(monday) {
            DOMenuRow(title: "Reçu \(DonneesText.nearDay(date, calendar: Calendar.current))") {
                Button("Changer la date") { edit(monday, from: date) }
                Button("Effacer la date", role: .destructive) { save(monday, value: 0) }
            }
        } else {
            // Entré dans l'app ce jour-là : reçu au plus tard à cette date.
            PLTRow(symbol: "calendar.badge.clock", title: "Reçu le", value: guess.map { "\(DonneesText.ordinal(Formatting.formatter("EEE d MMM", calendar: calendar).string(from: $0))) ?" } ?? "?",
                   showsChevron: true, showsSeparator: false, isValuePlaceholder: true,
                   action: { edit(monday, from: guess ?? Date()) })
        }
    }

    private func row(_ shift: ShiftFact, received date: Date) -> some View {
        let notice: Int = HorNoticeRules.workingDays(received: date, shiftStart: shift.start, calendar: calendar)
        let isAccepted: Bool = accepted.contains(shift.id.uuidString)
        let isShort: Bool = notice < days && !isAccepted
        let measure: String = DonneesText.plural(notice, "jour ouvré", "jours ouvrés")
        let subtitle: String = isAccepted ? "Accepté" : (isShort ? "\(measure), sous ton repère de \(days)" : measure)
        return DOMenuRow(title: "\(DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current))), \(HorText.span(shift.start, shift.end))", subtitle: subtitle) {
            ShareLink(item: DonneesText.ordinal(HorNoticeRules.draft(shiftStart: shift.start, days: notice, calendar: calendar))) {
                Label("Envoyer un message", systemImage: "square.and.arrow.up")
            }
            Button(isAccepted ? "Annuler « accepté »" : "J'ai accepté ce créneau") { toggleAccepted(shift) }
        }
    }

    private func edit(_ monday: Date, from date: Date) {
        draft = min(date, Date())
        editing = monday
    }

    private func save(_ monday: Date, value: Double) {
        received[HorNoticeRules.weekKey(monday, calendar: calendar)] = value
        HorStores.received.save(received)
        editing = nil
    }

    private func toggleAccepted(_ shift: ShiftFact) {
        var ids: [String] = accepted.split(separator: ",").map { String($0) }
        let id: String = shift.id.uuidString
        if ids.contains(id) {
            ids.removeAll { $0 == id }
        } else {
            ids.append(id)
        }
        accepted = ids.joined(separator: ",")
    }

    // MARK: Repère

    private var reference: some View {
        HStack {
            DOMention(text: "À vérifier, relevé le \(HorNoticeLaw.checkedOn)",
                      detail: "Temps partiel sans accord collectif : \(HorNoticeLaw.defaultWorkingDays) jours ouvrés (L3123-31). Un accord peut descendre à \(HorNoticeLaw.floorWorkingDays) (L3123-24). Il y a des exceptions : urgence, volontariat. Ce n'est pas un conseil juridique.")
            if let url = URL(string: HorNoticeLaw.sourceURL) {
                Link("Source", destination: url)
                    .font(.footnote.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
    }
}
