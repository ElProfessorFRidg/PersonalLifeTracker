import SwiftUI

/// Module experience_log : le CV, rempli avec ce que l'app sait déjà. On touche la feuille pour compléter.
struct CTExperienceView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(FirstName.key) private var firstName: String = ""
    @AppStorage(FirstName.planningKey) private var planningNames: String = ""
    @State private var data: CVData = CVData.load()
    @State private var past: [CTExperience] = []
    @State private var part: CVPart? = nil
    @State private var shared: SharedCV? = nil
    @State private var failed: Bool = false
    /// Les heures par employeur ne se recomptent pas à chaque lettre tapée.
    @State private var kept: Memo<SlowKey, [String: [SessionFact]]> = Memo()

    static let store: JSONFileStore<[CTExperience]> = JSONFileStore<[CTExperience]>(fileName: "module_experience_log.json")

    private struct SharedCV: Identifiable {
        let url: URL
        var id: String { return url.path }
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in
            page(facts)
        }
        .onAppear { past = CTExperienceView.store.load(defaultValue: []) }
        .onChange(of: data) { (_: CVData, new: CVData) in new.save() }
        .sheet(item: $shared) { (file: SharedCV) in
            PLTShareSheet(url: file.url).presentationDetents([.medium, .large])
        }
    }

    // MARK: Ce que l'app sait

    private func sheet(_ facts: AppFacts) -> CVSheet {
        let now: Date = Date()
        let worked: [String: [SessionFact]] = kept(SlowKey(facts, now: now, every: 900, calendar: Calendar.current)) { sessions(facts, now: now) }
        let known: [CVEntry] = CVSheet.measured(contracts: facts.contracts, sessions: worked, data: data, now: now, calendar: Calendar.current)
        return CVSheet(data: data, jobs: known + CVSheet.typed(past), guessedName: guessedName, guessedSchool: guessedSchool(now: now))
    }

    /// Sessions de taf finies et confirmées, une heure au moins par employeur.
    private func sessions(_ facts: AppFacts, now: Date) -> [String: [SessionFact]] {
        let memory: [UUID: UUID] = CTMultiEmployerView.placeMemory()
        var groups: [String: [SessionFact]] = [:]
        for s in ContratWork.workSessions(facts) where s.isConfirmed && s.end != nil {
            let employer: UUID? = ContratWork.employerID(of: s, facts: facts, placeMemory: memory, now: now, calendar: Calendar.current)
            guard let name = facts.employers.first(where: { $0.id == employer })?.name ?? s.placeName else { continue }
            groups[name, default: []].append(s)
        }
        return groups.filter { (_: String, list: [SessionFact]) -> Bool in
            list.reduce(0) { $0 + $1.countedMinutes(base: facts.base, now: now, calendar: Calendar.current) } >= 60
        }
    }

    /// Le nom complet donné pour lire les plannings, sinon le prénom.
    private var guessedName: String? {
        let full: String? = PlanningImportModel.parseNames(planningNames).filter { $0.contains(" ") }.max { $0.count < $1.count }
        return full ?? FirstName.shown(typed: firstName, planning: planningNames)
    }

    private func guessedSchool(now: Date) -> CVSchool? {
        return CVSheet.school(from: ExamModeStore().period(), now: now, calendar: Calendar.current)
    }

    // MARK: L'écran

    private func page(_ facts: AppFacts) -> some View {
        let sheet: CVSheet = self.sheet(facts)
        return PLTHeroScreen(title: "Mon CV") {
            ToolHeadline(sheet.missing.map { "Il manque \($0)" } ?? "Prêt à envoyer")
        } content: {
            CVPreview(sheet: sheet) { (touched: CVPart) in part = touched }
            inks
            if failed { PLTBanner(kind: .error, title: "Le PDF n'a pas pu être créé") }
            jobs(sheet)
            schools(sheet)
            PLTListGroup {
                PLTRow(symbol: "person.fill", title: "Toi", value: sheet.contacts.first ?? "À compléter", showsChevron: true,
                       isValuePlaceholder: sheet.contacts.isEmpty) { part = .you }
                PLTRow(symbol: "star.fill", title: "Langues, atouts, loisirs", showsChevron: true, showsSeparator: false) { part = .extras }
            }
        } bar: {
            Button("Envoyer mon CV") { share(sheet) }
                .buttonStyle(.pltPrimary)
                .disabled(sheet.name.isEmpty)
        }
        .sheet(item: $part) { (open: CVPart) in
            CVForm(part: open, sheet: sheet, employers: facts.employers.map { $0.name }, data: $data, past: past, savePast: save)
        }
        .sensoryFeedback(.selection, trigger: data.tint)
    }

    private var inks: some View {
        HStack(spacing: Theme.Spacing.m) {
            ForEach(CVPaper.inks.indices, id: \.self) { (index: Int) in
                Button { data.tint = index } label: {
                    Circle()
                        .fill(Color(hex: CVPaper.inks[index]))
                        .overlay { Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1) }
                        .overlay {
                            if data.tint == index { Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(Color.white) }
                        }
                        .frame(width: 34, height: 34)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.pltTap)
                .accessibilityLabel(CVPaper.inkName(index))
                .accessibilityAddTraits(data.tint == index ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func jobs(_ sheet: CVSheet) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Expérience")
            PLTListGroup {
                ForEach(sheet.jobs) { (job: CVEntry) in
                    PLTRow(title: job.role.isEmpty ? job.place : "\(job.role), \(job.place)", subtitle: job.period.isEmpty ? nil : job.period,
                           value: job.role.isEmpty ? "Ton poste" : nil, showsChevron: true, isValuePlaceholder: true) { part = .job(job.id) }
                }
                PLTRow(symbol: "plus", title: "Ajouter une expérience", showsSeparator: false) { part = .newJob }
            }
        }
    }

    private func schools(_ sheet: CVSheet) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Formation")
            PLTListGroup {
                ForEach(sheet.schools) { (school: CVSchool) in
                    PLTRow(title: school.title, subtitle: [school.place, school.period].filter { !$0.isEmpty }.joined(separator: ", "), showsChevron: true) {
                        part = .school(school.id)
                    }
                }
                PLTRow(symbol: "plus", title: "Ajouter une formation", showsSeparator: false) { part = .newSchool }
            }
        }
    }

    private func save(_ list: [CTExperience]) {
        past = list
        CTExperienceView.store.save(list)
    }

    private func share(_ sheet: CVSheet) {
        shared = CVPDF.write(sheet).map { SharedCV(url: $0) }
        failed = shared == nil
    }
}

