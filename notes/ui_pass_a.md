# Passe UI A : Paie, Contrat, Bilans, Quotidien, Accueil

**Non compilé, non testé.** Seuls contrôles faits : relecture, recherches de texte, équilibre des parenthèses et accolades.

## Fait
- Modules Paie, Contrat, Bilans, Quotidien et sous-écrans Paie : textes d'aide retirés, vrais pluriels, listes groupées, `PLTPickerRow` / `PLTStepperRow`, formulaires repliés derrière « + », valeurs connues en grisé.
- premium_planner : un message et un lien vers la convention si rien n'est majoré, sinon les 10 prochains jours majorés.
- payslip_check : heures, brut total, net d'abord ; le reste sous « Plus de lignes » ; estimation en grisé.
- pay_reconciliation : un mois sans heure dans l'app affiche « Pas de données » et ne compte ni dans l'écart, ni dans l'alerte, ni dans le partage (test ajouté).
- live_earnings, simulator : phrase utile tant qu'il n'y a rien à compter ou à comparer.
- Accueil et écran Paie racine : mise en page inchangée (refonte séparée), seulement textes, pluriels et impasses (lien vers Emploi sans contrat ni employeur).

## Choix à connaître
- Fiche de paie : une ligne laissée en grisé n'est pas comparée (sinon l'estimation serait comparée à elle-même).
- Date de paie : laisser le montant en grisé puis « Enregistrer » note le montant estimé comme reçu.
- Trajet : distance vide = distance à vol d'oiseau affichée en grisé.
- Retirés car sans effet sur le calcul : « Compte dans le quota » (heures en plus) et « Soumise à cotisations » (primes ; la valeur déjà enregistrée est gardée).

## Textes d'info gardés, et pourquoi
- Honnêteté : « Estimation », « Ta fiche de paie fait foi », « À vérifier », « Pas un avis juridique », « Indicatif, pas un conseil fiscal », sources et dates (SMIC, conventions, seuil fiscal).
- Seuil fiscal, bouton « Conditions » : âge et net imposable changent la réponse.
- Heures payées : « Congés et lissages non comptés », sinon un écart normal passe pour une erreur.
- Vrai taux : un trajet noté aussi dans les frais compte deux fois (affiché seulement si les deux modules sont actifs).
- Exports CSV/JSON : « Sans les majorations ni les primes ».
- Primes mensuelles : « En entier chaque mois, sans prorata ».
- Convention : où trouver l'IDCC ; seuil pour un temps partiel ; minimum non retirable.
- Quotidien : pause = aucune arrivée détectée ; notifications muettes de 22:00 à 05:00 ; badge après un départ détecté ; rappel de vacances à 18:00 ; « Comment faire » pour Concentration (iOS interdit de l'activer).
- Contrat, multi-sites : « Tes totaux ne changent pas ». Bilans : jours fériés hors Alsace-Moselle, légende de la carte, pas de mot de passe important dans les mémos.
