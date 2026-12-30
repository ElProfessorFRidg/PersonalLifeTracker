import SwiftUI

/// Module share_summary : tes heures d'une semaine ou d'un mois, écrites dans un message prêt à partir.
struct BLShareHoursView: View {
    @Environment(ModuleStore.self) private var modules

    var body: some View {
        FactsReader { (facts: AppFacts) in
            BLShareHoursPage(facts: facts, start: HoursMessage.suggested(now: Date(), sendsMonthly: modules.isActive("send_hours_reminder"), calendar: Calendar.current))
        }
    }
}

private struct BLShareHoursPage: View {
    let facts: AppFacts
    @AppStorage("plt.share_summary.clock") private var withClock: Bool = true
    @AppStorage("plt.share_summary.study") private var withStudy: Bool = false
    @State private var isMonth: Bool
    @State private var offset: Int
    @State private var job: UUID?
    /// Ce que tu as changé toi-même. Nil : le texte suit les choix.
    @State private var typed: String?
    @State private var contacts: [CTContact] = []
    @State private var copies: Int = 0
    private let closings: [String: Int] = PayMonth.closings(isActive: ModuleStore.isActive("pay_period", in: UserDefaults.standard))

    private let calendar: Calendar = Calendar.current

    init(facts: AppFacts, start: (isMonth: Bool, offset: Int)) {
        self.facts = facts
        _isMonth = State(initialValue: start.isMonth)
        _offset = State(initialValue: start.offset)
    }

    private var interval: DateInterval {
        if !isMonth { return FactPeriods.week(Date(), calendar: calendar, offset: offset) }
        let month: DateInterval = FactPeriods.month(Date(), calendar: calendar, offset: offset)
        return PayMonth.paid(month, employerKey: employerKey(on: month), closings: closings, calendar: calendar)
    }

    /// Le patron paie du 26 au 25 : les heures envoyées sont celles de sa paie.
    private func employerKey(on month: DateInterval) -> String {
        let live: [ContractFact] = facts.liveJobs(on: min(Date(), month.end.addingTimeInterval(-1)), calendar: calendar)
        let chosen: ContractFact? = live.first { $0.id == job } ?? (live.count == 1 ? live.first : nil)
        return chosen?.employerID?.uuidString ?? "none"
    }

    private var isWholeMonth: Bool { return isMonth && interval == FactPeriods.month(interval.start, calendar: calendar) }

    private var monthTitle: String {
        return DonneesText.capitalized(Formatting.formatter("LLLL yyyy", calendar: calendar).string(from: FactPeriods.month(Date(), calendar: calendar, offset: offset).start))
    }

    private var jobs: [ContractFact] { return facts.liveJobs(on: max(interval.start, min(Date(), interval.end.addingTimeInterval(-1))), calendar: calendar) }

    private var hasStudy: Bool {
        let period: DateInterval = interval
        return facts.sessions.contains { $0.activity == .education && $0.start >= period.start && $0.start < period.end }
    }

    private var message: HoursMessage {
        let period: DateInterval = interval
        let chosen: ContractFact? = jobs.count > 1 ? jobs.first(where: { $0.id == job }) : nil
        let own: AppFacts = chosen.map { facts.only($0, on: max(period.start, $0.start), calendar: calendar) } ?? facts
        return HoursMessage.make(period, isMonth: isWholeMonth, facts: own, withStudy: withStudy && hasStudy, withClock: withClock, now: Date(), calendar: calendar)
    }

    var body: some View {
        let ready: HoursMessage = message
        return PLTHeroScreen(title: "Partager mes heures") {
            ReponseHero(label: "Tes heures " + HoursMessage.name(interval, isMonth: isWholeMonth, calendar: calendar),
                        value: ready.isEmpty ? "Aucune heure" : Formatting.duration(minutes: ready.minutes),
                        note: ready.isEmpty ? nil : DonneesText.plural(ready.days, "jour", "jours"))
            Picker("Période", selection: periodBinding) {
                Text("Semaine").tag(false)
                Text("Mois").tag(true)
            }
            .pickerStyle(.segmented)
            DOPeriodNav(title: isMonth ? monthTitle : weekTitle,
                        previousLabel: "Période précédente", nextLabel: "Période suivante", canGoBack: offset > -24, canGoForward: offset < 0) { (delta: Int) in
                typed = nil
                offset = min(0, max(-24, offset + delta))
            }
        } content: {
            choices
            if ready.waiting > 0 { toConfirm(ready.waiting) }
            if ready.isEmpty {
                BLAddSessionButton()
            } else {
                MessageBubbleField(text: Binding<String>(get: { typed ?? ready.text }, set: { typed = $0 }))
                    .contextMenu {
                        Button { copy(typed ?? ready.text) } label: { Label("Copier", systemImage: "doc.on.doc") }
                    }
            }
            SendHoursReminderCard().id("send_hours_reminder")
        } bar: {
            send(typed ?? ready.text).disabled(ready.isEmpty)
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.success, trigger: copies)
        .onAppear { contacts = CTContactsView.store.load(defaultValue: []).filter { !ContratDocs.dialable($0.phone).isEmpty } }
    }

    private var weekTitle: String {
        switch offset {
        case 0: return "Cette semaine"
        case -1: return "La semaine dernière"
        default: return "Il y a \(-offset) semaines"
        }
    }

    private var periodBinding: Binding<Bool> {
        return Binding<Bool>(get: { isMonth }, set: { (value: Bool) in
            typed = nil
            isMonth = value
            offset = 0
        })
    }

    private var choices: some View {
        DOFlowLayout {
            DOPill(title: "Avec les horaires", isOn: withClock) {
                typed = nil
                withClock.toggle()
            }
            if hasStudy {
                DOPill(title: "Avec les cours", isOn: withStudy) {
                    typed = nil
                    withStudy.toggle()
                }
            }
            if jobs.count > 1 {
                ForEach(jobs) { (one: ContractFact) in
                    DOPill(title: one.employerName ?? one.kind.title, isOn: job == one.id) {
                        typed = nil
                        job = job == one.id ? nil : one.id
                    }
                }
            }
        }
    }

    private func toConfirm(_ count: Int) -> some View {
        NavigationLink {
            SessionsView(filter: .toConfirm)
        } label: {
            PLTListGroup {
                PLTRow(title: "À confirmer", value: "\(count)", showsChevron: true, showsSeparator: false)
            }
        }
        .buttonStyle(.pltRow)
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        copies += 1
    }

    @ViewBuilder
    private func send(_ text: String) -> some View {
        if let person = ContratDocs.managerToWarn(contacts), let url = ContratDocs.messageURL(phone: person.phone, text: text) {
            Link(destination: url) { Label("Écrire à \(person.name)", systemImage: "message.fill") }
                .buttonStyle(.pltPrimary)
            ShareLink(item: text) { Text("Envoyer autrement") }
                .buttonStyle(.pltText)
        } else {
            ShareLink(item: text) { Label("Envoyer", systemImage: "paperplane.fill") }
                .buttonStyle(.pltPrimary)
        }
    }
}
