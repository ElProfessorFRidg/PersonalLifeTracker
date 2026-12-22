import SwiftUI

/// Boutons posés sur la carte "Maintenant" (fond d'accent) : fond inversé pour garder le contraste.
struct NowCardButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(prominent ? palette.accent : palette.accentOn)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, Theme.Spacing.m)
            .background(prominent ? palette.accentOn : palette.accentOn.opacity(0.18),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Lien discret sous les boutons de la carte "Maintenant".
struct NowCardLinkStyle: ButtonStyle {
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.accentOn)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Ce que la carte "Maintenant" peut déclencher.
struct NowCardActions {
    var onStop: () -> Void
    var onChooseDoubt: () -> Void
    var onConfirm: () -> Void
    var onPostpone: () -> Void
    var onAddPlace: () -> Void
    var onSkipFirstPlace: () -> Void
    var onShowOthers: () -> Void
    var onWhy: () -> Void
}

/// Carte "Maintenant" : une seule chose à faire. La décision vient de DaySummary.decideNow.
struct AccueilNowCard: View {
    let decision: NowDecision
    /// Session dont parle la décision, nil pour le premier jour et l'état calme.
    let session: WorkSession?
    /// Vrai si une session en cours devrait être finie.
    let looksFinished: Bool
    /// Faux tant qu'aucun lieu n'existe (et que l'utilisateur n'a pas dit « Plus tard »).
    let proposesFirstPlace: Bool
    let calmMessage: String
    /// Autres questions en attente, hors celle affichée.
    let othersCount: Int
    let actions: NowCardActions

    private var canExplain: Bool {
        switch decision {
        case .confirmDetected, .chooseDoubt: return true
        case .confirmRunning, .firstDay, .calm: return false
        }
    }

    var body: some View {
        PLTCard(isNow: true) {
            HStack(alignment: .firstTextBaseline) {
                Text("MAINTENANT")
                    .font(.footnote.weight(.semibold))
                    .tracking(0.6)
                    .opacity(0.85)
                    .accessibilityLabel("Maintenant")
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                if canExplain {
                    Button("Pourquoi cette carte ?", action: actions.onWhy)
                        .buttonStyle(NowCardLinkStyle())
                }
            }
            mainContent
            linksRow
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        switch decision {
        case .confirmDetected:
            detectedContent
        case .confirmRunning:
            runningContent
        case .chooseDoubt:
            doubtContent
        case .firstDay:
            firstDayContent
        case .calm:
            calmContent
        }
    }

    @ViewBuilder
    private var linksRow: some View {
        if canExplain || othersCount > 0 {
            HStack(spacing: Theme.Spacing.m) {
                if canExplain {
                    Button("Pas maintenant", action: actions.onPostpone)
                        .buttonStyle(NowCardLinkStyle())
                }
                Spacer(minLength: 0)
                if othersCount > 0 {
                    Button("Voir les autres (\(othersCount))", action: actions.onShowOthers)
                        .buttonStyle(NowCardLinkStyle())
                }
            }
        }
    }

    private func textBlock(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.title2.weight(.bold))
            Text(message)
                .font(.subheadline)
                .opacity(0.9)
        }
    }

    private var calmContent: some View {
        let later: String = othersCount > 0 ? " Il en reste \(othersCount) pour plus tard." : ""
        return textBlock(title: "Rien à faire, profites-en.", message: calmMessage + later)
    }

    @ViewBuilder
    private var firstDayContent: some View {
        if proposesFirstPlace {
            textBlock(title: "On commence par un lieu ?",
                      message: "Ajoute ton taf ou ta fac. Dès que t'y es, je note tes heures tout seul. Rien ne sort de ton tel.")
            HStack(spacing: Theme.Spacing.s) {
                Button("Ajouter un lieu", action: actions.onAddPlace)
                    .buttonStyle(NowCardButtonStyle(prominent: true))
                Button("Plus tard", action: actions.onSkipFirstPlace)
                    .buttonStyle(NowCardButtonStyle(prominent: false))
            }
        } else {
            textBlock(title: "On commence quand tu veux.",
                      message: "Appuie sur Démarrer quand tu arrives au taf ou en cours. Je compte tes heures pour toi, et rien ne sort de ton tel.")
        }
    }

    @ViewBuilder
    private var detectedContent: some View {
        if let session = session {
            textBlock(title: NowCardText.detectedTitle(session), message: NowCardText.detectedMessage(session))
            HStack(spacing: Theme.Spacing.s) {
                Button("Oui, c'est bon", action: actions.onConfirm)
                    .buttonStyle(NowCardButtonStyle(prominent: true))
                correctLink(session)
            }
        } else {
            calmContent
        }
    }

    private func correctLink(_ session: WorkSession) -> some View {
        NavigationLink {
            SessionDetailView(session: session)
        } label: {
            Text("Corriger l'heure")
        }
        .buttonStyle(NowCardButtonStyle(prominent: false))
    }

    @ViewBuilder
    private var runningContent: some View {
        if let session = session {
            let start: String = Formatting.clock(session.startDate, calendar: session.calendar)
            if looksFinished {
                textBlock(title: "\(session.activity.title) depuis \(start), t'as fini ?",
                          message: "Arrête la session quand t'as terminé, ou corrige l'heure si elle est fausse.")
                HStack(spacing: Theme.Spacing.s) {
                    Button("Arrêter", action: actions.onStop)
                        .buttonStyle(NowCardButtonStyle(prominent: true))
                    correctLink(session)
                }
            } else {
                textBlock(title: "Tout roule, je compte.",
                          message: "\(session.activity.title) depuis \(start). T'as rien à faire.")
            }
        } else {
            calmContent
        }
    }

    @ViewBuilder
    private var doubtContent: some View {
        if let session = session, let end = session.endDate {
            let cal: Calendar = session.calendar
            let start: String = Formatting.clock(session.startDate, calendar: cal)
            let stop: String = Formatting.clock(end, calendar: cal)
            textBlock(title: "Il me faut une heure pleine.",
                      message: "Ta session de \(session.activity.title) de \(start) à \(stop) tombe entre :15 et :45. Choisis l'heure à garder.")
            Button("Choisir l'heure", action: actions.onChooseDoubt)
                .buttonStyle(NowCardButtonStyle(prominent: true))
        } else {
            calmContent
        }
    }
}

