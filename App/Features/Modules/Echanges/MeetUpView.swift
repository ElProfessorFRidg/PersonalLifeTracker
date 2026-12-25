import SwiftUI
import SwiftData

/// Module meet_up : deux plannings comparés d'un iPhone à l'autre, sans compte ni serveur.
struct MeetUpView: View {
    var body: some View {
        FactsReader { (facts: AppFacts) in MeetUpBody(facts: facts) }
    }
}

private struct MeetUpBody: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(FirstName.key) private var typedName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    let facts: AppFacts

    @State private var data: MeetData = MeetData.load()
    @State private var pickedID: Int? = nil
    @State private var isUnread: Bool = false
    @State private var nameDraft: String = ""

    private var calendar: Calendar { return Calendar.current }
    private var name: String? { return FirstName.shown(typed: typedName, planning: planningNames) }

    var body: some View {
        let now: Date = Date()
        let mine: MeetCode = MeetReader.mine(facts: facts, name: name ?? "", active: modules.enabledIDs, now: now, calendar: calendar)
        let friends: [MeetFriend] = data.friends.filter { $0.isOn && !$0.isOver(now: now, calendar: calendar) }
        let codes: [MeetCode] = friends.compactMap { $0.code }
        let isKnown: Bool = mine.days.contains { $0 != nil }
        let slots: [MeetSlot] = codes.isEmpty || !isKnown ? [] : MeetUp.all([mine] + codes, now: now, calendar: calendar)
        let slot: MeetSlot? = slots.first { $0.id == pickedID } ?? MeetUp.best(slots, now: now, calendar: calendar)
        PLTHeroScreen(title: "On se voit quand ?") {
            if !isKnown {
                ToolHeadline("Ton planning est vide")
                HorImportButton()
            } else if codes.isEmpty {
                ToolHeadline("Fais scanner ton code")
                plate(mine)
            } else if let slot = slot {
                PLTHeroCaption("Toi et \(MeetUp.people(friends.map { $0.name }))")
                ToolHeadline("\(MeetUp.dayText(slot.day, now: now, calendar: calendar)), \(MeetUp.hoursText(slot))")
                    .contentTransition(.opacity)
                MeetRails(people: people(mine, friends, day: slot.day), slot: slot)
                    .id("\(slot.id)-\(friends.map { $0.id }.joined())")
                    .padding(.vertical, Theme.Spacing.xs)
                PLTPair {
                    ShareLink(item: MeetUp.proposal(slot, now: now, calendar: calendar)) { Text("Proposer") }
                        .buttonStyle(.pltPrimary)
                    Button("Noter") { note(slot, with: friends) }
                        .buttonStyle(.pltSecondary)
                        .accessibilityLabel("Noter ce moment au planning")
                }
            } else {
                PLTHeroCaption("Toi et \(MeetUp.people(friends.map { $0.name }))")
                ToolHeadline("Aucun moment en commun")
            }
        } content: {
            if isUnread { PLTBanner(kind: .error, title: "Pas de code dans ce message") }
            if !data.friends.isEmpty { friendChips(now: now) }
            if !slots.isEmpty { days([mine] + codes, slot: slot, now: now) }
            if slots.count > 1 { list(slots, slot: slot, now: now) }
            if isKnown {
                exchange(mine, now: now)
                if !codes.isEmpty { plate(mine) }
            }
        }
        .sensoryFeedback(.success, trigger: data.friends.count) { (old: Int, new: Int) in new > old }
        .sensoryFeedback(.selection, trigger: pickedID)
        // Un code scanné pendant que l'écran est ouvert.
        .onChange(of: AppEntry.shared.receivedCodes) { _, _ in reload() }
    }

    private func reload() {
        withAnimation(.snappy) {
            data = MeetData.load()
            pickedID = nil
            isUnread = false
        }
    }

    private func change(_ edit: (inout MeetData) -> Void) {
        withAnimation(.snappy) {
            edit(&data)
            pickedID = nil
        }
        data.save()
    }

    // MARK: Les gens

    private func people(_ mine: MeetCode, _ friends: [MeetFriend], day: Int) -> [MeetRails.Person] {
        let others: [(String, UInt32)] = friends.map { (friend: MeetFriend) -> (String, UInt32) in
            (friend.name.isEmpty ? "Ton pote" : friend.name, friend.code?.mask(on: day) ?? 0)
        }
        return ([("Toi", mine.mask(on: day) ?? 0)] + others).enumerated().map { MeetRails.Person(id: $0.offset, name: $0.element.0, busy: $0.element.1) }
    }

    private func friendChips(now: Date) -> some View {
        DOFlowLayout {
            ForEach(data.friends) { (friend: MeetFriend) in
                let isOver: Bool = friend.isOver(now: now, calendar: calendar)
                let shown: String = friend.name.isEmpty ? "Ton pote" : friend.name
                Button {
                    change { (all: inout MeetData) in
                        guard let index = all.friends.firstIndex(where: { $0.id == friend.id }) else { return }
                        all.friends[index].isOn.toggle()
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: isOver ? "clock.arrow.circlepath" : (friend.isOn ? "checkmark" : "plus")).font(.caption.weight(.bold))
                        Text(isOver ? "\(shown), périmé" : shown).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .foregroundStyle(friend.isOn && !isOver ? palette.accentOn : palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                    .frame(minHeight: 44)
                    .background(friend.isOn && !isOver ? palette.accent : palette.fill, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.pltTap)
                .disabled(isOver)
                .contextMenu {
                    Button("Retirer \(shown)", systemImage: "trash", role: .destructive) { remove(friend) }
                }
                .accessibilityAddTraits(friend.isOn ? .isSelected : [])
                .accessibilityAction(named: "Retirer") { remove(friend) }
            }
        }
    }

    private func remove(_ friend: MeetFriend) {
        change { $0.friends.removeAll { $0.id == friend.id } }
        undoCenter?.register(message: "\(friend.name.isEmpty ? "Code" : friend.name) retiré") {
            change { $0.friends.append(friend) }
        }
    }

    // MARK: Les deux semaines

    private func days(_ codes: [MeetCode], slot: MeetSlot?, now: Date) -> some View {
        let all: [Int] = MeetUp.days(from: now, calendar: calendar)
        return PLTCard {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Array(all.enumerated()), id: \.element) { (index: Int, day: Int) in
                    let found: [MeetSlot] = MeetUp.slots(codes, day: day, now: now, calendar: calendar)
                    let isKnown: Bool = MeetUp.freeMask(codes, day: day, now: now, calendar: calendar) != nil
                    Button { withAnimation(.snappy) { pickedID = found.max { $0.hours < $1.hours }?.id } } label: {
                        MeetDayCell(date: MeetCode.date(day, calendar: calendar), hours: found.reduce(0) { $0 + $1.hours }, isKnown: isKnown,
                                    isPicked: slot?.day == day, index: index, calendar: calendar)
                    }
                    .buttonStyle(.pltTap)
                    .disabled(found.isEmpty)
                    .accessibilityLabel(MeetUp.dayText(day, now: now, calendar: calendar))
                    .accessibilityValue(!isKnown ? "Planning inconnu" : (found.isEmpty ? "Rien en commun" : found.map { MeetUp.hoursText($0) }.joined(separator: ", ")))
                }
            }
            .id(codes.map { $0.token }.joined())
        }
    }

    private func list(_ slots: [MeetSlot], slot: MeetSlot?, now: Date) -> some View {
        let shown: [MeetSlot] = Array(slots.prefix(8))
        return PLTListGroup {
            ForEach(shown) { (one: MeetSlot) in
                Button { withAnimation(.snappy) { pickedID = one.id } } label: {
                    PLTRow(title: MeetUp.dayText(one.day, now: now, calendar: calendar), value: MeetUp.hoursText(one), showsSeparator: one.id != shown.last?.id)
                }
                .buttonStyle(.pltRow)
                .accessibilityAddTraits(slot?.id == one.id ? .isSelected : [])
            }
        }
    }

    // MARK: Donner et recevoir

    @ViewBuilder
    private func plate(_ mine: MeetCode) -> some View {
        PLTCodePlate(text: mine.link, summary: "Code de ton planning, à faire scanner")
            .frame(maxWidth: 300)
            .frame(maxWidth: .infinity)
    }

    private func exchange(_ mine: MeetCode, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if name == nil {
                PLTTextField("Ton prénom", text: $nameDraft)
                    .textFieldStyle(.plt)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .onSubmit { typedName = FirstName.cleaned(nameDraft) }
            }
            PLTPair {
                ShareLink(item: MeetUp.invitation(mine, now: now, calendar: calendar)) { Label("Envoyer", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.pltSecondary)
                PasteButton(payloadType: String.self) { (strings: [String]) in receive(strings.first ?? "") }
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
        }
    }

    private func receive(_ text: String) {
        guard let code = MeetCode.find(in: text) else {
            withAnimation(.snappy) { isUnread = true }
            return
        }
        isUnread = false
        change { $0.receive(code) }
    }

    /// Trois heures au plus : la suite se règle dans le planning.
    private func note(_ slot: MeetSlot, with friends: [MeetFriend]) {
        guard SessionControls.acceptsTap() else { return }
        let start: Date = slot.start(calendar)
        let shift: PlannedShift = PlannedShift(start: start, end: min(slot.end(calendar), start.addingTimeInterval(3 * 3600)), activity: .personal,
                                               source: StudySlotsRules.reservedSource, note: "Avec \(MeetUp.people(friends.map { $0.name }))")
        context.insert(shift)
        context.saveOrReport()
        let uid: UUID = shift.uid
        let ctx: ModelContext = context
        undoCenter?.register(message: "Noté au planning") {
            let all: [PlannedShift] = (try? ctx.fetch(FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.uid == uid }))) ?? []
            for one in all { ctx.delete(one) }
            ctx.saveOrReport()
        }
    }
}

