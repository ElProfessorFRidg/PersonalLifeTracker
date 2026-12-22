# Guide : construire les modules d'un groupe

Règle prioritaire : voir « Règle d'interface » dans CLAUDE.md (pas de texte d'aide inutile, valeurs connues en grisé).

Groupes dans `App/Features/Modules/<Groupe>/<Groupe>Modules.swift` : `ids`, `screen(for:)`, `nudges(...)`. C'est le SEUL branchement :
l'onglet Outils, la fiche du module, l'Accueil (« À savoir ») et le routage s'en servent tout seuls. Ne touche ni Accueil, ni Réglages, ni RootView.

1. Lis la spec du module : `python3 scripts/module_info.py <id>` puis `python3 scripts/spec_section.py N` (jamais la spec entière).
2. Logique pure dans `App/Core/Logic/Modules/<Groupe>/*.swift` (Foundation seulement), sur `AppFacts` (`App/Core/Facts/AppFacts.swift` : lis-le, il a déjà
   périodes, minutes retenues, contrat du jour, taux, brut estimé, prochain créneau).
3. Écran : `struct XView: View` qui commence par `PLTScreen(title:) { ... }`. Données par `FactsReader { facts in ... }`.
   Écritures : `@Environment(\.modelContext)` avec les modèles existants. PAS de nouveau modèle SwiftData.
4. Données propres au module : `JSONFileStore<T>(fileName: "module_<id>.json")` (Codable) ou `@AppStorage("plt.<id>....")`.
5. Notifications : `ModuleReminderScheduler.replace(moduleID:with:)`, au plus 5 dates futures, reprogrammées quand l'écran change les données.
6. Message d'Accueil : `ModuleNudge` avec un id stable, seulement s'il est utile MAINTENANT. Pas de message permanent, pas plus d'un par module.
7. Registre : passe `isAvailable: true` sur la ligne du module dans `App/Core/Modules/ModuleRegistryData.swift` avec un `sed -i` sur cette ligne seule
   (d'autres agents modifient d'autres lignes en même temps). Réécris `summary` s'il répète le titre.
8. Tests : `Tests/UnitTests/<Groupe>ModulesTests.swift` (plusieurs fichiers possibles), attendus écrits à la main, calendrier explicite (`TestSupport.swift`).

## UX exigée
- Le résultat utile en premier (un chiffre, une phrase, une action), les réglages après. Un écran = une question de l'utilisateur.
- Pré-remplis avec ce que l'app sait déjà. Aucune saisie obligatoire pour voir quelque chose. État vide = explication en une phrase + un bouton qui règle le problème.
- Textes courts, tutoiement, ton détendu mais sérieux sur l'argent et le droit. Pas de tiret cadratin, pas d'emoji. Cibles 44 pt, étiquettes VoiceOver.
- Composants : PLTCard, PLTListGroup + PLTRow, StatTile, PLTChip, PLTBanner, PLTEmptyState, PLTSectionHeader, HourRibbon, `.buttonStyle(.pltPrimary)`.
  Couleurs par `palette` ou `PLTTone`. Montants par `settings.formatMoney(_:)`, durées par `Formatting.duration(minutes:)`, heures par `Formatting.clock`.
- Toute suppression passe par `UndoCenter` (`@Environment(UndoCenter.self) private var undoCenter: UndoCenter?`) ou une confirmation.

## Honnêteté
- Valeur légale = constante nommée avec source (URL) et date, vérifiée en ligne si possible, sinon « à vérifier » écrit dans l'écran. L'app informe, elle n'affirme pas un droit.
- Ce qui manque de données se dit (« Je ne sais pas encore »), jamais un chiffre inventé.

## Compilation (la CI macOS est le seul compilateur)
Swift 5, iOS 17. Types explicites, tableaux annotés, `switch` exhaustifs, imports complets, au plus 10 vues directes par ViewBuilder, vues découpées en petites
propriétés (le vérificateur de types échoue sur les gros corps), noms de types uniques dans tout le dépôt (`grep` avant de nommer ; préfixe par le groupe en cas de doute),
fonctions et propriétés privées aux fichiers. Relis chaque fichier une fois écrit.

## Outils communs ajoutés (passe UI du 22/12)
- `context.saveOrReport()` au lieu de `try? context.save()` : un échec s'affiche, il n'est jamais avalé.
- `Formatting.formatter(pattern, calendar:)` : formateur réutilisé, jamais `DateFormatter()` dans une vue.
- Graphiques : `tone.chart(palette)` ou `palette.chartWork/chartStudy/chartErrand` (contrôlées pour les daltoniens). `palette.work/study/errand` pour texte et icônes.
- `PLTEmptyState` : une ligne, `message` seulement si indispensable.

## Direction visuelle (22/12, demande d'Aubin) : à suivre partout
Référence : `design/reviews/2026-12-22-refonte/05-prototype/` (PNG et spec.md). Sombre d'abord, jamais de fond blanc, relief en trois niveaux.
- `PLTHeroScreen(title:isRoot:tone:) { bandeau } content: { groupes } bar: { action }` remplace `PLTScreen` dès qu'un écran a une réponse principale. Omettre `bar` s'il n'y a rien à faire. Ne jamais passer un `bar` qui peut être vide.
- Dans le bandeau : `PLTHeroCaption` (contexte), `PLTHeroFigure(valeur, suffix:, size:)` (le chiffre), `PLTGauge` ou `PLTSegmentBar`. Boutons simples = `Button` sans style. Bouton icône = `PLTHeroIcon` avec `.buttonStyle(.plain)`.
- Tonalité : `.work` vert, `.study` prune, `.errand` ocre, `.neutral` si aucune activité.
- Groupes en bandes d'un bord à l'autre, sans rayon (automatique dans `PLTScreen` et `PLTHeroScreen`). Jamais un groupe dans un groupe. Côte à côte dans une grille : ajoute `.environment(\.pltBand, false)` sur la grille.
- Bandeau neutre dès que rien ne tourne ; couleur de la session en cours sur les onglets seulement. `PLTHeroButtonStyle(tone:, isPrimary: true)` pour l'action principale du bandeau.
- Contrat dépassé : « dépasse de 2 h 37 », `palette.warning` (dans un bandeau : `palette.heroOver`).
- `PLTTicket` et `PLTTicketLine` pour un calcul.
- Groupes : `PLTSectionHeader` puis `PLTListGroup` ou `PLTCard` ; `raised: true` pour LE groupe mis en avant (un seul). 2 à 4 zones par écran.
- `PLTRow` : valeur à droite, icône seulement si elle aide ; avec une tonalité d'activité elle devient une barre de couleur ; `isValuePlaceholder: true` pour une valeur grisée.
- `PLTChoiceButton` (deux réponses), `PLTTwinFigures` (deux chiffres), `HourRibbon(planned:conflicts:showsAxis:)`.

## Direction V2 (22/12/2026, remplace les bandes pleine largeur)
Règles et modèles : `design/reviews/2026-12-22-refonte/06-implementation/DIRECTION-V2.md`. Composants dessinés : `PLTDayDial`, `PLTWeekGrid`, `PLTArcGauge`, `PLTBarChart`, `PLTAreaCurve`, `PLTProgressTrack`, `PLTSheetPanel`. `pltBand` n'existe plus.
