import SwiftUI

struct HorNoticeView: View {
    @Environment(\.palette) private var palette
    @AppStorage("plt.notice_check.days") private var days: Int = HorNoticeLaw.defaultWorkingDays
    @AppStorage("plt.notice_check.accepted") private var accepted: String = ""
    @AppStorage("plt.notice_check.received") private var receivedRaw: Double = 0

    var body: some View {
        PLTScreen(title: "Délai de prévenance") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    /// 0 : on prend la date à laquelle le créneau a été enregistré.
    private func received(_ shift: ShiftFact) -> Date {
        return receivedRaw > 0 ? Date(timeIntervalSince1970: receivedRaw) : shift.createdAt
    }

    private func short(_ facts: AppFacts) -> [ShiftFact] {
        let ignored: Set<String> = Set(accepted.split(separator: ",").map(String.init))
        return facts.shifts.filter { (s: ShiftFact) -> Bool in
            return s.activity == .work && s.start > Date() && !ignored.contains(s.id.uuidString)
                && s.source != "rotation"
                && HorNoticeRules.workingDays(received: received(s), shiftStart: s.start, calendar: Calendar.current) < days
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let contract: ContractFact? = facts.contract(on: Date(), calendar: Calendar.current)
        if let contract = contract, contract.weeklyHours >= HorNoticeLaw.fullTimeWeeklyHours {
            PLTBanner(kind: .info, title: "Ton contrat est à temps plein",
                      message: "La règle des 7 jours vise le temps partiel. Regarde ta convention, puis règle ton délai ci-dessous si elle en prévoit un.")
        }
        let list: [ShiftFact] = short(facts)
        if facts.shifts.isEmpty {
            HorNoPlanningCard(message: "Sans planning, je n'ai aucun préavis à vérifier.")
        } else if list.isEmpty {
            PLTCard { Text("Aucun créneau à venir sous les \(days) jours ouvrés.").font(.headline) }
        }
        ForEach(list) { shift in
            row(shift)
        }
        settingsCard
    }

    private func row(_ shift: ShiftFact) -> some View {
        let notice: Int = HorNoticeRules.workingDays(received: received(shift), shiftStart: shift.start, calendar: Calendar.current)
        return PLTCard {
            Text("\(HorText.day(shift.start)), \(HorText.span(shift.start, shift.end))").font(.headline)
            Text("Annoncé \(notice) jour(s) ouvré(s) avant, ton repère est \(days). Des exceptions existent (accord, urgence, volontariat).")
                .font(.subheadline)
            ShareLink(item: HorNoticeRules.draft(shiftStart: shift.start, days: notice, calendar: Calendar.current)) {
                Label("Message poli (brouillon)", systemImage: "square.and.arrow.up").frame(minHeight: 44)
            }
            Button("J'ai accepté volontairement") { accepted += accepted.isEmpty ? shift.id.uuidString : ",\(shift.id.uuidString)" }
                .frame(minHeight: 44)
        }
    }

    private var settingsCard: some View {
        PLTCard {
            Stepper("Mon repère : \(days) jours ouvrés", value: $days, in: 1...30)
            Toggle("Saisir la date de réception", isOn: Binding(get: { receivedRaw > 0 }, set: { receivedRaw = $0 ? Date().timeIntervalSince1970 : 0 }))
            if receivedRaw > 0 {
                DatePicker("Planning reçu le", selection: Binding(get: { Date(timeIntervalSince1970: receivedRaw) },
                                                                  set: { receivedRaw = $0.timeIntervalSince1970 }),
                           displayedComponents: .date)
            }
            Text("À vérifier : temps partiel sans accord collectif, \(HorNoticeLaw.defaultWorkingDays) jours ouvrés (L3123-31). Un accord peut descendre jusqu'à \(HorNoticeLaw.floorWorkingDays) (L3123-24). Relevé le \(HorNoticeLaw.checkedOn) sur des sources non officielles. Ce n'est pas un conseil juridique.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            if let url = URL(string: HorNoticeLaw.sourceURL) {
                Link("Voir la source", destination: url).frame(minHeight: 44)
            }
        }
    }
}
