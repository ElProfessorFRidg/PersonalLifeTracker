# Spec du prototype haute fidélité

Ossature : critique, section 5. Direction visuelle : sombre d'abord, clair teinté, zones de surface distinctes. `index.html` est entièrement cliquable : un seul état alimente tous les écrans, chaque cadre part d'une situation différente.

## 1. Tokens à changer (`design/tokens.json`, puis `gen_theme.py`)

Aujourd'hui, une carte ne ressort qu'à 1,14:1 du fond, en clair comme en sombre. Proposition : 1,23 puis 1,32 en sombre, 1,27 puis 1,13 en clair.

| Token | Sombre | Clair |
|---|---|---|
| background (niveau 0) | 0A0F19 | C6D2E6 |
| surface (groupe) | 1A2437 | E4EBF6 |
| surfaceRaised (mis en avant) | 2A3853 | F6F8FC |
| fill (piste, champ) | 33425F | CBD6E8 |
| separator | 2F3D59 | C3CFE3 |
| textPrimary | EEF2FA (inchangé) | 101726 (inchangé) |
| textSecondary, textTertiary (fusionnés) | B4BFD3 | 3C4860 |
| accent / accentSoft | 93ABFF / 2A3A6E | 1F3EA6 / CBD6F6 |
| work, study, errand (texte) | inchangés | 115C3B, 962A70, 6B4C00 |
| warning, danger | inchangés | 8A3C06, A32020 |
| chartStudy, chartErrand | E35CB0, C68A10 | B92786, 94690A |
| **heroWork** / heroStudy / heroErrand (nouveaux) | 16603F / 7A2A60 / 6B4D0A | 146B45 / 962A70 / 755400 |
| **heroNeutral** (nouveau) | 2C3B59 | 34456A |
| **heroOn** / heroWorkOn2 / heroNeutralOn2 | FFFFFF / CFEBDC / D3DCEC | FFFFFF / D8F0E3 / DDE5F3 |
| **heroWell** taf, cours, courses, neutre (boutons, piste) | 0C4029, 561A43, 483303, 1B2740 | 0D4A2F, 6C1B50, 533B00, 233252 |
| **heroOver** (dépassement, sur bandeau) | FFD9B8 | FFD9B8 |
| **heroFill** taf, neutre (jauge) | 8FE3B8, AFC0E4 | A5EBC7, C3D1EE |

Contrastes calculés. Sombre : secondaire 5,4 à 10,4 sur les 4 niveaux, accent 4,6 à 8,7, danger 5,1 à 8,4 (**jamais sur `fill`** : 4,41). Clair : secondaire 6,0 à 8,6, accent 6,0 à 8,6. Blanc sur heroWork 7,56 et 6,52, texte secondaire du bandeau 5,96 et 5,43. Aplats de graphique sur leur piste : 3,08 minimum. Minimum mesuré sur les textes des écrans : 4,93 (boutons désactivés exclus). Coches : 5 pour 1 au moins sur leur fond. AMOLED : à redériver, non dessiné.

**Bandes, pas cartes** : bandeau, groupes et barre du bas vont d'un bord à l'autre, sans rayon ni ombre ; le fond visible entre deux groupes et les titres font la séparation. Aucun groupe dans un groupe. Rayons : 14 pour les boutons, 8 pour les rubans, 22 pour les feuilles seulement. Marges 16, 22 entre groupes. Tailles : 76 / 54 / 34 à 38 / 20 à 26 / 17 / 15, chiffres à chasse fixe.

## 2. Composants (`App/Core/Design`)

- `PLTHero(tone:)` : couleur de la session en cours, sur tous les écrans racine (vert taf, prune cours, ocre courses). **Neutre dès que rien ne tourne.** Un écran qui parle d'autre chose (formulaire, réglages, session passée) reste neutre.
- `PLTGauge` : plein = fait, pointillé = prévu, trait = contrat. À côté, « dépasse de 2 h 37 » en `warning` si le prévu passe le contrat.
- `PLTActionBar` : `safeAreaInset(edge: .bottom)`. Le message Annuler (`UndoToastView`) se pose 10 pt au-dessus et part après 6 s. Avec VoiceOver, il reste.
- `PLTQuestionBar` : la ligne ouvre la session, deux boutons en contour. Sous 740 pt de haut, tout tient sur une ligne.
- `PLTTimeTile` et roue (`DatePicker` `.wheel`) : roue ouverte au toucher, « Détectée 21:00 » en grisé dessous pour y revenir.
- `PLTWeekRow`, `PLTTicket`, `PLTChoicePair`, `PLTSegmentBar`. `PLTListGroup` sans rayon, avec `raised:`.
- `StatsBarChart` : chiffre du fait dans la barre pleine, prévu au-dessus du pointillé, en gris, précédé de « + » s'il s'ajoute au fait.
- Réutilisés : `PLTScreen`, `PLTSectionHeader`, `PLTRow`, `PLTPickerRow`, `PLTStepperRow`, `ReliabilityBadge`, styles de boutons.

## 3. Contrat fonctionnel

« Annuler » = message avec retour arrière. Chaque écran suit l'ordre des blocs donné.

