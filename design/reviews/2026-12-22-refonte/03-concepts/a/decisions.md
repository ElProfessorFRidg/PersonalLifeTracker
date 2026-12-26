# Concept A : la tâche immédiate

**Idée.** Chaque écran a trois étages fixes : la réponse en haut (lue), le détail au milieu (consulté), l'action en bas sous le pouce (faite). Toutes les demandes de l'app passent par une seule file au-dessus de la barre d'onglets, une question à la fois, répondue en 1 tap avec Annuler. Elle disparaît sans rien déplacer au-dessus. Le fond plein en haut de l'Accueil dit « ça tourne » avant même de lire.

**Croquis écartés.** Frise de la journée en fond (belle, mais l'état se lit mal en 1 s) ; gros bouton unique central (inutile quand la détection marche seule) ; pile de cartes triées (c'est l'app actuelle).

## Navigation (4 onglets au lieu de 5)
- **Accueil** : session, session passée, À savoir (cloche)
- **Planning** : jour, créneau, photo ou texte, copie, congé, revue de semaine
- **Stats** : Semaine | Mois | Net estimé (la Paie) ; sessions, relevé, fiche de paie
- **Outils** : épinglés, 10 thèmes, recherche, Lieux, Réglages

## Actions par écran
| Écran | Principale | Secondaires visibles | Dans le menu |
|---|---|---|---|
| Accueil | répondre à la question, sinon Démarrer | Arrêter, Corriger, Ajouter, À savoir | |
| Planning | Créneau (ou régler le conflit) | Photo, semaine avant et après | copier, congé, revue, aujourd'hui |
| Stats | choisir le total | partager, base pleine ou exacte | |
| Paie | Vérifier ma fiche | taux, primes, ratio, masquer, relevé | base et détail, SMIC |
| Lieux | régler le souci, sinon Ajouter | type dans la ligne, fusionner | |
| Outils | chercher | ouvrir, épingler, activer ou couper | |
| Session | Confirmer | borne, pleine ou exacte, type, lieu, pauses, note | dupliquer, supprimer |

## Où va l'existant
- **Accueil** : carte Maintenant, reprise après coupure, lieux à vérifier, doute, « J'étais encore là » → file de questions. « Pas maintenant » → glisser la question vers le bas, et action d'accessibilité ; « Pourquoi » → Corriger. Nudges et configuration 5 sur 7 → À savoir. Tuiles du jour et ruban → Planning, ligne du jour. « Tout voir » → Stats, Sessions.
- **Stats** : moyennes et comparaison → détail d'une ligne (Prévu, Cours) ; période → flèches.
- **Paie** : historique des taux → toucher 12,00 € ; employeurs → choix du contrat sous le mois s'il y en a plusieurs.
- **Lieux** : carte, rayon, passages, calibrage, suppression → fiche du lieu ; Plans automatique → Réglages.
- **108 fonctions** : toutes dans Outils. Thèmes du code gardés (Planning 18, Études 5, Trajets 7, Lieux 12, Confort devenu Quotidien 18, Données 8). « Emploi et paie » (40) est coupé en Paie 13, Contrat 18, Équipe 5, Congés 4. Trois gabarits : réponse chiffrée, liste, formulaire.

## Gestes (taps, comptés dans le code actuel, app ouverte sur l'Accueil)
| Tâche | Avant | Après |
|---|---|---|
| Voir si ça tourne | 0 | 0 (chrono à 185 px du haut au lieu de 555) |
| Régler le doute d'hier pendant un taf | 6 : Voir les autres, ligne, Choisir l'heure pleine, option, Enregistrer, Confirmer | 1 |
| Corriger l'arrivée en cours | 3 + réglage : Corriger, Arrivée, Enregistrer | 2 + réglage |
| Arrêter | 2 (dialogue) | 1 + Annuler |
| Démarrer | 2 (feuille) | 1 |
| Heures de la semaine | 1 | 0 |
| Net estimé | 2 : Outils, Paie | 0 |
| Prochain taf | 1 | 0 |
| Conflit cours et taf | 3 : Outils, Études, Cours ou taf | 0 (1 pour agir) |
| Ajouter un créneau | 3 : Planning, menu, Ajouter | 2 |
| Trouver une fonction par son nom | 3 + frappe | 2 + frappe si la réponse est dans la liste, sinon 3 |
| Ouvrir Lieux ou Réglages | 1 | **2 (perte assumée, usage rare)** |

## SwiftUI (iOS 17)
- File de questions, boutons, recherche : `safeAreaInset(edge: .bottom)`. File unique : étendre `DaySummary.decideNow`, qui ne montre pas le doute tant qu'une session tourne.
- Texte à 200 % : `dynamicTypeSize.isAccessibilitySize` sort la question du bas et la met sous l'état ; choix empilés ; axe du planning masqué, horaires seuls. Seul l'Accueil est dessiné à 200 %.
- Semaine : `GeometryReader` par ligne ou Swift Charts `BarMark`. Session : `DatePicker` `.wheel` en ligne. Sélecteur de totaux : boutons avec trait `.isSelected`.
- **À créer** : garder « heure exacte » par session (`DouteView` ne propose que deux heures pleines) ; annuler un arrêt ; `quickAnswer(facts:)` facultatif par module pour les réponses dans Outils, calculé seulement pour les lignes visibles.

## Limites
- Données inventées pour remplir : répartition lun. et mar. (la somme fait bien 10 h 49), rayons, contenu des listes, frais de 4,50 €, et tout l'écran 10 (conflit de janvier).
- Calculés depuis le brief : 11 h 24 et 136,51 € après réponse, 15 h 37 prévu, 204,93 € fin décembre (12,00 € x 0,79, sans majoration du férié).
- Risques : l'écran vide sous l'Accueil quand rien n'attend est voulu ; un arrêt touché par erreur compte sur Annuler ; Stats contient la Paie, le mot « Paie » n'est donc visible que dans Outils.
- Rendu Chromium avec Inter à la place de SF, rien testé sur iPhone.
