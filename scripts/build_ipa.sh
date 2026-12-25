#!/usr/bin/env bash
# Construit un IPA NON SIGNÉ (AltStore le resigne à l'installation).
# usage: build_ipa.sh <version x.y.z> <build number> <sortie.ipa>
set -euo pipefail
VERSION="${1:?version}"; BUILD="${2:?build}"; OUT="${3:?sortie.ipa}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "ERREUR: version x.y.z requise"; exit 1; }
[[ "$BUILD" =~ ^[0-9]+$ ]] || { echo "ERREUR: numéro de build invalide"; exit 1; }
SCHEME="${SCHEME:-PersonalLifeTracker}"
rm -rf build && mkdir -p build
# Pas d'infos de débogage (jamais gardées) ni d'index de code. Mesuré le 24/12/2026 : aucun gain (253 s et 254 s), -Osize 417 s, singlefile 311 s.
DEBUT=$SECONDS
xcodebuild archive -project PersonalLifeTracker.xcodeproj -scheme "$SCHEME" \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/app.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
  GCC_GENERATE_DEBUGGING_SYMBOLS=NO COMPILER_INDEX_STORE_ENABLE=NO > build/archive.log 2>&1 || {
  # Le compilateur optimisé peut planter sans « error: » : la pile dit sur quelle fonction.
  grep -nE "error:|Stack dump|^[0-9]+\.|While |Assertion|SIL verification|terminated|signal" build/archive.log | cut -c1-600 | head -60
  tail -40 build/archive.log
  exit 65
}
tail -5 build/archive.log
echo "Durée de l'archive : $((SECONDS - DEBUT)) s"
APP=$(ls -d build/app.xcarchive/Products/Applications/*.app | head -1)
[ -d "$APP" ] || { echo "ERREUR: .app introuvable dans l'archive"; exit 1; }
APPEX="$APP/PlugIns/LifeTrackerWidgets.appex"
[ -d "$APPEX" ] || { echo "ERREUR: extension de widgets absente de l'app"; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist"; }
[ "$(plist "$APPEX" NSExtension:NSExtensionPointIdentifier)" = "com.apple.widgetkit-extension" ] || { echo "ERREUR: l'extension n'est pas une extension WidgetKit"; exit 1; }
[ "$(plist "$APPEX" CFBundleIdentifier)" = "$(plist "$APP" CFBundleIdentifier).widgets" ] || { echo "ERREUR: identifiant de l'extension incorrect"; exit 1; }
for KEY in CFBundleShortVersionString CFBundleVersion; do
  [ "$(plist "$APPEX" "$KEY")" = "$(plist "$APP" "$KEY")" ] || { echo "ERREUR: $KEY différent entre l'app et l'extension"; exit 1; }
done
# App Group : AltStore lit les entitlements dans le BINAIRE de l'app et de chaque extension (ALTApplication.entitlements),
# crée « groupe.TEAMID » puis l'écrit dans ALTAppGroups. Sans cette signature ldid, les widgets restent sur « Ouvre l'app ».
ENTITLEMENTS="Shared/LifeTracker.entitlements"
GROUP="group.io.github.elprofessorfridg.personallifetracker"
command -v ldid >/dev/null 2>&1 || brew install ldid-procursus || brew install ldid
for BUNDLE in "$APPEX" "$APP"; do
  BIN="$BUNDLE/$(plist "$BUNDLE" CFBundleExecutable)"
  ldid "-S$ENTITLEMENTS" "$BIN"
  # Pas de « grep -q » sur un tube : avec pipefail, il peut faire échouer ldid.
  FOUND=$(ldid -e "$BIN")
  [[ "$FOUND" == *"$GROUP"* ]] || { echo "ERREUR: App Group absent des entitlements de $BIN"; exit 1; }
done
rm -rf build/Payload && mkdir -p build/Payload && cp -R "$APP" build/Payload/
(cd build && zip -qry "../$OUT" Payload)
unzip -l "$OUT" | grep "Payload/.*\.app/Info.plist" >/dev/null || { echo "ERREUR: IPA invalide"; exit 1; }
unzip -l "$OUT" | grep "Payload/.*\.app/PlugIns/LifeTrackerWidgets\.appex/Info.plist" >/dev/null || { echo "ERREUR: widgets absents de l'IPA"; exit 1; }
echo "IPA: $OUT ($(stat -c%s "$OUT" 2>/dev/null || stat -f%z "$OUT") octets)"
