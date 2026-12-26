# Critique à l'aveugle : X, Y, Z

**Verdict : ossature Y, 5 onglets conservés.** On y greffe les listes, la recherche et l'état refusé de X, puis trois détails de Z. Le rail de Z est jeté.
Preuves : captures `blind/`, citées par numéro. Gestes **simulés** sur image, pas testés par une personne. Scores subjectifs. Cible : iOS 17 (`project.yml`).

## 1. Scores

| Dimension (max) | X | Y | Z |
|---|---|---|---|
| Tâches (25) | 19 : tout sur l'accueil (01), corriger est long | 21 : corriger en 3 gestes (18), conflit écrit (01, 10) | 15 : conflit jamais écrit (01, 07) |
| Composition (15) | 9 : tableau uniforme (01, 11) | 12 : 3 zones nettes (01) | 9 : le rail mange la largeur (01) |
| Hiérarchie (15) | 10 : tout pèse pareil sous le chrono | 13 : le chrono domine (01) | 9 : hier passe avant maintenant (01) |
| Actions, composants (15) | 11 : pas de flèches de semaine (06) | 12 : action en bas, mais mauvais bouton en Paie (13) | 9 : 3 boutons, « ... » et « Fonctions, 14 » (01, 02) |
| Cohérence (10) | 7 | 8 | 7 |
| États (10) | 9 : refusé et premier jour exemplaires (04, 05) | 6 : Démarrer paraît désactivé (04) | 7 |
| Adaptation (5) | 4 (28, 29) | 3 : onglets chiffrés intenables à 200 % (12) | 4 (23) |
| Accessibilité (5) | 4 | 3 | 3 |
| **Total** | **73** | **78** | **63** |

Contraste : 12 textes gris ou inactifs échantillonnés, tous à 5,3:1 ou plus. VoiceOver et cibles réelles non testables ici.
Look IA : X non, mais austère. Y non. Z un peu : points, pointillés et hachures décoratifs partout.

## 2. Tâches simulées (gestes, frappe exclue)

| Tâche | Base | X | Y | Z |
|---|---|---|---|---|
| 1. Ça tourne, depuis quand | 0, sous 2 cartes | 0 | 0 | 0 |
| 2a. Confirmer hier | environ 4 | 1 | 1 | 1 |
| 2b. Corriger le départ | environ 4 | environ 5 | 3 | 4 à 5 |
| 3. Heures et net | 1, puis 2 pour le net | 0 | 0 | 0 |
| 4. Prochain taf / conflit | 1 / absent | 0 / 1 | 0 / 0 | 0 / introuvable |
| 5. Ouvrir Frais | 3 | 3 | 3 | 3, ou 2 si le taf tourne |

## 3. Défauts

Aucun P0 visible.
- **Y, P1.** Démarrer grisé quand la localisation est refusée (04), alors que c'est le seul recours. Recherche inversée, meilleur résultat en bas (17). Trois chiffres servant d'onglets (12). « Pleines / Exactes » loin du total qu'il change (12).
- **Y, P2.** Badge « 3 » permanent (01). « Tu es où, là ? » est un texte d'aide (05). « Vérifier ma fiche de paie » en action principale (13). La question d'hier disparaît sans réponse (03).
- **X, P1.** Semaine sans flèches (06). Base de calcul globale, pleines ou exactes, introuvable (09, 11).
- **X, P2.** Aucun graphique (09). Pas de pause directe pendant le taf (20). À 200 %, les jours vides et passés ne sont plus visibles (29).
- **Z, P1.** Hier au-dessus du taf en cours (01). Conflit absent. À 200 %, question et compteurs sortent du premier écran (23).
- **Z, P2.** Deux sélecteurs empilés (09). Samedi et dimanche absents du graphique (09). Renvois « Fonctions de... » sur plusieurs écrans (09, 11, 12, 17).
- **Y et Z, P1 de données.** Les 25 min sont déjà dans 10 h 49 (Y02 passe à 11 h 24 ; Z11 « Dont 25 min à confirmer »). Le code exclut les sessions non confirmées (`PayCalculator.unconfirmedSessionCount`). X a raison : **« 25 min à confirmer, pas compté »**.

