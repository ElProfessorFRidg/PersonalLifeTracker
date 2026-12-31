import SwiftUI
import UIKit

/// Liste de contrôle, remplie par une photo du contrat ou à la main. Rien n'est gardé sauf si tu l'enregistres dans le journal.
struct CTContractCheckView: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @State private var statuses: [String: String] = [:]
    @State private var rateText: String = ""
    @State private var isCDD: Bool = false
    @State private var start: Date = Date()
    @State private var end: Date = Date().addingTimeInterval(90 * 86_400)
    @State private var trialDays: Int = 0
    /// Le niveau choisi dans la convention du contrat lu.
    @State private var level: String = ""
    @State private var saved: Bool = false
    @State private var reading: ContractReading? = nil
    @State private var isReading: Bool = false
    @State private var addsContract: Bool = false
    /// Cartes triées à la main, la dernière en dernier.
    @State private var sorted: [String] = []

    var body: some View {
        let total: Int = ContratDocs.checklist.count
        let present: Int = ContratDocs.checklist.filter { statuses[$0.id] == "present" }.count
        FonctionPage(title: "Avant de signer", hero: {
            ReponseHero(label: "Dans le contrat", value: present == total ? "Tout est présent" : "\(present) sur \(total)",
                        note: present == total ? nil : "points présents")
            PLTSegmentBar(done: present, total: total)
        }, content: {
            photoCard
            checklistCard
            rateCard
            trialCard
            questionsCard
        })
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: start) { (_: Date, value: Date) in
            if end < value { end = value }
        }
    }

    /// Un point absent de la photo reste « À vérifier » : la lecture a pu le rater.
    private var photoCard: some View {
        PLTCard {
            PLTSectionHeader(title: "Lire le contrat")
            ImageSourceButtons(isBusy: isReading) { (images: [UIImage]) in
                if images.isEmpty { return }
                isReading = true
                Task { @MainActor in
                    let found: ContractReading = await PayslipPhotoService.readContract(images)
                    isReading = false
                    use(found)
                }
            }
            if let reading = reading {
                if reading.hasValues {
                    Button("Ajouter ce contrat à l'app") { addsContract = true }
                        .buttonStyle(.pltPrimary)
                } else {
                    ToolNote("Rien de lisible sur ces pages.")
                }
            }
        }
        .sheet(isPresented: $addsContract) { PremierContratSheet(employer: nil, paper: reading) }
    }

    private func use(_ found: ContractReading) {
        reading = found
        level = ""
        saved = false
        for id in found.present { statuses[id] = "present" }
        sorted.removeAll { found.present.contains($0) }
        if let value = found.hourlyRate { rateText = String(value).replacingOccurrences(of: ".", with: ",") }
        if let kind = found.kind { isCDD = kind == .cdd || kind == .saisonnier }
        if let first = found.start { start = first }
        if let last = found.end { end = last }
        if let days = found.trialDays { trialDays = min(days, 120) }
    }

    private var rate: Double? {
        return PayCalculator.parseAmount(rateText).map { PayMath.double($0) }
    }

    /// La convention écrite sur le contrat photographié.
    private var agreement: ConventionPack? {
        guard let found = reading, found.kind != .stage, found.kind != .apprentissage else { return nil }
        let packs: [ConventionPack] = ConventionCatalog.bundled.packs
        if let code = found.idcc { return packs.first { $0.idcc.flatMap { Int($0) } == code } }
        return found.convention.flatMap { ConventionCatalog.named($0, in: packs) }
    }

    private var rateCard: some View {
        PLTCard {
            ArgentField(label: "Taux horaire brut proposé", text: $rateText,
                        placeholder: ArgentParse.text(cents: Int((ContratLaw.smicHourlyGross * 100).rounded())))
            if reading?.kind == .stage {
                internBanner
            } else if reading?.kind != .apprentissage, let below = ContratDocs.isBelowSmic(rate: rate) {
                PLTBanner(kind: below ? .warning : .info,
                          title: below ? "Sous le SMIC général" : "Au moins égal au SMIC",
                          message: "\(settings.formatMoney(ContratLaw.smicHourlyGross)) brut depuis le \(ContratLaw.smicSince). Autre minimum possible avant 18 ans, en alternance ou à Mayotte.")
            }
            let levels: [PackChoice] = agreement?.choices(for: .minimumRate) ?? []
            if !levels.isEmpty {
                PLTPickerRow("Ton niveau", selection: $level) {
                    Text("Pas précisé").tag("")
                    ForEach(levels) { (one: PackChoice) in Text(one.title).tag(one.id) }
                }
                if let least = levels.first(where: { $0.id == level }), let cents = least.hourlyCents, let value = rate {
                    let isBelow: Bool = Int((value * 100).rounded()) < cents
                    PLTBanner(kind: isBelow ? .warning : .info, title: isBelow ? "Sous le minimum de ta convention" : "Au moins le minimum de ta convention",
                              message: "\(least.source) À vérifier")
                }
            }
            CTSourceLink(source: reading?.kind == .stage ? InternPay.source : ContratLaw.smicSource)
        }
    }

    /// Une convention de stage ne se compare pas au SMIC.
    @ViewBuilder
    private var internBanner: some View {
        let minimum: Int = InternPay.rateCents(on: start, calendar: Calendar.current)
        if let value = rate {
            let isBelow: Bool = Int((value * 100).rounded()) < minimum
            PLTBanner(kind: isBelow ? .warning : .info, title: isBelow ? "Sous le minimum d'un stage" : "Au moins le minimum d'un stage",
                      message: "\(settings.formatMoney(Double(minimum) / 100)) de l'heure au-delà de deux mois. À vérifier")
        }
    }

    private var trialCard: some View {
        PLTCard {
            Toggle("C'est un CDD", isOn: $isCDD).frame(minHeight: 44)
            if isCDD {
                DatePicker("Début", selection: $start, displayedComponents: .date)
                DatePicker("Fin", selection: $end, in: start..., displayedComponents: .date)
            }
            PLTStepperRow("Période d'essai", valueText: trialDays == 0 ? "Pas saisie" : DonneesText.plural(trialDays, "jour", "jours"),
                          value: $trialDays, in: 0...120)
            if isCDD {
                let maximum: Int = ContratDocs.cddTrialMaxDays(start: start, end: end, calendar: Calendar.current)
                CTNote(text: "Repère pour ces dates : environ \(DonneesText.plural(maximum, "jour", "jours")) au plus.")
                if trialDays > maximum {
                    PLTBanner(kind: .warning, title: "Essai plus long que le repère", message: "Pose la question avant de signer.")
                }
                CTNote(text: "Prime de fin : en général \(ContratLaw.cddEndPercent) % du brut, sauf saisonnier ou job de vacances.")
                CTSourceLink(source: ContratLaw.cddEndSource)
            } else {
                CTNote(text: "Repère : 2 mois au plus pour un employé ou un ouvrier, renouvelable une fois si c'est prévu.")
            }
            CTSourceLink(source: ContratLaw.trialSource)
        }
    }

    /// Pas encore triés. « Je sais pas » compte comme répondu.
    private var left: [PLTDeck.Card] {
        return ContratDocs.checklist.filter { statuses[$0.id] == nil }.map { PLTDeck.Card(id: $0.id, title: $0.title) }
    }

    @ViewBuilder
    private var checklistCard: some View {
        if !left.isEmpty {
            VStack(spacing: Theme.Spacing.s) {
                PLTDeck(cards: left, total: ContratDocs.checklist.count, yes: "Présent", no: "Absent", skip: "Je sais pas") { (id: String, choice: Bool?) in
                    statuses[id] = choice.map { $0 ? "present" : "absent" } ?? "check"
                    sorted.append(id)
                    saved = false
                }
                if let last = sorted.last {
                    Button("Revenir à la carte d'avant") {
                        withAnimation(.snappy) { statuses[last] = nil }
                        sorted.removeLast()
                    }
                    .buttonStyle(.pltText)
                }
            }
        }
        let answered = ContratDocs.checklist.filter { statuses[$0.id] != nil }
        if !answered.isEmpty {
            PLTCard {
                Text("Dans le contrat").font(.headline)
                ForEach(answered, id: \.id) { item in
                    PLTPickerRow(item.title, selection: status(item.id)) {
                        Text("Présent").tag("present")
                        Text("Absent").tag("absent")
                        Text("À vérifier").tag("check")
                    }
                }
            }
        }
    }

    private var questionsCard: some View {
        let draft: String = ContratDocs.questionsDraft(statuses: statuses)
        return PLTCard {
            Text("Questions à poser").font(.headline)
            if draft.isEmpty {
                CTNote(text: "Tout est présent.")
            } else {
                Text(draft).font(.subheadline).textSelection(.enabled)
                ShareLink("Partager les questions", item: draft).buttonStyle(.pltPrimary)
            }
            if modules.isActive("contract_journal") {
                Button(saved ? "Enregistré dans le journal" : "Enregistrer dans le journal") { saveReport(draft) }
                    .disabled(saved)
            }
            CTNote(text: "Pas un avis juridique. Repères relevés le \(ContratLaw.checkedOn).")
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