/// Un jour des deux semaines : la jauge monte avec les heures libres en commun.
private struct MeetDayCell: View {
    @Environment(\.palette) private var palette
    @State private var isIn: Bool = false
    let date: Date
    let hours: Double
    let isKnown: Bool
    let isPicked: Bool
    let index: Int
    let calendar: Calendar

    var body: some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 0) {
            Text(String(DonneesText.dayTitle(date, calendar: calendar).prefix(1)).uppercased())
                .font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textSecondary)
            Text("\(calendar.component(.day, from: date))")
                .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(isKnown ? palette.textPrimary : palette.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .background {
            GeometryReader { (box: GeometryProxy) in
                Rectangle().fill(palette.success.opacity(0.3))
                    .frame(height: isIn ? box.size.height * CGFloat(min(1, hours / 16)) : 0)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .pltAnimation(.spring(duration: 0.5, bounce: 0.2).delay(Double(index) * 0.025), value: isIn)
            }
            .background(isKnown ? palette.fill.opacity(0.6) : Color.clear)
            .clipShape(shape)
        }
        .overlay {
            if isPicked { shape.strokeBorder(palette.success, lineWidth: 2) }
            else if !isKnown { shape.strokeBorder(palette.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
        }
        .contentShape(Rectangle())
        .onAppear { isIn = true }
    }
}

/// Mes heures prises sur deux semaines. Un jour de congé est libre : on ne travaille pas dessus.
enum MeetReader {
    static func mine(facts: AppFacts, name: String, active: Set<String>, now: Date, calendar: Calendar) -> MeetCode {
        let first: Date = calendar.startOfDay(for: now)
        let week: DateInterval = FactPeriods.week(first, calendar: calendar)
        let end: Date = calendar.date(byAdding: .day, value: 21, to: week.start) ?? now
        let range: DateInterval = DateInterval(start: week.start, end: end)
        func isOff(_ day: Date) -> Bool {
            return facts.leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
        }
        let shifts: [ShiftFact] = facts.shifts(in: range).filter { !($0.activity == .work && isOff($0.start)) }
        let classes: [ClassSlot] = ClassDayReader.classes(facts: facts, from: week.start, days: 21, calendar: calendar)
        var busy: [DateInterval] = shifts.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        busy += classes.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        for block in HorStores.activeBlocks(active.contains("blocked_periods")) where block.isHard {
            busy += HorBlockedRules.intervals(block, in: range, calendar: calendar).map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        }
        if active.contains("calendar_constraints") {
            let state: EchCalendarState = EchStores.calendar.load(defaultValue: EchCalendarState())
            busy += EchCalendarRules.intervals(state, hard: true).map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        }
        // Une semaine est connue dès qu'un créneau de taf ou un cours y est posé.
        let posed: [Date] = shifts.filter { $0.activity != .personal }.map { $0.start }
        let weeks: Set<Date> = Set((posed + classes.map { $0.start }).map { FactPeriods.week($0, calendar: calendar).start })
        return MeetCode.make(name: name, busy: busy, now: now, calendar: calendar) { (day: Date) -> Bool in
            weeks.contains(FactPeriods.week(day, calendar: calendar).start) || isOff(day)
        }
    }
}