**Pire que la base :** X perd le graphique ; X et Y éloignent Lieux d'un geste ; Z perd la lecture immédiate du chrono. Les trois perdent « Ta journée » (ruban et sessions du jour) et ne montrent pas les cartes de récupération.

## 4. Onglets : garder les 5

Retirer Lieux ne raccourcit aucune des 5 tâches. Cela ajoute un geste, casse une habitude et oblige à refaire `onReviewPlaces`. Seul gain : des cibles de 97 pt au lieu de 78, déjà suffisantes.
Ordre inchangé : Accueil, Planning, Lieux, Stats, Outils. Libellé « Stats ». Paie devient un segment de Stats.

## 5. Cahier des charges

**Règles communes**
- Une seule action pleine par écran, en bas, via `safeAreaInset`. À partir des tailles d'accessibilité, elle repasse dans le contenu.
- `PLTRow` sans icône ni sous-titre par défaut. Sous-titre seulement pour un fait (férié, conflit). Chevron droit = ouvre, chevron bas = déplie.
- Supprimer les bandeaux qui expliquent. Garder ceux qui signalent une erreur ou demandent une action.
- « ≈ » devant chaque montant estimé, sans phrase. Toute action réversible s'exécute tout de suite, avec Annuler (`UndoToastView`).

**Accueil** (Y01). De haut en bas :
1. Bandeau pleine largeur, couleur de `PLTCard(isNow:)` : date, « + », réglages ; « Taf, Marché du Canal » ouvre la session ; chrono ; barre 18:04 à 21:00 avec « reste 1 h 48 » (X01) ; **Arrêter** et **Corriger**. La pause va dans le détail. Supprimer « Salut ! » et « Tout roule ».
2. Lignes : Semaine 10 h 49 / 13 h avec barre, Décembre, Net estimé, Prochain taf « ven. 25, 18:00 à 21:00 », sous-titre « férié, aucun conflit » ou « conflit 2 h 00 ».
3. « Aujourd'hui » : `HourRibbon` et sessions du jour, « Tout voir ». Les tuiles Cours et Taf partent.
4. « À savoir » : 2 lignes au plus, puis « Tout voir ». Ni cloche ni badge.
5. Bas : question d'hier, deux boutons « 1 h 00 pleine » et « 25 min exacte », lien Corriger. Une question à la fois. La récupération passe avant. S'il existe plusieurs heures pleines non nulles, afficher « Choisir » et ouvrir le détail. « Exacte » enregistre les bornes exactes, `resolvedBound` l'accepte déjà.

États :
- *Rien en cours* : bandeau neutre, « Rien en cours », bouton plein « Démarrer au Marché du Canal », lien « Autre » (X03). La question d'hier reste, en boutons à contour.
- *Localisation refusée* (X04) : ligne « Localisation refusée » avec Autoriser ; bouton plein **« Démarrer à 18:00 »** si un créneau a commencé, sinon « Démarrer » ; liens « Autre heure » et « Pas venu ».
- *Premier jour* (X05) : « Ajouter ton lieu de taf », lien « Démarrer sans lieu », liste « À régler » de 5 lignes à valeurs grisées. Elle remplace `SetupCard` et disparaît une fois finie. Pas de compteurs à zéro.

**Planning** (Y09, Y10)
- En tête : prochain taf et conflit. Flèches de semaine. 7 lignes : jour, ruban horaire commun, horaires. Plein = fait, contour = prévu, hachuré = conflit, avec le mot écrit.
- Une ligne sous les flèches : « 15 h 37 prévues / 13 h » (X06).
- Toucher un jour le déplie (X07) : horaires, cours, férié, Congé, Échanger, Supprimer. Un seul jour ouvert.
- Bas : « + Créneau » plein, « Photo » secondaire. Reste dans « ... ». Vide : « Aucun créneau », et Photo devient l'action pleine.
- À 200 % : ruban masqué, horaires sous le jour, les 7 jours restent.

