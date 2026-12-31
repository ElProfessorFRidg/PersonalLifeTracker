import Foundation

struct GlossaryTerm: Equatable, Identifiable {
    let title: String
    let text: String
    /// Autres façons de le chercher.
    var aliases: [String] = []
    /// Nil : définition générale, sans règle chiffrée.
    var sourceURL: String? = nil
    /// Faux : règle connue mais non relue en ligne à cette date.
    var isChecked: Bool = false

    var id: String { return title }
}

/// Lexique (section 150). Les pages marquées `isChecked` ont été relues le 22/12/2026. Les règles sont celles du Code du travail
/// à défaut d'accord : une convention collective peut prévoir autre chose.
enum Glossary {
    static let checkedOn: String = "22/12/2026"
    private static let base: String = "https://www.service-public.gouv.fr/particuliers/vosdroits/"

    private static func page(_ sheet: String) -> String { return base + sheet }

    static let terms: [GlossaryTerm] = {
        let list: [GlossaryTerm] = first + second
        return list.sorted { DonneesText.fold($0.title) < DonneesText.fold($1.title) }
    }()

    private static let first: [GlossaryTerm] = [
        GlossaryTerm(title: "Brut", text: "Ton salaire avant les cotisations. C'est le montant écrit dans ton contrat.", aliases: ["salaire brut"], sourceURL: page("F559")),
        GlossaryTerm(title: "Net", text: "Ce qui reste après les cotisations. Le net payé est ce qui arrive sur ton compte, après l'impôt prélevé à la source s'il y en a.", aliases: ["salaire net", "net paye"], sourceURL: page("F559")),
        GlossaryTerm(title: "Net imposable", text: "Le montant qui sert à calculer l'impôt. Il est souvent un peu plus haut que le net payé, car certaines cotisations restent imposables.", aliases: ["imposable", "impot"]),
        GlossaryTerm(title: "Fiche de paie", text: "Le document que ton employeur te remet avec ton salaire : heures, brut, retenues, net. Garde-la sans limite de durée.", aliases: ["bulletin de salaire", "bulletin de paie"], sourceURL: page("F559"), isChecked: true),
        GlossaryTerm(title: "SMIC", text: "Le salaire horaire brut minimum légal. Il peut être réduit dans certains cas, par exemple pour certains mineurs ou en apprentissage.", aliases: ["salaire minimum"]),
        GlossaryTerm(title: "Heures complémentaires", text: "À temps partiel, les heures faites au-delà du contrat. Sans accord, elles sont limitées à un dixième du contrat et payées 10 % de plus. Un accord peut monter la limite à un tiers, avec 25 % de plus au-delà du dixième.", aliases: ["heure complementaire", "temps partiel"], sourceURL: page("F31920"), isChecked: true),
        GlossaryTerm(title: "Heures supplémentaires", text: "À temps plein, les heures au-delà de 35 h par semaine. Sans accord, les 8 premières sont payées 25 % de plus, les suivantes 50 % de plus.", aliases: ["heure supplementaire", "heures sup", "heure sup"], sourceURL: page("F2391"), isChecked: true),
        GlossaryTerm(title: "Majoration", text: "Un pourcentage ajouté au taux horaire normal, par exemple pour certaines heures, la nuit ou le dimanche. Le taux dépend de la loi, de ta convention et de ton contrat."),
        GlossaryTerm(title: "Convention collective", text: "Un accord qui fixe des règles propres à un métier ou à un secteur : primes, majorations, congés. Son nom est écrit sur ta fiche de paie.", aliases: ["accord de branche", "ma convention"]),
        GlossaryTerm(title: "IDCC", text: "Le numéro à 4 chiffres qui identifie une convention collective. Il sert à trouver la bonne sur Légifrance.", aliases: ["numero de convention"]),
        GlossaryTerm(title: "Avenant", text: "Un ajout au contrat de travail qui en change une partie, comme les heures ou le salaire. Un élément essentiel comme la paie ne peut pas être changé sans ton accord.", aliases: ["modification du contrat"], sourceURL: page("F2339"), isChecked: true)
    ]

