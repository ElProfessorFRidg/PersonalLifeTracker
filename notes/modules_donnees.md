# Modules Données et sécurité

NON COMPILÉ ici : pas de compilateur Swift. Les tests sont écrits, jamais lancés.

## Fait
- data_trust : score par semaine, mois, jour et lieu, avec raisons qui ouvrent la session. Badge dans LieuxView et l'entête de SessionDetailView.
- reliability_center : état global, 3 actions au plus, sessions à vérifier, liens vers les écrans existants.
- break_in : progression (10 confirmations ou 14 jours, 15 si beaucoup de corrections), 3 questions, « Passer ».
- folder_backup : dossier au choix, copie automatique une fois par jour au passage en arrière-plan, relue après écriture, liste, restauration, import d'un export JSON.
- Export au format 2 : ajoute employeurs, contrats, taux, planning, congés, journal, mesures de calibration, fichiers des modules, réglages. Le format 1 reste lisible.
- privacy_shield : écran opaque dans le sélecteur d'apps, masquage pendant un enregistrement, mode démo sur une base fictive en mémoire.
- biometric_lock : Face ID, Touch ID ou code, délai réglable. Activer exige un essai réussi. Sans code sur l'iPhone, rien ne se verrouille.
- icloud : explication et état de la sauvegarde. tamper_log : chaîne SHA-256, vérification, comparaison d'une ancienne empreinte.
- proof_pack : PDF A4 paginé. backup_signals et nfc : guides Raccourcis. glossary, ask_assistant, voice_corrections.
- 3 intents ajoutés : « Signal d'arrivée », « Signal de départ », « Pointer (arrivée ou départ) ».

## Pas fait
- Synchro iCloud et lecture NFC dans l'app : impossibles avec un compte Apple gratuit.
- L'app ne peut pas savoir si une automatisation Raccourcis existe. Aucun intent ajouté à AppShortcuts.
- Lexique : seules les fiches F559, F2391, F31920, F86, F2258, F990 et F2339 ont été relues (22/12/2026). Les autres liens affichent « à vérifier ».

## Choix hors spec
- Le « flou » est un écran opaque : un flou laisse deviner des chiffres. C'est une fenêtre à part, sinon les feuilles ouvertes resteraient visibles.
- Le mode démo change toute la base au lieu de masquer chaque montant. Entrer ou sortir remet la navigation à zéro. La détection et Siri continuent sur la vraie base ; certains réglages et fichiers de modules restent les vrais (« Tout supprimer » en démo toucherait la vraie découverte de lieux).
- Restaurer ajoute ce qui manque et garde la version actuelle. Une option remet les anciennes valeurs. Une session en cours dans la sauvegarde revient terminée à l'heure de la sauvegarde, à confirmer.
- Verrouillage, dossier choisi et état du téléphone ne sont jamais sauvegardés.
- Le fichier de sauvegarde est en clair, l'écran le dit.
- Barèmes du score : choix de l'app, écrits dans l'écran.
- Une session créée par un signal reste à confirmer.

## Limites connues
- Après une restauration, il faut fermer et rouvrir l'app pour relire les réglages. Annuler remet la base (sans le journal) et les fichiers, pas les réglages.
- Si le téléphone a déjà un journal scellé, restaurer garde le sien, sauf avec l'option « anciennes valeurs ».
- Le message d'Accueil du rodage ignore les corrections (elles ne sont pas dans AppFacts), donc il peut s'arrêter plus tôt que l'écran.

## Lignes risquées à vérifier en CI ou sur iPhone
- SecurityOverlay.swift : `UIWindow` au niveau alerte + 1, ordre des phases au lancement et pendant Face ID.
- SecurityOverlay.swift `stage` : `.modelContainer` et `.environment(ModuleStore)` remplacés en mode démo.
- FolderBackupView.swift : un seul `.fileImporter` dont le type change (dossier ou JSON).
- FolderBackupService.swift : signet de dossier après redémarrage, et iCloud Drive non téléchargé. `@AppStorage` y est mis à jour depuis un autre fil.
- DataTrustView.swift : `#Predicate` sur trois `kindRaw`.
- LifeTrackerIntents.swift : paramètres facultatifs dans une automatisation sans confirmation.
- ReglagesDonnees.swift : base retrouvée depuis les modèles, `MainActor.assumeIsolated` si la base est vide.