/// Session en cours : chrono en direct (le parent fournit `now` via TimelineView), lieu, heure de début.
struct AccueilRunningCard: View {
    @Environment(\.palette) private var palette
    let session: WorkSession
    let now: Date
    let onStop: () -> Void

    var body: some View {
        let cal: Calendar = session.calendar
        let start: String = Formatting.clock(session.startDate, calendar: cal)
        let seconds: Int = session.exactSeconds(now: now)
        let placeName: String = session.place?.name ?? "Sans lieu"
        let origin: String = session.source == .manual ? "démarrée à la main" : "détectée"
        return PLTCard {
            HStack {
                PLTChip("\(session.activity.title) en cours", kind: session.activity.chipKind)
                Spacer(minLength: 0)
            }
            Text(placeName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text(Formatting.timer(seconds: seconds))
                .font(.system(size: 48, weight: .semibold, design: .default).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .accessibilityLabel("Durée de la session en cours")
                .accessibilityValue(Formatting.duration(seconds: seconds))
                .accessibilityAddTraits(.updatesFrequently)
            Text("Depuis \(start), \(origin).")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            HStack(spacing: Theme.Spacing.s) {
                Button(action: onStop) {
                    Label("Arrêter", systemImage: "stop.fill")
                }
                .buttonStyle(.pltSecondary)
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    Label("Corriger", systemImage: "pencil")
                }
                .buttonStyle(.pltSecondary)
            }
        }
    }
}
