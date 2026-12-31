import Foundation

// Un univers par mois : ses objets, ses couleurs, son écriture, son décor et ce qu'on remplit à la fin. L'année a son bocal, la fin d'un contrat sa valise, la semaine prend le mois où elle tombe.
// Partout, le taf est l'objet carré, les cours l'objet rond et les courses l'objet pointu.

/// L'écriture d'un récap. Toutes sont déjà dans l'iPhone.
enum RetroFont: Equatable {
    case rounded
    case plain
    case serif
    case wide
    case tight
    case hand
}

/// Le récipient de la dernière page, en largeurs de récipient.
struct RetroVessel: Equatable {
    /// Hauteur de l'intérieur, puis ce qui dépasse au-dessus et en dessous.
    let height: Double
    var head: Double = 0
    var foot: Double = 0
    /// Rayon des coins du bas, et de ceux du haut une fois fermé.
    var corner: Double = 0
    var dome: Double = 0
    /// De combien le fond est plus étroit que le haut, de chaque côté.
    var taper: Double = 0
    /// Épaisseur des bords.
    var glass: Double = 0.03
    /// Part de l'écran prise en largeur, au plus.
    var most: Double = 0.76
    /// Vide laissé en haut : l'intérieur n'est jamais plein à craquer.
    var fill: Double = 0.94

    /// Surface de l'intérieur pour une largeur de 1, bords compris.
    var area: Double {
        let cut: Double = (1 - Double.pi / 4)
        return height * (1 - taper) - 2 * cut * corner * corner - 2 * cut * dome * dome
    }
}

enum RetroTheme: Int, CaseIterable, Equatable {
    case bocal
    case janvier
    case fevrier
    case mars
    case avril
    case mai
    case juin
    case juillet
    case aout
    case septembre
    case octobre
    case novembre
    case decembre
    /// La fin d'un contrat.
    case valise

    /// L'année garde le bocal. Une semaine à cheval sur deux mois suit son jeudi, comme son numéro.
    static func of(_ kind: RetroKind, _ interval: DateInterval, calendar: Calendar) -> RetroTheme {
        if kind == .year { return .bocal }
        if kind == .job { return .valise }
        let day: Date = kind == .week ? calendar.date(byAdding: .day, value: 3, to: interval.start) ?? interval.start : interval.start
        return RetroTheme(rawValue: calendar.component(.month, from: day)) ?? .bocal
    }

    // MARK: Mots

    /// « Mars » ; « Année » pour le bocal.
    var name: String {
        switch self {
        case .bocal: return "Année"
        case .valise: return "Contrat"
        default: return DonneesText.capitalized(DonneesText.months[rawValue - 1])
        }
    }

    /// La promesse de la première page.
    var promise: String {
        switch self {
        case .bocal: return "On remplit ton bocal."
        case .janvier: return "On remplit ta boule à neige."
        case .fevrier: return "On remplit ta boîte de chocolats."
        case .mars: return "On remplit ton pot de fleurs."
        case .avril: return "On remplit ton aquarium."
        case .mai: return "On remplit ton panier."
        case .juin: return "On gonfle ton grand ballon."
        case .juillet: return "On remplit ta coupe glacée."
        case .aout: return "On remplit ton seau."
        case .septembre: return "On remplit ton cartable."
        case .octobre: return "On remplit ton chaudron."
        case .novembre: return "On remplit ta brouette."
        case .decembre: return "On décore ton sapin."
        case .valise: return "On remplit ta valise."
        }
    }

    /// Le bouton de la dernière page.
    var keep: String {
        switch self {
        case .bocal: return "Garder mon bocal"
        case .janvier: return "Garder ma boule à neige"
        case .fevrier: return "Garder ma boîte"
        case .mars: return "Garder mon pot"
        case .avril: return "Garder mon aquarium"
        case .mai: return "Garder mon panier"
        case .juin: return "Garder mon ballon"
        case .juillet: return "Garder ma coupe"
        case .aout: return "Garder mon seau"
        case .septembre: return "Garder mon cartable"
        case .octobre: return "Garder mon chaudron"
        case .novembre: return "Garder ma brouette"
        case .decembre: return "Garder mon sapin"
        case .valise: return "Garder ma valise"
        }
    }

