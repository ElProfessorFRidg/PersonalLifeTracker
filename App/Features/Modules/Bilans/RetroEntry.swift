import SwiftUI

/// Le récap d'une période, à revoir quand on veut : dans Stats et dans Bilans. Rien sans assez de sessions confirmées.
struct RetroEntry: View {
    let kind: RetroKind
    let interval: DateInterval
    let facts: AppFacts

    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(RetroSeen.openedKey) private var opened: String = ""
    @State private var shown: Retro?

    var body: some View {
        if let retro = ready {
            RetroCover(retro: retro) {
                shown = retro
                opened = RetroSeen.adding(retro.id, to: opened)
            }
            .fullScreenCover(item: $shown) { (retro: Retro) in RetroView(retro: retro) }
        }
    }

    private var ready: Retro? {
        if !modules.isActive("recaps") { return nil }
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let gross: String? = RetroMoney.gross(facts, interval: interval, settings: settings, isPayActive: modules.isActive("pay"),
                                              now: now, calendar: calendar)
        return RetroRules.make(kind, interval: interval, facts: facts, gross: gross, now: now, calendar: calendar)
    }
}

/// Le récap du moment sur l'Accueil : la grande carte tant qu'il n'a pas été ouvert, une ligne pour le revoir ensuite.
struct RetroInviteCard: View {
    let offer: RetroOffer
    let onOpen: () -> Void
    let onHide: () -> Void

    var body: some View {
        Group {
            if offer.isOpened {
                PLTListGroup {
                    PLTRow(symbol: "play.fill", tone: .neutral, title: offer.retro.againTitle, showsChevron: true, showsSeparator: false, action: onOpen)
                }
            } else {
                RetroCover(retro: offer.retro, action: onOpen)
            }
        }
        .contextMenu {
            Button(action: onHide) { Label("Masquer", systemImage: "eye.slash") }
        }
        .accessibilityAction(named: "Masquer", onHide)
    }
}
