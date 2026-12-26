import SwiftUI

/// Collègues lus sur un planning ou saisis à la main : avec qui la prochaine fois, puis les créneaux et l'équipe.
struct EchTeamView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var team: [EchMember] = []
    @State private var name: String = ""
    @State private var message: String = ""
    @State private var week: Date = Date()
    @State private var feedback: String? = nil
    @State private var isAdding: Bool = false
    @AppStorage(TeamImport.key) private var fromPlanning: String = ""

    var body: some View {
        FactsReader { facts in
            screen(facts.withoutLeaveShifts(calendar: Calendar.current).shifts.filter { $0.activity == .work && $0.end > Date() })
        }
        .onAppear { team = EchStores.team.load(defaultValue: []) }
        .sheet(isPresented: $isAdding) {
            ToolSheet("Horaires d'une personne", close: "Annuler") { form }
                .scrollDismissesKeyboard(.interactively)
        }
    }

    private func screen(_ upcoming: [ShiftFact]) -> some View {
        PLTHeroScreen(title: "Mon équipe") {
            hero(upcoming.first)
        } content: {
            if let feedback = feedback, !isAdding { ToolNote(feedback) }
            if !team.isEmpty {
                TeamDays(team: team, mine: upcoming)
                shifts(Array(upcoming.prefix(5)))
                members
            } else {
                NavigationLink {
                    PlanningImportView(week: Date())
                } label: {
                    Label("Lire un planning d'équipe", systemImage: "camera")
                }
                .buttonStyle(.pltSecondary)
            }
            PLTCard {
                Toggle("Remplir avec mes plannings importés", isOn: Binding<Bool>(
                    get: { fromPlanning == TeamImport.yes },
                    set: { (on: Bool) in fromPlanning = on ? TeamImport.yes : TeamImport.no }))
                    .frame(minHeight: 44)
            }
        } bar: {
            DOAddButton(title: "Ajouter des horaires") {
                feedback = nil
                isAdding = true
            }
        }
    }

    /// Avec qui tu travailles la prochaine fois.
    @ViewBuilder
    private func hero(_ next: ShiftFact?) -> some View {
        if team.isEmpty {
            CrewFaces(names: [])
            ToolHeadline("Personne dans ton équipe")
        } else if let shift = next {
            let mates: [String] = EchTeamRules.present(team, start: shift.start, end: shift.end)
            PLTHeroCaption("\(DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current))), \(HorText.span(shift.start, shift.end))")
            if !mates.isEmpty { CrewFaces(names: mates) }
            ToolHeadline(mates.isEmpty ? "Personne de connu" : "Avec \(mates.joined(separator: ", "))")
        } else {
            ToolHeadline("Aucun créneau à venir de ton côté")
        }
    }

    @ViewBuilder
    private func shifts(_ upcoming: [ShiftFact]) -> some View {
        if upcoming.isEmpty {
            NavigationLink {
                PlanningImportView(week: Date())
            } label: {
                Text("Importer un planning")
            }
            .buttonStyle(.pltSecondary)
        } else {
            PLTListGroup {
                ForEach(upcoming) { shift in
                    row(shift)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ shift: ShiftFact) -> some View {
        let mates: [String] = EchTeamRules.present(team, start: shift.start, end: shift.end)
        let free: [String] = EchTeamRules.free(team, on: shift.start, calendar: Calendar.current)
        let title: String = "\(DonneesText.capitalized(DonneesText.nearDay(shift.start, calendar: Calendar.current))), \(HorText.span(shift.start, shift.end))"
        let with: String = mates.isEmpty ? "Personne de connu" : "Avec \(mates.joined(separator: ", "))"
        let subtitle: String = free.isEmpty ? with : "\(with)\nPeut-être libre : \(free.joined(separator: ", "))"
        DOMenuRow(title: title, subtitle: subtitle) {
            ShareLink(item: "Salut ! Tu pourrais prendre ou échanger mon créneau du \(title) ?") {
                Label("Demander un échange", systemImage: "square.and.arrow.up")
            }
        }
    }

    private var form: some View {
        PLTCard {
            PLTTextField("Prénom ou initiales", text: $name).textFieldStyle(.plt)
            EchNamePills(name: $name)
            PLTDateRow("Semaine", date: $week)
            PLTTextField("Lundi 9h-17h, mardi 9h-13h", text: $message, axis: .vertical)
                .lineLimit(3...10)
                .textFieldStyle(.plt)
            Button("Enregistrer") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || message.isEmpty)
            if let feedback = feedback { ToolNote(feedback) }
            Text("Reste sur cet iPhone, jamais exporté.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var members: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Équipe")
            PLTListGroup {
                ForEach(team) { member in
                    DOMenuRow(title: member.name, subtitle: nextSlots(member)) {
                        Button("Ajouter une semaine") {
                            name = member.name
                            feedback = nil
                            isAdding = true
                        }
                        Button("Effacer", role: .destructive) { remove(member) }
                    }
                }
            }
        }
    }

    private func nextSlots(_ member: EchMember) -> String {
        let next: [EchTeamSlot] = EchTeamRules.upcoming(member, after: Date())
        if next.isEmpty { return "Aucun créneau à venir" }
        return next.map { "\(HorText.day($0.start)), \(HorText.span($0.start, $0.end))" }.joined(separator: "\n")
    }

    private func add() {
        let calendar: Calendar = Calendar.current
        let read: PlanningMessageParser.Result = PlanningMessageParser.read(message, week: week, calendar: calendar, names: [name])
        if read.entries.isEmpty {
            feedback = "Je n'ai compris aucun horaire."
            return
        }
        var weeks: [Date: [EchTeamSlot]] = [:]
        for entry in read.entries {
            let monday: Date = PlanningRules.weekStart(for: entry.day, calendar: calendar)
            for r in entry.ranges {
                weeks[monday, default: []].append(EchTeamSlot(start: ScheduleTextParser.date(day: entry.day, minutes: r.startMinutes, calendar: calendar),
                                         end: ScheduleTextParser.date(day: entry.day, minutes: r.endMinutes, calendar: calendar)))
            }
        }
        for (monday, slots) in weeks { team = EchTeamRules.merging(team, name: name, monday: monday, slots: slots, calendar: calendar) }
        EchStores.team.save(team)
        feedback = "\(DonneesText.plural(weeks.values.reduce(0) { $0 + $1.count }, "créneau retenu", "créneaux retenus")), \(DonneesText.plural(read.skippedLines.count, "ligne ignorée", "lignes ignorées"))."
        message = ""
        isAdding = false
    }

    private func remove(_ member: EchMember) {
        team.removeAll { $0.id == member.id }
        EchStores.team.save(team)
        undoCenter?.register(message: "\(member.name) effacé") {
            var all: [EchMember] = EchStores.team.load(defaultValue: [])
            all.append(member)
            EchStores.team.save(all)
            team = all
        }
    }
}
