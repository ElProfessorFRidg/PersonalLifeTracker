import SwiftUI

/// Module work_messages : le message au responsable, déjà écrit avec tes horaires. Le texte se change dans la bulle.
struct WorkMessageView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @AppStorage("plt.work_messages.formal") private var isFormal: Bool = true
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    @State private var kind: WorkMessageKind? = nil
    @State private var delay: Int = 10
    @State private var day: Date = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    /// Ce que tu as changé toi-même. Nil : le texte suit les choix.
    @State private var typed: String? = nil
    @State private var contacts: [CTContact] = []
    @State private var chosen: UUID? = nil

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts, now: Date())
        }
        .onAppear { contacts = CTContactsView.store.load(defaultValue: []).filter { !ContratDocs.dialable($0.phone).isEmpty } }
    }

    private var person: CTContact? {
        return contacts.first { $0.id == chosen } ?? ContratDocs.managerToWarn(contacts)
    }

    private func page(_ facts: AppFacts, now: Date) -> some View {
        let calendar: Calendar = Calendar.current
        let me: String = FirstName.shown(typed: firstName, planning: planningNames) ?? ""
        let known: WorkMessageFacts = WorkMessageFacts.make(facts: facts, boss: person?.name.split(separator: " ").first.map { String($0) } ?? "",
                                                            me: me, now: now, calendar: calendar)
        let likely: WorkMessageKind = known.likely(now: now, calendar: calendar)
        let shown: WorkMessageKind = kind ?? likely
        let written: String = WorkMessage.text(shown, facts: known, formal: isFormal, delay: delay, day: day, now: now, calendar: calendar)
        return PLTHeroScreen(title: "Message au taf") {
            kinds(likely: likely, shown: shown)
        } content: {
            options(shown, facts: facts, known: known)
            bubble(written, kind: shown)
            Picker("Ton du message", selection: $isFormal) {
                Text("Vous").tag(true)
                Text("Tu").tag(false)
            }
            .pickerStyle(.segmented)
            if contacts.count > 1 { people }
        } bar: {
            send(typed ?? written)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: isFormal) { typed = nil }
        .onChange(of: delay) { typed = nil }
        .onChange(of: day) { typed = nil }
        .sensoryFeedback(.selection, trigger: shown)
    }

    /// Le plus probable en premier.
    private func kinds(likely: WorkMessageKind, shown: WorkMessageKind) -> some View {
        DOFlowLayout {
            ForEach([likely] + WorkMessageKind.allCases.filter { $0 != likely }) { (one: WorkMessageKind) in
                DOPill(title: one.title, isOn: one == shown) {
                    typed = nil
                    kind = one
                }
            }
        }
    }

    @ViewBuilder
    private func options(_ shown: WorkMessageKind, facts: AppFacts, known: WorkMessageFacts) -> some View {
        switch shown {
        case .late:
            DOFlowLayout {
                ForEach([5, 10, 15, 20, 30, 45], id: \.self) { (minutes: Int) in
                    DOPill(title: "\(minutes) min", isOn: delay == minutes) { delay = minutes }
                }
            }
        case .dayOff:
            PLTCard { DatePicker("Quel jour ?", selection: $day, in: Date()..., displayedComponents: .date).frame(minHeight: 44) }
        case .sick:
            if let shift = known.shift { sickDay(shift, facts: facts) }
        case .schedule, .pay, .missingHours, .moreHours, .certificate:
            EmptyView()
        }
    }

    /// Le planning suit : la journée passe en maladie, et le créneau n'attend plus de réponse.
    @ViewBuilder
    private func sickDay(_ shift: ShiftFact, facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let title: String = DonneesText.dayTitle(shift.start, calendar: calendar)
        PLTListGroup {
            if PlanningWeekRules.isOnLeave(shift, leaves: facts.leaves, calendar: calendar) {
                PLTRow(symbol: "checkmark", title: "Noté malade, \(title)", showsSeparator: false)
            } else {
                PLTRow(symbol: "cross.case.fill", title: "Me noter malade, \(title)", showsSeparator: false) {
                    PlanningActions.addLeave(from: shift.start, to: shift.start, kind: LeaveKindChoice.sick.rawValue, note: "", employerUID: nil,
                                             message: "Noté malade", context: context, undo: undoCenter)
                }
            }
        }
    }

    private func bubble(_ written: String, kind: WorkMessageKind) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 32)
            TextField("Ton message", text: Binding<String>(get: { typed ?? written }, set: { typed = $0 }), axis: .vertical)
                .font(.body)
                .foregroundStyle(palette.accentOn)
                .tint(palette.accentOn)
                .padding(.vertical, 14)
                .padding(.leading, 18)
                .padding(.trailing, 25)
                .background(palette.accent, in: ChatBubble(isMine: true))
        }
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
    private func send(_ text: String) -> some View {
        if let person = person, let url = ContratDocs.messageURL(phone: person.phone, text: text) {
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
