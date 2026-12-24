# PROGRESS : avancement réel (généré par scripts/gen_progress.py, édité à la main avec preuves)

Règles : un statut sans preuve est faux. `python3 scripts/check_progress.py` le vérifie. Statuts : NON COMMENCÉ, EN COURS, CODÉ NON TESTÉ, TESTS AUTO OK, VÉRIFIÉ SIMULATEUR, VÉRIFIÉ SUR APPAREIL, BLOQUÉ.
La colonne Preuve contient un chemin evidence/... ou une URL de run CI. VÉRIFIÉ SUR APPAREIL exige un fichier evidence contenant la ligne `Confirmé par l'utilisateur :`.

## Mise à jour CI/CD du 2026-11-16

Workflows modifiés : pull-request.yml produit aussi l'artefact IPA ; manual-build.yml publie cet IPA dans une pré-release unique build-<run_id>, après réussite des tests. Les tags stables et bêta gardent leur publication existante avec source AltStore. Validation des entrées de build et vérification ZIP sans arrêt anticipé du pipeline. NON TESTÉ sur macOS pour cette modification : environnement Linux ; aucune nouvelle release publiée pendant cette intervention.

## Noms CI/CD du 2026-11-16

Les sept workflows utilisent des noms anglais classiques : CI, PR Checks, Build and Test, Manual Build, Beta Release, Release, Publish AltStore Source. Les libellés des jobs, étapes et champs de saisie sont en anglais. Les identifiants des jobs et les noms techniques des artefacts restent identiques pour conserver les références existantes. Modification limitée aux libellés ; exécution macOS NON TESTÉE pour ce renommage.

## Téléchargement du dernier build du 2026-11-16

Workflow pull-request.yml modifié : après tests et archive réussis, publication d'une pré-release Latest Build (PR #N) avec lien IPA fixe pr-N-latest/PersonalLifeTracker.ipa, tag actualisé sur le commit source et résumé de téléchargement. Publication limitée aux PR du dépôt ; les forks gardent les artefacts sans permission d'écriture. Un échec de build conserve le dernier IPA publié. NON TESTÉ en Actions pour cette modification ; lien disponible après première publication réussie.

## Compatibilité des IPA de PR du 2026-11-22

Le workflow pull-request.yml produit les IPA en version 0.0.1 comme les bêtas publiées. Le numéro de build reste celui du run GitHub Actions, et l’identifiant de bundle reste identique au projet. Remplacement via AltStore sur appareil NON TESTÉ.

## Tests ciblés de la préversion

Les workflows `_build-test.yml` et `pull-request.yml` permettent à la branche de préversion de la PR #2 d’exécuter les tests du module des heures manquantes. Les autres builds utilisent la suite complète par défaut.

## Refonte V2 et version 0.2.0 du 2026-12-22

- Tous les écrans refaits selon `design/reviews/2026-12-22-refonte/06-implementation/DIRECTION-V2.md`. Première critique indépendante sur captures réelles : 63/100 (`07-qa/critique-1.md`), corrections faites ensuite, pas renotées.
- Pauses non payées déduites des stats, de la paie, du contrat, des widgets et de l'activité en direct.
- Montant en direct aligné sur le chrono. Semaines d'avant le suivi retirées des heures du contrat.
- CI verte sur 4f11a63 : https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions?query=branch%3Aclaude%2Ffunny-pasteur-a0v12u (1236 tests).
- 0.2.0 publiée le 2026-12-22 depuis e16e3b2 : https://github.com/ElProfessorFRidg/PersonalLifeTracker/releases/tag/v0.2.0 (run https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51195824054).
- Nouveau workflow `parcours.yml` : un robot ouvre chaque écran dans le simulateur, touche chaque bouton et note ceux qui ne font rien (résultats sur les branches `ci-parcours-*`).
- Workflows modifiés : `pull-request.yml` publie une bêta par compilation verte (`v0.2.1-beta.N`) et met à jour `source-beta.json` ; `altstore-source.yml` prend les notes de la release pour les bêtas.
- Workflows modifiés pendant ces étapes : `_build-test.yml` et `pull-request.yml` (captures et rapports poussés sur `ci-screens`, écriture limitée à ce job), `release.yml` (publication par `release/STABLE_VERSION`).
- NON TESTÉ sur iPhone : détection en arrière-plan, notifications, widgets, activité en direct, Siri, VoiceOver, très grand texte. Les scénarios de référence n'ont pas été rejoués un par un : ils restent NON COMMENCÉ.

## Nuit du 2026-12-23 : détection, lieux, boutons

