# Groupe École (10 modules) : NON COMPILÉ, NON TESTÉ

## Fait
- Code de parked/step9 remis en place, relu, terminé ; parked supprimé (Heures manquantes, liens Réglages/Accueil et cartes d'Accueil jetés).
- Les 10 modules : écran + `isAvailable: true`. Messages d'Accueil pour tous sauf `notes`.
- Vacances 2026-2027 et 2027-2028 (métropole hors Corse) relevées le 22/12/2026 : education.gouv.fr/calendrier-scolaire et arrêté du 21/07/2026 (legifrance JORFTEXT000054457294), lus via l'outil web. Fin d'été 2028 non publiée : 31/08 supposé (écrit dans l'écran). Années passées retirées.
- Nouveaux : emploi du temps (saisie, semaines A/B, annulation, envoi au planning, .ics), bac en approche, cours contre travail.
- Section Pauses et Notes dans le détail de session.
- Tests : 3 fichiers parked remis (2 attendus changés, voir plus bas) + EcoleModulesTests.

## Pas fait
- Emploi du temps : photo et PDF, répétitions RRULE du .ics, moteur de différences à la réimportation (section 97), comparaison prévu/réel propre (seulement via le planning).
- Calendrier : import EventKit/ICS des vacances.
- Mode examens : objectifs d'heures suspendus et annotation des stats (fonctions pures prêtes, `ExamModeRules.goalsSuspended/statsNote`, non branchées dans stats/contrat) ; suggestion depuis le calendrier. Les rappels des AUTRES groupes ne se taisent pas (`ExamMode.allows`).
- Pauses : pas de détection de sortie temporaire ; pauses non déduites des stats ni de la paie.
- Notes : pas dans l'export, la chronologie ni les bilans (`DayNoteStore.shared`, `day_notes.json`). Pas de message d'Accueil.
- Trajet : pas de vélo, pas de BackgroundTasks, pas de départ depuis la position actuelle pour les rappels hors écran (domicile ou durée par défaut).
- Cours/travail : pas de détail du quota au-delà des heures de la semaine, pas de lien disponibilités/échanges.
- Toujours pas de test d'écran.

## Choix hors spec
- Dimanche de Pâques retiré de la liste des fériés (11 jours légaux, L3133-1) ; Pâques calculé par `FrenchHolidays` (tests parked ajustés : 12 -> 11, prochain férié 29/03/2027).
- Créneau de révision réservé : activité « perso », note « Révision » (avant : « cours »).
- Budget : sommeil 8 h/nuit, vie quotidienne 4 h/jour, trajet 40 min/jour de cours, révision 10 h/semaine, tout réglable ; « à l'approche » = 30 jours.
- Alternance A à D dans l'ordre choisi (`SchoolTimetable.order`, nil : lettres qui ont des cours, A B au moins). Semaines calendaires, sauf option « Sauter les vacances » (`skipsHolidays`) : une semaine sans cours du lundi au vendredi ne compte pas. L'activer active le calendrier scolaire.
- `SchedulePlaceLoader` compte les vacances même calendrier scolaire désactivé : avec le saut des vacances puis le calendrier redésactivé, ses lettres peuvent différer de l'écran. Humeur en mot (Bien, Moyen, Dur), pas d'emoji.

## Lignes risquées
- Première compilation de tout le groupe.
- Rappels programmés seulement à l'ouverture des écrans (nuit courte, trajet, pauses) : un changement de planning ailleurs ne les met pas à jour, et désactiver un module ou finir une session ne retire pas un rappel déjà programmé.
- `ModuleReminderScheduler` écarte 22:00-05:00 : un départ avant 05:00 n'est pas notifié.
- `EcoleSnapshotLoader.load()` relit le JSON du bundle à chaque calcul des messages (chaque minute).
- PartirMaintenantCard : MKDirections et LocationOnce jamais exécutés.
