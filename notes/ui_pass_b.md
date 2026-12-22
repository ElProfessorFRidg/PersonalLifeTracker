# Passe UI B : modules École, Horaires, Échanges, Données, Widgets, et le reste des écrans

**Non compilé, non testé.** Seuls contrôles faits : relecture, recherches de texte, équilibre des parenthèses et accolades.

## Fait
- Modules École, Horaires, Échanges, Données, Widgets ; Calendrier, Notes, Pauses, Trajet, Fonctionnalités, Lieux, import de planning : textes d'aide retirés, vrais pluriels, listes groupées, pastilles ou segments pour 2 ou 3 choix, `PLTPickerRow` / `PLTStepperRow`, formulaires repliés, « 1er janvier ».
- Réglages : une seule liste pour Fonctions, Assistant, Emploi, Diagnostic, Instantanés ; base de calcul en segments.
- Onboarding : un titre et au plus une phrase par étape. Les modules indisponibles ne sont plus proposés.
- Assistant de configuration : les étapes sont des lignes à toucher ; la raison s'affiche seulement si l'étape est bloquée.
- Diagnostic et « Pourquoi j'ai raté ça ? » : chaque correctif a un seul bouton ; le détail s'affiche seulement s'il y a un problème.
- Emploi, Congés, Heures du contrat : une carte de tête, une liste, un bouton principal.

## À savoir pour la refonte séparée
Planning, Stats, Lieux (liste), Outils et détail de session : la mise en page avait déjà été changée avant la consigne de ne plus y toucher. Rien n'a été annulé.

## Lignes retirées car sans effet
- Détail de session : « Planning : Aucun » (texte en dur).
- Heures du contrat : « Encore prévu » et « Projection » tant que le planning n'est pas branché (toujours 0) ; « Repos compensateur » (jamais réglable) ; compteurs masqués tant que la règle des écarts n'est pas choisie (toujours 0).
- Heures du contrat : les feuilles « classement » et « répartition » n'avaient aucun bouton ; leur chiffre utile est dans la carte de la semaine.

## Textes d'info gardés, et pourquoi
- Permissions : « choisis Toujours, sinon rien n'est noté app fermée » (conséquence invisible).
- Vie privée : export et sauvegarde non chiffrés ; Plans envoie la position à Apple ; Siri répond sans déverrouiller ; captures d'écran non masquées.
- Journal scellé : « Ne prouve ni que tes heures sont exactes, ni leur date. » Même mention pour le dossier de preuves.
- iCloud : je ne vois pas quand la copie arrive. Widgets : iOS coupe l'affichage après 8 h. NFC : à confirmer.
- Congés : « Estimation », unité, fériés non retirés ; règles « À vérifier » avec l'article source.
- Heures du contrat : « À vérifier avec ton contrat », sessions comptées sans distinguer l'employeur ; alerte sans notification, même pendant les congés.
- Indemnité de fin : pas toujours due, liens officiels.
- Diagnostic : les réglages lus sont ceux d'aujourd'hui, donc des pistes.
- École : A/B compte les vacances, .ics récurrents non importés, mode examens coupe des rappels, zone sans vacances connues, lundi de Pentecôte à vérifier.
- Pauses : non déduites des stats ni de la paie. Stats : session en cours comprise, heure à choisir, période pas finie.
- Import : changer de semaine efface tes corrections. Module coupé : aucune donnée supprimée.
- Échanges et horaires : « Rien n'est annulé dans ton planning », jours remplis inchangés, notes de collègues jamais exportées.

## Reste à voir
- `Formatting.dayTitle` et `PlanningRules.weekTitle` écrivent toujours « 1 janvier » : corrigé à l'appel par `DonneesText`, à centraliser.
- Textes de `SetupChecklist`, `DiagnosticRules`, `MissAnalysis` : hors périmètre, inchangés.
