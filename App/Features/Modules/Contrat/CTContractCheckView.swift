import SwiftUI

/// Liste de contrôle remplie à la main (pas de scan). Rien n'est gardé sauf si tu l'enregistres dans le journal.
struct CTContractCheckView: View {
    @Environment(ModuleStore.self) private var modules
    @State private var statuses: [String: String] = [:]
    @State private var rateText: String = ""
    @State private var isCDD: Bool = false
    @State private var start: Date = Date()
    @State private var end: Date = Date().addingTimeInterval(90 * 86_400)
    @State private var trialDays: Int = 0
    @State private var saved: Bool = false

    var body: some View {
        PLTScreen(title: "Avant de signer") {
            rateCard
            trialCard
            checklistCard
            questionsCard
        }
    }

    private var rate: Double? {
        return Double(rateText.replacingOccurrences(of: ",", with: "."))
    }

    private var rateCard: some View {
        PLTCard {
            TextField("Taux horaire brut proposé", text: $rateText).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
            if let below = ContratDocs.isBelowSmic(rate: rate) {
                PLTBanner(kind: below ? .warning : .info,
                          title: below ? "Sous le SMIC général" : "Au moins égal au SMIC",
                          message: "SMIC brut : \(String(format: "%.2f", ContratLaw.smicHourlyGross)) depuis le \(ContratLaw.smicSince) (hors Mayotte). Avant 18 ans ou en alternance, un autre minimum peut s'appliquer. À vérifier.")
            }
            CTSourceLink(source: ContratLaw.smicSource)
        }
    }

    private var trialCard: some View {
        PLTCard {
            Toggle("C'est un CDD", isOn: $isCDD)
            if isCDD {
                DatePicker("Début", selection: $start, displayedComponents: .date)
                DatePicker("Fin", selection: $end, in: start..., displayedComponents: .date)
            }
            Stepper(trialDays == 0 ? "Essai : pas saisi" : "Essai : \(trialDays) jours", value: $trialDays, in: 0...120)
            if isCDD {
                let maximum: Int = ContratDocs.cddTrialMaxDays(start: start, end: end, calendar: Calendar.current)
                CTNote(text: "Repère : 1 jour par semaine, soit environ \(maximum) jours au plus pour ces dates.")
                if trialDays > maximum {
                    PLTBanner(kind: .warning, title: "Essai plus long que le repère", message: "Pose la question avant de signer.")
                }
                CTNote(text: "Prime de fin de CDD : en général au moins \(ContratLaw.cddEndPercent) % du brut total, avec des exceptions (contrat saisonnier, job pendant les vacances d'étudiant, entre autres).")
                CTSourceLink(source: ContratLaw.cddEndSource)
            } else {
                CTNote(text: "Repère CDI : 2 mois au plus pour un employé ou un ouvrier, renouvelable une fois si c'est prévu.")
            }
            CTSourceLink(source: ContratLaw.trialSource)
        }
    }

    private var checklistCard: some View {
        PLTCard {
            Text("Dans le contrat ?").font(.headline)
            ForEach(ContratDocs.checklist, id: \.id) { item in
                VStack(alignment: .leading) {
                    Text(item.title).font(.subheadline)
                    Picker(item.title, selection: status(item.id)) {
                        Text("Présent").tag("present")
                        Text("Absent").tag("absent")
                        Text("À vérifier").tag("check")
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    private var questionsCard: some View {
        let draft: String = ContratDocs.questionsDraft(statuses: statuses)
        return PLTCard {
            Text("Questions à poser").font(.headline)
            if draft.isEmpty {
                CTNote(text: "Tout est coché présent.")
            } else {
                Text(draft).font(.subheadline).textSelection(.enabled)
                ShareLink("Partager le brouillon", item: draft).frame(minHeight: 44)
            }
            if modules.isActive("contract_journal") {
                Button(saved ? "Enregistré dans le journal" : "Enregistrer dans le journal") { saveReport(draft) }
                    .frame(minHeight: 44)
                    .disabled(saved)
            }
            CTNote(text: "Ce n'est pas un avis juridique. Repères relevés le \(ContratLaw.checkedOn), à vérifier avec ta convention.")
        }
    }

    private func status(_ id: String) -> Binding<String> {
        return Binding<String>(get: { statuses[id] ?? "check" }, set: { statuses[id] = $0; saved = false })
    }

    private func saveReport(_ draft: String) {
        var entries: [CTJournalEntry] = CTJournalView.store.load(defaultValue: [])
        entries.append(CTJournalEntry(date: Date(), kind: "Note", title: "Vérification avant signature",
                                      note: draft.isEmpty ? "Tous les points présents." : draft))
        saved = CTJournalView.store.save(entries)
    }
}
