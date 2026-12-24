#!/bin/zsh
# Compila sin firma y firma después con tu certificado de desarrollo. Uso: scripts/build.sh [Release|Debug]
set -euo pipefail
cd "${0:A:h}/.."
CONF=${1:-Release}
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
ID=$(security find-identity -p codesigning -v | awk '/Apple Development/{print $2; exit}')
[[ -n "$ID" ]] || { echo "No hay certificado «Apple Development». Créalo en Xcode > Settings > Accounts."; exit 1; }
# El equipo se lee del certificado y no se escribe en el repositorio.
TEAM=$(security find-certificate -a -Z -p -c "Apple Development" | awk -v id="$ID" '/^SHA-1 hash:/{ok=($3==id)} ok&&/BEGIN CERT/{p=1} ok&&p{print} /END CERT/{p=0}' | openssl x509 -noout -subject -nameopt sep_multiline | sed -n 's/^ *OU=//p' | head -1)
[[ ${#TEAM} -eq 10 ]] || { echo "No he podido leer el equipo del certificado."; exit 1; }
GROUP="$TEAM.local.nimbus"
# Cada compilación, una versión mayor: con varias copias del mismo identificador en el Mac, macOS abre la más nueva y actualiza sus widgets.
VERSION=$(date +%y%m%d.%H%M)
xcodegen generate --quiet
xcodebuild -project Nimbus.xcodeproj -scheme Nimbus -configuration "$CONF" -destination 'platform=macOS,arch=arm64' -derivedDataPath build/dd NIMBUS_GROUP="$GROUP" CURRENT_PROJECT_VERSION="$VERSION" build -quiet
APP=build/Bob-0.app
rm -rf "$APP"; cp -R "build/dd/Build/Products/$CONF/Bob-0.app" "$APP"
for f in App/Nimbus Widgets/NimbusWidgets; do sed "s/__NIMBUS_GROUP__/$GROUP/" "$f.entitlements" > "build/${f:t}.entitlements"; done
APPEX=$APP/Contents/PlugIns/NimbusWidgets.appex
for l in $APP/Contents/MacOS/*.dylib(N) $APPEX/Contents/MacOS/*.dylib(N); do codesign --force -s "$ID" -o runtime "$l"; done
# Sin la letra los widgets salen con la del sistema; sin Metadata.appintents no se pueden configurar ni apuntar lecciones.
for f in GoogleSansFlex-Rounded.ttf Metadata.appintents; do [[ -e "$APPEX/Contents/Resources/$f" ]] || { echo "Falta $f en la extensión de los widgets."; exit 1; }; done
codesign --force -s "$ID" -o runtime --entitlements build/NimbusWidgets.entitlements "$APPEX"
codesign --force -s "$ID" -o runtime --entitlements build/Nimbus.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "Listo: $PWD/$APP"