    /// « 1 glaçon = 2 h »
    func piece(_ activity: ActivityType) -> String {
        let isDisc: Bool = RetroShape.of(activity) == .disc
        switch self {
        case .bocal: return isDisc ? "rond" : "carré"
        case .janvier: return isDisc ? "boule de neige" : "glaçon"
        case .fevrier: return isDisc ? "bonbon" : "chocolat"
        case .mars: return isDisc ? "marguerite" : "fleur"
        case .avril: return "poisson"
        case .mai: return isDisc ? "tomate" : "tartine"
        case .juin: return "ballon"
        case .juillet: return isDisc ? "boule" : "esquimau"
        case .aout: return isDisc ? "ballon" : "château"
        case .septembre: return isDisc ? "pomme" : "cahier"
        case .octobre: return isDisc ? "œil" : "citrouille"
        case .novembre: return isDisc ? "marron" : "feuille"
        case .decembre: return isDisc ? "boule" : "cadeau"
        case .valise: return isDisc ? "chaussette" : "tee-shirt"
        }
    }

    // MARK: Allure

    var font: RetroFont {
        switch self {
        case .bocal, .janvier, .aout: return .rounded
        case .fevrier, .novembre: return .serif
        case .mars, .mai: return .plain
        case .avril, .juin, .decembre: return .wide
        case .juillet, .octobre, .valise: return .tight
        case .septembre: return .hand
        }
    }

    /// Les textes au milieu plutôt qu'à gauche.
    var isCentered: Bool {
        switch self {
        case .fevrier, .juillet, .decembre: return true
        default: return false
        }
    }

    /// Les ballons montent : le tas se fait en haut et le texte passe en bas.
    var isRising: Bool { return self == .juin }

    /// Points par seconde, par seconde : la neige et les feuilles prennent leur temps.
    var gravity: Double {
        switch self {
        case .janvier, .novembre: return 1100
        case .avril, .juin: return 950
        default: return 1800
        }
    }

    var vessel: RetroVessel {
        switch self {
        case .bocal: return RetroVessel(height: 1.34, head: 0.175, corner: 0.2)
        case .janvier: return RetroVessel(height: 1, head: 0.02, foot: 0.34, corner: 0.5, dome: 0.5, glass: 0.025, most: 0.8, fill: 0.86)
        case .fevrier: return RetroVessel(height: 1.12, head: 0.16, foot: 0.02, corner: 0.05, glass: 0.055, most: 0.78)
        case .mars: return RetroVessel(height: 0.98, head: 0.46, foot: 0.08, corner: 0.06, taper: 0.13, glass: 0.05, most: 0.72, fill: 0.88)
        case .avril: return RetroVessel(height: 0.98, head: 0.12, foot: 0.05, corner: 0.05, glass: 0.025, most: 0.84, fill: 0.84)
        case .mai: return RetroVessel(height: 0.78, head: 0.5, foot: 0.02, corner: 0.12, taper: 0.05, glass: 0.05, most: 0.82, fill: 0.88)
        case .juin: return RetroVessel(height: 1.04, head: 0.32, corner: 0.5, dome: 0.42, glass: 0.02, most: 0.82, fill: 0.93)
        case .juillet: return RetroVessel(height: 0.92, head: 0.36, foot: 0.38, corner: 0.2, taper: 0.2, glass: 0.03, most: 0.7, fill: 0.84)
        case .aout: return RetroVessel(height: 0.95, head: 0.42, foot: 0.04, corner: 0.07, taper: 0.11, glass: 0.045, most: 0.74, fill: 0.86)
        case .septembre: return RetroVessel(height: 1.12, head: 0.2, foot: 0.05, corner: 0.16, glass: 0.05, most: 0.74)
        case .octobre: return RetroVessel(height: 0.86, head: 0.22, foot: 0.24, corner: 0.42, glass: 0.05, most: 0.78, fill: 0.9)
        case .novembre: return RetroVessel(height: 0.66, head: 0.12, foot: 0.3, corner: 0.08, taper: 0.17, glass: 0.035, most: 0.7, fill: 0.86)
        case .decembre: return RetroVessel(height: 1.24, head: 0.18, foot: 0.17, most: 0.84)
        case .valise: return RetroVessel(height: 0.76, head: 0.24, foot: 0.09, corner: 0.09, dome: 0.09, glass: 0.05, most: 0.84, fill: 0.9)
        }
    }

    // MARK: Couleurs

    /// Première page, page de nuit, dernière page, et les autres qui tournent.
    private struct Papers {
        let opening: RetroLook
        let night: RetroLook
        let jar: RetroLook
        let others: [RetroLook]
    }