/// Un bloc de la feuille à compléter.
private struct CVForm: View {
    @Environment(\.dismiss) private var dismiss
    let part: CVPart
    let sheet: CVSheet
    let employers: [String]
    @Binding var data: CVData
    let past: [CTExperience]
    let savePast: ([CTExperience]) -> Void

    @State private var experience: CTExperience = CTExperience(role: "", organisation: "")
    @State private var school: CVSchool = CVSchool(title: "")
    @State private var job: CVJob = CVJob()
    @State private var isRemoved: Bool = false

    var body: some View {
        ToolSheet(title) {
            switch part {
            case .you: you
            case .extras: extras
            case .job(let id): if let known = measured(id) { knownJob(known) } else { typedJob(isNew: false) }
            case .newJob:
                hiddenJobs
                typedJob(isNew: true)
            case .school: schoolFields(isNew: false)
            case .newSchool: schoolFields(isNew: true)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: fill)
        .onDisappear(perform: keep)
    }

    private var title: String {
        switch part {
        case .you: return "Toi"
        case .extras: return "Langues, atouts, loisirs"
        case .job(let id): return measured(id)?.place ?? "Expérience"
        case .newJob: return "Nouvelle expérience"
        case .school: return "Formation"
        case .newSchool: return "Nouvelle formation"
        }
    }

    private func measured(_ id: String) -> CVEntry? {
        return sheet.jobs.first { $0.id == id && $0.isMeasured }
    }

    private func fill() {
        switch part {
        case .job(let id):
            if let found = past.first(where: { $0.id.uuidString == id }) { experience = found }
            job = data.jobs[id] ?? CVJob()
        case .school(let id):
            if let found = sheet.schools.first(where: { $0.id == id }) { school = found }
        default: break
        }
    }

    /// Fermer garde ce qui est écrit : pas de bouton à chercher pour une simple correction.
    private func keep() {
        if isRemoved { return }
        switch part {
        case .job(let id):
            if measured(id) != nil {
                if data.jobs[id] != job, !(job == CVJob() && data.jobs[id] == nil) { data.jobs[id] = job }
            } else if let index = past.firstIndex(where: { $0.id.uuidString == id }), !experience.role.isEmpty, past[index] != experience {
                var list: [CTExperience] = past
                list[index] = experience
                savePast(list)
            }
        case .school(let id):
            var list: [CVSchool] = sheet.schools
            guard let index = list.firstIndex(where: { $0.id == id }), !school.title.isEmpty, list[index] != school else { return }
            list[index] = school
            data.schools = list
        default: break
        }
    }

    // MARK: Les champs

    private var you: some View {
        PLTCard {
            PLTTextField(sheet.name.isEmpty ? "Prénom et nom" : sheet.name, text: $data.name).textFieldStyle(.plt).textContentType(.name)
            PLTTextField("Cherche un job le week-end", text: $data.headline, axis: .vertical).textFieldStyle(.plt)
            PLTTextField("Téléphone", text: $data.phone).textFieldStyle(.plt).textContentType(.telephoneNumber).keyboardType(.phonePad)
            PLTTextField("E-mail", text: $data.email).textFieldStyle(.plt).textContentType(.emailAddress).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            PLTTextField("Ville", text: $data.city).textFieldStyle(.plt).textContentType(.addressCity)
        }
    }

    private var extras: some View {
        PLTCard {
            PLTTextField("Anglais B2, espagnol B1", text: $data.languages, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("Langues")
            PLTTextField("Permis B, à l'aise en caisse", text: $data.assets, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("Atouts")
            PLTTextField("Handball, guitare", text: $data.hobbies, axis: .vertical).textFieldStyle(.plt).accessibilityLabel("Loisirs")
        }
    }

    @ViewBuilder
    private func knownJob(_ known: CVEntry) -> some View {
        PLTCard {
            PLTTextField(known.role.isEmpty ? "Ton poste" : known.role, text: $job.role).textFieldStyle(.plt)
            PLTTextField("Ce que tu y fais", text: $job.missions, axis: .vertical).lineLimit(2...5).textFieldStyle(.plt)
        }
        Button("Retirer du CV") {
            isRemoved = true
            data.hidden.append(known.id)
            dismiss()
        }
        .buttonStyle(.pltSecondary)
    }

    /// Un employeur retiré revient d'un toucher.
    @ViewBuilder
    private var hiddenJobs: some View {
        if !data.hidden.isEmpty {
            DOFlowLayout {
                ForEach(data.hidden, id: \.self) { (name: String) in
                    DOPill(title: "Remettre \(name)") {
                        data.hidden.removeAll { $0 == name }
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func typedJob(isNew: Bool) -> some View {
        PLTCard {
            PLTTextField("Poste", text: $experience.role).textFieldStyle(.plt)
            PLTTextField("Entreprise", text: $experience.organisation).textFieldStyle(.plt)
            PLTHints(text: $experience.organisation, known: past.reversed().map { $0.organisation } + employers)
            PLTTextField("Juillet à août 2025", text: $experience.period).textFieldStyle(.plt).accessibilityLabel("Période")
            PLTTextField("Ce que tu y faisais", text: $experience.missions, axis: .vertical).lineLimit(2...5).textFieldStyle(.plt)
        }
        if isNew {
            Button("Ajouter") {
                savePast(past + [experience])
                dismiss()
            }
            .buttonStyle(.pltPrimary)
            .disabled(experience.role.isEmpty || experience.organisation.isEmpty)
        } else {
            CTDeleteButton(what: "cette expérience") {
                isRemoved = true
                savePast(past.filter { $0.id != experience.id })
                dismiss()
            }
        }
    }

    @ViewBuilder
    private func schoolFields(isNew: Bool) -> some View {
        PLTCard {
            PLTTextField("Bac STI2D", text: $school.title).textFieldStyle(.plt).accessibilityLabel("Diplôme")
            PLTTextField("Lycée, ville", text: $school.place).textFieldStyle(.plt)
            PLTTextField("En cours, 2027", text: $school.period).textFieldStyle(.plt).accessibilityLabel("Année")
        }
        if isNew {
            Button("Ajouter") {
                data.schools = [school] + sheet.schools
                dismiss()
            }
            .buttonStyle(.pltPrimary)
            .disabled(school.title.isEmpty)
        } else {
            CTDeleteButton(what: "cette formation") {
                isRemoved = true
                data.schools = sheet.schools.filter { $0.id != school.id }
                dismiss()
            }
        }
    }
}
