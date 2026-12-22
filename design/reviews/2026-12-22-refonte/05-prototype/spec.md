# Spec du prototype haute fidélité

Ossature : critique, section 5. Direction visuelle : sombre d'abord, clair teinté, zones de surface distinctes. `index.html` est interactif (onglets, jours, semaines, réponse d'hier, Arrêter, avec Annuler).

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
| **heroWell** taf, neutre (boutons, piste) | 0C4029, 1B2740 | 0D4A2F, 233252 |
| **heroFill** taf, neutre (jauge) | 8FE3B8, AFC0E4 | A5EBC7, C3D1EE |

Contrastes calculés. Sombre : secondaire 5,4 à 10,4 sur les 4 niveaux, accent 4,6 à 8,7, danger 5,1 à 8,4 (**jamais sur `fill`** : 4,41). Clair : secondaire 6,0 à 8,6, accent 6,0 à 8,6. Blanc sur heroWork 7,56 et 6,52, texte secondaire du bandeau 5,96 et 5,43. Aplats de graphique sur leur piste : 3,08 minimum. Minimum mesuré sur les textes des écrans : 5,14. AMOLED : à redériver, non dessiné.

Rayons : 22 pour bandeau et barre du bas, 18 pour les groupes (nouveau, entre `medium` et `large`), 14 pour les boutons, 8 pour les rubans. Marges 16, 20 entre groupes. Tailles : 76 / 54 / 34 à 38 / 20 à 26 / 17 / 15, chiffres à chasse fixe.

## 2. Nouveaux composants, dans `App/Core/Design`

- `PLTHero(tone:)` : bloc pleine largeur sous la barre d'état, couleur de l'activité en cours (work, study, errand, neutre). Un seul par écran. Remplace `PLTCard(isNow:)`, aujourd'hui en accent.
- `PLTGauge(done:planned:target:)` : plein = fait, pointillé = prévu, trait = contrat.
- `PLTActionBar` : `safeAreaInset(edge: .bottom)` ; dans le contenu si `isAccessibilitySize`.
- `PLTQuestionBar` : question d'hier ou récupération, une à la fois, récupération d'abord.
- `PLTWeekRow` : jour, ruban, horaires, dépliable. `PLTTicket` : calcul de paie. `PLTChoicePair` : pleine ou exacte. `PLTSegmentBar` : « 2 sur 5 ».
- À étendre : `HourRibbon` (prévu en contour, conflit hachuré), `PLTListGroup(raised:)`, `PLTRow` (barre d'activité, chevron bas, valeur grisée), `StatsBarChart` (prévu en pointillé).

Réutilisés tels quels : `PLTScreen`, `PLTSectionHeader`, `PLTPickerRow`, `PLTFieldStyle`, `ReliabilityBadge`, `UndoToastView`, styles de boutons.

## 3. Ordre des blocs

| Écran | De haut en bas |
|---|---|
| Accueil, en cours | Hero taf : date, +, réglages ; lieu ; chrono ; jauge ; Arrêter, Corriger. Cette semaine (`PLTGauge`, puis Décembre et Net). Prochain taf. Aujourd'hui (`HourRibbon`, sessions). À savoir (2 lignes). Bas : `PLTQuestionBar` |
| Rien en cours | Hero neutre : prochain début en grand. Question en contour. Suite identique. Bas : Démarrer, Autre |
| Localisation refusée | Hero neutre : 18:00. Ligne Autoriser. Question. Suite identique. Bas : Démarrer à 18:00, Autre heure, Pas venu |
| Premier jour | Hero neutre : 0 sur 5. À régler, 5 lignes. Bas : Ajouter ton lieu de taf, Démarrer sans lieu |
| Planning | Hero : prochain taf, conflit. Flèches et jauge de la semaine. 7 `PLTWeekRow`. Bas : Créneau, Photo |
| Jour déplié | Taf (2 heures), Cours, Conflit ou férié, puis Congé, Échanger, Supprimer |
| Stats, Semaine et Mois | Hero : sélecteur, période, total, jauge. Graphique (niveau mis en avant). Détail : à confirmer, cours, moyenne, semaine d'avant, base |
| Stats, Paie | Hero : sélecteur, mois, net, jauge jusqu'au 31. `PLTTicket`. Ce mois-ci. Réglages de paie |
| Lieux | Carte. Hero du lieu où tu es. Zones qui se touchent. Autres lieux. Réglages |
| Un lieu | Carte. Hero : nom, total du mois. Zone (rayon, type, fiabilité). Sessions. Renommer, Fusionner, Supprimer |
| Outils | Hero neutre : recherche. Favoris (mis en avant). Thèmes en 3 groupes : Argent et contrat, Semaine, App |
| Recherche | Champ, Annuler. Meilleur résultat en grand. Fonctions. Tes données. Clavier |
| Session à confirmer | Zone `surface`, pas verte, car pas comptée : lieu, Arrivée, Départ, ruban. `PLTChoicePair`. Type, net, pauses, note. Bas : Confirmer |
| Session en cours | Hero taf : lieu, chrono, jauge, Arrivée, Départ. Type, net, pauses, note. Bas : Pause, Arrêter |
| Fonction, réponse | Hero : contexte, chiffre, jauge. Calcul (`PLTTicket`). Un visuel. Aucun bouton |
| Fonction, liste | Hero : 2 sur 5. À prendre (mis en avant). Déjà pris. Rappel. Bas : champ d'ajout |
| Fonction, formulaire | Hero neutre : montant. 3 choix. Lignes grisées. Bouton. Clavier |

## 4. Données et écarts

- Hier n'est jamais compté avant réponse. Exacte : 11 h 14 et 134,93 €. Pleine (12:00 à 13:00) : 11 h 49 et 140,46 €. Une seule fonction `T()` alimente tous les écrans.
- Sans taf en cours, le 1 h 08 disparaît : 9 h 41 et 120,24 €. Fin de mois : 7 h 48 restantes affichées 73,95 € (différence des arrondis, pour que le total tombe juste).
- Inventés pour remplir : horaires de lundi et mardi, courses du 23, conflit du 4 janvier, frais, liste, rayon. « Emploi et paie » (40) est coupé en Paie, Contrat, Équipe, Congés : à ajouter dans `ModuleCatalog`.
- L'Accueil à 200 % est le seul écran dessiné en grand texte. Aucun écran de cours en cours : `heroStudy` et `heroErrand` ne sont que calculés.
- Non testé : iPhone réel, VoiceOver, SF Pro (rendu avec Inter). Vérifié dans Chromium à 390 x 844 et 375 x 667, avec un nom de lieu long.
