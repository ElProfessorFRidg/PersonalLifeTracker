# CI/CD : comment ça marche

## Workflows
| Fichier | Déclencheur | Rôle |
|---|---|---|
| _build-test.yml | appelé | trois jobs en parallèle : tests simulateur en deux moitiés (avec les garde-fous Python), IPA non signé (option) |
| ci.yml | push sur main | build + tests |
| pull-request.yml | PR | build + tests, puis bêta 0.2.N (N = numéro du run) dans source-beta.json ; la stable suivante doit être 0.3.0 ou plus |
| premier-lancement.yml | appelé par pull-request.yml, ou à la main | la vraie app : configuration, cinq onglets, relance. Deux parties en parallèle. Pas de bêta si elle se fige (résultats : branches ci-premier-lancement-icone-config et -demo-vide) |
| beta.yml | tag `v1.2.0-beta.1` | build, pré-release GitHub avec IPA, mise à jour de source-beta.json |
| release.yml | tag `v1.2.0` | build, release GitHub avec IPA, mise à jour de source.json |
| manual-build.yml | à la main | IPA en artefact (sans release) |
| altstore-source.yml | appelé par beta/release, ou à la main | écrit la source AltStore sur la branche `altstore-source` |

Pourquoi `workflow_call` : une release créée avec GITHUB_TOKEN ne déclenche pas d'autres workflows. On enchaîne donc dans le même run.

## Liens AltStore (remplace OWNER/REPO)
- Stable : `altstore://source?url=https://raw.githubusercontent.com/OWNER/REPO/altstore-source/source.json`
- Bêta : `altstore://source?url=https://raw.githubusercontent.com/OWNER/REPO/altstore-source/source-beta.json`
Le dépôt doit être public pour que raw.githubusercontent.com réponde sans authentification.

## IPA non signé
AltStore resigne l'IPA avec ton compte Apple gratuit à l'installation. Les entitlements (App Group...) sont limités par le compte gratuit : voir section 54 et ENABLE_CLOUDKIT. `build_ipa.sh` inscrit l'App Group des widgets avec `ldid`. La source AltStore déclare les permissions lues dans l'IPA : AltStore refuse d'installer une app dont une permission n'est pas déclarée.

## Publier
```
git tag v0.0.1-beta.1 && git push origin v0.0.1-beta.1   # pré-release
git tag v0.0.1 && git push origin v0.0.1                  # release
```
Notes de version : section du tag dans CHANGELOG.md (extract_changelog.py), sinon Unreleased.

## État de vérification de ce kit (honnête)
Vérifié dans l'environnement de génération (Linux) : syntaxe YAML des workflows, `bash -n` des scripts, scripts Python (exécutés), génération de source AltStore et sa validation, oracles contre une mutation.
NON vérifié : compilation Swift/XcodeGen, exécution des workflows sur GitHub, noms exacts des simulateurs, runner `macos-latest`, `xcresulttool` (la sous-commande peut varier selon Xcode), ldid, format de source accepté par la version d'AltStore installée, installation sur iPhone. La phase 1 sert à les prouver pour de vrai.

## Publier sans pousser de tag (ajout du 2026-11-16, demandé par l'utilisateur)
beta.yml et release.yml se déclenchent aussi quand un push de branche modifie `release/BETA_VERSION` ou `release/STABLE_VERSION`.
Le fichier contient le tag voulu (`v0.0.1-beta.1`, `v0.0.1`). Le workflow crée lui-même le tag et la release sur le commit poussé (`gh release create --target`).
Pour publier : change la version dans le fichier, commit, push. Le déclenchement par tag marche toujours.
