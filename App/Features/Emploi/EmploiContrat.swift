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

    /// Un autre contrat du même employeur prend la suite : rien ne se termine.
    static func goesOn(_ c: Contract, calendar: Calendar) -> Bool {
        guard let end = c.endDate else { return true }
        return JobHistory.whole(PaieData.fact(c), in: PaieData.history(c), calendar: calendar).end != end
    }

    static func hours(_ c: Contract) -> String {
        if c.weeklyHours <= 0 { return "À renseigner" }
        return DonneesText.glued("\(EmploiFormat.plain(c.weeklyHours)) h")
    }

    static func status(_ c: Contract, calendar: Calendar) -> ContractStatus {
        let now: Date = Date()
        // La suite est déjà signée : le contrat n'est pas « bientôt terminé ».
        let isOver: Bool = c.endDate.map { calendar.startOfDay(for: $0) < calendar.startOfDay(for: now) } ?? false
        let end: Date? = isOver ? c.endDate : JobHistory.whole(PaieData.fact(c), in: PaieData.history(c), calendar: calendar).end
        return ContractRules.status(start: c.startDate, end: end, trialEnd: c.trialEndDate, now: now, calendar: calendar)
    }

    /// Le SMIC horaire ne vaut pas tel quel pour une alternance ou un stage : pas de valeur proposée.
    static func canProposeSmic(_ kind: ContractKind) -> Bool {
        return kind != .apprentissage && kind != .stage
    }
}

/// Suppressions et avenant, annulables.
@MainActor
enum EmploiActions {
    /// Nouvelles heures. Un avenant s'arrête la veille et reprend à la date dite : les semaines d'avant gardent leur compte.
    @discardableResult
    static func change(_ contract: Contract, to change: HoursChange, context: ModelContext, undo: UndoCenter?) -> Bool {
        let calendar: Calendar = Calendar.current
        let uid: UUID = contract.uid
        let before: (hours: Double, end: Date?) = (contract.weeklyHours, contract.endDate)
        var added: UUID? = nil
        var moved: [UUID] = []
        if change.isWhole(PaieData.fact(contract), calendar: calendar) {
            contract.weeklyHours = change.weeklyHours
        } else {
            let rates: [PayRate] = (try? context.fetch(FetchDescriptor<PayRate>())) ?? []
            let next: Contract = duplicate(contract)
            next.uid = UUID()
            next.createdAt = Date()
            next.startDate = change.from
            next.weeklyHours = change.weeklyHours
            next.trialEndDate = contract.trialEndDate.flatMap { $0 >= change.from ? $0 : nil }
            next.hourlyGrossRate = PayCalculator.rate(on: change.from, rates: PaieData.rateEntries(contract: contract, payRates: rates), calendar: calendar).map { PayMath.double($0) }
            context.insert(next)
            next.employer = contract.employer
            contract.endDate = calendar.date(byAdding: .day, value: -1, to: change.from)
            // Un taux déjà prévu pour plus tard suit le nouveau contrat.
            for rate in rates where rate.contractUID == uid && rate.effectiveDate > change.from {
                rate.contractUID = next.uid
                moved.append(rate.uid)
            }
            added = next.uid
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            return false
        }
        undo?.register(message: "Contrat à jour") {
            let all: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
            for rate in (try? context.fetch(FetchDescriptor<PayRate>())) ?? [] where moved.contains(rate.uid) { rate.contractUID = uid }
            if let new = all.first(where: { $0.uid == added }) { context.delete(new) }
            if let old = all.first(where: { $0.uid == uid }) {
                old.weeklyHours = before.hours
                old.endDate = before.end
            }
            context.saveOrReport()
        }
        return true
    }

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
        let uid: UUID = employer.uid
        let contracts: [Contract] = employer.contracts.map { duplicate($0) }
        // Ses créneaux et ses congés restent, sans lui : un planning qui montre un employeur disparu ne se filtre plus.
        var shifts: Set<UUID> = []
        var leaves: Set<UUID> = []
        for shift in (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? [] where shift.employerUID == uid {
            shifts.insert(shift.uid)
            shift.employerUID = nil
        }
        for leave in (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? [] where leave.employerUID == uid {
            leaves.insert(leave.uid)
            leave.employerUID = nil
        }
        context.delete(employer)
        do {
            try context.save()
        } catch {
            context.rollback()
            return false
        }
        undo?.register(message: "Employeur supprimé") {
            context.insert(copy)
            for contract in contracts {
                context.insert(contract)
                contract.employer = copy
            }
            for shift in (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? [] where shifts.contains(shift.uid) { shift.employerUID = uid }
            for leave in (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? [] where leaves.contains(leave.uid) { leave.employerUID = uid }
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
