# Modules Horaires et Échanges

STATUT : NON COMPILÉ, NON TESTÉ (pas de toolchain Swift ici). Tests écrits à la main, jamais exécutés.

## Fait (17 écrans, registre `isAvailable: true`)
- Horaires : périodes bloquées (impact, conflits, brouillon), motifs (1 à 4 semaines, 3 répétitions, ajout confirmé), historique (mois, comparaison de 2 semaines, partage), rotation A/B (jusqu'à 4), changements (instantané `module_planning_diff.json`), délai de prévenance, fin probable, charge, périodes creuses.
- Échanges : remplacements, carnet d'échanges (solde, rappel la veille), équipe (collage des horaires d'un collègue), 3 propositions, disponibilités en texte, demande de dernière minute, agenda en lecture seule, import collage/fichier texte, CSV, ICS, ou photo via l'écran existant.
- `project.yml` : une ligne `INFOPLIST_KEY_NSCalendarsFullAccessUsageDescription`.
- Messages d'Accueil : blocage, changement sous 48 h, semaine chargée, semaine creuse, échange à rendre.

## Pas fait
- Extension de partage (« Partager vers l'app ») : absente, dit dans l'écran.
- Hachures dans le planning et les widgets, silence des rappels pendant un blocage.
- Archive : images d'origine, PDF, versions, purge. Disponibilités et propositions : image et PDF.
- Motifs : jours fériés appris, pairs/impairs, mensuel, activation automatique de la rotation.
- Rotation : question « A ou B ? » à l'import photo (écran d'import non possédé).
- Équipe : collecte automatique à l'import photo, contacts (work_contacts).
- Changements : notification système à l'import (seulement message d'Accueil), ScheduleVersion.
- Trajets, révisions, nuit courte non pris en compte. Agenda : niveau par mot-clé ; la charge ne le lit pas.
- Récurrences ICS et journées entières ICS ignorées (comptées à l'écran).

## Choix hors spec
- Délai de prévenance : constante dans `HorNoticeLaw` (pas `contracts.json`, hors de mes fichiers). 7 jours ouvrés (L3123-31), plancher 3 par accord (L3123-24), relevé le 2026-12-22 par recherche web sur sources secondaires ; texte officiel non ouvert : « à vérifier ». Repère modifiable. Jours ouvrés = lundi à vendredi hors fériés, pleins entre réception et créneau.
- Repos de 11 h (L3131-1) : de mémoire, non vérifié, « à vérifier » à l'écran.
- Date de réception par défaut : création du créneau.
- Périodes creuses : montant en brut (pas de net inventé), congé = un cinquième du quota par jour.
- Instantané : pris à la première ouverture, remplacé seulement sur « Accepter » ; tout ajout dans une semaine connue (même par rotation) apparaît comme changement.
- Cache agenda : heures et identifiants seulement, rafraîchi à l'ouverture des écrans agenda, disponibilités et dernière minute (pas des propositions).
- Les `nudges` lisent les fichiers JSON du groupe (pas strictement purs).

## Lignes les plus risquées
1. `project.yml` : `INFOPLIST_KEY_NSCalendarsFullAccessUsageDescription` (si Xcode ne la reprend pas, plantage à la demande d'accès ; vérifier l'Info.plist du build).
2. `PasteButton(payloadType:)` qui appelle des méthodes de la vue (isolation MainActor).
3. `EchCalendarViews` : `EKEvent` (optionnels implicites) et `requestFullAccessToEvents`.
4. `HorShiftWriter` : fermetures d'annulation qui capturent le `ModelContext`.
5. Gros corps `@ViewBuilder` (`EchOfferView.impact`, `HorBlockedView`) : temps du vérificateur de types.

## Ordre des semaines (A B, A B B A, C A B)
- `HorRotation.order` (optionnel) : indices de `weeks`, 1 à 8 positions. Nil : A, B, C, D à tour de rôle. `WeekCycleRules` (dans HorRotationRules) sert aussi à l'emploi du temps des cours.
- « Cette semaine c'est la... » choisit une position. Changer l'ordre garde la semaine en cours à sa place.
- Reconnaissance (`HorRotationRules.detect`) : semaines jusqu'à la semaine en cours (16 au plus), heures à 15 min près, semaine vide ou avec congé inconnue, ordre le plus court avec au moins une semaine revue à sa place. Limite : quatre semaines « A B B A » seules donnent « A B B » (la cinquième lève le doute).
- SwiftUI (pastilles, écran de création) : NON COMPILÉ.

