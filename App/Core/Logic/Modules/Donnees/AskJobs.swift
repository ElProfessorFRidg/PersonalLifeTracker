import Foundation

/// Deux jobs ou plus : chacun avec ses heures, son planning et son taux. Pur.
struct AskJob {
    let name: String
    /// Les mots qui ne désignent que lui : « Monop », « boulangerie ».
    let words: Set<String>
    let facts: AppFacts
}

enum AskJobs {
    /// Vide avec un seul employeur : rien à séparer.
    static func split(_ facts: AppFacts, now: Date, calendar: Calendar) -> [AskJob] {
        let active: [ContractFact] = facts.liveJobs(on: now, calendar: calendar).filter { $0.employerID != nil }
        if active.count < 2 { return [] }
        let names: [Set<String>] = active.map { (c: ContractFact) -> Set<String> in
            let places: [String] = c.placeIDs.compactMap { facts.place($0)?.name }
            return Set(([c.employerName ?? ""] + places).flatMap { DonneesText.words($0) }.filter { $0.count >= 4 && !generic.contains($0) })
        }
        return active.enumerated().map { (index: Int, c: ContractFact) -> AskJob in
            let others: Set<String> = names.enumerated().filter { $0.offset != index }.reduce(into: Set<String>()) { $0.formUnion($1.element) }
            let name: String = c.employerName.flatMap { $0.isEmpty ? nil : $0 } ?? c.placeIDs.compactMap { facts.place($0)?.name }.first ?? "Job \(index + 1)"
            return AskJob(name: name, words: names[index].subtracting(others), facts: facts.only(c, on: now, calendar: calendar))
        }
    }

    private static let generic: Set<String> = ["chez", "magasin", "travail", "boulot", "samedi", "dimanche", "centre", "paris"]

    /// Le job nommé dans la question. Aucun, ou plusieurs : nil.
    static func named(_ words: [String], in jobs: [AskJob]) -> AskJob? {
        // « Combien de temps entre la boulangerie et Monop » parle des deux.
        let found: [AskJob] = jobs.filter { !$0.words.isDisjoint(with: words) }
        return found.count == 1 ? found.first : nil
    }

    /// Le lieu de taf nommé dans une phrase : « dimanche au Zinc ». Nil sans nom, ou s'il y en a deux.
    static func place(_ words: [String], facts: AppFacts) -> PlaceFact? {
        let works: [PlaceFact] = facts.places.filter { $0.type == .taf }
        if works.count < 2 { return nil }
        func own(_ one: PlaceFact) -> Set<String> {
            let employers: [String] = facts.contracts.filter { $0.placeIDs == [one.id] }.compactMap { $0.employerName }
            return Set((employers + [one.name]).flatMap { DonneesText.words($0) }.filter { $0.count >= 4 && !generic.contains($0) })
        }
        let found: [PlaceFact] = works.filter { (one: PlaceFact) -> Bool in
            let others: Set<String> = works.filter { $0.id != one.id }.reduce(into: Set<String>()) { $0.formUnion(own($1)) }
            return !own(one).subtracting(others).isDisjoint(with: words)
        }
        return found.count == 1 ? found.first : nil
    }

    /// « Samedi 18h 23h au Zinc » : « chez Zinc », que le lecteur de planning reconnaît.
    static func said(_ line: String, facts: AppFacts) -> String {
        for name in facts.jobNames {
            let bare: String = name.replacingOccurrences(of: "(?i)^(?:le|la|les) |^l['\u{2019}]", with: "", options: .regularExpression)
            if bare.count < 3 { continue }
            let pattern: String = "(?i)\\s+(?:(?:au|aux|chez|à la|a la|à l['\u{2019}]|à|a|le|la|les)\\s+)*" + NSRegularExpression.escapedPattern(for: bare) + "\\s*$"
            if let found = line.range(of: pattern, options: .regularExpression) { return line.replacingCharacters(in: found, with: " chez " + bare) }
        }
        return line
    }

    /// Ce qui n'a de sens que job par job : le taux, les heures en plus, la fin du contrat. La question à poser à chacun.
    static func perJob(_ words: [String], folded: String) -> String? {
        let isJob: Bool = DonneesText.hasStem(words, ["job", "boulot", "taf", "employeur", "contrat", "patron"])
        if isJob, DonneesText.hasStem(words, ["mieux", "plus"]), DonneesText.hasStem(words, ["pai", "paye", "rapport", "gagn"]) { return "mon taux horaire" }
        // « Je gagne plus où ? »
        if words.contains("ou"), words.contains("plus") || words.contains("mieux"), DonneesText.hasStem(words, ["gagn", "paye", "paie"]) { return "mon taux horaire" }
        if isJob, words.contains("chaque") || folded.contains("par job") || folded.contains("par contrat") || folded.contains("par employeur") { return folded }
        if words.contains("taux"), !words.contains("impot"), !words.contains("smic") { return "mon taux horaire" }
        if words.contains("sup") || DonneesText.hasStem(words, ["supplementaire", "complementaire"]), words.contains("ai") || words.contains("fait"), words.contains("combien") { return folded }
        if words.contains("contrat"), DonneesText.hasStem(words, ["fini", "termin"]) || words.contains("fin"), words.contains("quand") { return folded }
        return nil
    }

    /// Une ligne par job.
    static func joined(_ answers: [(name: String, answer: AskAnswer)]) -> AskAnswer? {
        guard let first = answers.first?.answer, answers.allSatisfy({ $0.answer.understood }) else { return nil }
        return AskAnswer(text: answers.map { "\($0.name) : \($0.answer.text)" }.joined(separator: "\n"), basis: answers.allSatisfy({ $0.answer.basis == first.basis }) ? first.basis : nil, understood: true, moduleID: first.moduleID)
    }
}