    /// Le papier de chaque page. Deux pages de suite n'ont jamais le même.
    func looks(_ pages: [(art: RetroArt, usual: RetroLook)]) -> [RetroLook] {
        guard let papers: Papers = RetroTheme.papers[self] else { return pages.map { $0.usual } }
        /// Ceux qui ne tournent pas.
        let fixed: [RetroLook?] = pages.map { (page: (art: RetroArt, usual: RetroLook)) -> RetroLook? in
            switch page.art {
            case .opening: return papers.opening
            case .evening(_, _, let isMorning) where !isMorning: return papers.night
            case .jar: return papers.jar
            default: return nil
            }
        }
        var list: [RetroLook] = []
        for i in pages.indices {
            let after: RetroLook? = i + 1 < fixed.count ? fixed[i + 1] : nil
            let turned: [RetroLook] = papers.others.indices.map { papers.others[(i + $0) % papers.others.count] }
            let free: RetroLook? = turned.first(where: { $0.background != list.last?.background && $0.background != after?.background })
            list.append(fixed[i] ?? free ?? turned[0])
        }
        return list
    }

    /// Le papier de la carte d'entrée.
    var cover: RetroLook { return RetroTheme.papers[self]?.opening ?? .opening }
    var jarLook: RetroLook { return RetroTheme.papers[self]?.jar ?? .jar }

    /// Tous les papiers d'un univers, pour les contrôler.
    var looks: [RetroLook] {
        guard let papers = RetroTheme.papers[self] else { return RetroLook.all }
        return [papers.opening, papers.night, papers.jar] + papers.others
    }

