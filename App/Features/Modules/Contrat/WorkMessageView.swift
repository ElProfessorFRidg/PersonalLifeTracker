import SwiftData
import SwiftUI

/// La maladie déjà notée : combien de jours, et ce que la Sécu verse.
private struct SickLeaveRoute: Identifiable {
    let id: UUID = UUID()
    let entry: LeaveEntry?
    var kind: LeaveKindChoice = .sick
}

/// Module work_messages : le message au responsable, déjà écrit avec tes horaires. Le texte se change dans la bulle.
struct WorkMessageView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.openURL) private var openURL
    /// Les retards déjà notés, relus avec l'écran.
    @State private var delays: [QuoDelay] = []
    @AppStorage("plt.work_messages.formal") private var isFormal: Bool = true
    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    @State private var kind: WorkMessageKind?
    /// Nil : le retard probable d'après ton trajet, sinon dix minutes.
    @State private var delay: Int?
    @State private var cause: String = ""
    @Environment(\.pltOpenedPart) private var openedPart
    @State private var showsAll: Bool = false
    /// Le sujet déjà choisi en arrivant.
    private let arrived: WorkMessageKind?
    @AppStorage(WorkMessageAsk.key) private var asked: String = ""
    @State private var day: Date
    /// Ce que tu as changé toi-même. Nil : le texte suit les choix.
    @State private var typed: String? = nil
    @State private var contacts: [CTContact] = []
    @State private var chosen: UUID? = nil
    @State private var sick: SickLeaveRoute? = nil
    @State private var travel: ArgentTravelData
    private let given: ArgentTravelData?
    /// Ce que ta phrase disait déjà : le jour, les minutes, les dates.
    private let said: WorkMessageSaid
    /// Les dates choisies ici, ou celles de la feuille du congé. Nil : les congés déjà notés.
    @State private var leaveFirst: Date?
    @State private var leaveLast: Date?

    /// Nil : le sujet le plus probable maintenant.
    /// `travel` : le trajet en cours de saisie, pas encore enregistré.
    init(kind: WorkMessageKind? = nil, travel: ArgentTravelData? = nil, leave: DateInterval? = nil, delay: Int? = nil, said text: String? = nil) {
        let calendar: Calendar = Calendar.current
        let found: WorkMessageSaid = text.map { WorkMessageSaid.read($0, now: Date(), calendar: calendar) } ?? WorkMessageSaid()
        let dates: DateInterval? = leave ?? found.leave
        said = found
        arrived = kind
        _delay = State(initialValue: found.delay ?? delay)
        _day = State(initialValue: found.day ?? calendar.date(byAdding: .day, value: 7, to: Date()) ?? Date())
        _kind = State(initialValue: kind)
        _leaveFirst = State(initialValue: dates?.start)
        _leaveLast = State(initialValue: dates?.end)
        _travel = State(initialValue: travel ?? ArgentTravelData())
        given = travel
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts, now: Date())
        }
        // Siri peut demander un sujet, écran déjà ouvert ou non.
        .onChange(of: asked, initial: true) {
            guard let wanted = WorkMessageAsk.take() else { return }
            typed = nil
            kind = wanted
        }
        .sheet(item: $sick) { (route: SickLeaveRoute) in CongesEditSheet(entry: route.entry, defaultDay: Date(), kind: route.kind) }
        .onAppear {
            // « Retards » ouvre directement ce sujet.
            if openedPart == "delay_log" && kind == nil { kind = .late }
            if given == nil { travel = ArgentTravelData.load() }
            delays = QuoStores.delays.load(defaultValue: [])
            contacts = CTContactsView.store.load(defaultValue: []).filter { !ContratDocs.dialable($0.phone).isEmpty }
        }
    }

    private var person: CTContact? {
        return contacts.first { $0.id == chosen } ?? ContratDocs.managerToWarn(contacts)
    }

    private func page(_ facts: AppFacts, now: Date) -> some View {
        let calendar: Calendar = Calendar.current
        let me: String = FirstName.shown(typed: firstName, planning: planningNames) ?? ""
        var known: WorkMessageFacts = WorkMessageFacts.make(facts: facts, boss: person?.name.split(separator: " ").first.map { String($0) } ?? "",
                                                            me: me, now: now, calendar: calendar)
        let short: SmicGap? = SmicGap.of(ArgentJob.from(facts: facts, now: now, calendar: calendar), base: facts.base,
                                         birth: birthStamp == 0 ? nil : Date(timeIntervalSince1970: birthStamp), override: smicOverride, now: now, calendar: calendar)
        if let gap = short { (known.rateCents, known.smicCents, known.gapCents) = (gap.rateCents, gap.smicCents, gap.grossCents) }
        if let shift = said.shift(in: facts.shifts, calendar: calendar) { known.shift = shift }
        if let first = leaveFirst { known.leaveFirst = first }
        if let last = leaveLast { known.leaveLast = last }
        let likely: WorkMessageKind = known.likely(now: now, calendar: calendar)
        let shown: WorkMessageKind = kind ?? likely
        if shown == .transport && travel.mode == .transit {
            let hours: Double = ArgentJob.from(facts: facts, now: now, calendar: calendar).contract?.weeklyHours ?? 0
            known.passCents = travel.passCents
            known.refundCents = TransitRefund.dueCents(passCents: travel.passCents, weeklyHours: hours)
        }
        let intern: ContractFact? = InternPay.current(facts, now: now, calendar: calendar)
        if intern != nil { known.internCents = InternPay.rateCents(on: now, calendar: calendar) }
        var special: Set<WorkMessageKind> = []
        if intern != nil { special.insert(.internship) }
        if short != nil { special.insert(.minimum) }
        if let raise = HoursRaise.current(facts, now: now, calendar: calendar), raise.isDue {
            (known.averageMinutes, known.contractMinutes) = (raise.averageMinutes, raise.contractMinutes)
            special.insert(.raiseHours)
        }
        known.cause = cause
        let late: Int = delay ?? QuoDelayRules.proposed(facts: facts, now: now)
        let here: Date? = shown == .late ? QuoDelayRules.arrived(facts: facts, now: now) : nil
        let written: String = WorkMessage.text(shown, facts: known, formal: isFormal, delay: late, day: day, now: now, calendar: calendar)
        return PLTHeroScreen(title: "Message au taf") {
            kinds(likely: likely, shown: shown, special: special)
        } content: {
            if let here = here {
                arrivedCard(here, shift: QuoDelayRules.shift(facts: facts, now: now))
            } else {
                options(shown, facts: facts, known: known, late: late)
                bubble(written, kind: shown)
                Picker("Ton du message", selection: $isFormal) {
                    Text("Vous").tag(true)
                    Text("Tu").tag(false)
                }
                .pickerStyle(.segmented)
                if contacts.count > 1 { people }
            }
            if shown == .late { DelaysSection(delays: $delays) }
        } bar: {
            if here == nil {
                send(typed ?? written) { if shown == .late { noteDelay(known.shift, late: late, now: now) } }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: isFormal) { typed = nil }
        .onChange(of: delay) { typed = nil }
        .onChange(of: cause) { typed = nil }
        .onChange(of: day) { typed = nil }
        .sensoryFeedback(.selection, trigger: shown)
    }

    /// Le plus probable en premier.
    private func kinds(likely: WorkMessageKind, shown: WorkMessageKind, special: Set<WorkMessageKind>) -> some View {
        let topics: (list: [WorkMessageKind], hidden: Int) = WorkMessage.topics(likely: likely, shown: shown, arrived: arrived, special: special, showsAll: showsAll)
        return DOFlowLayout {
            ForEach(topics.list) { (one: WorkMessageKind) in
                DOPill(title: one.title, isOn: one == shown) {
                    typed = nil
                    kind = one
                }
            }
            if topics.hidden > 0 {
                DOPill(title: "Autres", isOn: false) { withAnimation(.snappy) { showsAll = true } }
                    .accessibilityLabel(DonneesText.plural(topics.hidden, "autre sujet", "autres sujets"))
            }
        }
    }

    @ViewBuilder
    private func options(_ shown: WorkMessageKind, facts: AppFacts, known: WorkMessageFacts, late: Int) -> some View {
        switch shown {
        case .late:
            DOFlowLayout {
                ForEach(QuoDelayRules.choices(usual: late), id: \.self) { (minutes: Int) in
                    DOPill(title: DonneesText.glued(Formatting.duration(minutes: minutes)), isOn: late == minutes) { delay = minutes }
                }
            }
            causes
            if let shift = known.shift {
                let isNoted: Bool = QuoDelayRules.isNoted(shift, in: delays)
                PLTListGroup {
                    PLTRow(symbol: isNoted ? "checkmark" : "clock.badge.exclamationmark", title: isNoted ? "Retard noté" : "Noter ce retard", showsSeparator: false) {
                        noteDelay(shift, late: late, now: Date())
                    }
                }
            }
        case .dayOff:
            PLTCard { DatePicker("Quel jour ?", selection: $day, in: Date()..., displayedComponents: .date).frame(minHeight: 44) }
            accepted(from: day, to: day, kind: .other, facts: facts)
        case .leave:
            if let first = known.leaveFirst {
                let last: Date = max(first, known.leaveLast ?? first)
                PLTCard {
                    DatePicker("Premier jour", selection: Binding<Date>(get: { first }, set: { (picked: Date) in moveLeave(from: first, last: last, to: picked) }), displayedComponents: .date)
                        .frame(minHeight: 44)
                    DatePicker("Dernier jour", selection: Binding<Date>(get: { last }, set: { (picked: Date) in
                        typed = nil
                        leaveFirst = first
                        leaveLast = picked
                    }), in: first..., displayedComponents: .date)
                        .frame(minHeight: 44)
                }
                accepted(from: first, to: last, kind: .paid, facts: facts)
            }
        case .sick:
            if let shift = known.shift { sickDay(shift, facts: facts) }
        case .accident:
            PLTListGroup {
                PLTRow(symbol: known.hasAccident ? "checkmark" : "bandage.fill", title: known.hasAccident ? "Accident noté" : "Noter mon arrêt", showsChevron: true,
                       showsSeparator: false) { openAccident() }
            }
        case .minimum:
            if known.smicCents > 0 {
                PLTListGroup {
                    PLTRow(symbol: "checkmark.seal", title: "Je suis déjà payé au SMIC", value: WorkMessage.euros(known.smicCents), showsSeparator: false) { correctRate(facts) }
                        .accessibilityHint("Corrige ton taux dans l'app")
                }
            }
        case .schedule, .pay, .payslip, .missingHours, .moreHours, .certificate, .transport, .advance, .internship, .raiseHours:
            EmptyView()
        }
    }

    private var causes: some View {
        DOFlowLayout {
            ForEach(QuoDelayRules.causes, id: \.self) { (one: String) in
                DOPill(title: one, isOn: cause == one) { cause = cause == one ? "" : one }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cause")
    }

    /// Le retard annoncé reste noté, une fois par créneau.
    private func noteDelay(_ shift: ShiftFact?, late: Int, now: Date) {
        guard let shift = shift else { return }
        note(QuoDelay(date: now, cause: cause, expectedArrival: QuoDelayRules.arrival(start: shift.start, delay: late, now: now), shiftStart: shift.start))
    }

    private func note(_ delay: QuoDelay) {
        withAnimation(.snappy) { delays = QuoDelayRules.noting(delay, in: QuoStores.delays.load(defaultValue: [])) }
        QuoStores.delays.save(delays)
    }

    /// Tu y es déjà : plus personne à prévenir, l'heure est connue. À l'heure, rien à noter non plus.
    @ViewBuilder
    private func arrivedCard(_ here: Date, shift: ShiftFact?) -> some View {
        let isLate: Bool = shift.map { here.timeIntervalSince($0.start) >= 60 } ?? false
        let isNoted: Bool = shift.map { QuoDelayRules.isNoted($0, in: delays) } ?? false
        if isLate { causes }
        PLTListGroup {
            PLTRow(symbol: "mappin.and.ellipse", title: "Arrivé à \(Formatting.clock(here, calendar: Calendar.current))",
                   value: QuoDelayRules.lateText(arrival: here, shiftStart: shift?.start), showsSeparator: isLate)
            if isLate {
                PLTRow(symbol: isNoted ? "checkmark" : "clock.badge.exclamationmark", title: isNoted ? "Retard noté" : "Noter ce retard", showsSeparator: false) {
                    note(QuoDelay(date: Date(), cause: cause, expectedArrival: here, shiftStart: shift?.start))
                }
            }
        }
    }

    /// La réponse est oui : le planning et les congés le savent, sans aller le noter ailleurs.
    private func accepted(from first: Date, to last: Date, kind: LeaveKindChoice, facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let isNoted: Bool = [first, last].allSatisfy { (date: Date) -> Bool in
            facts.leaves.contains { PlanningRules.leaveCovers(day: date, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
        }
        return PLTListGroup {
            if isNoted {
                PLTRow(symbol: "checkmark", title: "Noté dans ton planning", showsSeparator: false)
            } else {
                PLTRow(symbol: "calendar.badge.checkmark", title: "C'est accepté, le noter", showsSeparator: false) {
                    PlanningActions.addLeave(from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: last), kind: kind.rawValue,
                                             note: kind == .other ? "Jour libre" : "", employerUID: nil, message: kind == .other ? "Jour libre noté" : "Congés notés", context: context, undo: undoCenter)
                }
            }
        }
    }

    /// Changer le premier jour garde la durée.
    private func moveLeave(from first: Date, last: Date, to picked: Date) {
        typed = nil
        leaveFirst = picked
        leaveLast = picked.addingTimeInterval(last.timeIntervalSince(first))
    }

    /// L'arrêt déjà noté, sinon un neuf : dates et montant de la Sécu dans la même feuille.
    private func openAccident() {
        let found: [LeaveEntry] = (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        let limit: Date = Date().addingTimeInterval(-3 * 86_400)
        let last: LeaveEntry? = found.filter { $0.kindRaw == LeaveKindChoice.accident.rawValue && $0.endDay >= limit }.max { $0.startDay < $1.startDay }
        sick = SickLeaveRoute(entry: last, kind: .accident)
    }

    /// Le taux noté ici était en retard, pas la paie : il est corrigé à chaque hausse du SMIC.
    private func correctRate(_ facts: AppFacts) {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        guard let contract = job.contract else { return }
        let birth: Date? = birthStamp == 0 ? nil : Date(timeIntervalSince1970: birthStamp)
        let isAdult: Bool = birth.map { ContratAge.age(birth: $0, on: now, calendar: calendar) >= 18 } ?? true
        let entries: [PayRateEntry] = SmicGap.corrections(job.rates, birth: birth, override: smicOverride, now: now, calendar: calendar)
        // Noté « SMIC », il suivra la prochaine hausse tout seul.
        if PaieTauxActions.save(entries, note: isAdult ? "SMIC" : "", editing: nil, contractUID: contract.id, context: context, undo: undoCenter) {
            typed = nil
            kind = nil
        }
    }

    /// Le planning suit : la journée passe en maladie, et le créneau n'attend plus de réponse.
    @ViewBuilder
    private func sickDay(_ shift: ShiftFact, facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let title: String = DonneesText.dayTitle(shift.start, calendar: calendar)
        PLTListGroup {
            if PlanningWeekRules.isOnLeave(shift, leaves: facts.leaves, calendar: calendar) {
                PLTRow(symbol: "checkmark", title: "Noté malade, \(title)", showsChevron: true, showsSeparator: false) {
                    let found: [LeaveEntry] = (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []
                    sick = found.first { PlanningRules.leaveCovers(day: shift.start, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }.map { (e: LeaveEntry) -> SickLeaveRoute in SickLeaveRoute(entry: e) }
                }
            } else {
                PLTRow(symbol: "cross.case.fill", title: "Me noter malade, \(title)", showsSeparator: false) {
                    PlanningActions.addLeave(from: shift.start, to: shift.start, kind: LeaveKindChoice.sick.rawValue, note: "", employerUID: nil,
                                             message: "Noté malade", context: context, undo: undoCenter)
                }
            }
        }
    }

    private func bubble(_ written: String, kind: WorkMessageKind) -> some View {
        MessageBubbleField(text: Binding<String>(get: { typed ?? written }, set: { typed = $0 }))
            .modifier(BubblePop(trigger: kind))
    }

    private var people: some View {
        DOFlowLayout {
            ForEach(contacts) { (one: CTContact) in
                DOPill(title: one.name, isOn: one.id == person?.id) {
                    typed = nil
                    chosen = one.id
                }
            }
        }
    }

    @ViewBuilder
    private func send(_ text: String, onWrite: @escaping () -> Void) -> some View {
        if let person = person, let url = ContratDocs.messageURL(phone: person.phone, text: text) {
            Button {
                onWrite()
                openURL(url)
            } label: { Label("Écrire à \(person.name)", systemImage: "message.fill") }
                .buttonStyle(.pltPrimary)
            ShareLink(item: text) { Text("Envoyer autrement") }
                .buttonStyle(.pltText)
        } else {
            ShareLink(item: text) { Label("Envoyer", systemImage: "paperplane.fill") }
                .buttonStyle(.pltPrimary)
        }
    }
}

/// La bulle se regonfle quand le sujet change, comme un message qui arrive.
private struct BubblePop: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let trigger: WorkMessageKind

    func body(content: Content) -> some View {
        if reducesMotion || reducesAnimations {
            content
        } else {
            content.keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { view, scale in
                view.scaleEffect(scale, anchor: .bottomTrailing)
            } keyframes: { _ in
                CubicKeyframe(0.9, duration: 0.09)
                SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
            }
        }
    }
}
