import SwiftUI
import SwiftData

/// Contrat suivi et ses textes, les mêmes dans Emploi, Heures du contrat et Congés.
enum EmploiContrat {
    /// Le contrat actif aujourd'hui, sinon le dernier commencé, sinon le prochain.
    static func current(of employer: Employer, calendar: Calendar) -> Contract? {
        return followed(employer.contracts, calendar: calendar)
    }

    /// Employeur du contrat suivi, sinon le premier.
    static func lead(_ employers: [Employer], calendar: Calendar) -> Employer? {
        let all: [Contract] = employers.flatMap { (e: Employer) -> [Contract] in e.contracts }
        return followed(all, calendar: calendar)?.employer ?? employers.first
    }

    private static func followed(_ contracts: [Contract], calendar: Calendar) -> Contract? {
        let spans: [ContractSpan] = contracts.map { (c: Contract) -> ContractSpan in ContractSpan(id: c.uid, start: c.startDate, end: c.endDate) }
        return ContractRules.followedIndex(in: spans, at: Date(), calendar: calendar).map { contracts[$0] }
    }

    static func hours(_ c: Contract) -> String {
        if c.weeklyHours <= 0 { return "À renseigner" }
        return DonneesText.glued("\(EmploiFormat.plain(c.weeklyHours)) h")
    }

    static func status(_ c: Contract, calendar: Calendar) -> ContractStatus {
        return ContractRules.status(start: c.startDate, end: c.endDate, trialEnd: c.trialEndDate, now: Date(), calendar: calendar)
    }

    /// Le SMIC horaire ne vaut pas tel quel pour une alternance ou un stage : pas de valeur proposée.
    static func canProposeSmic(_ kind: ContractKind) -> Bool {
        return kind != .apprentissage && kind != .stage
    }
}

/// Suppressions annulables.
@MainActor
enum EmploiActions {
    static func delete(_ contract: Contract, context: ModelContext, undo: UndoCenter?) -> Bool {
        let copy: Contract = duplicate(contract)
        let employerUID: UUID? = contract.employer?.uid
        context.delete(contract)
        do {
            try context.save()
        } catch {
            context.rollback()
            return false
        }
        undo?.register(message: "Contrat supprimé") {
            let employers: [Employer] = (try? context.fetch(FetchDescriptor<Employer>())) ?? []
            context.insert(copy)
            copy.employer = employers.first(where: { $0.uid == employerUID })
            context.saveOrReport()
        }
        return true
    }

    static func delete(_ employer: Employer, context: ModelContext, undo: UndoCenter?) -> Bool {
        let copy: Employer = Employer(name: employer.name)
        copy.uid = employer.uid
        copy.colorHex = employer.colorHex
        copy.conventionID = employer.conventionID
        copy.createdAt = employer.createdAt
        context.delete(employer)
        do {
            try context.save()
        } catch {
            context.rollback()
            return false
        }
        undo?.register(message: "Employeur supprimé") {
            context.insert(copy)
            context.saveOrReport()
        }
        return true
    }

    private static func duplicate(_ c: Contract) -> Contract {
        let copy: Contract = Contract(kind: c.kind, startDate: c.startDate, endDate: c.endDate, weeklyHours: c.weeklyHours, employer: nil)
        copy.uid = c.uid
        copy.hourlyGrossRate = c.hourlyGrossRate
        copy.trialEndDate = c.trialEndDate
        copy.placeUIDs = c.placeUIDs
        copy.createdAt = c.createdAt
        return copy
    }
}

/// Ligne d'une feuille : libellé à gauche, champ à droite, unité. Toucher la ligne ouvre le clavier.
struct EmploiChamp: View {
    @Environment(\.palette) private var palette
    @FocusState private var isFocused: Bool
    let title: String
    let placeholder: String
    @Binding var text: String
    var unit: String = ""

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(title)
                .font(.body)
                .foregroundStyle(palette.textPrimary)
                .accessibilityHidden(true)
            Spacer(minLength: Theme.Spacing.s)
            PLTTextField(placeholder, text: $text)
                .textFieldStyle(.plt)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .frame(maxWidth: 140)
                .focused($isFocused)
                .accessibilityLabel(title)
            if !unit.isEmpty {
                Text(unit)
                    .font(.body)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
}

/// « SMIC au 1er décembre 2026, à vérifier » et sa source, sous un taux grisé.
struct EmploiSmicSource: View {
    var body: some View {
        let calendar: Calendar = Calendar.current
        let date: String = PaieFormat.longDate(SmicReference.effectiveDate(calendar: calendar), calendar: calendar)
        VStack(alignment: .leading, spacing: 0) {
            ArgentNote("SMIC au \(date), à vérifier")
            if let url = URL(string: SmicReference.sourceURL) {
                Link("Source : \(SmicReference.sourceName)", destination: url)
                    .buttonStyle(.pltText)
            }
        }
    }
}
