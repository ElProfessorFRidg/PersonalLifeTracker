# Modules Argent (groupe Paie)

STATUT : NON COMPILÉ, NON TESTÉ (pas de toolchain Swift). La CI est le seul compilateur.

## Fait (13 modules, `isAvailable: true`)
- Socle pur `App/Core/Logic/Modules/Paie/ArgentShared.swift` : contrat suivi, réglages, estimation sur une période quelconque (mêmes `PayRules`), `ArgentPeriod` (fonction pure "du 26 au 25", réutilisable), saisies.
- `simulator` : semaine réelle + prévue + créneaux imaginés, autre taux, scénarios enregistrés.
- `month_forecast` : reste estimé avec fourchette, frais, épargne, "ce que tu touches" (pay_date).
- `premium_planner` : dimanches et fériés sur 60 jours, supplément du créneau type, cases à cocher.
- `live_earnings` : compteur à la seconde pendant une session en cours, masqué en mode discret.
- `true_hourly_rate`, `travel_cost`, `expenses` (CSV), `savings`, `tax_threshold`.
- `pay_period` (clôture par employeur, rappel 3 j avant), `pay_date` (week-ends et fériés, rappel, montant reçu).
- `payslip_check` (saisie guidée, comparaison ligne à ligne, message modifiable), `pay_reconciliation` (6 périodes, deux sens).
- Accueil : messages pay_period, pay_date, savings, tax_threshold.
- Tests : `Tests/UnitTests/PaieModulesTests.swift`.

## Pas fait (écarts avec la spec)
- Un seul contrat suivi (celui en cours), pas de multi-employeur dans ces écrans.
- Simulateur : pas de comparaison A/B côte à côte, pas de glisser-déposer, ni annuler/rétablir, ni "appliquer au planning", ni alertes de repos, congés ou changement de convention.
- live_earnings : ni widget ni Live Activity.
- pay_period : l'écran Paie et le relevé restent en mois civil (fichiers non possédés) ; score de fiabilité et envoi des heures non alignés.
- payslip_check : pas de scan OCR, pas de contrôle des congés.
- pay_reconciliation : quota proratisé simple, sans les règles de report de la section 106 ; pas de journal ni d'extrait de planning.
- expenses : pas de photo ni de lecture du ticket, export CSV seulement. travel_cost : pas de MapKit (distance saisie ou vol d'oiseau).
- premium_planner : pas d'option "appliquer au planning". pay_date : jour saisi, pas lu sur la fiche.
- Primes mensuelles/annuelles sur une période à cheval : le mois de versement annuel est comparé au début de période (décalage d'un mois possible avec une clôture le 25).

## Valeurs légales (relues en ligne le 2026-12-22)
| Valeur | Où | Source |
|---|---|---|
| SMIC 12,51 EUR brut depuis le 01/12/2026 (historique depuis janvier 2022 : 10,57 / 10,85 / 11,07 / 11,27 / 11,52 / 11,65 / 11,88 / 12,02 / 12,31, Insee https://www.insee.fr/fr/statistiques/1375188) | `SmicReference` | https://www.legifrance.gouv.fr/jorf/id/JORFTEXT000055143987 ; https://www.urssaf.fr/accueil/outils-documentation/taux-baremes/montant-smic.html ; https://code.travail.gouv.fr/fiche-ministere-travail/le-smic |
| 35 h ; +25 % sur 8 h puis +50 % | pack général | Légifrance L3121-27 (LEGIARTI000033020376), L3121-36 (LEGIARTI000033020341) |
| 1er mai : +100 % (établissements qui ne peuvent pas fermer) | pack général | L3133-6 (LEGIARTI000033020878) |
| Heures complémentaires : +10 % jusqu'à 1/10, +25 % au-delà | texte "à renseigner" du pack (NON calculé, le format n'a pas cette règle) | L3123-29 (LEGIARTI000033019947) |
| Seuil étudiant 2025 : 5 405 EUR | `ArgentTaxThreshold` | https://www.impots.gouv.fr/particulier/salaires-et-assimiles |
| Seuil 2026 : 5 554 EUR, CALCULÉ, pas publié | idem | règle BOFiP BOI-RSA-CHAMP-20-50-50-20 (SMIC moyen x 3) |
| Seuil 2027 : 5 692 EUR, PROVISOIRE | idem | suppose 12,51 toute l'année |
`tax.json` (spec 29) n'est pas créé : constantes en Swift. SMIC toujours pas dans `legal.json`.

## Tests existants adaptés
- `PayCalculatorTests` : SMIC 12,02 / 01-01-2026 devient 12,51 / 01-12-2026, date "plus de 6 mois" déplacée au 01-06-2027, ajout de l'historique.
- `ConventionPackTests` : le pack général est maintenant VÉRIFIÉ (test renommé, valeurs contrôlées).

## À faire par le propriétaire des écrans Paie
`PaieView.swift` (~ligne 669) et `PaieTauxView.swift` (~lignes 140 et 223) écrivent encore que le SMIC n'est "pas vérifiée" : textes à changer. `PaieTauxView` "Je suis au SMIC" ne propose que la valeur actuelle à partir du 01/12/2026 (les mois d'avant : 12,31 puis 12,02, voir `SmicReference.history`).

## Lignes risquées (compilation)
1. `ArgentUI.swift` : `ArgentScreen` générique, `@ViewBuilder inner` avec `let` puis `if`.
2. `ArgentForecastViews.swift` : `TimelineView(.periodic(from:by:))` avec closure non annotée.
3. `ArgentPeriodViews.swift` : `binding<V>(_ keyPath: WritableKeyPath, _:)` générique.
4. `ArgentRateTaxViews.swift` / `ArgentSavingsExpensesViews.swift` : gros `body` avec `let` (vérificateur de types).
5. `ArgentShared.swift` : closure `rateOnDay` et `secondsByRate[r, default: 0]`.
