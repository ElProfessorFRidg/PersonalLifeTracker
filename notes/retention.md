# Donner envie de revenir : ce qui a été retenu, et pourquoi

Recherche du 24/12/2026. L'app n'a ni serveur ni mesure d'audience : rien ici n'est prouvé chez nous, ce sont des choix appuyés sur des sources.

## Ce que disent les sources
| Constat | Source |
|---|---|
| La plupart des apps utilitaires gardent moins de 10 % des gens au bout de 30 jours. | OneSignal, benchmarks 2024 (9,2 %) ; AppsFlyer T3 2026 repris par Spreadcast (2,5 %) |
| Une notification multiplie par 3,5 l'ouverture dans l'heure, mais un envoi quotidien fixe ne fait pas rester plus longtemps. | JMIR mHealth 2023, essai randomisé, e38342 |
| Plus de notifications impersonnelles : plus de désinstallations (étude sur des apps de vente). | Innovative Marketing 2021, « Mobile apps in retail » |
| On abandonne une app de suivi pour : bugs, saisie trop longue, notifications pénibles, manque de personnalisation, lassitude. | Revue JMIR, PMC11694054 |
| Souligner un objectif raté ou une série cassée démotive. | Consumer Psychology Review 2026, arcp.70004 (cite Silverman et Barasch 2023) |
| Les séries tiennent par la peur de perdre, pas par l'utilité. L'Europe les range dans le design addictif. | Centre commun de recherche (UE), JRC148512 |
| Un repère lié à un événement ancre mieux une habitude qu'un rappel à heure fixe. | CHI 2015, « Beyond Self-Tracking and Reminders » |
| Un ton de conversation, simple et chaleureux, est le mieux reçu. | Nielsen Norman Group, « The Impact of Tone of Voice » |
| Après 50 ans : on préfère qu'on s'adresse à soi directement, sans émoticône ; trop d'empathie peut paraître condescendant. | PMC6284808 ; CUI 2026, 3816046.3816212 |

## Ce que l'app en fait
| Fonction | Règle |
|---|---|
| Bonjour + prénom | Prénom donné, ou lu à côté d'un nom en majuscules. Un mot seul est proposé en grisé, jamais dit. |
| Phrase du moment | Part du planning, de la session ou du congé. Une par jour et par moment, chacune revient après toutes les autres. |
| Chiffre du jour | Une découverte par jour, calculée sur les sessions confirmées. Absent quand les données manquent. |
| Rétro | Semaine (dimanche 18 h à mardi), mois (dernier soir au 3), année (20 décembre au 10 janvier). Grande carte tant qu'il n'est pas ouvert, puis une ligne « Revoir » ; un appui long le masque. Tout le temps dans Stats (semaine, mois) et Bilans (mois, année), dès 3 sessions confirmées, 2 pour la semaine. Avance toute seule (7 s par page, 14 s pour la devinette) comme dans l'app de budget d'Aubin, à sa demande ; jamais avec VoiceOver, le contrôle de sélection, « Réduire les animations » ou un très grand texte. |
| Rappels | Dimanche et dernier soir du mois, à l'heure où la rétro s'ouvre. Rien à raconter : pas de rappel. |

## Pour toi (`SmartPicks`)
Règles pures, testées : une carte par fonction, triées par urgence (95 en retard, 78 semaine vide, 62 fiche de paie, 40 bon à savoir, 20 à découvrir). Une fonction coupée qui sonne n'y passe pas : elle est proposée à part, avec « Activer », une tous les deux jours. Une carte d'information s'efface après ouverture, une carte à traiter reste. Une habitude : trois jours différents, même jour de la semaine, à deux heures près, sur 60 jours.
Le même choix sert à l'appui long sur l'icône, au widget « Pour toi » (préparé pour trois jours à la fermeture de l'app, 12 h de validité après le dernier moment, aucun montant) et à la ligne « Je finis à quelle heure ? » de Demande-moi.
Écrans vides (`Starters`) : ce que l'app connaît déjà ouvre le formulaire rempli. Emploi du temps : les cours suivis ces 14 derniers jours, ramenés à la demi-heure.
« Quoi de neuf » (`News`) : une ligne sur l'Accueil jusqu'à l'ouverture, puis dans Réglages. Changer `News.edition` pour l'annoncer de nouveau.

## Refusé
Série de jours à ne pas casser, points, relance « tu nous manques », compte à rebours, retard affiché, comparaison avec d'autres.

## Relecture des textes (testée par `testEveryPhraseFollowsTheHouseRules`)
66 caractères au plus, tutoiement, aucun accord masculin ou féminin, pas d'emoji, pas de montant, pas de reproche. Arrêt maladie et congé non payé : jamais « profite ».

## À vérifier sur iPhone (NON TESTÉ)
1. Toucher « Ton prénom ? », laisser vide avec un prénom grisé, puis OK.
2. Phrase juste avant, pendant et après une session.
3. Rétro : passage d'une page à l'autre, appui long, glisser vers le bas, devinette, tas qui suit l'inclinaison du téléphone et s'écarte du doigt, petits chocs dans la main, « Garder mon bocal » puis « Enregistrer l'image », VoiceOver, très grand texte.
4. Rappel du dimanche à 18 h.
5. « Pour toi » : cartes qui défilent, appui long « Masquer », « Activer » depuis la carte.
6. Gestes : retour en glissant partout, périodes, lignes, et leur entente avec le défilement et les cartes. Secouer pour annuler, pluie de pièces.
7. Widget « Pour toi », Siri (« Ouvre mes frais dans Life Tracker »), recherche de l'iPhone, appui long sur l'icône.
8. Retoucher l'onglet Outils (recherche), zoom des tuiles (iOS 26), « Quoi de neuf » animé.
