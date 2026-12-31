# Consignes communes d'implémentation (refonte du 22/12)

Lis d'abord : `CLAUDE.md`, `notes/modules_guide.md` (dernière section), `design/reviews/2026-12-22-refonte/05-prototype/spec.md`, les PNG de tes écrans dans ce dossier (outil Read), la section 5 de `04-critique/critique.md`, puis `App/Core/Design/PLTHero.swift`, `PLTGauge.swift`, `HourRibbon.swift`, `PLTRow.swift`, `PLTCard.swift`, `PLTFields.swift`.

But : les vrais écrans SwiftUI ressemblent au prototype (structure, hiérarchie, bandeau, relief), avec les vraies données. Ce n'est pas un habillage : réorganise l'écran.

Règles
- Aucune fonction, donnée ou action existante ne disparaît. Si tu en déplaces une, note où. Aucune donnée d'exemple du prototype dans le code.
- Une estimation reste marquée (≈ ou « Estimation »). Une session à confirmer n'est jamais comptée. Mêmes totaux partout : réutilise les calculs existants.
- Pas de texte d'aide. États vides d'une ligne. Valeur connue en grisé (`isValuePlaceholder`). Une action principale. Français, tutoiement, pas de tiret cadratin ni d'emoji.
- Couleurs uniquement par `palette`. Graphiques : `tone.chart(palette)`, jamais `palette.work/study`. Danger jamais sur `palette.fill`.
- Texte jusqu'aux tailles d'accessibilité : rien de coupé, `AnyLayout` ou `ViewThatFits` si une ligne ne tient pas. Cibles 44 pt. VoiceOver : libellés sur les boutons icône.
- Aucun compilateur Swift ici, seule la CI macOS compile (Swift 5, iOS 17) : types explicites, 10 vues max par builder, pas de longues chaînes `+`, `switch` exhaustifs, relis chaque appel contre la vraie signature. Pas de `DateFormatter()` dans une vue (`Formatting.formatter`), `context.saveOrReport()` et jamais `try? context.save()`.
- Performance : aucun calcul d'historique dans un `TimelineView` à la seconde, rien de lourd dans `body`.
- Logique nouvelle = fonction pure dans `App/Core/Logic` avec tests. N'affaiblis aucun test ; si un test décrit une ancienne interface, adapte-le honnêtement et signale-le.
- Écris seulement dans tes dossiers. Un besoin dans `App/Core/Design` : signale-le dans ton rapport, ou crée un fichier privé à ton dossier. Pas de commit, pas de push, pas de PROGRESS.md.
- Commentaires courts en français. Supprime le code mort que tu crées.

Rapport final, 15 lignes max : fichiers, fonctions déplacées, écarts au prototype, doutes de compilation, tests touchés.

## Mise à jour après la 3e critique
- Autorisation : voir la dernière ligne de `../STATUS.md` (décision d'Aubin). `CORRECTIONS.md` prime sur le prototype, `MIGRATION.md` donne le contrat fonctionnel.
- Les groupes sont des bandes pleine largeur (déjà dans `PLTCard`, `PLTListGroup`, `PLTTicket`, `PLTScreen`, `PLTHeroScreen`). Relis `App/Core/Design/PLTHero.swift`, `PLTCard.swift`, `PLTTicket.swift`, `UndoCenter.swift`.
- Temps compté d'une session : `session.worked(base:now:)`, pauses non payées retirées. `DaySessionInput` et `PaySessionInput` prennent `unpaid:` (`UnpaidBreaks.bySession()`).
- `ModuleCatalog.sections`, `ranked(query:)` et `ModuleKeywords` existent déjà, avec tests.
- Conflits taf contre cours : `ClassWorkRules.conflicts` et `EcoleClasses.slots` existent.
- Fin de lot : `python3 scripts/ui_inventory.py --diff design/reviews/2026-12-22-refonte/06-implementation/inventaire-avant.txt`, justifie chaque « DISPARU » de tes dossiers.
