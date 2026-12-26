# Assistant de configuration (setup_assistant)

Retour d'usage : rien n'aide à configurer l'app, rien ne se configure tout seul. L'assistant lit l'état réel et propose des actions en un tap.

## Fichiers
- `App/Core/Logic/SetupChecklist.swift` : règles pures (faits en valeurs simples, 7 étapes, statuts done / todo / blocked / notApplicable, progression, règle d'affichage de la carte).
- `App/Core/Services/SetupAutomation.swift` : `SetupFactsBuilder` (état réel vers faits), `SetupDismissal` (« Plus tard » dans UserDefaults), `SetupAutomation` (actions en un tap).
- `App/Features/Setup/SetupAssistantView.swift` (écran poussé, sans argument) et `SetupCard.swift` (carte de l'Accueil).
- Accueil : `SetupCard()` sous les cartes de récupération. Réglages : ligne « Assistant de configuration » en tête.

## Étapes (dans l'ordre)
1 Localisation « Toujours » (bloquée si « Pendant l'utilisation » ou refusée, action : réglages iOS). 2 Notifications. 3 Premier lieu de type taf. 4 Employeur et contrat (emploi actif). 5 Taux horaire (paie active, bloqué sans contrat). 6 Planning (planning_ocr actif). 7 Heures du contrat (contract_hours actif, bloqué sans contrat, fait quand un contrat a des heures par semaine > 0).

## « Tout configurer »
Ouvre les étapes manquantes une à une, avec les mêmes pages que l'onboarding : une phrase, puis la fenêtre iOS au toucher du bouton. L'assistant ne crée plus de lieu ni d'employeur tout seul ; le contrat vient de la feuille « Ton contrat » et s'annule d'un toucher. Les fonctions utiles sont activées une fois après l'onboarding (`ModuleStore.enableRecommendedOnce`).

## « Plus tard »
`SetupDismissal` garde le drapeau et les étapes de permission bloquées à ce moment. La carte revient si une autre permission se bloque (règle `shouldShowCard`, testée).