**Stats** (structure Y12, sans ses onglets chiffrés)
- Un seul sélecteur : **Semaine, Mois, Paie**. Puis flèches de période et grand total « 10 h 49 / 13 h ».
- Graphique actuel à 7 jours, contour pointillé pour le prévu, sans légende rédigée.
- Lignes : À confirmer (pas compté), Prévu dimanche 15 h 37, Cours, Moyenne par jour, Semaine d'avant, puis Base de calcul en `PLTPickerRow`. Partager en haut à droite. Vide : « Aucune session » et « Ajouter une session passée ».

**Paie** (Y13) : grand « ≈ 130,98 € net », puis un ticket : Heures, Taux, Primes, Brut, Ratio, Net. Valeurs modifiables au toucher. Dessous : Prévu au 31, À confirmer, Convention, Historique des taux, Vérifier ma fiche, Relevé (CSV, JSON). Aucun bouton plein. L'œil reste. Sans taux : champ grisé 12,51 € et Enregistrer (X12). Les quatre bandeaux actuels disparaissent, « sous le SMIC » reste sur la ligne du taux.

**Lieux** (Y15 et X17) : carte en haut, puis lignes « nom, type, en cours ou dernier passage ». Un lieu ouvre son écran (Z13) : carte, rayon, type, sessions, fiabilité, Renommer, Fusionner, Supprimer. Zones qui se touchent : une ligne avec « Réduire » et « Ignorer ». Les réglages de découverte et de Plans vont en bas. Supprimer « Comment ça compte ».

**Outils** (X13 à X16) : recherche en haut, meilleur résultat en premier, fonctions puis données. Favoris en lignes avec valeur, à la place des tuiles. Thèmes en accordéon, déjà codé. Valeur affichée seulement si elle est déjà calculée, jamais 108 calculs à l'ouverture. « Activer ou couper » en bas.

**Détail de session** (Y18, Y23) : lieu ; Arrivée et Départ côte à côte ; roue ouverte seulement après un toucher ; choix pleine ou exacte avec durée ; Type ; Pauses ; Note ; net estimé. Bas : « Confirmer 1 h 00 », ou « Arrêter » et « Pause » si elle tourne (Z17). Heure détectée en gris sous l'heure corrigée. Dupliquer et Supprimer dans « ... ». Remplace `DouteView` et « Trois façons de compter ».

**Gabarits de fonction** (titre au centre, réglages dans une feuille avec Épinglé et Active, X23)
- *Réponse* (X22, Y20) : contexte, grand chiffre, 3 à 5 lignes de calcul. Pas de bouton s'il n'y a rien à faire.
- *Liste* (Y21) : « 2 sur 5 », non cochés d'abord, ajout en bas, rappel. Vide : suggestions grisées à ajouter (X25).
- *Formulaire* (Y22) : montant en grand, clavier ouvert, 3 choix visibles, valeurs probables en gris, bouton « Noter 4,50 € » au-dessus du clavier.

**À prendre de Z, rien d'autre :** « 13 h atteintes à 18:23 » (19) dans Heures du contrat, la pause en session, l'écran d'un lieu.
**À jeter :** rail, hachures hors conflit, « Fonctions, 14 », bande de compteurs fixe, cloche, recherche inversée, double sélecteur.

## 6. À vérifier avant de livrer

1. Même total sur Accueil, Stats, Paie et Outils, session à confirmer exclue.
2. Question d'hier et récupération simultanées, nom de lieu long, 200 %, sombre, petit iPhone.
3. Inventaire avant et après, dont Fusionner, Lieux ignorés, CSV, JSON, Copier et Revoir la semaine.
4. Captures du simulateur et VoiceOver : les maquettes ne prouvent ni la lecture vocale ni les cibles de 44 pt.
