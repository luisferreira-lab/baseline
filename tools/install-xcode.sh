#!/usr/bin/env bash
# Compila com o Xcode (widgets do macOS e Atalhos inclusos), assina com a sua conta gratuita e instala em ~/Applications.
# Diferente do iPhone, no Mac esta versão não vence em 7 dias: ela não usa nenhuma permissão que exija perfil.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.homebrew/bin:$PATH"
command -v xcodegen >/dev/null || { echo "Falta o XcodeGen: brew install xcodegen"; exit 1; }

LINE=$(security find-identity -v -p codesigning | grep "Apple Development" | head -1 || true)
[ -n "$LINE" ] || { echo "Falta um certificado Apple Development (Xcode > Settings > Accounts)"; exit 1; }
HASH=$(echo "$LINE" | awk '{print $2}')
NAME=$(echo "$LINE" | sed 's/^[^"]*"//; s/"$//')
TEAM=$(security find-certificate -c "$NAME" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/^ *organizationalUnitName *= *//p' | head -1)
[ -n "$TEAM" ] || { echo "Não consegui ler o Team ID do certificado"; exit 1; }
echo "DEVELOPMENT_TEAM = $TEAM" > Config/Local.xcconfig

xcodegen generate --quiet
xcodebuild -project Baseline.xcodeproj -scheme Baseline -configuration Release -destination 'platform=macOS' \
  -derivedDataPath build/dd ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build > build/xcode.log 2>&1 \
  || { grep -E "error:" build/xcode.log | sort -u | head -40; echo "Não compilou. Detalhes em build/xcode.log."; exit 1; }

# Assina de dentro para fora, com as permissões já preenchidas com o seu time.
APP=build/dd/Build/Products/Release/Baseline.app
EXT="$APP/Contents/PlugIns/BaselineWidgets.appex"
for f in App Widgets; do sed "s/\$(TeamIdentifierPrefix)/$TEAM./" "Config/$f.entitlements" > "build/$f.entitlements"; done
codesign --force --timestamp=none --sign "$HASH" --entitlements build/Widgets.entitlements "$EXT"
codesign --force --timestamp=none --sign "$HASH" --entitlements build/App.entitlements "$APP"
codesign --verify --deep --strict "$APP"

DEST="$HOME/Applications/Baseline.app"
REQ() { codesign -d -r- "$1" 2>&1 | grep designated || true; }
OLD=$(REQ "$DEST")
pkill -x Baseline 2>/dev/null && sleep 0.5 || true
rm -rf "$DEST"
ditto "$APP" "$DEST"
# Com outra assinatura, o macOS ignora a permissão antiga mesmo ligada nos Ajustes; é preciso pedir de novo.
if [ -n "$OLD" ] && [ "$OLD" != "$(REQ "$DEST")" ]; then
  tccutil reset ScreenCapture local.luis.baseline || true
  tccutil reset Accessibility local.luis.baseline || true
fi
# A cópia de compilação não pode ficar registrada, senão os widgets aparecem duplicados.
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
pluginkit -r "$PWD/$EXT" 2>/dev/null || true
"$LS" -u "$PWD/$APP" 2>/dev/null || true
"$LS" -f "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/BaselineWidgets.appex" 2>/dev/null || true
if find "$DEST" -name 'embedded.provisionprofile' | grep -q .; then echo "validade: há um perfil com prazo"; else echo "validade: sem perfil, não vence"; fi
open "$DEST"
echo "instalado: $DEST"
