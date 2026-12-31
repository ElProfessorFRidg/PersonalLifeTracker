# Direction V2 : prime sur les captures de 05-prototype et sur BRIEF.md pour tout ce qui est visuel

Aubin a trouvé la première maquette « vieille application, pas de design, pas de hiérarchie, pas d'arrondi ». Il a laissé le choix du nouveau style. Les parcours, le contenu et les règles métier de `spec.md`, `MIGRATION.md` et `CORRECTIONS.md` restent valables ; leur mise en page en bandes plates est abandonnée.

Références à ouvrir : `08-direction-v2/A.png`, `B.png`, `C.png` (données d'exemple).

| Écran | Modèle |
|---|---|
| Accueil | A gauche : cadran 24 h (`PLTDayDial`), chrono au centre, Arrêter et Pause dessous, carte Cette semaine, question d'hier avec 2 pilules |
| Planning | C milieu : grille de semaine (`PLTWeekGrid`), carte du jour choisi, conflit avec action |
| Lieu (fiche) | B gauche : carte en haut, `PLTSheetPanel` qui la recouvre |
| Session (détail) | B gauche sans la carte : chrono ou durée en grand, `PLTProgressTrack` entre arrivée et départ |
| Stats, semaine | A droite : `PLTArcGauge`, puis `PLTBarChart` par jour, puis carte du net |
| Stats, mois et Paie | B droite : montant en très grand, `PLTAreaCurve` du net cumulé, puis le ticket |
| Outils et fonctions | mêmes cartes ; une seule réponse en grand en haut, dessinée quand il y a de quoi |

## Règles
1. Un seul héros par écran : un chiffre 3 à 6 fois plus grand que le reste, ou un instrument dessiné avec de vraies données. Jamais de dessin décoratif ni de courbe inventée.
2. Trois niveaux de texte au plus par carte, différents en taille ET en graisse. Unité plus petite et en gris.
3. Couleur = information : vert taf, rose cours, bleu courses, ambre alerte. Boutons principaux : vert ou rose dans une tête d'activité (`PLTHeroButtonStyle(isPrimary: true)`), blanc ailleurs (`pltPrimary`). Rien d'autre n'est coloré.
4. Cartes `PLTCard` et `PLTListGroup` arrondies, posées sur le fond, 12 à 16 d'écart. Jamais de carte dans une carte, jamais 4 cartes identiques d'affilée : regrouper en une liste, ou varier (héros, paire de tuiles, liste).
5. Coins : toujours `Theme.Radius` (small champs, medium blocs internes, group cartes, sheet panneaux) ; boutons et pastilles en `Capsule`.
6. Chiffres importants en `design: .rounded` avec `.monospacedDigit()`. `.contentTransition(.numericText())` si la valeur change sous les yeux.
7. Animation par ressort courte, coupée si `pltReduceAnimations` ou Réduire les animations.
8. Barre d'onglets et feuilles : celles du système.
9. Aucun effet lourd : pas de flou empilé, pas de `TimelineView` à la seconde autour de tout un écran. `DialFace` hors de la vue qui bat la seconde.
