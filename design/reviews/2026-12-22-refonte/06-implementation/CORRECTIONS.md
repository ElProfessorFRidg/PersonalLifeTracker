# Corrections à appliquer dans l'app (3e critique). Elles priment sur le prototype.

1. Heures pleines : la règle de l'app (`FullHourRounding`, `SessionQuickAnswer`) ne change pas. De :15 à :45, l'utilisateur choisit. La durée affichée est toujours celle qui est comptée : `session.worked(base:now:)`.
2. Localisation : 4 états (pas demandée, pendant l'utilisation, toujours, refusée). Étape validée seulement avec « Toujours ». Après un refus : « Ouvrir Réglages ». Jamais d'« Annuler » sur une permission.
3. Premier jour : heures du contrat en grisé, l'action principale ouvre le champ, « OK » confirme la valeur grisée.
4. Session à confirmer : rien de présélectionné si l'utilisateur n'a pas de choix passé ; sinon son dernier choix.
5. Bandeau de l'Accueil en cours : Arrêter (principal, toujours à gauche) et Pause. Corriger = toucher le titre du bandeau. En pause : Reprendre (principal, à gauche), Arrêter. Même ordre dans la session. Si le module Pauses est coupé : Arrêter et Corriger.
6. Conflit : les horaires proposés laissent le temps de trajet connu entre les deux lieux. Trajet inconnu : « 0 min de trajet » écrit à côté.
7. Cette semaine : si le prévu dépasse le contrat, fait / contrat et « dépasse de ». Sinon « reste ». Jamais les deux.
8. Nouveau lieu : l'accord de localisation recentre la carte et efface l'alerte.
9. En pause, l'état est dans la ligne du titre, jamais sur deux lignes à côté du chiffre.
10. Erreurs de saisie revalidées à chaque frappe. Démarrer juste après Arrêter part de l'heure courante, sans minute comptée deux fois.
