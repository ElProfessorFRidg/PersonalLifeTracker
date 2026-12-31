# Concept B : le fil

Un rail vertical unique : trait plein = fait, segment épais = en cours (rempli à la proportion de temps écoulé), pointillé = prévu, anneau épais = à confirmer. Il change d'échelle selon l'écran (jour, semaine, mois, visites d'un lieu, étapes d'une session). Chaque écran de fonction garde en haut son attache au rail (« Taf, mer. 23 »), qui ramène à l'objet.

## Navigation
- **Accueil** (fil, ouvert sur maintenant ; haut = passé, bas = à venir) > session, créneau ouvert sur place, fonctions liées ; Ajouter ; Réglages
- **Planning** (semaine en continu) > jour, créneau, import, copie, congé, revue
- **Lieux** (dernier passage, prochain passage) > lieu > visites, réglages, fonctions
- **Bilan** : Heures (semaine ou mois) | Paie (mois)
- **Outils** : fonctions de l'objet en cours, favoris, 8 objets, recherche en bas

Même ordre d'onglets qu'aujourd'hui, Statistiques devient Bilan et absorbe Paie.

## Actions
| Écran | Principale | Visibles | Dans le menu … |
|---|---|---|---|
| Accueil, en cours | Arrêter | Pause, Corriger ; 1 h ou 25 min sur la session d'hier | fonctions liées, dupliquer, supprimer |
| Accueil, rien / refusé / premier jour | Démarrer / Autoriser / Ajouter mon taf | rien / Démarrer à 18:00 / Importer un planning | |
| Créneau ouvert | Modifier | Prime, Avant de partir, Échanger | les 14 du créneau, supprimer |
| Planning | Ajouter un créneau (vide : Importer) | Importer | copier, congé, revoir, aujourd'hui |
| Bilan Heures / Paie | aucune / Partager le relevé | partager, base / masquer les montants | CSV, taux, calcul |
| Lieux / lieu | aucune | Ajouter, Réduire la zone / type, rayon | fusionner, supprimer |
| Session | Arrêter, ou le choix d'heure | Pause ; arrivée et départ corrigés sur le rail | dupliquer, supprimer |
| Gabarit chiffre / liste / formulaire | aucune / cocher / Enregistrer | réglages connus en grisé | options rares |

## Où va chaque fonction (108 sur 108, comptées par script sur ModuleRegistryData)
| Objet | Accès sur place | Fonctions |
|---|---|---|
| Session (18) | menu … de la session, écran Session | Gains en direct, Pauses, Heure de fin, Fin de journée, Je rentre, Corriger à la voix, Notes, Concentration, Journée difficile, Badgeuse, Retards, Temps annexes, Frais, Widgets, Maintenant, Rejouer ma journée, Assistant du jour, Heures manquantes |
| Créneau (14) | créneau ouvert dans le fil ou le Planning | Pars maintenant, Avant de partir, Échanges, Équipe, Remplacements, Dernière minute, Primes à venir, Délai de prévenance, Nuit courte, Repos, Brief du matin, Coût du trajet, Temps de trajet, Multi-sites |
| Semaine (18) | menu … du Planning, Bilan Heures | Planning en photo, Planning par texte, Importer, Anciens plannings, Motifs de planning, Rotation A/B, Changements, Plannings proposés, Mes dispos, Périodes bloquées, Agenda perso, Charge à venir, Périodes creuses, Ta fin de semaine, Revue de la semaine, Équilibre, Envoi des heures, Fériés de l'année |
| Mois et paie (15) | Bilan Paie | Paie, Fin de mois, Simulateur, Date de paie, Période de paie, Vérifier ma fiche, Heures payées, Vrai taux horaire, Seuil fiscal, Objectifs d'épargne, Bilans, Régularité, Carte de l'année, Avant et maintenant, Partager mes heures |
| Lieu (9) | Lieu ouvert | Découverte des lieux, Calibrer, Mémos de lieu, Tag NFC, Signaux de secours, Pourquoi c'est raté ?, Batterie vide, Horloge, Rodage |
| Contrat (16) | Mon contrat (Outils, favori) et repère 13 h | Emploi, Heures du contrat, Employeurs, Congés, Avant de signer, Journal du contrat, Contraintes, Règles selon l'âge, Contacts du taf, Dossier justificatif, Expériences, Entretien, Stage, alternance, Mode vacances, Départ en vacances, Retour de congé |
| Cours (6) | événement Cours du fil, Outils | Vacances et fériés, Emploi du temps, Mode examens, Bac en approche, Créneaux de révision, Cours ou taf |
| Réglages (12) | Réglages, Outils | Recherche, Demande-moi, Termes expliqués, Notifications, Instantanés, Fiabilité, Centre de fiabilité, Verrouillage, iCloud, Sauvegarde auto, Confidentialité, Journal scellé |

