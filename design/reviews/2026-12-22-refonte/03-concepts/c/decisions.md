# Concept C : listes denses, tout se déplie sur place

Aucune carte. Une seule brique, la ligne : libellé à gauche, réponse à droite. Chevron bas = se déplie ici, chevron droit = ouvre un écran, double chevron = menu. Pas d'icône ni de description par ligne. Gris = valeur connue ou proposée, noir = valeur réelle.

## Arbre (4 onglets au lieu de 5)
- **Accueil** : en cours, à confirmer, ensuite, compteurs, puis à régler. Ouvre la session, Ajouter, Réglages.
- **Planning** : semaines à la suite, total dans l'en-tête, jours vides regroupés. Un jour se déplie.
- **Bilan** : segment Heures | Paie, même liste par période. Une semaine ou un mois se déplie.
- **Outils** : recherche, épinglés, 9 thèmes repliés (108 fonctions), puis Ton app : Lieux, Emploi, Détection, Activer ou couper, Réglages.

## Actions par écran
| Écran | Principale | Secondaires |
|---|---|---|
| Accueil | Répondre au doute (Pleine ou Exacte), sinon Démarrer | Arrêter, corriger ou reporter (menu), déplier |
| Planning | Aucune ; Importer une photo si vide | Ajouter, copier, congé, revoir (menu) ; modifier, échanger, supprimer (jour déplié) |
| Bilan | Aucune ; taux horaire si absent | Partager, masquer les montants, déplier |
| Lieux | Aucune ; Ajouter si vide | Réduire les zones, rayon, type, fusionner, supprimer |
| Outils | Chercher | Déplier un thème, épingler (menu) |
| Session | Arrêter ou Confirmer | Heures, type, lieu, pause, note ; dupliquer, supprimer (menu) |
| Fonction | Une seule selon le type | Réglages, épingler, couper : feuille, hors du flux |

Pleine et Exacte ont le même poids exprès : mettre 1 h 00 en avant pour 25 min faites pousserait à gonfler la paie.

## Où va l'existant
| Aujourd'hui | Concept C |
|---|---|
| Carte Maintenant, « Voir les autres », « Pourquoi », « Pas maintenant » | À confirmer : une ligne par session ; pourquoi et plus tard dans son menu |
| Configuration, À savoir, lieux à vérifier, sauvegarde, revoir les sessions | À régler, sous les compteurs ; en tête si la détection est coupée |
| Tuiles Aujourd'hui, ruban, Ta journée, Tout voir | Semaine dépliée ; barres horaires du Planning ; Sessions et filtres depuis Bilan, un jour |
| Flèches de semaine, tuiles Prévu et Fait | Défilement et en-tête de semaine |
| Stats : Semaine ou Mois, flèches, graphique, moyennes, évolution | Lignes de période ; moyenne, contrat et écart dans la semaine dépliée ; le graphique disparaît, ses valeurs restent |
| Pleines ou exactes (Stats) | Réglages (y est déjà) |
| Paie : convention, primes, taux, relevé, CSV, JSON, détail du calcul | Bilan, Paie : Calcul, Relevé ; le détail se déplie dans le mois |
| Onglet Lieux, sa fiche | Outils, Ton app ; fiche dépliée ; aussi depuis le lieu d'une session |
| Emploi et paie (40) | Coupé en Paie 14 (avec Fin de mois et Primes à venir, pris à Planning), Contrat 14, Au taf 14 |
| Les 108 écrans | Tous gardés, sur un des 3 types |

## Gestes (touches depuis l'app ouverte sur Accueil, compté dans le code)
| Tâche | Avant | Après |
|---|---|---|
| Ça tourne, depuis quand | 0 | 0 |
| Confirmer hier pendant une session | 5 : Voir les autres, session, Choisir l'heure pleine, option, Enregistrer | 1 |
| Même chose, rien en cours | 3 | 1 |
| Corriger l'arrivée en cours | 3 + roue | 2 + roue |
| Arrêter | 2 (confirmation) | 1 (annulable) |
| Heures de la semaine, puis net du mois | 3 : Stats, Outils, Paie | 0 |
| Prochain créneau, férié | 1 | 0 |
| Conflit avec les cours | 3 et plus : Outils, thème, Cours ou taf | 1 (déplier) |
| Trouver une fonction | 3 : Outils, thème, ligne | 3, ou 2 si la valeur affichée suffit |
| Fonction épinglée | 2 | 2, ou 1 pour la valeur |
| Lieux | 1 | 2 (défilement en plus) : le prix à payer |

## Faisabilité SwiftUI (iOS 17)
`List(.plain)`, `Section`, `DisclosureGroup` avec style maison pour le chevron à droite, `.searchable`, `DatePicker(.compact)`, `Menu`, `.sheet` avec `presentationDetents`. Texte agrandi : `ViewThatFits` ou `dynamicTypeSize.isAccessibilitySize` passe la valeur sous le libellé. Barres horaires : `GeometryReader`, masquées en grand texte.
À écrire : un `summary(for:)` par module pour la valeur dans Outils, calculé au dépliage du thème (coût réel, 108 cas ; sans valeur, la ligne reste nue) ; « Exacte » comme réponse au doute (DouteView ne propose que des heures pleines) ; annuler après Arrêter ; Démarrer à une heure passée depuis Accueil (existe dans SessionAjout) ; regrouper les jours vides.

## Limites
- Valeurs ajoutées pour remplir, à ne pas prendre pour des données : détail par jour (3 h 35, 6 h 06, 1 h 08 = 10 h 49), semaine du 14, 12:00 à 13:00 pour l'heure pleine, lieux 2 et 3, frais. Calculés depuis le brief : 15 h 37 prévues, 204,93 € au 31 (sans majoration de férié), 10,74 € en direct.
- L'onglet Outils de départ n'a pas pu être vu (captures 21 toutes noires) : lu dans le code.
- Maquette fixe rendue par Chromium : ni VoiceOver, ni appareil testés. À 200 %, Ensuite et Compteurs passent sous le pli.
- Risque : sans carte ni couleur, la hiérarchie tient au gras et à l'ordre. À vérifier en critique.