- 2e64865 vert en CI (1282 tests exécutés), bêta v0.2.1-beta.109 publiée : https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51232249076.
- Ensuite, commit suivant : détection reliée au planning, départs et arrivées ratés proposés, rappel « Tu y es ? », identification des lieux par planning et emploi du temps, onboarding avec retour arrière et demandes iOS directes, contrats, objectifs, frais et examens modifiables, partage de planning vers l'app, raccourcis de l'icône. Règles pures testées en local sous Linux (Swift 6.0.3) ; SwiftUI et SwiftData seulement en CI.
- Identification des lieux : simulations de 150 vies inventées (`PlaceIdentityScenariosTests`), seuils réglés sur ces mêmes simulations. Ce n'est pas une preuve sur le terrain.
- `project.yml` : `INFOPLIST_FILE` (`Config/App-Info.plist`) pour recevoir une photo ou un PDF d'une autre app.
- 7e9977f vert, bêta v0.2.1-beta.111 : https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51236938066. 841f103 vert, bêta v0.2.1-beta.112 : https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51239874893.
- Calendrier de l'iPhone et fichiers `.ics`, zone de vacances trouvée par le code postal, boutons Enregistrer grisés tant que rien n'a changé.
- Emploi du temps lu sur une photo ou une capture (`TimetablePhotoReader`, `PixelGrid`) : 11 tests sur des grilles inventées, plus un essai hors dépôt sur 8 captures rendues par un navigateur (Pronote simulé, sombre compressé, blanc, bandes de couleur) : 126 cours sur 128 aux bons horaires, les 2 autres marqués « à vérifier ». Jamais essayé sur une vraie capture Pronote.
- Fiche de paie lue sur une photo ou un PDF (`PayslipReader`) : 5 tests sur des fiches inventées, jamais essayé sur une vraie fiche.
- Journée de cours en un bloc (`ClassDayRules.planned`) : fin prévue, widgets, activité en direct, compte à rebours et Accueil suivent l'emploi du temps.
- Robot `parcours.yml` : premier passage plein de fausses alertes (touches perdues par le simulateur lent, segments déjà choisis). Le robot compare maintenant les images, réessaie une fois et ignore ce qui est déjà choisi.
- Bêtas 113 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51243551583), 114 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51246448279) et 115 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51249765953) vertes et publiées : toucher l'heure dans la grille, fiche de paie vers contrat, pause de sortie courte, habitude d'horaire (BN), remplacement (S), alerte de quota (AN), message de retard (W), « Tu y étais ? » sur l'Accueil (Y), départ et cours dans le brief (AA), Centre de contrôle iOS 18 (BC), réveil AlarmKit iOS 26 (module `wake_alarm`, hors spec).
- Ensuite, défauts trouvés en suivant les parcours de bout en bout : un planning photo refait était refusé (chevauchement) et remplace maintenant l'ancien ; un planning photo n'avait pas de lieu, donc ni trajet ni « Pars maintenant » ; toucher un rappel n'ouvrait pas son écran ; l'alerte de planning tardif (section 70) existait en règles pures sans être branchée.
- Contrat lu sur photo ou PDF (`ContractReader`) : 5 tests sur des contrats inventés, jamais essayé sur un vrai contrat.
- Une archive `e.tar` (export des fichiers du dépôt, rien de privé vu dans sa liste) avait été poussée par erreur : retirée, `*.tar` ignoré. Elle reste dans l'historique de la branche.
- Robot, passage 3 : 71 modules touchés (lots a et c), mais seulement 2 écrans du premier jour sans données. Le lot `modules-b` s'est arrêté au bout de 2 écrans (capture refusée par le simulateur), donc un tiers des fonctions n'a pas été touché. Les boutons « morts » notés sont presque tous des segments touchés juste après un lancement : pas de cause trouvée dans le code, à confirmer. `parcours.yml` et le robot changés : 28 petits tests au lieu de 5, attente du simulateur, dernier essai sur un écran neuf avant de noter un bouton mort. Passage 4 lancé ensuite.
- Bêtas 116 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51252846728), 117 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51256228855) et 118 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51259634202) vertes et publiées. PR Checks 119 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51263169993) rouge : une fonction isolée à l'écran principal appelée d'ailleurs, corrigée au commit 380faea.
- Messages collés : 24 vrais messages d'essai (hors dépôt), 5 lus avant, tous relus après réécriture (`PlanningMessageParser`). « Mêmes horaires que la semaine dernière, sauf… » (`PlanningRepeat`, 6 tests).
- Planning Excel sans dépendance (`Inflate`, `SpreadsheetReader`, `SpreadsheetPlanning`) : 9 dispositions fabriquées avec openpyxl et LibreOffice lues juste, 4 500 fichiers abîmés sans plantage, hors dépôt. Aucun vrai planning Excel d'employeur essayé.
- Contrats : 6 styles inventés, 2 reconnus en entier avant, 6 après. Fiches de paie : 5 styles inventés, 2 complets avant, 5 après. Toujours aucun vrai document.
- Lieux : nouvelles vies simulées. Défaut réel trouvé : un stage aux heures de cours devenait « ton école » avec certitude (`replacesSchool`). Détail dans `notes/place_identification.md`.
- Salle de cours lue sur la photo, dans un `.ics` ou dans un calendrier, et questions sur les cours dans Demande-moi (`AskClasses`).
- Bêtas 120 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51263780228), 121 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51267242764) et 122 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51271517280) vertes et publiées. Bêtas 127 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51276641659) et 128 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51280043167) vertes et publiées ; 123 à 126 annulées par les envois suivants.
- Conversation WhatsApp ou SMS exportée (`PlanningChatLog`), jour annulé, « tu finis à 17h samedi » (`PlanningAdjust`), CDD terminé où il y a encore des heures (`ContractContinuation`), collègues d'un planning gardés avec accord (`ScheduleTeamReader`, `AskTeam`) : tests locaux verts. Aucune vraie conversation exportée d'un téléphone essayée.
- Corriger à la phrase : 18 phrases d'essai, 10 ratées avant, toutes comprises après. Demande de dernière minute : même lecteur que les plannings. Demande-moi : heure du lever et du départ (`AskDeparture`).
- L'Accueil propose une fonction coupée quand les données montrent qu'elle servirait (`FeatureSuggestionRules`, 10 règles, 8 tests). Configuration : « Recommandé » coché d'office ; « L'essentiel » allumait 21 fonctions après coup, corrigé.
- Tous les écrans de fonctions vus au moins une fois sur les captures sombres de la bêta 118. Corrigés : valeurs connues absentes (vacances, trajet, réception du planning, nom), lignes en double, minuscules en début de ligne.
- Robot, passage 4 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51259627465) : lots `modules-a` et `modules-b` finis, 16 « morts ». Cause trouvée : l'ordre des boutons dans l'arbre n'est pas celui de la requête, donc le nom noté n'était pas celui du bouton touché et le choix déjà coché passait pour mort. Robot corrigé, passage 5 à lancer avec le lot suivant.
- Trouvé sur la capture de l'Assistant de journée, puis cherché partout : une session en cours s'accrochait à un créneau du soir ; deux créneaux qui se suivent donnaient la fin du premier ; « Pars maintenant » était programmé avant chaque cours de la journée. Une seule règle maintenant (`ShiftChain`, 9 tests), utilisée par la détection, l'Accueil, les widgets, Demande-moi et les rappels. La suite du créneau n'était pas lue dans la base à l'arrivée : requête élargie, vérifiée seulement par la compilation et les tests de la CI.
- Rappels de fin de semaine, de la semaine et des fériés : le texte dit ce qui est prévu (`WeekAheadRules`, 4 tests). L'heure et le texte sont ceux du dernier passage dans l'app.
- Robot, passage 4, lot `ecrans` : 11 « morts », même erreur d'étiquette ; chaque bouton cité a bien son action dans le code. Ses captures à la taille d'un iPhone ont montré un vrai défaut : le contenu réapparaissait sous la barre du bas. Corrigé, à revoir sur les prochaines captures.
- « T'as fini ? » (`LateEndRules`, 6 tests, `LateEndReminder`) : pendant de « Tu y es ? » quand iOS rate un départ. Même interrupteur, `missing_hours`. Notification et boutons NON TESTÉS sur iPhone.
- Lieux : dix vies simulées de plus (internat, fournil, ménage à l'aube, baby-sitting, fermeture à 1 h 30, hôpital, bibliothèque, école en face de chez soi), trois erreurs corrigées, `PlaceIdentityScenariosTests` 40 tests sous Linux.
- Messages de planning : 90 tournures inventées passées dans le lecteur sous Linux, 9 lectures fausses corrigées, « tous les samedis » ajouté (`PlanningEveryTests` 5 tests sous Linux), cas ajoutés à `PlanningMessageParserTests`.
- Robot, passage 4 : `INATTEIGNABLE` sur Avant de signer vient du sélecteur Fichiers d'Apple, resté ouvert (visible sur la capture). « Choisir dans Fichiers » noté mort dans l'import : le bouton touché était « Coller », grisé.
- Robot, passage 4 terminé (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51259627465, ancien code) : 11 alertes dans `modules-c`. Une vraie, le + de Badgeuse sans effet (le sélecteur de date effaçait la saisie), corrigée ici et dans Rejouer ma journée et Dépannage, pas encore revérifiée par le robot. Les autres : choix déjà sélectionnés ou sélecteur Fichiers d'Apple ; « Réserver le créneau de 12:30 » une fois sans effet sur 35 boutons, cause non trouvée.
- Bêta 129 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51283791652) verte et publiée. Toutes les bêtas portaient la version 0.2.1 : l'installateur d'Aubin n'affichait pas de mise à jour. `pull-request.yml` donne maintenant 0.2.<numéro du run> à chaque bêta (tag `v0.2.N-beta`), contrôle ajouté à `validate_altstore_source.py --self-test`. La prochaine stable doit être 0.3.0 ou plus.
- App figée sur l'Accueil après la configuration, puis écran noir à la relance (signalé par Aubin sur iPhone). Reproduit au simulateur par `PremierLancementUITests` (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51291466384 : 3 tests, 3 échecs, pile d'appels sur la branche `ci-premier-lancement`). Cause : `ModuleStore.init` réécrivait les réglages à chaque création, et l'Accueil comme Lieux en créaient un pendant leur dessin ; l'écriture relançait le dessin, sans fin. Corrigé : lecture seule pendant le dessin (`ModuleStore.isActive(_:in:)`), tests `DrawingWritesNothingTests` (222 écritures avant, 0 après). Nouveau workflow `premier-lancement.yml`, obligatoire avant toute bêta dans `pull-request.yml`. Vérifié au simulateur : https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51296110371 (premier lancement 3 sur 3, 1673 tests verts), bêta 0.2.133 publiée. Le passage 5 du robot, fait sur l'ancien code, échouait déjà sur Accueil et Lieux (« Timed out ») : même cause, signal non creusé sur le moment. Passage 6 lancé. NON TESTÉ sur iPhone.
- Bêta 0.2.133 ouverte par Aubin sur son iPhone : Accueil et Planning s'affichent (captures du 23 décembre, 10 h 41). Retour : l'Accueil montrait 9 h 17 au lieu de 13 h, quota réduit à 5 jours sur 7 parce que le contrat commence le jour de sa saisie. Corrigé pour la semaine en cours, test `testContractStartingThisWeekKeepsItsHours`.
- Faux passages à Domicile (capture d'Aubin du 23 décembre, 10 h 51 : 00:45, 09:50 et 10:40 sans avoir bougé). Cause : à l'ouverture, iOS répond « dans la zone » et la présence n'était pas gardée après la fermeture de l'app, donc une arrivée de plus était notée. Corrigé à la source (`GeofenceService.isStillThere`) et à l'affichage (`DetectionPlanning.visits` : un nouveau passage demande une absence d'au moins 15 min). Pas vérifié sur iPhone.
- Conventions (demande d'Aubin : ajouter l'IDCC 1505, mettre les autres à jour, en ajouter). Règle changée exprès : un pack de la liste peut maintenant porter des valeurs, à condition d'être vérifié, daté et d'avoir une source officielle (`testBundledValuesAreVerifiedAndSourced` remplace `testBundledPacksOtherThanGenericHaveNoRuleValues`). Une valeur lue sur une copie privée du texte le dit dans sa source. Ajouts au calcul : nuit à plusieurs taux, jours fériés à un taux propre, heures complémentaires avant les heures supplémentaires, choix en un toucher. Le 1er mai garde son taux légal quand un taux plus bas est choisi pour les autres fériés. Limites : certaines conventions n'ont ni nuit ni dimanche trouvés (dit dans « À savoir »), primes en euros par heure pas calculées, minima de janvier 2027 à reprendre pour les IDCC 1090, 1483, 1518. Écran pas vérifié sur iPhone.
- Planning passé et semaines du contrat (captures d'Aubin du 23 décembre : créneau du 6 novembre ajouté après coup « prévu, rien de noté », « 0 h sur 5 h 34 », six semaines à « -13 h ») : `PastPlanningRules` (pur) et `PastPlanning` (service) créent une session confirmée pour un créneau de taf (ou de cours saisi à la main) ajouté une fois terminé, hors congé et hors « Non » déjà répondu. La session suit le créneau (modifié, déplacé, supprimé, congé, annulation) tant qu'elle n'est ni corrigée, ni annotée, ni supprimée à la main ; un balayage au retour dans l'app rattrape les créneaux déjà là, sans jamais supprimer de session. Un créneau prévu d'avance garde la question « Tu y étais ? », et « C'est fait » est visible sous la ligne. `WeekBalance.isUntracked` et `isComparable` : une semaine finie sans rien de noté ou coupée par le contrat n'entre plus dans les compteurs, la moyenne ni le min et max ; sans session, l'historique part de la semaine en cours. Tests : `PastPlanningRulesTests` (10), `ContractHoursBalanceTests` (26, dont 3 nouveaux ; `ContractHoursBalance.quota` sert aussi à Stats) 0 échec en local sous Linux ; `PastPlanningTests` (2, SwiftData) seulement en CI. Rendu iPhone non vérifié.
- Réveil (question d'Aubin du 23 décembre : « 25 min pour y aller, utilise quoi ? ») : c'était la distance à vol d'oiseau depuis le domicile, plus la marge, annoncées comme un seul trajet. Maintenant : durée réglée à la main, sinon Plans pour l'heure d'arrivée (`HomeTravelService`, un trajet connu n'est pas redemandé), sinon vol d'oiseau. Trajet et marge affichés à part, réglables dans Réveil et Trajet. `HomeTravelTests` 7 tests sous Linux. La réponse de Plans n'est pas vérifiée sur iPhone.
- Calculs illogiques (liste de 13 demandée par Aubin le 23 décembre, puis « corrige les ») : plus aucun prorata d'heures ni « X h par jour » ; congés retirés avec les vraies heures de leurs créneaux (`HoursLeave`) ; heures attendues calculées à un seul endroit (`ContractHoursInputs.target`) pour Mon contrat, Accueil, Outils, Planning, Stats, Bilans, Demande-moi et l'alerte ; heures du mois × 52 / 12 ; fiche mensualisée reconnue d'après ses heures ou sa base (`ArgentMonthlyPay`) ; congé payé passé et session sans lieu payés (`ArgentWorkedRules`) ; fin de mois d'après les jours habituels (`ArgentUsualWeek`) ; moyennes par semaine entière ; jour férié prévu demandé ; temps restant du mode bac. 188 tests purs passés sous Linux sur 15 suites touchées ; écrans et `PastPlanningTests` : CI seulement. Bêta 0.2.141 : 1725 tests passés en CI (run 51320549518). Rien n'est vérifié sur iPhone.
- Paie du mois et mois de Stats (demande d'Aubin du 23 décembre) : `ArgentMonthlyPay.estimate` est le seul calcul du mois (Paie, Accueil, Outils, Stats, fin de mois, période, jour de paie, seuil d'impôt, Demande-moi). Salaire mensuel reconnu sur une fiche ou choisi dans Paie (`ArgentPayBasisData`, sauvegardé avec les autres fichiers), base pleine seulement si le contrat couvre tout le mois. Stats : rythme par semaine entière (`StatsMonthPace`). Net de Demande-moi divisé par 100 en trop, corrigé. 146 tests purs passés sous Linux sur 11 suites ; écrans : CI seulement, pas vérifiés sur iPhone. Limites : le vrai taux horaire et le gain de la session en cours restent à l'heure ; pas d'historique si le mode de paie change en cours de contrat.
- Planning en liste (demande d'Aubin du 23 décembre) : `PlanningWeekLines` (pur) donne chaque ligne de la semaine (prévu, en cours, à confirmer, rien de noté, pas fait, fait), avec l'arrivée et le départ mesurés par les passages gardés (`PlaceVisitLog`) quand ils couvrent au moins la moitié du créneau. Cocher et « Tout est fait » passent par `PlanningActions.tickAll`, un seul « Annuler ». 6 tests sous Linux. Écran `PlanningWeekList` et heures dans la grille : NON VUS, rien essayé sur iPhone.
- Taux par mois (même demande) : `PayRateRules.change` (mois seul ou à partir de là, le taux d'avant revient, une augmentation notée plus tard reste), feuille `PaieMonthRateSheet`, périodes face au SMIC de leur époque, suivi des hausses du SMIC une fois par valeur (`followSmic`). SMIC de janvier 2022 à octobre 2024 ajoutés d'après l'Insee (https://www.insee.fr/fr/statistiques/1375188). Deux tests existants changés parce que ces dates ont maintenant une valeur connue (octobre 2024 : 11,65 ; premier SMIC connu : janvier 2022). 5 tests de plus sous Linux. Défaut trouvé en route : un taux daté d'avant le contrat faisait oublier celui du contrat, corrigé.
- Semaines A à D dans n'importe quel ordre (même demande), sous-agent relu : `WeekCycleRules`, `HorRotationRules.detect`, `SchoolTimetable.order`. 64 tests sous Linux. Limite : quatre semaines « A B B A » seules sont lues « A B B », la cinquième lève le doute.
- Détection des lieux (même demande), sous-agent relu : 9 profils de vie simulés, avec et sans planning, passés dans l'enregistrement des arrêts puis le classeur, à 3, 7 et 14 jours (`PlaceProfilesTests`, 12 tests sous Linux). Causes corrigées : second passage de moins de 2 h jeté, relevé perdu entre deux fiches du même bâtiment, internat et poste de nuit pris pour le domicile, vacances qui faisaient douter de la maison. Restent des questions sans planning : école, internat, garde alternée. Ce sont des simulations, pas une preuve sur le terrain.
- PR Checks 142 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51349193771) vert, bêta 0.2.142 publiée, IPA téléchargée et lue.
- PR Checks 145 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51354638277) : 1 770 tests unitaires verts. Premier essai de « First Launch » en échec (onglet Lieux sans réponse 60 s avec les données de démo, machine déjà lente avant), second essai vert sur le même commit. Bêta 0.2.145 publiée, IPA téléchargée et lue. PR Checks 144 refusé par le contrôle des tests (assertions dans une fonction à part), corrigé.
- Vu en capture CI : « 08:05 à 11:58, 4 h 00 » (heures arrondies). La durée dit maintenant « comptées » dans la semaine et dans le jour (`testRecountedHoursAreFlagged`).
- Widget bloqué sur « Ouvre l'app » (capture iPhone, app signée par certificat). Cause probable, pas prouvée sur l'appareil : le profil du certificat n'accorde pas notre App Group, et le code ne connaissait que le renommage d'AltStore. Même défaut décrit dans https://github.com/ryanbr/noop/issues/2916. Corrigé : groupes lus dans la signature de l'exécutable ou le profil, trousseau en second passage, accusé de lecture écrit par le widget (`WidgetChannelTests`, 7 tests sous Linux). Lecteur vérifié sur l'IPA 0.2.145 publiée : bon groupe pour l'app et l'extension. Trousseau et widget NON TESTÉS sur iPhone. PR Checks 147 verte (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51366568489), IPA 0.2.147 publiée.
- Planning, refonte de l'usage (demande d'Aubin du 23 décembre). Trois maquettes, une critique à l'aveugle, une version finale. L'écran : prochain taf, « À confirmer », semaines à la suite avec barre face au contrat, mois derrière le titre (`PlanningView`, `PlanningRowsView`, `PlanningCalendar`, `PlanningHorizonData`). Ajout par jours touchés (`PlanningAddView`, `PlanningDrafts`), une feuille par créneau (`PlanningShiftSheet`). Habitudes lues par jour de semaine et par cycle de 1 à 4 semaines (`PlanningHabits.rhythm`). Une réponse « J'y étais pas » est gardée un an au lieu de 30 jours (attendu du test d'expiration porté de 40 à 400 jours).
- « Fait » automatique élargi (même demande : « fait, ça va se mettre automatiquement si tu es au taf à cette heure-là ») : `DetectionPlanning.follows` accepte 1 h d'avance, 30 min de retard, un départ de 30 min avant à 1 h 30 après, au lieu de 15 min partout. Les attendus de `testFollowsNeedsBothEndsWithinFifteenMinutes` ont donc changé, le test s'appelle `testBeingThereDuringTheShiftIsEnough`. Hors des 15 min, une heure en zone de doute garde l'heure vue, pas celle du planning. `SeenShifts` note un créneau passé où la position t'a vu sans session, une seule fois. Tests purs passés sous Linux ; ceux qui touchent la base, au Mac de la CI. Avec une vraie position sur l'iPhone d'Aubin : NON TESTÉ.
- Relecture du nouveau Planning par un autre agent, cinq défauts corrigés avant publication : nuit du dimanche au lundi comptée dans deux semaines (`testSundayNightBelongsToOneWeekOnly`), créneau passé ajouté après coup qui prenait les heures prévues au lieu des heures vues, « Fait » automatique qui attendait un passage par l'Accueil, session annulée qui pouvait revenir (`testHandledShiftIsNotLogged`), heures déjà réglées perdues en ouvrant le formulaire complet.
- Heures en plus et en moins (demande d'Aubin du 23 décembre : « c'est pas forcément très clair »). L'écart avec le contrat avait huit formulations et deux calculs : l'Accueil et Stats disaient « reste » sans retirer ce qui était déjà prévu. Une seule règle, `HoursGap` (fait, à confirmer et prévu, face au contrat), sur Planning, Accueil, Stats et Mon contrat ; `HoursTally` additionne les 8 dernières semaines finies ; `HoursWaiting` donne aux autres écrans le même « à confirmer » que Planning, une semaine qui attend une réponse n'est plus annoncée en moins. Attendus changés pour cette raison dans `AccueilRulesTests` et `StatsWeekPlanTests` (« reste 2 h 11 » devient 1 h 11 en moins quand 1 h est prévue). `HoursGapTests`, 6 tests, et 2 dans `PlanningHorizonTests`.
- Compilation 151 (nouveau Planning) : application et tests unitaires passés, bêta non publiée. `testChangingTheAppIcon` a figé l'app plus de 2 minutes au retour à l'icône d'origine. La pile capturée montre `UIApplication.alternateIconName` relu par `IconeAppView.init` pendant `setAlternateIconName`, qui attend la même file d'iOS. `AppIconSwitcher` ne lit plus l'icône qu'une fois. Ensuite, `testChangingTheAppIcon` renforcé : il passe par Réglages et change quatre fois. Sur les captures : titre de semaine et heures d'arrivée remis sur une ligne, contrat d'exemple prolongé pour voir l'écart avec le contrat.
- Bêta 0.2.153 publiée : application, tests unitaires, premier lancement et changement d'icône passés au simulateur. Ses captures montraient encore deux écarts pour la même semaine (49 min en plus dans Planning et Stats, 2 h 46 en moins sur l'Accueil et Mon contrat) : une session dont l'arrondi reste à choisir était ignorée d'un côté. Elle garde maintenant sa durée exacte partout ; `testEveryScreenGivesTheSameGap` compare les quatre calculs.
- Bêta 0.2.154 publiée : les captures de Planning, Stats, Accueil et Mon contrat donnent le même écart (3 h 49 en plus). « À confirmer 3 h 00 » y passait encore à la ligne sous la jauge, corrigé.
- Robot, passage 7 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51437532520, sauf `modules-c`) : 5 boutons « morts ». Corrigés : le moins du jour de paie sur « Dernier du mois », et la barre choisie de Stats, qui n'était pas annoncée comme choisie. « Fermer » et le lieu déjà coché de Session passée viennent de l'écran ouvert sans feuille par le robot : il l'ouvre maintenant en feuille. « Choisir dans Fichiers » de l'import s'ouvrait aux passages 5 et 6 avec le même code, à revoir au passage 8. Les 5 lignes « inatteignables » de Fonctionnalités restent à expliquer.
- Robot, passage 7, lot `modules-c` : barre du jour de Mon contrat (déjà corrigée avec celle de Stats), et semaine unique de Rotation affichée « A » avec une lettre qui ne changeait rien. Une seule semaine type s'affiche maintenant « Pareil chaque semaine », sans réglage d'ordre. Le moins de Badgeuse était à 0, grisé : normal. `testModulesC5` s'est arrêté parce que le sélecteur Fichiers s'est ouvert plus de 2 s après le toucher et a recouvert le bouton. Robot rendu plus patient (attente de 5 s avant de retoucher, écran qui finit de s'ouvrir, moins au minimum essayé après un plus), aucune vérification retirée. Passage 8 lancé avec ce lot.
- Bêtas 0.2.155 et 0.2.156 publiées, compilation, tests unitaires et premier lancement verts. Robot, passage 8 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51457374442) : `modules-a` et `modules-b` verts, 3 alertes ailleurs. « Lecture » de Rejouer ma journée testé à 0 h 08 sur une journée vide : l'écran s'ouvre maintenant sur la dernière journée qui a une session (`ReplayRulesTests`). Lieu déjà coché de Session passée non annoncé comme choisi : `PLTRadioRow` corrigé. Lignes « inatteignables » de Fonctionnalités : le robot confondait l'ordre de l'arbre et celui de la requête, il cherche maintenant par nom et vérifie qu'il voit plus de 100 fonctions. Passage 9 lancé pour confirmer.
- Bêta 0.2.157 publiée. Robot, passage 9 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51475860111) : `modules-a` et `modules-b` verts. Un vrai défaut, « Suivant » de Rejouer ma journée sans effet à la fin de la journée (cas ouvert par défaut depuis la 0.2.157) : il repart au premier événement, et les deux boutons sont grisés sur une journée vide. Trois lignes de Fonctionnalités « inatteignables » : la demande de notifications d'iOS, ouverte par l'activation juste avant, les couvrait (trace du passage 9). Le robot y répond maintenant. Passage 10 lancé.
- Bêta 0.2.158 publiée. Robot, passage 10 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51494112687) : les trois lots de modules verts, une ligne de Fonctionnalités couverte par la demande d'autorisation du réveil (toucher du robot perdu pendant l'ouverture). Il recommence maintenant tant que la fenêtre est là. Passage 11 lancé.
- « Ton horloge semble décalée de 1 h 40 » signalé par Aubin sur iPhone, heure inchangée. Le redémarrage n'était reconnu que si le compteur du téléphone avait baissé : éteint peu après un démarrage puis rallumé, il a déjà dépassé l'ancienne valeur et l'écart passe pour un saut. Reproduit par `testRestartHiddenByTheCounterProvesNothing` (107 min écoulées, 7 au compteur, 1 h 40 d'écart). La cause exacte sur son iPhone n'est pas prouvée. Une heure qui semble avancer n'alerte plus et ne remet plus de session en doute ; une heure qui recule, si. Alerte déjà enregistrée oubliée, textes raccourcis. Limite : une heure avancée à la main n'est plus signalée tant qu'elle n'est pas remise.
- Bêta 0.2.159 pas publiée (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51595250664) : tests unitaires verts, « Premier lancement » rouge. La fenêtre de localisation d'iOS a mis environ 8 s à s'ouvrir, XCTest l'a fermée sur « Ne pas autoriser » et le toucher en attente est tombé sur « Réglages de l'iPhone ». Le robot l'accepte maintenant même en retard. Rien changé dans l'app pour ça.
- Fonctions posées dans les écrans (demande d'Aubin : elles restaient à chercher et à activer dans Outils). `ToolSpots.swift` dit lesquelles et où, quatre au plus par endroit ; `ToolRow.swift` les affiche : ouverte d'un toucher et allumée au passage, ou un interrupteur quand elle sonne ou change un calcul. Réveil et départ calculés sous le prochain taf (moins de 24 h) et dans la feuille d'un créneau. Outils inchangé.
- Semaine vide du Planning : `PlanningCycle.swift` reprend la rotation réglée, sinon le rythme reconnu, et pose les créneaux (lieu et employeur de la dernière fois, congés et jours bloqués sautés, un seul Annuler). Tests : `PlanningCycleTests` (6, lancés ici), `ToolSpotsTests` (2, CI). Pas vu sur iPhone.
- Bêta 0.2.160 publiée (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51599160760) : fausse alerte d'horloge et fonctions posées dans les écrans. Vu sur les captures : « Partir à » du soir affiché pendant une session en cours, sans dire de quel créneau il parle ; caché dans ce cas. Captures ajoutées : semaine vide à remplir (`09g`), interrupteurs coupés (`09f`).
- Vu sur la capture `09g` (run https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51603513004, annulé avant publication) : une semaine avec seulement un férié ou des cours ne proposait pas « Remplir en semaine B ». Corrigé (`PlanningRows.isWorkless`), `testWeekWithoutWorkCanBeFilled` ; 10 tests `PlanningRowsTests` passés en local, rendu NON VÉRIFIÉ avant la prochaine capture.
- PR Checks 165 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51610176436) : tous les contrôles verts au premier essai. Bêta 0.2.165 publiée, IPA téléchargée et lue.
- Accueil des jours sans rien refait d'après deux captures de l'iPhone (`AccueilRestHero`, `NextSlotHeadline`, `AccueilRules.nextWeek`). Règles testées en local ; écran et capture 01b à voir en CI ; NON VÉRIFIÉ sur iPhone.
- Accueil : carte des 7 prochains jours et dates à ne pas rater (`UpcomingRules`, `AccueilDaysCard`), veille de férié dans la phrase, férié sur les créneaux, animations communes (`PLTMotion`), neige et confettis (`AccueilFete`). Règles testées en local (58 tests des quatre classes touchées) ; écrans à voir en CI ; NON VÉRIFIÉ sur iPhone.
- Compilation plus rapide : tests en deux jobs parallèles, IPA dans un troisième, premier lancement en deux parties, sans index ni dSYM, captures en 8 bits ; code mort retiré. `mesure.yml` est temporaire : il chronomètre quatre réglages d'archive, puis sera supprimé. Gains à mesurer sur le prochain PR Checks.
- PR Checks 168 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51627214169) : tous les contrôles verts, captures 01 et 01b relues. Bêta 0.2.168 publiée, lien de l'IPA vérifié.
- PR Checks 167 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51620560452) : tous les contrôles verts au premier essai, capture 02d relue. Bêta 0.2.167 publiée, IPA téléchargée et lue.
- PR Checks 166 (https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51615946271) : tous les contrôles verts au premier essai, captures 02, 02d et 04 relues. Bêta 0.2.166 publiée, IPA téléchargée et lue.
- Liste des lieux refaite d'après une capture de l'iPhone : dernier passage lu dans les sessions, les visites iOS et le journal de la zone (`PlacePassages`, `PlaceRow`), heures du mois, carte qui ouvre un lieu, bande sous l'heure de l'iPhone. Tests et captures passés en CI (166) ; NON VÉRIFIÉ sur iPhone.
- Lieux et domicile proposés d'eux-mêmes : endroit actuel, arrêts repérés, lieux manquants, étape Domicile au premier lancement (`PlaceHereRules`, `PlaceProposalRules`, `PlaceProposalCard`). Tests purs passés en local ; écrans, tests SwiftData et captures à voir en CI ; vraie position et arrivées iOS NON VÉRIFIÉES sur iPhone.
- Notifications sans maximum par jour, silence de nuit sans perte (arrivées et départs livrés sans son), mode économie d'énergie retiré partout, question sur les rappels ignorés retirée (voir notes/ERREURS.md). 71 tests passés en local (`DetectionNotificationTests`, `DiagnosticRulesTests`, `MissAnalysisTests`, `ClockCheckTests`) ; livraison sans son la nuit NON VÉRIFIÉE sur iPhone.
- Reste sans usage depuis cette refonte : la vue `PLTWeekGrid` (ses calculs `WeekGridMath` gardent leurs tests).
- Icône de l'app au choix (demande d'Aubin du 23 décembre, section 49) : dix icônes dessinées en plus de celle d'origine, chacune en normale, sombre et teintée, choisies dans Réglages, Apparence (`AppIconChoice`, `IconeAppView`). `project.yml` : `ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS`. `testChangingTheAppIcon` change l'icône et relance l'app au simulateur, dans « First Launch » : vert au run 149, app figée au run 151, corrigé ensuite (`notes/ERREURS.md`). Sur l'iPhone d'Aubin, avec sa signature : NON TESTÉ.
- NON TESTÉ sur iPhone : tout ce qui dépend de la localisation réelle, le partage depuis une autre app, l'appui long sur l'icône, l'appareil photo, la lecture d'une vraie capture Pronote, d'une vraie fiche de paie ou d'un vrai contrat, la sonnerie du réveil, le bouton du Centre de contrôle.
- Mon contrat : première semaine mal comptée (signalé par Aubin, capture : S45, 17 h, « semaine incomplète », laissée hors de la moyenne et des heures en plus). Une semaine coupée par le contrat compte maintenant dès que ses heures y sont ; en dessous, rien n'est réclamé, comme avant. Planning et Stats suivent la même règle. Avec les chiffres de la capture : 13 h 40, 4 h en plus et 1 dépassement sur 6 avant, 14 h 09, 8 h en plus et 2 sur 7 après. Reproduit puis corrigé sous Linux (61 tests de `ContractHoursBalanceTests`, `PlanningHorizonTests` et `PlanningWeekRulesTests`). NON TESTÉ sur iPhone.
- Accueil qui parle et rétros (demande d'Aubin du 24 décembre : « des Bonjour X et plein de phrases », et un vrai système pour revenir) : `AccueilMots` (phrase du moment), `FirstName`, `ChiffreDuJour`, `RetroRules` et leurs écrans (`AccueilBonjour`, `AccueilDecouverte`, `RetroView`). Tout tient dans le module Bilans (`recaps`), sauf le bonjour. Rappel du dimanche et de fin de mois réécrits. Recherche, sources et refus dans `notes/retention.md`. 31 tests de logique passés sous Linux ; écrans compilés seulement par la CI. NON TESTÉ sur iPhone.

## Phases

| ID | Titre | Étape | Statut | Preuve | Note |
|---|---|---|---|---|---|
| phase:P0_ui | Phase 0 : artefact UI + thème validé par l'utilisateur | 0 | TESTS AUTO OK | evidence/P0_ui.md | Validée par l'utilisateur le 2026-11-16. Vue seulement dans Chromium par l'orchestrateur. Devise à ajouter aux Réglages en Phase 2. |
| phase:P1_ci | Phase 1 : CI (build + tests) verte | 1 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43814312689 | Vert sur la PR 1 (détail : evidence/phase1-ci.md). ci.yml sur main jamais exécuté. |
| phase:P1_beta | Phase 1 : pré-release avec IPA | 1 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43836366614 | v0.0.1-beta.1 publiée avec IPA (evidence/phase1-beta.md). Workflows beta.yml et release.yml MODIFIÉS le 2026-11-16 : déclenchement aussi par push de release/BETA_VERSION ou release/STABLE_VERSION. |
| phase:P1_release | Phase 1 : release avec IPA | 1 | NON COMMENCÉ |  | Débloquée (même mécanisme que la bêta) mais jamais exécutée. À lancer quand le noyau compile. |
| phase:P1_altstore | Phase 1 : source AltStore + installation réelle | 1 | EN COURS |  | source-beta.json en ligne et joignable (evidence/phase1-beta.md). Installation réelle sur iPhone : À VÉRIFIER PAR L'UTILISATEUR. Pas d'icône. |

## Noyau

| ID | Titre | Étape | Statut | Preuve | Note |
|---|---|---|---|---|---|
| core:core_models | Noyau : modèles SwiftData, ModuleRegistry, écran Fonctionnalités | 1 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43877060132 | Modèles, registre (108 modules, tous encore « bientôt »), écran Fonctionnalités, Réglages (thème, devise, base de calcul, export JSON). Build + tests + archive verts en CI. Jamais lancé sur simulateur ni iPhone par quiconque : aucun écran vu. |
| core:core_places | Noyau : lieux, sessions, saisie manuelle, onglets Accueil et Lieux | 1 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43877060132 | Lieux (carte, rayon), sessions, saisie manuelle, démarrage et arrêt manuel, Accueil, onboarding de base. Logique testée en CI. Écrans jamais vus à l'écran ; permissions et carte NON TESTÉES sur appareil. |
| core:core_geofence | Géorepérage, arrivée/départ, notifications, diagnostic, annuler partout | 2 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43889057891 | Moteur de détection (logique pure) et règles de notification testés en CI. Géorepérage réel, relance en arrière-plan, notifications et leurs actions : NON TESTÉS, seulement vérifiables sur iPhone. Seuils choisis par l'agent (5 min, 3 min, 6 notifs par jour, silence 22:00 à 04:59), voir notes/core_geofence.md. État du moteur non persisté. |
| core:core_classify | Classification travail/études/courses, apprentissage, récupération | 3 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43956320212 | Logique testée en CI. Écrans jamais vus, rien vérifié sur iPhone. Détail et limites : notes/core_classify.md. Seuils hors spec choisis par l'agent. |
| core:core_time_rounding | Heures : timestamp exact + base normalisée + zone de doute (13.1) | 1 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43877060132 | Arrondi, zone de doute, durées, choix utilisateur stocké à part de l'heure exacte : testés en CI. Écran de choix jamais vu à l'écran. Mutation à la main (14 en 15) non faite. |

## Modules (registre MODULES.md)

| ID | Titre | Étape | Statut | Preuve | Note |
|---|---|---|---|---|---|
| module:planning_ocr | Planning par photo, alerte de planning tardif | 7 | CODÉ NON TESTÉ |  | Import local photo avec vérification manuelle. Alerte de retard non raccordée. Vérification iOS dans la PR #2. |
| module:place_discovery | Découverte automatique des lieux | 10 (avancée à la demande) | CODÉ NON TESTÉ |  | Arrivées et départs CLVisit rapprochés, liste de suggestions, catégories et adresses via Plans à la demande. Régressions ajoutées. Détails et état des vérifications dans notes/place_discovery.md. |
| module:employment | Employeurs, contrats, fin de contrat | 5 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43956320212 | Logique testée en CI. Écrans jamais vus, rien vérifié sur iPhone. Détail et limites : notes/employment.md. Rappels de fin de contrat calculés mais pas envoyés. |
| module:pay | Salaire, paie, conventions, primes, historique des taux | 5 (base), 6 (conventions, primes) | EN COURS |  | Base de l'étape 5 testée en CI (heures, brut et net estimés, historique des taux, export). SMIC 12,02 NON VÉRIFIÉ. Conventions et primes (étape 6) pas faites. |
| module:school_calendar | Calendrier scolaire, vacances, jours fériés | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:notes | Notes de journée | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:search | Recherche globale | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:weekly_review | Revue de la semaine | 10 | CODÉ NON TESTÉ |  | File de sessions terminées à vérifier dans Accueil et Planning. Notification dominicale non implémentée. Vérification iOS dans la PR #2. |
| module:recaps | Bilans mensuels et annuels | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:live_activity_widgets | Live Activity, widgets, App Intents, contrôles, galerie de widgets | 8 (base, contrôles), 10 (galerie) | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:missing_hours | Détection d'heures manquantes | 10 | CODÉ NON TESTÉ |  | Détection de trous du planning saisi, revue, motifs et saisie préremplie. Rappels automatiques et estimation par contrat non raccordés. |
| module:contract_hours | Équilibrage des heures du contrat, compteurs, repos compensateur, alerte de quota | 6 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:pattern_detection | Détection de motifs de planning | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:schedule_archive | Historique des plannings | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:now_card | Carte Maintenant (ActionEngine) | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:smart_notifications | Notifications qui apprennent (coordinateur) | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:data_trust | Score de fiabilité des données | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:undo_safety | Annuler partout et instantanés | 2 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43889057891 | Toast Annuler, instantanés quotidiens, restauration : logique testée en CI. Écrans jamais vus. Pas fait : secousse, annulation des modifications d'heure, restauration sélective. |
| module:place_calibration | Auto-calibration des lieux | 3 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43956320212 | Logique testée en CI. Écrans jamais vus, rien vérifié sur iPhone. Détail et limites : notes/place_calibration.md. Aucune mesure n'est encore enregistrée par la détection : la carte reste vide. |
| module:battery_recovery | Récupération après batterie vide | 3 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43956320212 | Logique testée en CI. Écrans jamais vus, rien vérifié sur iPhone. Détail et limites : notes/battery_recovery.md. |
| module:detection_help | Assistant de dépannage de la détection | 3 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43956320212 | Logique testée en CI. Écrans jamais vus, rien vérifié sur iPhone. Détail et limites : notes/detection_help.md. |
| module:multi_employer | Plusieurs employeurs | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:leave | Congés payés | 6 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:simulator | Simulateur et semaine en direct | 10 (simulateur), 11 (semaine en direct) | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:pay_date | Date de paie attendue | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:tax_threshold | Seuil fiscal | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:exam_mode | Mode examens | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:breaks | Pauses | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:short_night | Alerte nuit courte | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:study_slots | Créneaux libres de révision | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:travel_departure | Trajet et Pars maintenant | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:travel_cost | Coût du trajet | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:going_home | Je rentre | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:savings | Objectifs d'épargne | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:send_hours_reminder | Rappel d'envoi des heures | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:focus | Concentration | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:nfc | Tag NFC | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:biometric_lock | Verrouillage Face ID | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:icloud | Sauvegarde iCloud | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:expenses | Suivi des frais | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:replacements | Remplacements | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:regularity | Statistiques de régularité | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:contract_journal | Journal de contrat | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:vacation_mode | Mode vacances de l'app | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:work_contacts | Contacts du taf | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:badge_reminder | Rappel de badgeuse | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:departure_checklist | Check avant de partir | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:voice_corrections | Corrections à la voix | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:weekly_balance | Équilibre de la semaine | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:share_summary | Résumé partageable | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:proof_pack | Dossier justificatif | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:shift_swaps | Carnet d'échanges de créneaux | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:end_of_day_countdown | Compte à rebours de fin de journée | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:rough_day | Journée difficile | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:premium_planner | Primes de dimanche et de férié à venir | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:month_forecast | Prévision du solde de fin de mois | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:morning_brief | Brief du matin | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:schedule_rotation | Rotation de planning A/B | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:rest_alert | Alerte de jours consécutifs et de repos | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:share_import | Import par la feuille de partage (et planning par texte) | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:payslip_check | Vérificateur de fiche de paie | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:interview_prep | Préparation d'entretien | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:availability_planner | Générateur de disponibilités | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:end_prediction | Prédiction d'heure de fin | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:experience_log | Carnet d'expériences | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:planning_diff | Détecteur de changements de planning | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:tamper_log | Journal infalsifiable | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:load_forecast | Prévision de charge | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:exam_budget | Mode bac en approche | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:return_recap | Retour de congé | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:heatmap | Carte de chaleur annuelle | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:place_memos | Mémos de lieu | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:travel_calibration | Cohérence du trajet | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:delay_log | Trace de retard | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:pay_reconciliation | Régularisation des heures payées | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:plan_proposals | Plannings proposés | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:holiday_outlook | Jours fériés de l'année | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:self_compare | Comparaison avec ton passé | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:blocked_periods | Périodes bloquées | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:class_work_tradeoff | Arbitrage cours contre travail | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:weekend_preview | Aperçu de ta fin de semaine | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:low_period_alert | Anticipation des périodes creuses | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:vacation_prep | Prêt à partir en vacances | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:team_swaps | Équipe et échanges malins | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:planning_text | Planning par texte | 10 | CODÉ NON TESTÉ |  | Collage d’une semaine datée, un jour par ligne, relecture et correction. Feuille de partage et apprentissage non implémentés. Vérification iOS dans la PR #2. |
| module:live_earnings | Compteur de gains en direct | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:true_hourly_rate | Vrai taux horaire | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:notice_check | Délai de prévenance | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:backup_signals | Signaux de secours (Wi-Fi, Bluetooth, CarPlay, charge, NFC) | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:folder_backup | Sauvegarde automatique dans un dossier Fichiers | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:privacy_shield | Protection à la capture et mode démo | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:ask_assistant | Demande-moi tout (assistant local) | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:break_in | Phase de rodage | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:clock_check | Contrôle de l'horloge | 3 | TESTS AUTO OK | https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43956320212 | Logique testée en CI. Écrans jamais vus, rien vérifié sur iPhone. Détail et limites : notes/clock_check.md. |
| module:age_rules | Règles selon l'âge | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:last_minute_offer | Demande de dernière minute | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:school_timetable | Emploi du temps scolaire | 9 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:extra_time | Temps annexes | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:constraint_counters | Compteurs de contraintes | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:pay_period | Période de paie personnalisée | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:contract_check | Vérificateur de contrat avant signature | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:internship_log | Carnet de stage ou d'alternance | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:day_replay | Rejouer ma journée | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:glossary | Termes expliqués | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:multi_site | Déplacements entre sites | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:calendar_constraints | Agenda perso comme contrainte | 11 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:day_assistant | Assistant de journée (détection de l'inhabituel) | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |
| module:reliability_center | Centre de fiabilité | 10 | CODÉ NON TESTÉ |  | Écran et logique livrés (refonte V2). La suite de tests passe en CI, sans preuve attachée à ce module. Jamais vérifié sur iPhone. |

## Scénarios de référence (section 4)

| ID | Titre | Étape | Statut | Preuve | Note |
|---|---|---|---|---|---|
| scenario:A | Journée mixte | - | NON COMMENCÉ |  |  |
| scenario:B | Courses | - | NON COMMENCÉ |  |  |
| scenario:C | Travail un samedi | - | NON COMMENCÉ |  |  |
| scenario:D | Passage rapide | - | NON COMMENCÉ |  |  |
| scenario:E | Pause | - | NON COMMENCÉ |  |  |
| scenario:F | GPS coupé ou téléphone éteint | - | NON COMMENCÉ |  |  |
| scenario:G | Planning photo | - | NON COMMENCÉ |  |  |
| scenario:H | Rattrapage du passé | - | NON COMMENCÉ |  |  |
| scenario:I | Oubli de GPS | - | NON COMMENCÉ |  |  |
| scenario:J | Vacances scolaires | - | NON COMMENCÉ |  |  |
| scenario:K | Fin de mois | - | NON COMMENCÉ |  |  |
| scenario:L | Mode examens | - | NON COMMENCÉ |  |  |
| scenario:M | Départ à l'heure | - | NON COMMENCÉ |  |  |
| scenario:N | Noyau seul | - | NON COMMENCÉ |  |  |
| scenario:O | Deux employeurs | - | NON COMMENCÉ |  |  |
| scenario:P | Fin de CDD | - | NON COMMENCÉ |  |  |
| scenario:Q | Nuit courte | - | NON COMMENCÉ |  |  |
| scenario:R | Module activé puis désactivé | - | NON COMMENCÉ |  |  |
| scenario:S | Remplacement | - | NON COMMENCÉ |  |  |
| scenario:T | Mode vacances de l'app | - | NON COMMENCÉ |  |  |
| scenario:U | Planning tardif | - | NON COMMENCÉ |  |  |
| scenario:V | Correction vocale | - | NON COMMENCÉ |  |  |
| scenario:W | Retard annoncé | - | NON COMMENCÉ |  |  |
| scenario:X | Dossier justificatif | - | NON COMMENCÉ |  |  |
| scenario:Y | Heures manquantes | - | NON COMMENCÉ |  |  |
| scenario:Z | Prévision de fin de mois | - | NON COMMENCÉ |  |  |
| scenario:AA | Brief du matin | - | NON COMMENCÉ |  |  |
| scenario:AB | Rotation A/B | - | NON COMMENCÉ |  |  |
| scenario:AC | Jours consécutifs | - | NON COMMENCÉ |  |  |
| scenario:AD | Import par partage | - | NON COMMENCÉ |  |  |
| scenario:AE | Semaines toutes différentes | - | NON COMMENCÉ |  |  |
| scenario:AF | Fiche de paie douteuse | - | NON COMMENCÉ |  |  |
| scenario:AG | Planning modifié | - | NON COMMENCÉ |  |  |
| scenario:AH | Intégrité | - | NON COMMENCÉ |  |  |
| scenario:AI | Cycle détecté | - | NON COMMENCÉ |  |  |
| scenario:AJ | Rééquilibrage du contrat | - | NON COMMENCÉ |  |  |
| scenario:AK | Jour férié | - | NON COMMENCÉ |  |  |
| scenario:AL | Retour de congé | - | NON COMMENCÉ |  |  |
| scenario:AM | Heures payées en moins | - | NON COMMENCÉ |  |  |
| scenario:AN | Quota proche | - | NON COMMENCÉ |  |  |
| scenario:AO | Plannings proposés | - | NON COMMENCÉ |  |  |
| scenario:AP | Simulateur en direct | - | NON COMMENCÉ |  |  |
| scenario:AQ | Jour bloqué | - | NON COMMENCÉ |  |  |
| scenario:AR | Semaine bloquée | - | NON COMMENCÉ |  |  |
| scenario:AS | Arbitrage | - | NON COMMENCÉ |  |  |
| scenario:AT | Fin de semaine adaptée | - | NON COMMENCÉ |  |  |
| scenario:AU | Période creuse | - | NON COMMENCÉ |  |  |
| scenario:AV | Historique | - | NON COMMENCÉ |  |  |
| scenario:AW | Départ en vacances | - | NON COMMENCÉ |  |  |
| scenario:AX | Équipe | - | NON COMMENCÉ |  |  |
| scenario:AY | Planning par texte | - | NON COMMENCÉ |  |  |
| scenario:AZ | Carte Maintenant | - | NON COMMENCÉ |  |  |
| scenario:BA | Notifications qui apprennent | - | NON COMMENCÉ |  |  |
| scenario:BB | Gains en direct | - | NON COMMENCÉ |  |  |
| scenario:BC | Contrôles | - | NON COMMENCÉ |  |  |
| scenario:BD | Vrai taux horaire | - | NON COMMENCÉ |  |  |
| scenario:BE | Fiabilité | - | NON COMMENCÉ |  |  |
| scenario:BF | Annuler | - | NON COMMENCÉ |  |  |
| scenario:BG | Délai de prévenance | - | NON COMMENCÉ |  |  |
| scenario:BH | Calibration d'un lieu | - | NON COMMENCÉ |  |  |
| scenario:BI | Batterie vide | - | NON COMMENCÉ |  |  |
| scenario:BJ | Dépannage | - | NON COMMENCÉ |  |  |
| scenario:BK | Widgets | - | NON COMMENCÉ |  |  |
| scenario:BL | Live Activity de 9 heures | - | NON COMMENCÉ |  |  |
| scenario:BM | Bases de calcul | - | NON COMMENCÉ |  |  |
| scenario:BN | Cas de doute | - | NON COMMENCÉ |  |  |
| scenario:BO | Signal de secours | - | NON COMMENCÉ |  |  |
| scenario:BP | Sauvegarde dans un dossier | - | NON COMMENCÉ |  |  |
| scenario:BQ | Capture et démo | - | NON COMMENCÉ |  |  |
| scenario:BR | Demande-moi tout | - | NON COMMENCÉ |  |  |
| scenario:BS | Scanner papier | - | NON COMMENCÉ |  |  |
| scenario:BT | Rodage | - | NON COMMENCÉ |  |  |
| scenario:BU | Horloge | - | NON COMMENCÉ |  |  |
| scenario:BV | Règles selon l'âge | - | NON COMMENCÉ |  |  |
| scenario:BW | Demande de dernière minute | - | NON COMMENCÉ |  |  |
| scenario:BX | Emploi du temps scolaire | - | NON COMMENCÉ |  |  |
| scenario:BY | Temps annexes | - | NON COMMENCÉ |  |  |
| scenario:BZ | Compteurs de contraintes | - | NON COMMENCÉ |  |  |
| scenario:CA | Période de paie du 26 au 25 | - | NON COMMENCÉ |  |  |
| scenario:CB | Contrat avant signature | - | NON COMMENCÉ |  |  |
| scenario:CC | Carnet de stage | - | NON COMMENCÉ |  |  |
| scenario:CD | Rejouer ma journée | - | NON COMMENCÉ |  |  |
| scenario:CE | Termes expliqués | - | NON COMMENCÉ |  |  |
| scenario:CF | Déplacements entre sites | - | NON COMMENCÉ |  |  |
| scenario:CG | Agenda comme contrainte | - | NON COMMENCÉ |  |  |
| scenario:CH | Assistant de journée | - | NON COMMENCÉ |  |  |
| scenario:CI | Centre de fiabilité | - | NON COMMENCÉ |  |  |
| scenario:CJ | Questions sans modèle | - | NON COMMENCÉ |  |  |
| scenario:CK | Ta semaine | - | NON COMMENCÉ |  |  |

## Journal des erreurs et limites connues

(voir notes/ERREURS.md)
