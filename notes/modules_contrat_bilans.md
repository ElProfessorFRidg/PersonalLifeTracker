# Modules des groupes Contrat et Bilans

STATUT : NON COMPILÉ, NON TESTÉ. Écrit sous Linux sans toolchain Swift. Seule la CI dira si ça compile et si les tests passent.

## Fait (23 modules, isAvailable: true, chacun en version courte)
Logique pure : App/Core/Logic/Modules/{Contrat,Bilans}. Écrans : App/Features/Modules/{Contrat,Bilans}.
Données propres : JSONFileStore `module_<id>.json` ou `@AppStorage plt.<id>.*`. Aucun modèle SwiftData ajouté.
Messages d'Accueil : rest_alert, multi_employer, age_rules, return_recap, holiday_outlook, place_memos, recaps.
Rappels : recaps, weekend_preview, holiday_outlook (5 au plus), age_rules.
Tests : Tests/UnitTests/{Contrat,Bilans}ModulesTests.swift (19 tests, valeurs calculées à la main).

## Pas fait (écarts avec la spec)
- Partout : pas de scan Vision, pas de pièces jointes, pas d'export PDF ni image (texte partagé seulement), pas de widgets ni App Intents.
- multi_employer : pas de filtre employeur dans les autres écrans (stats, paie, recherche), pas de conflit de trajet, pas de couleur d'employeur.
- contract_check : liste remplie à la main, pas de comparaison au minimum conventionnel.
- work_contacts : pas de sélecteur de contacts iOS ; "en retard" part de minutes choisies, pas d'un calcul de trajet.
- extra_time : pas de modèles par employeur ni de question à l'arrivée ; non branché sur paie ni relevé.
- multi_site : distance à vol d'oiseau (pas MapKit), pas de reclassement en "trajet pro", pas de ligne de frais, réglage "compté" purement mémo.
- rest_alert, age_rules : pas de règles de convention ; la date de naissance n'est pas reprise par short_night, breaks ou le simulateur ; pas d'abattement SMIC jeunes.
- constraint_counters : bornes sur les heures exactes (pas la base 13.1), pas de période de référence de convention, limite saisie seulement pour les dimanches.
- recaps : pas de bilan hebdomadaire ni de notes de journée. regularity : pas de découpage par lieu ou employeur.
- heatmap : pas de filtre employeur ni de vacances scolaires. self_compare : heures seulement, pas de décomposition par lieu.
- weekly_balance : pas d'objectifs. return_recap : pas de solde de congés ni d'état des permissions.
- holiday_outlook : pas de majoration du pack ni de motif détecté. day_replay : pas de carte, pas de correction autre que via la session.
- search : pas de questions en langage naturel, pas de filtres, pas de barre sur chaque onglet.
- place_memos : pas de notification à l'arrivée, pas de Face ID ; message d'Accueil seulement si une session tourne dans le lieu.

## Valeurs légales (ContratLaw.swift, relevées le 22 décembre 2026)
Vues dans des EXTRAITS de recherche web ; les pages n'ont pas pu être ouvertes (domaine bloqué). L'écran dit "à vérifier avec ton contrat".
- SMIC brut 12,51 euros depuis le 1er décembre 2026 : https://www.legifrance.gouv.fr/jorf/id/JORFTEXT000055143987
- Adulte : 10 h/jour, 48 h/semaine, 44 h sur 12 semaines : https://www.service-public.gouv.fr/particuliers/vosdroits/F1911
- 16-17 ans : 8 h, 35 h, repos 12 h, 2 jours consécutifs, nuit 22 h-6 h : https://www.service-public.gouv.fr/particuliers/vosdroits/F2216
- Moins de 16 ans : 7 h/jour, repos 14 h, nuit 20 h-6 h : F2216 via résumé de recherche, le moins sûr (35 h/semaine supposé identique).
- Pause : 20 min dès 6 h (adulte), 30 min après 4 h 30 (mineur) : https://www.service-public.gouv.fr/particuliers/vosdroits/F18205
- 6 jours au plus par semaine civile (L3132-1) : https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006902580
- Essai CDD (1 jour/semaine, 2 semaines ou 1 mois), CDI employé 2 mois : https://www.service-public.gouv.fr/particuliers/vosdroits/F1643
- Prime de précarité 10 % avec exceptions : https://www.service-public.gouv.fr/particuliers/vosdroits/F803
- Repos quotidien adulte 11 h : https://www.service-public.gouv.fr/particuliers/vosdroits/F990 (via résumé).

## Lignes risquées à la compilation
1. BLHeatmapView : `Canvas` + `SpatialTapGesture` dans `grid` (vérificateur de types).
2. BLSearchView.destination : `switch` avec `if let` dans un ViewBuilder ; init de LieuDetailView et SessionDetailView.
3. BLRecapsView : `TabView` + `ForEach(Array(cards.enumerated()), id: \.offset)`.
4. CTRestView : `ForEach(short, id: \.restart)` sur un tableau de tuples.
5. Vues (MainActor avec Xcode 16) : les fonctions `nudges` ne doivent appeler aucun membre statique de vue (CTPrefs sert à ça).