Hors registre : Sessions (tout l'historique) = le fil vers le haut ; ses filtres par type restent à dessiner ; Diagnostic, Assistant de configuration, Instantanés, Fonctionnalités, export et suppression restent dans Réglages. Lieux découverts et messages « À savoir » deviennent des événements du fil, à leur heure (non dessiné).

## Gestes (touches, lancement et saisie exclus ; avant = lu dans le code, session en cours)
| Tâche | Avant | Après |
|---|---|---|
| Ça tourne, depuis quand | 0 | 0 |
| Régler l'heure d'hier | 5 : Voir les autres, ligne, Choisir l'heure pleine, option, Enregistrer | 1 |
| Corriger une arrivée d'hier | 4 : Tout voir, ligne, Arrivée, Enregistrer | 3 |
| Arrêter | 2 (dialogue) | 1, avec Annuler |
| Heures semaine / mois / net | 1 / 2 / 2 | 0 / 0 / 0 |
| Détail de la paie | 2 : Outils, Paie | 1 |
| Prochain créneau / mer. 30 | 1 / 2 | 0 / 0 |
| Noter un frais, formulaire ouvert | 4 : Outils, champ, Frais, Noter un frais | 2 depuis la session, 3 par recherche |
| Fonction quelconque par recherche | 3 | 3, aucun gain |

## Faisabilité SwiftUI (iOS 17, non compilé)
- Rail : `LazyVStack` et une vue `RailRow` (Grid, `Path` en fond). Ouverture sur maintenant : `ScrollViewReader`. Totaux et recherche : `safeAreaInset(edge: .bottom)`. Feuille : `presentationDetents`. Aucun geste caché.
- Texte agrandi : `dynamicTypeSize.isAccessibilitySize` passe l'heure au-dessus, empile les boutons, et les totaux descendent dans le fil.
- **Modèle à toucher** : « 25 min exacte » par session n'existe pas (la base est globale, `chosenEnd` ne couvre que la zone de doute et 12:04 serait arrondi à 12:00). Il faut un booléen facultatif sur `WorkSession` et un cas dans `SessionDurations.retained`.
- Arrêter sans dialogue s'appuie sur `UndoCenter` ; s'il est coupé, garder le dialogue.
- Risque : le fil mélange sessions, créneaux et événements, donc borner la requête (7 jours avant, 14 après, puis charger au défilement).

## Limites
- Répartition par jour composée pour tomber sur les totaux du brief : 5 h 04 + 25 min + 4 h 12 + 1 h 08 = 10 h 49, plus 3 h la semaine 51 = 13 h 49. Dates de visite, rayon, liste à cocher et 8,50 € sont aussi des exemples. Taux 12,00 € et ratio 0,79 viennent des captures ; projections sans prime de férié.
- Beaucoup de créneaux le même jour allongent le fil : la tâche 4 peut alors demander un défilement.
- Le texte à 200 % n'est dessiné que pour l'Accueil, le sombre aussi.
