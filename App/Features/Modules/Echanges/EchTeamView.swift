import SwiftUI

struct EchTeamView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var team: [EchMember] = []
    @State private var name: String = ""
    @State private var message: String = ""
    @State private var week: Date = Date()
    @State private var feedback: String? = nil

    var body: some View {
        PLTScreen(title: "Mon équipe") {
            FactsReader { facts in
                shifts(facts)
            }
            form
            members
        }
        .onAppear { team = EchStores.team.load(defaultValue: []) }
    }

    @ViewBuilder
    private func shifts(_ facts: AppFacts) -> some View {
        let upcoming: [ShiftFact] = Array(facts.shifts.filter { $0.activity == .work && $0.end > Date() }.prefix(5))
        if team.isEmpty {
            PLTCard { Text("Ajoute les horaires d'un ou une collègue ci-dessous pour voir avec qui tu bosses.").font(.subheadline) }
        } else if upcoming.isEmpty {
            HorNoPlanningCard(message: "Aucun créneau à venir de ton côté.")
        } else {
            ForEach(upcoming) { shift in
                card(shift)
            }
        }
    }

    private func card(_ shift: ShiftFact) -> some View {
        let mates: [String] = EchTeamRules.present(team, start: shift.start, end: shift.end)
        let free: [String] = EchTeamRules.free(team, on: shift.start, calendar: Calendar.current)
        let when: String = Formatting.dayTitle(shift.start, calendar: Calendar.current)
        return PLTCard {
            Text("\(when), \(HorText.span(shift.start, shift.end))").font(.headline)
            Text(mates.isEmpty ? "Personne de connu en même temps." : "Avec : \(mates.joined(separator: ", "))")
                .font(.subheadline)
            if !free.isEmpty {
                Text("Pas prévus ce jour-là d'après le planning, à confirmer : \(free.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                ShareLink(item: "Salut ! Tu pourrais prendre ou échanger mon créneau du \(when), \(HorText.span(shift.start, shift.end)) ?") {
                    Label("Demander un échange", systemImage: "square.and.arrow.up").frame(minHeight: 44)
                }
            }
        }
    }

    private var form: some View {
        PLTCard {
            Text("Retenir les horaires d'une personne").font(.headline)
            TextField("Prénom ou initiales", text: $name).textFieldStyle(.roundedBorder)
            DatePicker("Semaine", selection: $week, displayedComponents: .date)
            TextField("Lundi 9h-17h, un jour par ligne", text: $message, axis: .vertical)
                .lineLimit(3...10)
                .textFieldStyle(.roundedBorder)
            Button("Retenir") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || message.isEmpty)
            if let feedback = feedback { Text(feedback).font(.footnote) }
            Text("Gardé sur ton iPhone seulement, jamais partagé ni exporté.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private var members: some View {
        if !team.isEmpty {
            PLTListGroup {
                ForEach(team) { member in
                    PLTRow(symbol: "person.fill", tone: .neutral, title: member.name,
                           subtitle: "\(member.slots.count) créneau(x). Touche pour effacer.",
                           action: { remove(member) })
                }
            }
        }
    }

    private func add() {
        let calendar: Calendar = Calendar.current
        let read: PlanningMessageParser.Result = PlanningMessageParser.read(message, week: week, calendar: calendar)
        if read.entries.isEmpty {
            feedback = "Je n'ai compris aucun horaire."
            return
        }
        var slots: [EchTeamSlot] = []
        for entry in read.entries {
            for r in entry.ranges {
                slots.append(EchTeamSlot(start: ScheduleTextParser.date(day: entry.day, minutes: r.startMinutes, calendar: calendar),
                                         end: ScheduleTextParser.date(day: entry.day, minutes: r.endMinutes, calendar: calendar)))
            }
        }
        team = EchTeamRules.merging(team, name: name, monday: PlanningRules.weekStart(for: week, calendar: calendar),
                                    slots: slots, calendar: calendar)
        EchStores.team.save(team)
        feedback = "\(slots.count) créneau(x) retenu(s), \(read.skippedLines.count) ligne(s) ignorée(s)."
        message = ""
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