    private static let papers: [RetroTheme: Papers] = [
        .janvier: Papers(opening: RetroLook(0x1D4B78, 0xFFFFFF), night: RetroLook(0x0F2947, 0xF1F8FF), jar: RetroLook(0x1D4B78, 0xFFFFFF, soft: 0x3E77AC),
                         others: [RetroLook(0xA9D3EE, 0x0B2A45, soft: 0xE8F5FD), RetroLook(0x2F6EA5, 0xFFFFFF, soft: 0x3C78AE), RetroLook(0xBFE3E0, 0x0A3330, soft: 0xF0FBFA)]),
        .fevrier: Papers(opening: RetroLook(0xA80F38, 0xFFEDE2), night: RetroLook(0x3D1710, 0xFFE4CC), jar: RetroLook(0xFBC9D3, 0x560A20, soft: 0x4A1D14),
                         others: [RetroLook(0xFFD5DC, 0x560A20, soft: 0xFFF2F0), RetroLook(0xFFF0E0, 0x47180F, soft: 0xFFFFFF), RetroLook(0xA80F38, 0xFFEDE2, soft: 0xB82448)]),
        .mars: Papers(opening: RetroLook(0xFFDD3C, 0x12331A), night: RetroLook(0x1C3F6E, 0xFFF6D8), jar: RetroLook(0x9AD6F0, 0x0A2C40, soft: 0x5B2A18),
                      others: [RetroLook(0xB9E39A, 0x12331A, soft: 0xF3FBE8), RetroLook(0xFFA8B6, 0x43091A, soft: 0xFFF0F0), RetroLook(0xFFF7E0, 0x12331A, soft: 0xFFFFFF)]),
        .avril: Papers(opening: RetroLook(0x0B6785, 0xF0FEFF), night: RetroLook(0x062F4A, 0xDDF6FF), jar: RetroLook(0xFFD9B8, 0x3A1C05, soft: 0x2C9FBF),
                       others: [RetroLook(0x7FD8DC, 0x04303A, soft: 0xD9F7F6), RetroLook(0x0A5272, 0xEAFBFF, soft: 0x1C7497), RetroLook(0xB4EBD6, 0x04332A, soft: 0xEDFBF5)]),
        .mai: Papers(opening: RetroLook(0xFFF6E4, 0x2A1710), night: RetroLook(0x274B2A, 0xFFF6E4), jar: RetroLook(0x9FD07F, 0x16290C, soft: 0x6B3F1C),
                     others: [RetroLook(0xF9D66B, 0x2A1710, soft: 0xFFF6E4), RetroLook(0xBFE0A8, 0x16290C, soft: 0xFFFBEF), RetroLook(0xFFF6E4, 0x2A1710, soft: 0xFFFFFF)]),
        .juin: Papers(opening: RetroLook(0x86CEF8, 0x08233F), night: RetroLook(0x2B2F77, 0xF5F1FF), jar: RetroLook(0x86CEF8, 0x08233F, soft: 0xC6E9FF),
                      others: [RetroLook(0xFFC2D4, 0x47071F, soft: 0xFFF0F4), RetroLook(0xD3C4FF, 0x1D1047, soft: 0xF5F1FF), RetroLook(0xFFE08A, 0x3A2500, soft: 0xFFF8DF)]),
        .juillet: Papers(opening: RetroLook(0xFF7B9C, 0x36000F, soft: 0xFFF1C4), night: RetroLook(0x232A6B, 0xFFF3D6, soft: 0x3A4390), jar: RetroLook(0xFFF1C4, 0x4A1F05, soft: 0xFFFFFF),
                         others: [RetroLook(0xB5F0CD, 0x07381F, soft: 0xFFFFFF), RetroLook(0x5AD3DB, 0x002E34, soft: 0xE6FBFC), RetroLook(0xFFF1C4, 0x4A1F05, soft: 0xFF9DB5)]),
        .aout: Papers(opening: RetroLook(0xFFB26B, 0x3A1500), night: RetroLook(0x1B2C63, 0xFFEBC7), jar: RetroLook(0x8EDDEA, 0x03303A, soft: 0xB8233A),
                      others: [RetroLook(0x8EDDEA, 0x03303A, soft: 0xF1FCFE), RetroLook(0xF8E0A6, 0x3B2703, soft: 0xFFF9E8), RetroLook(0xFFB9A3, 0x431105, soft: 0xFFF1EB)]),
        .septembre: Papers(opening: RetroLook(0xFBFBF4, 0x1A2C86), night: RetroLook(0x1E4637, 0xF4F7EA), jar: RetroLook(0xFFE27A, 0x1F2A5C, soft: 0x23306F),
                           others: [RetroLook(0xFBFBF4, 0x1A2C86, soft: 0xFFFFFF), RetroLook(0x1E4637, 0xF4F7EA, soft: 0x2F5F4C), RetroLook(0xDDE8FC, 0x1A2C86, soft: 0xFFFFFF)]),
        .octobre: Papers(opening: RetroLook(0x1D1133, 0xFFB95C), night: RetroLook(0x0F0A1E, 0xE8D8FF), jar: RetroLook(0x3A1F66, 0xFFD9A0, soft: 0x15101F),
                         others: [RetroLook(0xF58A2C, 0x1D0C2B, soft: 0xFFC98C), RetroLook(0x45277A, 0xFFE2B8, soft: 0x5F3D9C), RetroLook(0xB5D44A, 0x1D1133, soft: 0xE6F2B4)]),
        .novembre: Papers(opening: RetroLook(0xEBDDC2, 0x3A2012), night: RetroLook(0x2F3A3F, 0xF6E7CC), jar: RetroLook(0xC9D3CF, 0x26302C, soft: 0x3F5B52),
                          others: [RetroLook(0x7E3219, 0xFFE9CC, soft: 0x9C4B2C), RetroLook(0xEBDDC2, 0x3A2012, soft: 0xFBF5E6), RetroLook(0xC9D3CF, 0x26302C, soft: 0xF1F5F3)]),
        .decembre: Papers(opening: RetroLook(0xB01C2B, 0xFFF3DA), night: RetroLook(0x122A47, 0xFFF3DA), jar: RetroLook(0xB01C2B, 0xFFF3DA, soft: 0x12633F),
                          others: [RetroLook(0x0F5438, 0xFFF3DA, soft: 0x22734F), RetroLook(0xFFF3DA, 0x0E4630, soft: 0xFFFFFF), RetroLook(0xB01C2B, 0xFFF3DA, soft: 0xBF3140)]),
        .valise: Papers(opening: RetroLook(0xE9A62B, 0x2A1600), night: RetroLook(0x10343A, 0xFFE9BF), jar: RetroLook(0x86C5BC, 0x0B2F2B, soft: 0xF6E3BE),
                        others: [RetroLook(0x1B6663, 0xFFF4DC, soft: 0x24726F), RetroLook(0xF7E9CC, 0x2C1A0C, soft: 0xFFF9EC), RetroLook(0xA83A22, 0xFFF1DC, soft: 0xB3452C)])
    ]
}
