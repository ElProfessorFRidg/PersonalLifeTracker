# Contrat fonctionnel et plan de migration

## Ce qui ne change pas
Schéma SwiftData, réglages enregistrés, identifiants des modules et favoris, format de sauvegarde JSON et export CSV, détection, notifications et leurs liens, calculs de paie et d'heures. Aucune migration de données.
Seul réglage modifié : le thème par défaut passe d'Auto à Sombre quand rien n'a été choisi. Un choix enregistré est respecté.

## Inventaire
`inventaire-avant.txt` : actions, lignes et destinations de chaque dossier avant la refonte (`scripts/ui_inventory.py`). À la fin de chaque lot : `python3 scripts/ui_inventory.py --diff .../inventaire-avant.txt`. Chaque « DISPARU » est justifié dans le rapport du lot : renommé (vers quoi), déplacé (où), ou restauré.

| Avant | Après |
|---|---|
| Onglets Accueil, Planning, Lieux, Stats, Outils | Les mêmes |
| Paie ouverte depuis Outils et les liens | Pareil, et aussi troisième segment de Stats |
| DouteView, « trois façons de compter » | Détail de session : pleine ou exacte, heures modifiables |
| SetupCard sur l'Accueil | Premier jour : « x sur y réglés » calculé par `SetupChecklist.progress`, puis À régler |
| Cartes de récupération | Barre du bas ou carte, avant la question d'hier |
| Menu Planning (revoir, copier, congé, importer, aujourd'hui) | Bouton « ... » et barre Créneau, Photo |
| « Emploi et paie », 40 modules | Paie, Contrat, Équipe, Congés (mêmes identifiants) |

## Lots
0. Commun : tokens, composants, thème par défaut (fait).
1. Accueil et sessions. 2. Planning et lieux. 3. Stats, paie, réglages, modules argent, contrat, bilans. 4. Outils et autres modules. Dossiers disjoints.
5. Assemblage : CI (compilation, tests), captures sombre, clair, grand texte, diff d'inventaire, QA indépendante, corrections, deux passes au moins.

## Retour arrière
Un commit par étape. Revenir en arrière = `git revert` des commits de la refonte, sans effet sur les données puisque le schéma ne bouge pas.
