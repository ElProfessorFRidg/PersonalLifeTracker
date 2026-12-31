# ERREURS et limites connues
(aucune pour l'instant)

## 2026-11-16 : décision de l'utilisateur, étapes enchaînées sans test sur iPhone
La section 60 et phases/PHASE_2_BUILD.md demandent que l'étape N soit utilisable sur un vrai iPhone avant l'étape N+1.
L'utilisateur a écrit : « Enchaîne sans attendre, fais tout avec sub agents Sonnet ». Les étapes 2 et suivantes sont donc
construites sur un noyau qui n'a été vu sur aucun écran. Conséquence : tous les statuts restent au plus TESTS AUTO OK,
rien n'est VÉRIFIÉ SUR APPAREIL, et un défaut du noyau peut se propager.

## 2026-11-16 : échappement CSV des retours CRLF
Le run https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/43950545457
échoue sur PayExportTests.testCSVEscaping : le champ contenant CRLF est rendu sans guillemets.
Swift regroupe CRLF dans un seul Character ; contains sur les caractères CR et LF séparés ne le détecte pas.
Correction : inspecter unicodeScalars pour les séparateurs, guillemets, CR et LF.
Le test existant CRLF est conservé et un cas CR seul est ajouté. Aucun oracle modifié.
Validation locale : scripts Python et contrôle du diff ; tests Swift/iOS NON TESTÉS localement (Linux sans Swift/Xcode).
La nouvelle exécution GitHub Actions doit confirmer la correction.

## 2026-11-22 : seuil et activité par défaut dans les tests de lieux

Le [run 50](https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/45068103866) a compilé l’app et exécuté 570 tests. Deux scénarios de découvertes répétées utilisaient un arrêt de 20 minutes, qui est maintenant éligible à lui seul. Les données de test utilisent des arrêts de 15 minutes pour vérifier la répétition et l’expiration indépendamment du seuil d’un arrêt unique. Le troisième test attendait qu’un type de lieu illisible devienne « Taf ». Il vérifie maintenant que ce cas reste personnel et ne peut pas démarrer de session automatique. Le scénario d’un arrêt unique suffisamment long reste couvert séparément.

## 2026-12-23 : l'app se figeait en changeant d'icône

Le [run 151](https://github.com/ElProfessorFRidg/PersonalLifeTracker/actions/runs/51438942278) échoue sur `testChangingTheAppIcon` : app sans réponse plus de deux minutes. Le même test était passé au run 149. La pile (`pile-1` sur `ci-premier-lancement`) montre le fil principal arrêté dans `UIApplication.alternateIconName`, qui attend la file où `setAlternateIconName` attend iOS. L'écran relisait ce nom à chaque construction, donc aussi quand iOS affiche son annonce. Réglages le faisait aussi, par le `NavigationLink`.
Correction : `AppIconSwitcher.shared` lit iOS une seule fois et garde le choix. Ne jamais appeler `alternateIconName` ailleurs. Le test passe maintenant par Réglages et change quatre fois.

## 2026-12-24 : première semaine de contrat écartée

`WeekBalance.isComparable` excluait toute semaine coupée par le contrat, même avec 17 h faites sur 13. Seul le manque est inconnu une telle semaine, pas le trop : `isLackExcused` suffit. `ContractHoursInputs.target` cherchait aussi le contrat au lundi, donc jamais trouvé quand il commence après : Planning ne comparait pas cette semaine.
Le test existant ne couvrait qu'une première semaine sous les heures du contrat. Cas à 17 h et à 13 h pile ajoutés, sans changer les attendus existants.

## 2026-12-24 : fonctions retirées à la demande de l'utilisateur, 5 tests en moins

L'utilisateur ne veut plus de maximum de notifications par jour (sections 45 et 123) ni du mode économie d'énergie dans l'app (« ça sert à rien »). La question « Tu ne réagis plus à ces rappels, je les coupe ? » (section 123) part aussi : il ne la reconnaît pas, et iOS propose déjà de couper une app qu'on n'ouvre pas.
Tests retirés avec le code qu'ils couvraient : `testVerdictDailyLimit`, `testDailyLimitCountsOnlyTheSameDay`, `testDayBoundaryUsesCalendarTimeZone`, `testFiveUnansweredRemindersLeadToAProposal`, `testProposalWaitsAMonthAfterAnAnswer`, `testLowPowerModeIsWarningNotBlocking`. Ajouté : `testOldDailyMaximumIsIgnored`. Aucun test retiré pour faire passer un contrôle.
L'alerte d'horloge et les autres rappels restent : l'utilisateur les trouve pratiques.

## 2026-12-25 : récap impossible à revoir

`RetroSeen` servait à la fois pour « ouvert » et « masqué » : un récap regardé une fois disparaissait de l'Accueil, et celui de la semaine n'avait aucune autre entrée. La refonte du dessin n'a donc jamais été proposée à qui avait ouvert l'ancienne version.
Deux clés maintenant (`plt.recaps.opened`, `plt.recaps.hidden`). À retenir : tout ce qui se montre une fois doit avoir une entrée fixe, et un robot qui ferme puis rouvre (`testRecapCanBeSeenAgain`).

## 2026-12-25 : pièces coincées sous le couvercle des récaps

`RetroStage.settle` s'arrêtait dès que le tas était calme, avant que le couvercle se pose (2,9 s) : une pièce pouvait dépasser du bord, jusqu'à 21 points. Vu en CI sur février seulement (les calculs diffèrent un peu entre Linux et macOS), mais 7 récipients sur 13 étaient touchés en faisant varier la hauteur de l'écran.
Le tas attend maintenant le couvercle, et rétrécit un peu s'il est trop serré. À retenir : un test de physique se rejoue avec de petites variations, un seul cas qui passe ne prouve rien.

## 2026-12-25 : un test appelle un écran hors du fil principal

`NewsTests` appelait `ModuleScreens.hasScreen`, isolé au fil principal, depuis un test ordinaire : aucun test ne s'est compilé, sur les deux lots. L'analyse de syntaxe sous Linux ne le voit pas.
Le test porte maintenant `@MainActor`. À retenir : un test qui touche `ModuleScreens`, `AppEntry` ou une vue le porte toujours.

## 2026-12-25 : deux créneaux tapés auraient proposé de vider la semaine

La recherche d'Outils réutilise la lecture d'un message. Or un message de deux créneaux dans la même semaine vaut planning complet : les autres créneaux importés étaient proposés à la suppression.
Vu en relisant, avant toute bêta. La lecture sait maintenant que le texte est tapé (`isTyped`) et ne fait qu'ajouter. À retenir : réutiliser un écran, c'est aussi reprendre ce qu'il efface.

## 2026-12-25 : revenir en glissant ne marchait pas depuis une ligne

Sur iOS 26, l'app laissait faire le geste du système, « déjà partout sur l'écran ». Il renonce quand le doigt part lentement d'une ligne ou d'un bouton, donc presque partout dans une app de listes. Annoncé dans les nouveautés avant d'avoir été essayé.
Comparé par le robot à plusieurs endroits et vitesses (`testSwipeBackFromAnywhere`), avec iOS seul et avec nos deux réparations. Notre geste passe maintenant devant sur toutes les versions. Reste connu : sur une ligne, iOS annule parfois son animation au lever du doigt, l'écran se remet alors en place puis recule tout seul. Les treize essais du robot reviennent tous, l'un d'eux après plus d'une seconde. Pas essayé sur un vrai iPhone. À retenir : un geste s'essaie lentement, vite, et sur une ligne, pas seulement dans le vide.

## 2026-12-25 : une fête des heures du contrat en double

Des confettis ajoutés sur l'Accueil quand les heures du contrat sont faites, alors que `WeekGoal` le fêtait déjà depuis la carte « Cette semaine ». Vu avant toute bêta, retiré. À retenir : chercher dans le CHANGELOG avant d'ajouter une surprise ou une proposition.

## 2026-12-25 : un « bouton sans nom » qui n'en était pas un

Le robot signalait un bouton sans nom à la place exacte de chaque « … » du Planning. Expliqué deux fois de travers (actions vides d'une ligne, puis `Menu` sans `buttonStyle`) avant de lire l'arbre de l'écran : iOS 26 pose un bouton sans nom à l'intérieur du bouton nommé de chaque menu, VoiceOver lit celui du dessus. À retenir : lire l'arbre (`app.debugDescription`) avant d'expliquer. `testEveryButtonHasAName` vérifie chaque écran et ne laisse passer que ce cas.

## 2026-12-25 : bêta construite mais pas publiée (403)

Un envoi `[skip ci]` a changé un fichier de `.github/workflows` pendant que la bêta du commit précédent se construisait. GitHub a refusé ensuite de poser l'étiquette sur l'ancien commit (« Resource not accessible by integration »), sans doute parce que son fichier d'automatisation n'était plus celui de la branche. À retenir : ne pas toucher aux workflows entre un envoi et la sortie de sa bêta.

## 2026-12-25 : « Quoi de neuf » figé, et des captures vides restées vertes

L'écran « Quoi de neuf » n'avait qu'une liste fixe : ouvert une fois, il ne revenait plus jamais. Signalé par Aubin. Il suit maintenant le CHANGELOG par date, et `check_progress.py` refuse un CHANGELOG daté sans l'écran qui va avec.
Le même jour, les captures en grand texte passées à 3 800 points sont sorties unies : au-delà de 8 192 pixels de haut l'image est vide, et le test ne le disait que dans son rapport. `assertRendered` échoue maintenant sur toute image vide. À retenir : ouvrir les captures après avoir changé leur taille, un test vert ne dit pas qu'il y a quelque chose dessus.

## 2026-12-25 : un nom supprimé, encore appelé ailleurs

`News.edition` retiré, mais `RootView` l'appelait : dix minutes de Mac perdues. L'analyse de syntaxe sous Linux ne voit pas les noms manquants. À retenir : `grep` de chaque nom retiré ou renommé, dans tout le dépôt, avant d'envoyer. Refait le même jour avec `inputs`, passé de valeur à fonction dans `StatsView` et encore lu par le bouton Partager : une deuxième construction perdue. Le `grep` vaut aussi pour un nom gardé qui change de forme.

## 2026-12-25 : une fonction ajoutée, un compte oublié

Le module `trophees` a fait échouer `ModuleCatalogTests` : il compte les fonctions facultatives, 109 avant, 110 maintenant. À retenir : en ajoutant un module, chercher l'ancien total dans les tests (`grep -rn "\b109\b" Tests`), pas seulement la liste `extras`.

- 2026-12-25 : nouveauté « Planning du mois » ajoutée sans `demo` ni `moduleID`, test NewsTests rouge sur Mac seulement. Le contrôle est maintenant dans `scripts/check_progress.py`. Même envoi : exemple de ticket commençant à 13:15, dans la zone de doute, donc jamais imprimé. Un exemple de session commence à l'heure pile ou à la demie.
- 25/12 : `size_t` (ex. `pthread_get_stacksize_np`) arrive en `Int` dans Swift, pas en `UInt`. Un fichier de test non compilé ici a bloqué toute une bêta : relire les types des appels C avant d'envoyer.

## Une animation lancée dans `.onAppear` déplaçait tout l'écran
- Symptôme : sur Parcoursup, une bande vide sous le titre pendant plusieurs secondes.
- Cause : `withAnimation(.repeatCount(3)) { … }` dans `.onAppear` anime aussi la mise en page qui se pose au même moment (zone sûre, fond).
- Règle : à l'apparition, changer l'état sans `withAnimation` et poser `.animation(_:value:)` sur le seul dessin qui bouge.

## Un contrôle local en erreur, envoyé quand même
- Symptôme : build refusé en une minute par `check_tests_integrity.py` (test sans `XCTAssert`).
- Cause : sortie lue avec `| tail -1`, l'erreur était la ligne d'avant et le code de sortie était perdu.
- Règle : lire le code de sortie des contrôles, jamais seulement leur dernière ligne.

## Un nom d'animation en double, envoyé sans compiler
- Symptôme : la version envoyée ne compile pas (`NewsItem.Demo` avait deux cas `plane`).
- Cause : commit fait dans la même commande que la compilation locale, sans attendre son résultat. La vérification de syntaxe ne voit pas les doublons.
- Règle : compiler le banc local, lire le résultat, puis seulement faire le commit.
- 2026-12-25 : « heures prévues » recalculées à cinq endroits, et deux règles différentes pendant un service (Stats gardait la fin du créneau, Planning et Paie l'oubliaient). Corrigé avec `ShiftFact.minutesLeft`. Avant d'écrire un nouveau filtre `start > now`, chercher la règle existante, et tester que deux écrans disent le même chiffre.
- 2026-12-25 : une cinquième fonction dans le menu « semaine » a fait échouer `ToolSpotsTests` après 20 minutes de build, car ce test ne tourne pas sur le banc local. Le compte est maintenant vérifié aussi dans `ToolSortingTests`, qui y tourne.
- 2026-12-25 : une largeur calculée dans un `ForEach` avec `Double` et `CGFloat` mélangés (`CTEmployerSplit`) : « unable to type-check in reasonable time », invisible sur le banc local. Et le script d'IPA cachait l'erreur (`tail -40`). Règle : dans une vue, jamais plus d'une conversion par expression ; les tailles se calculent dans une fonction à part, typée. Le script affiche maintenant les lignes d'erreur.
- 2026-12-25 : « Tu y es » sans heure dans Lieux (capture d'Aubin). L'heure venait seulement des visites d'iOS, livrées en retard ou jamais, et tout arrêt de plus de 24 h était oublié même avec une position qui le confirme. Règle : une information attendue d'iOS a toujours une solution de repli dans l'app, et la phrase dit ce qu'on sait vraiment (« environ », « au moins », « après »).
- 2026-12-25 : `Palette.dark` écrit de mémoire dans `CityView` (c'est `Theme.dark`) : build Mac perdu, les vues ne se compilent pas sur le banc local. Règle : avant d'envoyer une vue, chercher par grep chaque nom de l'app utilisé pour la première fois.
- 2026-12-26 : un « + » dans un message collé bloquait l'app sans fin (`MessageScanner` : un signe envoyé vers la lecture des nombres, qui rendait « lu » sans avancer). Aucun test n'avait de « + ». Règle : une boucle de lecture vérifie qu'elle a avancé, et chaque lecteur de texte passe quelques minutes sur des textes abîmés au hasard avant d'être cru solide.
- 2026-12-26 : `hold` utilisé dans `OutilsSearchResults` alors qu'il était déclaré dans `OutilsView` : build Mac perdu, une vue ne se compile pas sur le banc local. Règle : le contrôle avant envoi cherche maintenant un état utilisé dans un autre type du même fichier sans y être déclaré.

## 2026-12-26 : « Annuler » sans effet une fois l'écran quitté

La bannière d'annulation et l'historique restent après la fermeture d'un écran, mais une quinzaine d'écrans n'enregistrent leurs données que dans `.onChange(of: data)`, qui ne se déclenche plus sur une vue fermée. Trouvé en relisant le code, pas sur un iPhone.
`$data.undo { … }` (`App/Core/Undo/SavedUndo.swift`) relit le fichier, le modifie et l'enregistre. À retenir : une action d'annulation enregistre elle-même, et ne remet que ce que l'action a touché (`ItemRevert`).

## 2026-12-26 : une fonction du fil principal appelée depuis un calcul

`NotedActions` est `@MainActor` : `NotedActions.untilPayday` appelée par `PaieModules.nudges`, qui ne l'est pas, build Mac perdu. Règle : une fonction qui ne fait que lire et calculer s'écrit `nonisolated static` dans une classe d'actions.

## 2026-12-26 : un rappel qui ne sonnait jamais

Dans `TodosView`, `HomeworkView`, `DrivingView`, `BigDayView`, `AppointmentsView`, `CTJobHuntView` et `SubscriptionsView`, ajouter une chose sans toucher « Activer » l'enregistrait, mais sa fonction restait éteinte : aucun rappel n'était programmé. Trouvé en corrigeant `ToolSpotsTests` (une fonction de `ModulePermissions.reminderIDs` doit être dans `ToolSpots.switched`). Règle : un écran qui ajoute une chose à rappeler appelle `ModuleStore.turnOn` ou `ModulePermissions.use` d'abord.

## 2026-12-26 : deux fichiers du même nom

`App/Features/Outils/TripRoad.swift` créé alors que `App/Features/Modules/Paie/TripRoad.swift` existait : build Mac refusé (« filename used twice »). Règle : avant de créer un fichier ou un type, chercher son nom dans tout le dépôt.

## 2026-12-26 : le robot accuse un bouton caché sous la barre du bas

Passage 24, « Demande-moi » : « Corriger à la voix » dit sans effet. La ligne était sous la barre du bas, `isHittable` répondait vrai et la barre prenait le toucher. Règle : dans `reveal`, un bouton recouvert par un autre bouton ou un champ se fait d'abord défiler. NON TESTÉ sur Mac avant le prochain passage.

## 2026-12-26 : « sauf mercredi » écrit après les heures

« Du lundi au vendredi 9h-17h sauf mercredi » posait aussi le mercredi : l'exception n'était lue que si elle venait avant les heures. Trouvé en essayant des phrases au banc. À retenir : tester une règle de lecture dans les deux ordres.

## 2026-12-26 : des créneaux perdus ou inventés sans rien dire

Soixante vrais messages de responsable essayés au banc : « les 16, 23 et 30 janvier » perdait le 23, « 19/01 : OFF » posait 19 h à 1 h, « Lun. 18 janv. » posait deux lundis, un tableau donnait les heures des autres. À retenir : pour un lecteur de texte, essayer de vrais formats collés, et comparer le nombre de créneaux attendus, pas seulement « ça a lu quelque chose ».

## 2026-12-26 : « Grosse journée mardi » affichée toute la semaine

L'habitude se lisait dans les sessions badgées. Les cours ne se badgent pas : une journée cours puis taf n'était jamais « habituelle ». Trouvé en rejouant une semaine heure par heure au banc. À retenir : rejouer une semaine complète montre ce qu'un test à une heure donnée ne montre pas, la répétition.

## 2026-12-26 : un créneau posé pendant un congé, annoncé quand même

Le widget (« Prochain »), la charge à venir, le week-end, les places pour réviser, le retard, le carnet d'échanges et la semaine à envoyer lisaient `facts.shifts` sans retirer les jours de congé. À retenir : tout ce qui parle d'un taf à venir lit `facts.withoutLeaveShifts(calendar:)`. Garde : `ShiftsOnLeaveTests`.

## 2026-12-26 : l'Accueil essayé avec d'autres vies que celle d'un étudiant

Nuits, resto en coupure, contrat fini, nouveau taf, congé, arrêt : rejoués jour par jour au banc. Trouvé : « 16 h prévues » pour deux nuits de suite (`shifts(in:)` rend les créneaux qui touchent le jour, pas ceux qui y commencent), « demande un week-end » alors que le contrat est fini, « ta prochaine journée sans rien » un jour déjà vide. À retenir : un écran qui parle se relit avec cinq profils, pas un.

## 2026-12-26 : des rappels de créneau avalés par les heures calmes

« Pars maintenant » avant 5 h, la fin de pause et la fin de service après 22 h étaient jetés sans rien dire : le filtre des heures calmes ne regardait pas à quoi servait le rappel. Trouvé en rejouant une semaine de nuits. À retenir : un rappel collé à un créneau sonne toujours (`NotificationCoordinator.whileAwake`). NON TESTÉ sur un vrai iPhone.

## 2026-12-26 : deux jobs, un seul taux

`AppFacts.grossEstimate` prenait le contrat le plus récent pour toutes les sessions : avec deux employeurs, le brut de « Demande-moi » et de la rétro était faux. Trouvé en jouant une étudiante à deux jobs. À retenir : une session a son contrat, trouvé par le lieu ou l'employeur (`contract(on:placeID:employerID:)`), jamais « le contrat du jour ». Même oubli pour les heures : le total des deux jobs était comparé à un seul contrat, et Mon contrat comptait aussi les heures de l'autre. Une semaine se compare à `weekContract`, un contrat à `only(contract)`. Et un planning importé pour un job retirait les créneaux de l'autre de la même semaine : tout ce qui remplace un planning passe par `PlanningJob.owns`.

## 2026-12-26 : une variable sortie de son bloc, trouvée trop tard

La date de paie de l'Accueil lisait encore `job`, devenu la variable d'une boucle : aucun Mac n'a pu construire l'app. Cause : ce fichier n'est compilé que sur Mac. À retenir : `swiftc -frontend -typecheck -primary-file` avec des modules Apple vides signale déjà les noms introuvables, sans Mac.

## 2026-12-26 : un paramètre ajouté, un appel oublié

`MissedShiftReminder.reminder` a reçu `facts`, mais l'appel de `sessionStopped` était resté sans : pas de version construite. La vérification locale ne gardait que les noms introuvables. À retenir : elle garde aussi les arguments manquants ou en trop, qui ne dépendent pas des modules Apple.

## 2026-12-26 : de nouvelles réponses devant les anciennes, tests partiels

Deux fichiers de réponses ajoutés à « Demande-moi » prenaient la place de trois anciennes réponses. Le comparateur de questions l'avait montré pour l'une, et seuls les tests du nouveau fichier avaient été lancés. À retenir : après toute nouvelle réponse, lancer tous les tests `Ask*`, pas ceux du fichier ajouté.

## 2026-12-26 : un créneau annulé était ajouté

« Votre shift du samedi 16 janvier de 10:00 à 18:00 a été annulé » se lisait comme un créneau à ajouter. Les tests ne couvraient « annulé » que sans heures. À retenir : pour chaque mot qui enlève quelque chose, tester aussi la phrase avec des heures dedans.

## 2026-12-26 : la pause et le total d'un tableau devenaient un créneau

Un export « Date, Début, Fin, Pause, Durée » donnait 9 h-17 h et aussi 0 h 30-7 h 30. Le test ne contenait que les colonnes utiles. À retenir : pour un fichier reçu, essayer les colonnes qu'on n'attend pas (pause, total, semaine, matricule).

## 2026-12-26 : « j'ai pas bossé hier » visait un cours

La phrase prenait la dernière session du jour, sans regarder l'activité dite. À retenir : pour tout ce qui supprime, tester un jour avec deux activités.

## 2026-12-26 : un tableau tourné donnait l'horaire d'un collègue

Jours en rangées et gens en colonnes : le lecteur mélangeait les colonnes sans rien dire. À retenir : pour un tableau, tester la même équipe tournée, avec deux colonnes par jour, sans le nom des jours, et vérifier la personne d'à côté aussi.

## 26 décembre, réponse changée, test d'un autre fichier oublié

- La réponse « Ton solde est dans Congés » a cassé `LeaveIdeasTests`, qui n'a pas « Ask » dans son nom. Le build Mac était parti avec un test rouge.
- Règle : avant chaque envoi, lancer tous les tests du banc, pas seulement ceux du sujet.
- 26/12 : commit local lancé en même temps que les tests, donc avec un test rouge (« Tom te remplace samedi 14h-18h et toi… », une espace avalée par le motif d'heure). Règle : lire le résultat des tests d'abord, enregistrer ensuite, jamais dans le même envoi.

- 27/12 : « Toute la semaine prochaine repos » enlevait la semaine en cours (« toute la semaine » était lu avant « prochaine »). Pour chaque phrase qui retire des jours, vérifier la date exacte, pas seulement qu'il y a sept jours.
- 27/12 : une réponse renvoyait vers « leave_now », une fonction qui n'existe pas (la vraie est `travel_departure`). `check_progress.py` refuse maintenant un nom inconnu dans une réponse.
- 27/12 : « je bosse pas la semaine prochaine sauf samedi » proposait d'enlever samedi, « ma banque est fermée samedi » enlevait le taf, « repos mercredi prochain » dit un mercredi visait aujourd'hui. Pour chaque règle qui retire : essayer sauf, mais, ni, matin, prochain, et un autre lieu que le taf.
- 27/12 : l'app se fermait quand une étiquette commençait par un chiffre ou un guillemet suivi d'un jour (« 14:00 samedi »). `DonneesText.label` s'appelait elle-même en espérant que la majuscule change le texte. Règle : jamais d'appel récursif dont l'arrêt dépend d'un texte modifié, une variable suffit.
- 27/12 : « LUN repos, MAR 9-13, MER 14-20 » décalait toute la semaine d'un jour (« MAR » lu « MA » + « R », mardi repos). Pour chaque format de planning : essayer aussi tout en majuscules, jours abrégés, avec « R » pour repos.
- 27/12 : « Bonjour Sam, voici tes horaires : le 15/01 de 8h à 12h… » ajoutait un créneau le samedi (« Sam » lu comme samedi). Un prénom peut ressembler à un jour : essayer chaque lecture avec une formule de politesse devant.
- 27/12 : « samedi 16 au magasin de la rue du 8 mai » remplissait tous les jours du 16 janvier au 8 mai. Essayer chaque lecture avec une adresse, un nom de rue daté et un lieu après « au ».
- 27/12 : « Léa : lundi 9h-17h » puis « Toi : jeudi 12h-20h » donnait aussi les jours de Léa, et « M 19/01 RH » un service de 19 h à 1 h. Essayer chaque planning avec une ligne « Toi » à côté d'un collègue, et des dates « jj/01 » à « jj/09 ».
- 27/12 : « vendredi de la semaine pro repos » enlevait les sept jours, et « lundi de la semaine pro 9h-13h » remplissait toute la semaine. Pour chaque règle sur une semaine entière : essayer avec un jour nommé avant et après « semaine ».
- 27/12 : « lundi 18 au samedi 23 : 14h-21h, repos jeudi » gardait le jeudi travaillé, et « Équipe A / Équipe B » donnait les heures des deux. Après une période, essayer « repos X », « X repos », « (repos le 21) », et une période qui finit avant X.
- 27/12 : « j'ai fait 14h-18h samedi », déjà noté, passait au planning du samedi suivant parce que la correction refusée laissait la main à la lecture d'un créneau. Une phrase au passé ne doit jamais ajouter de créneau à venir.
- 27/12 : « dans combien de jours le bac » répondait « Pas noté » après l'ajout des dates jamais notées. Vu par la comparaison des 4100 questions, avant l'envoi. Une réponse « pas noté » doit laisser passer tout ce que l'app sait dater seule.
- 27/12 : « Tom vient à ta place samedi, toi tu fais vendredi 9h-13h » posait aussi samedi 9h-13h. Corrigé. Et la référence des tableaux copiés (`bn.out`) contenait des erreurs de compilation : toujours lire les premières lignes d'une référence avant de s'y fier.
- 27/12 : « j'ai commencé à 9h » le matin, sans session en cours, proposait de changer le début de la session de la veille. Une phrase sans jour parle d'aujourd'hui avant de parler d'hier.
- 27/12 : « 12 euros 50 de l'heure » donnait un taux de 50 € : le dernier nombre collé à « de l'heure » gagnait. Pour chaque montant, essayer aussi « 12 euros 50 » et le montant en lettres.
- 27/12 : « de 14h à 20h moins le quart » donnait 20 h, et « à midi et demi » donnait un rendez-vous nommé « Et demie ». Pour chaque lecture d'heure, essayer aussi « et demie », « et quart », « moins le quart ».
- 27/12 : « les 18, 19 et 21 9h-17h » perdait le 21 sans le dire (collé à l'heure). Pour chaque liste de jours, compter les jours lus et essayer sans deux-points.
- 27/12 : un jour sans mois prenait la date la plus proche, passée ou non : « le 30 » dit un 13 partait au mois d'avant. Vérifier le mois lu, pas seulement le jour. La sonde l'affiche maintenant.
- 27/12 : le premier lancement échouait (« le domicile n'est pas proposé ») alors que l'écran était affiché : le robot l'avait cherché pendant la transition, puis touchait « Plus tard » 8 s après sans regarder à nouveau. Dans un robot, relire l'écran juste avant chaque toucher.
- 27/12 : la capture du ticket montrait 28,44 € pour 2 h 50 et pour 5 h, valeur écrite en dur dans l'exemple. Dans une capture d'exemple, refaire chaque calcul affiché : une page de présentation avec un chiffre faux fait douter de l'app.
- 27/12 : Rodage demandait « C'est juste ? » avec un seul bouton, « C'est bon ». Aubin ne savait pas comment dire non. Une question posée par l'app montre toujours toutes ses réponses, la négative comprise.
- 27/12 : Rodage affichait « 1 / 15 confirmations » alors qu'Aubin n'avait rien confirmé : le planning l'avait fait à sa place. Un chiffre que l'app remplit seule dit toujours d'où il vient. Et ouvrir une notification n'est pas une correction.
- 28/12 : une session supprimée sur place revenait à la sortie, parce que la reprise d'arrivée cherchait un début à une minute près. Une suppression à la main est une réponse : chaque reprise automatique doit la relire.
- 28/12 : le net du mois donnait deux chiffres selon l'écran (jour de clôture ou mois civil). Un chiffre montré à deux endroits vient d'une seule fonction, avec un test qui compare les deux.
- 28/12 : plusieurs listes n'avaient que « Supprimer », et une faute de frappe obligeait à tout refaire. Chaque liste où on ajoute permet aussi de modifier.
- 28/12 : le banc de test n'avait pas les tests de réglage des lieux, alors qu'une règle changeait. Avant de changer une règle, vérifier que ses tests tournent dans le banc.
- 28/12 : deux nouveautés pointaient vers « core », qui n'a pas d'écran, et l'instantané du jour se créait sur une app vide. Ces deux tests n'existent que sur Mac : quand un changement touche les nouveautés ou les instantanés, relire NewsTests et UndoTests avant d'envoyer.
- 28/12 : les heures d'une nuit comptaient sur son jour de début dans l'Accueil et Demande-moi, et se partageaient à minuit dans Stats et Paie. Chaque total d'heures passe par `SessionDurations.worked`, et `PayRandomTests` compare les écrans sur des mois tirés au hasard. Additionner des secondes, jamais des minutes déjà arrondies.
- 28/12 : exclure les sessions à confirmer du total commun aurait fait sonner le rappel d'heures trop tard, parce que le service en cours vu par le GPS n'est pas confirmé. Avant de changer un total partagé, relire chacun de ses usages : un total montre le sûr, une prévision et une alarme gardent aussi l'en cours.
- 28/12 : un rappel qui tombe dans les heures calmes est retiré sans rien dire. « En sortant du taf » à 23 h ne sonnait donc jamais. Chaque nouveau rappel se demande ce qui arrive la nuit : heure choisie (`Todos.askedKey`), service en cours (`whileAwake`), ou une autre heure.
- 28/12 : ajouter un champ obligatoire à un élément gardé en JSON aurait fait jeter tous les anciens éléments de la liste (jamais arrivé dans une bêta). `JSONRepair.completed` le remplit maintenant ; toute lecture de données gardées passe par `JSONFileStore` ou `JSONRepair.read`, jamais par `try? JSONDecoder()`. Une énumération ajoutée à un élément reste à déclarer optionnelle.
- 28/12 : 540 questions déjà présentes dans les tests, posées sur une vie remplie, donnaient encore des réponses à côté (« les 7 derniers jours » répondait sur le mois). Un test qui vérifie seulement « a compris » ne suffit pas : lire les réponses, et vérifier le texte.
- 28/12 : « enlève la pause d'hier » proposait de supprimer la session, parce que « enlève » + un jour suffisait. Une phrase qui supprime doit nommer ce qu'elle supprime, et un test vérifie que les mots voisins (pause, note, rappel) n'y mènent pas.
- 28/12 : les périodes bloquées et l'agenda n'étaient lus que par « Mes dispos ». Une donnée qui dit « je suis pris » passe par `AppFacts.withOwnTimes()` partout où l'app cherche un trou libre.
- 28/12 : « Demande-moi » disait « j'ai pas compris » sur des données que l'app garde (échanges, stage, temps en plus). Une fonction qui garde des données ajoute sa question à `AskKept`.
- 28/12 : la recherche ne connaissait que les heures, les lieux et les outils. Une nouvelle fonction où l'on note du texte s'ajoute à `NotedSource`.
- 28/12 : une clé écrite deux fois dans une table (`"icloud"` dans `ToolTwins`) compile mais plante au premier accès (jamais arrivé dans une bêta, le banc l'a vue). Relire toute la table avant d'ajouter une ligne ; un contrôle cherche maintenant les clés en double avant chaque envoi.
- 28/12 : plusieurs écrans s'ouvraient sur une période vide (« cette semaine » un lundi) avec un bouton vers la bonne. La période de départ est celle qui a quelque chose à montrer, et reste modifiable.
- 28/12 : deux écrans écrivaient le même message de retard sans se parler. Quand une fonction dit ou note la même chose qu'une autre, elle écrit dans les données de l'autre.
- 28/12 : la détection ne regardait ni la fin du contrat ni les congés : passer au magasin en client lançait une session de taf. Tout ce qui suppose « tu bosses ici » demande d'abord `offWork` (détection) ou `isHired` / `lastDay` (rappels, remplissages).
- 28/12 : les horaires types ne s'apprenaient que dans le planning rentré : sans planning, rien n'était proposé alors que les sessions disaient tout. Tout ce qui lit une habitude passe par `LivedShifts.habits`, jamais par `facts.shifts` seul. Et l'Accueil proposait « Habitudes de planning » d'après le nombre de sessions, cours compris : une proposition vérifie que son écran a quelque chose à dire.
- 28/12 : « 17h 21h30 » se lisait « 17h 2 » puis « 1h30 », parce que les minutes acceptaient un seul chiffre. Dans une expression régulière, des minutes sont deux chiffres, et pas suivies d'un « h ».
- 28/12 : « exposé jeudi 14 » se notait au jeudi suivant, le numéro partait dans le texte. Un jour suivi d'un numéro se lit ensemble, et seulement si ce numéro tombe bien ce jour-là.
- 28/12 : la ligne d'une fonction éteinte montre sa description depuis le 27, mais le robot touchait encore la ligne pour l'allumer. Quand un geste change, chercher le test robot qui le fait (`grep` sur le nom de l'écran dans `Tests/UITests`) et le changer dans le même envoi.
- 28/12 : toucher une session dans la fiche d'un lieu figeait l'app (reproduit sur Mac, trace : `LieuDetailView.body` et `SessionDetailView` redessinés sans fin). La fiche lisait `dismiss`, qui change quand un écran s'ouvre par-dessus : elle se redessinait, recréait la page ouverte, dont l'horloge `TimelineView(.periodic(from: Date()…))` repartait, et ainsi de suite. Un écran qui contient des liens ferme avec `.closesScreen(when:)`, jamais avec `dismiss` (contrôlé par `check_progress.py`), et une horloge part d'une date fixe.
- 28/12 : le robot touchait chaque bouton d'un écran, mais jamais les boutons de l'écran ouvert derrière : le gel était invisible. `testDeep…` descend maintenant deux écrans plus loin.
- 28/12 : « Mon contrat » disait « Majoration à vérifier » alors que le taux de la convention était déjà dans l'app. Avant d'écrire « à vérifier », chercher si l'app connaît la réponse.
- 28/12 : sur 24 conventions écrites depuis Légifrance, la relecture à froid a trouvé 6 phrases fausses (accord régional pris pour national, accord expiré, alinéa non étendu) et 4 taux calculés sur le salaire minimum, pas le vrai. Une valeur légale se relit par quelqu'un qui ne voit pas la première lecture : portée, base de calcul, extension, date de fin. Preuves dans `notes/conventions_preuves.json`.
- 28/12 : le même mois donnait deux salaires : l'écran Paie comptait les majorations, les récaps, « Demande-moi » et les échanges multipliaient les heures par le taux. Tout montant passe par `AppFacts.gross(of:)` ou `grossEstimate` (`WorkPay.swift`), jamais par « heures x taux » dans un écran.
- 28/12 : « Majoration inconnue » s'affichait alors que la convention donne les choix possibles. Quand il ne manque qu'une décision, montrer la question, pas l'absence.
- 28/12 : deux conventions neuves étaient écartées en silence, leur texte date de 1972 et 1973 et le contrôle refusait avant 1990. Seul le Mac l'a vu : `ConventionPackTests` et les fichiers de l'app manquaient sur le banc. Quand on ajoute des données, faire tourner ici le test qui les charge pour de vrai.
- 28/12 : la fiche d'un lieu disait 13 h 49 et sa liste 12 h 35, la session en cours manquait dans l'une. Deux totaux de la même période comptent les mêmes sessions.
- 29/12 : un collègue dont la case était mal lue disparaissait de la journée sans un mot, et la liste s'arrêtait à « et 3 autres » dans l'écran censé tout montrer. Un écran de détail montre tout ; ce qui n'a pas pu être lu se dit par son nom.
- 29/12 : la tournée des robots était verte alors qu'aucun n'avait ouvert un créneau à venir, l'écran tout juste refait. Avant de dire « les robots n'ont rien trouvé », chercher dans leurs notes le nom du nouveau bouton ; s'il n'y est pas, écrire le parcours.
- 30/12 : une capture d'iPhone d'un planning d'équipe ne donnait aucun créneau. Vision lisait l'image entière, noir compris : 98 textes sur 172, 27 horaires sur 36 ratés. Recadrée sur la feuille : 36 sur 36. Les tests du lecteur partaient tous d'un texte déjà parfait, jamais d'une vraie image : `Tests/Lecture` fait maintenant lire cinq images par le vrai code, sur Mac (workflow « Lecture d'un planning »).
- 30/12 : un écart « 0,008 de la hauteur de l'image » mélangeait des rangées serrées dans une image très haute. Un seuil de distance dépend de la taille du texte, pas de celle de l'image.
- 30/12 : agrandir l'image n'améliore pas toujours la lecture (« 14:00 » devient « 11:00 » à x3). Comparer plusieurs réglages sur une vraie image avant de choisir, et vérifier avec une donnée indépendante (le total imprimé).
- 30/12 : « Net estimé » comptait déjà les majorations, mais l'écran ne le disait pas : impossible de savoir si le dimanche ou la nuit y étaient. Un montant calculé montre ce qu'il contient, et une règle inconnue se dit (« À renseigner ») au lieu de compter zéro en silence.
- 30/12 : deux fonctions qui se ressemblaient étaient cachées l'une derrière l'autre (`ToolTwins`) au lieu d'être réunies : deux écrans, deux interrupteurs, et des liens dans les deux sens. Avant d'ajouter une fonction, chercher celle qui répond déjà à la même question et y poser une partie (`ToolMerges`), avec sa migration.
- 30/12 : réunir deux fonctions allume parfois celle qui contient l'autre. Si elle sonne ou coupe le suivi, elle s'allume muette (`ModuleStore.quieten`), sinon une vieille pause ou des rappels jamais demandés reviennent.
- 30/12 : le compte de tests baisse d'un (3547 à 3546) : la courbe de « Fin de mois » (`EarningsCurve`) est retirée avec son écran, Paie dessine déjà celle du mois ; ses deux tests partent, un test de clôture arrive.
- 30/12 : `ModuleRegistry.swift` s'est mis à lire `ToolMerges`, or la cible des tests d'écran (project.yml) compile ce fichier sans le reste de l'app : rien ne se construisait sur le Mac, alors que le banc Linux passait. Règle : un fichier partagé avec une autre cible ne lit que lui-même ; le contrôle local le compile seul avant chaque envoi.

## 2026-12-30 : quatre fonctions listées sans écran à elles
Le run 52841915057 échoue sur AppFactsTests.testAvailableGroupModulesHaveAScreen (`end_prediction`, `low_period_alert`, `return_recap`,
`travel_calibration`) : leurs écrans sont partis dans une autre fonction, leur identifiant était resté dans la liste du groupe. L'app ouvrait déjà
le bon écran par `ToolMerges`. Correction : ils quittent la liste. Le contrôle local compare maintenant chaque liste avec ses routes avant l'envoi.

## 2026-12-31 : le robot comptait encore l'ancienne liste
`testEveryFeatureTurnsOnFromItsRow` voulait plus de 100 fonctions, il en reste 91 après les réunions. L'app allait bien, mais la suite du test
(allumer depuis la ligne) n'a pas tourné. Quand une liste change de taille, chercher les seuils chiffrés dans `Tests/UITests` avant l'envoi.
Le même jour, « Réglages de l'iPhone » passait pour un bouton mort dans Fin de journée : l'écran s'ouvre sur sa partie « Tu finiras sûrement vers »,
le bouton est alors sous le titre et le robot touchait le titre. `reveal` remonte maintenant l'écran dans ce cas.

## 2026-12-31 : une ligne « Saisir » qui choisissait le mois déjà affiché
Vérifier ma fiche : la ligne du dernier mois remettait `offset` à la valeur qu'il avait déjà, donc rien ne bougeait ; pour les autres mois, le changement se faisait
plus haut, hors de l'écran. Trouvé par le robot. Une ligne qui change le haut d'une page doit y remonter.