| Écran | Blocs, de haut en bas | Ce que fait chaque action |
|---|---|---|
| Accueil, en cours | Bandeau, Cette semaine, Prochain taf et conflit, Aujourd'hui, À savoir, question d'hier | **Arrêter** termine à l'heure actuelle, Annuler. Corriger ouvre la session. Pleine ou exacte la compte, Annuler. + : session passée ou créneau |
| Accueil, après Arrêter | Bandeau neutre « 1 h 08 aujourd'hui », puis pareil | La session reste dans Aujourd'hui. Corriger l'ouvre. **Démarrer** en relance une, Autre choisit le lieu |
| Localisation refusée | Bandeau, Autoriser, question, suite | **Démarrer à 18:00**. Autre heure ouvre la roue. Pas venu retire le créneau, Annuler |
| Premier jour | 0 sur 5, À régler | Interrupteurs et champs sur place, compteur mis à jour. **Ajouter ton lieu de taf**. Démarrer sans lieu |
| Session | Bandeau (lieu, total, net, Arrivée, Départ), roue, pleine ou exacte, type, pauses, note, Supprimer | Tout se modifie sur place, total et net recalculés à chaque changement. **Enregistrer** ou **Confirmer** affiche la durée. Annuler jette le brouillon. Erreurs qui bloquent : départ avant l'arrivée, heure à venir, pause trop longue, chevauchement. En cours et sans changement : Pause, **Arrêter** |
| Planning | Bandeau (prochain taf, conflit), semaine, 7 jours | Flèches sans limite. **Créneau** et Photo. « ... » : aujourd'hui, copier la semaine d'avant, revue, par texte |
| Jour à venir | Taf, Cours, Conflit, férié | Heures changées sur place, conflit recalculé, « Réglé » en vert, Annuler. Congé retire les heures du prévu. Échanger propose 3 jours libres. Supprimer demande confirmation |
| Jour passé ou commencé | Une ligne par session | Corriger et Supprimer seulement, et la paire pleine ou exacte si elle n'est pas comptée |
| Stats | Bandeau (Semaine, Mois, Paie), graphique, détail | Base de calcul : exactes ou pleines, tout se recalcule. Partager : résumé ou CSV |
| Paie | Bandeau, calcul, ce mois-ci, réglages | Taux, primes, ratio modifiables, net recalculé. « sous le SMIC, 12,51 € » ouvre le décret (`ContratLaw.smicSource`). L'œil masque tous les montants |
| Lieux, un lieu | Carte, bandeau, zones, lieux, réglages | Réduire supprime le chevauchement, Ignorer cache l'alerte, Annuler. Rayon en direct sur la carte. Fusionner déplace les sessions. Supprimer confirme et garde les sessions |
| Outils | Bandeau (recherche), favoris, 10 thèmes en 3 groupes | Un thème ouvert montre ses propres fonctions. Modifier : étoiles. Activer ou couper : interrupteurs. Une fonction coupée sort de la recherche |
| Recherche | Champ, meilleur résultat, fonctions, données | Nom, titre et résumé, sans accents, tous les mots exigés (`ModuleCatalog.matches`). Ordre : nom qui commence, nom qui contient, titre, résumé. Sinon « Aucun résultat » |
| Fonction | Réponse, liste ou formulaire | 108 noms réels. Sans calcul disponible : « Aucune donnée », jamais un chiffre inventé |

## 4. À 375 x 667

Question d'hier sur une ligne. Le jour ouvert défile pour tenir entre la barre d'état et la barre d'action. Le conflit est sous Prochain taf, à toutes les tailles.

## 5. Données et limites

- Hier n'est jamais compté avant réponse. Exacte : 11 h 14 et 134,93 €. Pleine : 11 h 49 et 140,46 €. Fin de mois : 73,95 € restants, par différence, pour que le total tombe juste.
- Après Arrêter à 19:12, le reste du créneau (1 h 48) sort du prévu : semaine 13 h 49, mois 187,86 €.
- Prune : mardi 5 janvier, cours en cours. Inventés : horaires du 18 au 22, courses du 23, créneaux de janvier, frais, liste, rayons.
- **Choix du prototype à confirmer** : arrondi des heures pleines à l'heure la plus proche ; une seule paire pleine ou exacte, celle du 22 (12:00 à 13:00).
- « Emploi et paie » (40) est coupé en Paie 13, Contrat 18, Équipe 5, Congés 4 : à reporter dans `ModuleCatalog`.
- **Simplifié ou retiré, à garder dans l'app** : Dupliquer une session, Historique des taux, liste des lieux ignorés, mois et semaines sans données, session de nuit après minuit, plusieurs contrats, cartes de récupération (elles passent avant la question d'hier). Photo, Convention, Vérifier ma fiche et les fonctions sans calcul ouvrent leur gabarit vide.
- Le clavier et la carte sont dessinés. Accueil seul à 200 %. AMOLED non dérivé. Non testé : iPhone, VoiceOver, SF Pro (rendu avec Inter).

## 6. Vérifications

Script Chromium, à 390 x 844 et 375 x 667 :
- 76 contrôles de parcours au clic (recherche, thèmes, correction, arrêt, message de 6 s, conflit, mardi 22, mêmes totaux partout, taux) : tous passent.
- Exploration automatique : 700 états par taille, environ 22 000 clics déclenchés par script. **0 bouton inerte**, 0 erreur, 0 débordement, 0 cible sous 44 (largeur des touches du clavier dessiné exclue). Ne compte pas comme inerte un choix déjà sélectionné ou un bouton désactivé. Tous les états possibles ne sont pas couverts.