    private static let second: [GlossaryTerm] = [
        GlossaryTerm(title: "CDD", text: "Un contrat à durée déterminée : il a une fin prévue et doit être écrit, avec un motif précis.", aliases: ["contrat a duree determinee"]),
        GlossaryTerm(title: "CDI", text: "Un contrat à durée indéterminée : il n'a pas de date de fin prévue.", aliases: ["contrat a duree indeterminee"]),
        GlossaryTerm(title: "Prime de précarité", text: "Une indemnité versée à la fin de certains CDD, en général 10 % du brut touché. Elle n'est pas due dans plusieurs cas, par exemple un job pendant les vacances scolaires ou un CDI accepté à la suite.", aliases: ["indemnite de fin de contrat", "precarite"], sourceURL: page("F803")),
        GlossaryTerm(title: "Période d'essai", text: "Le début du contrat, pendant lequel toi ou ton employeur pouvez arrêter plus facilement. Sa durée maximale dépend du type de contrat.", aliases: ["essai"], sourceURL: page("F1643")),
        GlossaryTerm(title: "Préavis", text: "Le temps entre l'annonce de la fin du contrat et ton dernier jour. Sa durée dépend du contrat et de la convention.", aliases: ["demission"]),
        GlossaryTerm(title: "Solde de tout compte", text: "Le document remis à la fin du contrat, avec le détail des sommes versées. Si tu signes le reçu, tu as 6 mois pour contester les sommes qui y sont écrites.", aliases: ["fin de contrat"], sourceURL: page("F86"), isChecked: true),
        GlossaryTerm(title: "Licenciement", text: "Ton employeur met fin à ton CDI. Il lui faut une cause réelle et sérieuse, et un entretien avant.", aliases: ["licencier", "licencie", "etre vire"], sourceURL: page("F2835"), isChecked: true),
        GlossaryTerm(title: "Rupture conventionnelle", text: "Toi et ton employeur mettez fin au CDI d'un commun accord. T'as une indemnité, et le chômage reste possible.", aliases: ["rupture conventionelle", "rupture co"], sourceURL: page("F19030"), isChecked: true),
        GlossaryTerm(title: "Congés payés", text: "Tu gagnes 2,5 jours ouvrables par mois de travail chez le même employeur, à temps plein comme à temps partiel. Ça fait 30 jours, soit 5 semaines, pour une année complète.", aliases: ["conge", "vacances"], sourceURL: page("F2258"), isChecked: true),
        GlossaryTerm(title: "Jours ouvrables", text: "Tous les jours sauf le jour de repos hebdomadaire et les jours fériés chômés. En général, du lundi au samedi.", aliases: ["ouvrable"], sourceURL: page("F2258"), isChecked: true),
        GlossaryTerm(title: "Jours ouvrés", text: "Les jours vraiment travaillés dans l'entreprise, souvent du lundi au vendredi.", aliases: ["ouvre"]),
        GlossaryTerm(title: "Repos quotidien", text: "Au moins 11 heures d'affilée entre deux journées de travail. Des exceptions existent dans certaines activités, et la règle est plus stricte pour les mineurs.", aliases: ["11 heures", "repos"], sourceURL: page("F990"), isChecked: true),
        GlossaryTerm(title: "Pause", text: "Au moins 20 minutes d'affilée dès que tu travailles 6 heures. Pour les mineurs, la règle est plus protectrice. Elle n'est pas toujours payée.", aliases: ["temps de pause"], sourceURL: page("F18205")),
        GlossaryTerm(title: "Repos compensateur", text: "Du temps de repos donné à la place, ou en plus, du paiement de certaines heures.", aliases: ["recuperation"])
    ]

    static func search(_ query: String) -> [GlossaryTerm] {
        let q: String = DonneesText.fold(query)
        if q.isEmpty { return terms }
        return terms.filter { (t: GlossaryTerm) -> Bool in
            return DonneesText.fold(t.title).contains(q) || t.aliases.contains(where: { DonneesText.fold($0).contains(q) })
                || DonneesText.fold(t.text).contains(q)
        }
    }

    /// Le terme cité dans une phrase, le plus long d'abord (« net imposable » avant « net »).
    static func find(in sentence: String) -> GlossaryTerm? {
        let text: String = " " + DonneesText.words(sentence).joined(separator: " ") + " "
        var best: (term: GlossaryTerm, length: Int)? = nil
        for t in terms {
            for name in [t.title] + t.aliases {
                let key: String = DonneesText.words(name).joined(separator: " ")
                if text.contains(" \(key) ") && key.count > (best?.length ?? 0) { best = (term: t, length: key.count) }
            }
        }
        return best?.term
    }
}
