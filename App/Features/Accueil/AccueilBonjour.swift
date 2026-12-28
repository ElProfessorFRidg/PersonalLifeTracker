import SwiftUI

/// Tête de l'Accueil : le jour, « Bonjour Léa », et une phrase qui part de ce qui se passe vraiment. Les boutons ronds à droite.
struct AccueilBonjour<Buttons: View>: View {
    let input: MotsInput
    private let buttons: Buttons

    @AppStorage(FirstName.key) private var typed: String = ""
    @AppStorage(FirstName.planningKey) private var planning: String = ""
    @AppStorage(FirstName.askedKey) private var hasAnswered: Bool = false
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isAsking: Bool = false
    @State private var draft: String = ""
    /// Phrases touchées depuis l'ouverture.
    @State private var turn: Int = 0

    init(input: MotsInput, @ViewBuilder buttons: () -> Buttons) {
        self.input = input
        self.buttons = buttons()
    }

    /// Le mode démo se montre à quelqu'un d'autre : pas de prénom.
    private var name: String? {
        return DemoMode.shared.isOn ? nil : FirstName.shown(typed: typed, planning: planning)
    }

    private var guess: String? { return FirstName.guess(planning: planning)?.name }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    PLTHeroCaption(AccueilRules.title(input.now, calendar: input.calendar))
                    Text(AccueilMots.hello(name: name, now: input.now, calendar: input.calendar))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: Theme.Spacing.s)
                buttons
            }
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                Text(AccueilMots.phrase(input, turn: turn))
                    .font(.system(.title3, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .pltAnimation(.smooth(duration: 0.25), value: turn)
                    .contentShape(Rectangle())
                    .onTapGesture { nextPhrase() }
                    .sensoryFeedback(.selection, trigger: turn)
                // Le jour d'une fête, son dessin.
                if let feast = AccueilMots.feast(input), !typeSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                    FeastObject(kind: feast, side: 88)
                }
            }
            if name == nil && !hasAnswered && !DemoMode.shared.isOn { ask }
        }
        .alert("Ton prénom ?", isPresented: $isAsking) {
            TextField(guess ?? "Prénom", text: $draft)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
            Button("OK") { save() }
            Button("Pas maintenant", role: .cancel) { hasAnswered = true }
        }
    }

    private var ask: some View {
        HStack(spacing: 0) {
            Button {
                draft = ""
                isAsking = true
            } label: {
                Text("Ton prénom ?")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize()
                    .padding(.leading, Theme.Spacing.m)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            Button { withAnimation(.snappy) { hasAnswered = true } } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .accessibilityLabel("Ne plus demander ton prénom")
        }
        .foregroundStyle(palette.heroOn)
        .background(PLTHeroColors(tone: .neutral, palette: palette).well, in: Capsule())
    }

    /// Toucher la phrase en donne une autre. Toutes lues, ou douze de suite : les pièces tombent.
    private func nextPhrase() {
        turn += 1
        if turn % max(2, min(12, AccueilMots.count(input))) == 0 { NotificationCenter.default.post(name: .pltRain, object: nil) }
    }

    /// Champ laissé vide : le prénom grisé est le bon.
    private func save() {
        let own: String = FirstName.cleaned(draft)
        typed = own.isEmpty ? (guess ?? "") : own
        hasAnswered = true
    }
}

extension AccueilData {
    /// Ce que la phrase du haut a besoin de savoir.
    func mots(isPaused: Bool, isRough: Bool, isFirstDay: Bool) -> MotsInput {
        let today: Date = calendar.startOfDay(for: now)
        let live: SessionFact? = facts.running
        return MotsInput(now: now, calendar: calendar, running: live, isPaused: isPaused,
                         plannedEnd: live.flatMap { DaySummary.plannedEnd(sessionStart: $0.start, activity: $0.activity, shifts: planned, now: now) },
                         idle: idle, next: slots.first(where: { $0.start > now }), usual: usual, doneMinutes: (nightSeconds ?? work.seconds + study.seconds) / 60, isBetweenServices: work.seconds >= 3600,
                         isAfterClasses: AccueilRules.isAfterClasses(slots, now: now, calendar: calendar), weekGap: week.gap,
                         leave: facts.leaves.first(where: { calendar.startOfDay(for: $0.startDay) <= today && calendar.startOfDay(for: $0.endDay) >= today }),
                         nextLeave: facts.leaves.filter { $0.kind == LeaveKindChoice.paid.rawValue && calendar.startOfDay(for: $0.startDay) > today }.min { $0.startDay < $1.startDay },
                         contract: facts.job(on: now, calendar: calendar), isRough: isRough, isFirstDay: isFirstDay,
                         isAfterNight: AccueilMots.isAfterNight(facts.sessions, now: now, calendar: calendar),
                         finished: FinishedContract.last(facts, now: now, calendar: calendar) ?? FinishedContract.afterLastService(facts, now: now, calendar: calendar),
                         lastService: FinishedContract.lastService(facts, now: now, calendar: calendar),
                         debut: NewJobDay.of(facts, now: now, calendar: calendar),
                         comeback: LeaveReturn.of(facts, now: now, calendar: calendar),
                         lexique: lexique)
    }
}
