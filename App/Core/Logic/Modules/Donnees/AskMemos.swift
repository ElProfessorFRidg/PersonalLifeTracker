import Foundation

/// « C'est quoi le code du casier ? » : ce que tu as noté, pas l'écran où chercher. Pur.
enum AskMemos {
    private static let hollow: Set<String> = ["quoi", "quel", "quelle", "quels", "quelles", "code", "numero", "comment", "retrouver", "retrouve", "donne", "dis", "rappelle", "connais", "sais", "note", "noter", "noté", "memo", "memos",
                                              "deja", "encore", "avec", "pour", "dans", "chez", "taf", "boulot", "travail", "est", "les", "des", "mes", "mon", "une", "moi", "passe", "mot", "plus", "souviens", "affiche", "montre", "mets"]
    private static let twins: [Set<String>] = [["casier", "vestiaire"], ["porte", "digicode", "entree", "immeuble"], ["badge", "matricule"], ["wifi", "wi"]]

    /// À la place d'une réponse vague : rien trouvé, ou « il est dans tes mémos ».
    static func better(than answer: AskAnswer, question: String, memos: [BLMemo], now: Date, calendar: Calendar) -> AskAnswer {
        if answer.understood && answer.moduleID != "place_memos" { return answer }
        let found: [String] = matching(question, in: BilansMemos.open(memos, now: now, calendar: calendar))
        if found.isEmpty { return answer }
        return AskAnswer(text: found.prefix(3).joined(separator: "\n"), basis: nil, understood: true, moduleID: "place_memos")
    }

    /// Les mémos qui parlent de tous les mots de la question, le dernier noté d'abord.
    static func matching(_ question: String, in memos: [BLMemo]) -> [String] {
        let words: [String] = DonneesText.words(question)
        var wanted: [String] = words.filter { $0.count >= 3 && !hollow.contains($0) }
        // « C'est quoi le code ? » : tous tes codes.
        if wanted.isEmpty, words.contains("code") { wanted = ["code"] }
        if wanted.isEmpty || wanted.count > 3 { return [] }
        let hits: [BLMemo] = memos.filter { (memo: BLMemo) -> Bool in
            let noted: [String] = DonneesText.words(memo.text)
            return wanted.allSatisfy { (word: String) -> Bool in
                let same: Set<String> = (twins.first { $0.contains(word) } ?? []).union([word])
                return noted.contains { (one: String) -> Bool in same.contains { one == $0 || (min($0.count, one.count) >= 4 && (one.hasPrefix($0) || $0.hasPrefix(one))) } }
            }
        }
        // Le mot exact passe devant son voisin.
        let exact: [BLMemo] = hits.filter { (memo: BLMemo) -> Bool in wanted.allSatisfy { DonneesText.words(memo.text).contains($0) } }
        return (exact.isEmpty ? hits : exact).reversed().map { $0.text }
    }
}
