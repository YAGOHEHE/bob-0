#!/bin/zsh
# Prepara la descarga pública: build/Bob-0-<versión>.dmg, universal, sin widgets y con firma local. No pide certificado. Uso: scripts/publicar.sh
set -euo pipefail
cd "${0:A:h}/.."
# Lo primero, fuera el instalador anterior: si algo falla, no queda uno viejo con el mismo nombre.
rm -f build/Bob-0-*.dmg(N)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
fail() { echo "$1" >&2; exit 1; }
[[ -f LICENSE ]] || fail "Falta LICENSE."
VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)".*/\1/p' project.yml)
[[ -n "$VERSION" ]] || fail "No encuentro MARKETING_VERSION en project.yml."

WORK=build/publicar
STAGE=$WORK/dmg
APP=$STAGE/Bob-0.app
BUILT=$WORK/dd/Build/Products/Release/Bob-0.app
DMG=build/Bob-0-$VERSION.dmg
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# Al salir no queda ninguna copia registrada: con dos del mismo identificador, macOS puede abrir la que no es.
clean() {
  for copy in $BUILT $APP; do "$LS" -u "$PWD/$copy" >/dev/null 2>&1 || true; done
  rm -rf $WORK
}
trap clean EXIT
rm -rf $WORK; mkdir -p $STAGE

xcodegen generate --quiet
nice xcodebuild -project Nimbus.xcodeproj -scheme Nimbus -configuration Release -destination 'generic/platform=macOS' -derivedDataPath $WORK/dd \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO NIMBUS_GROUP=local.nimbus CURRENT_PROJECT_VERSION="$(date +%y%m%d.%H%M)" \
  OTHER_SWIFT_FLAGS="\$(inherited) -file-prefix-map \"$PWD\"=." build -quiet
ditto $BUILT $APP

# Fuera los widgets: necesitan un App Group, y macOS solo lo da a una app firmada con un equipo de Apple.
rm -rf $APP/Contents/PlugIns
# Los símbolos de depuración apuntan a las carpetas de quien compila.
xcrun strip -S $APP/Contents/MacOS/Bob-0
xattr -cr $APP

# Los mismos permisos que con certificado, menos el App Group.
cp App/Nimbus.entitlements $WORK/Nimbus.entitlements
plutil -remove 'com\.apple\.security\.application-groups' $WORK/Nimbus.entitlements
for l in $APP/Contents/MacOS/*.dylib(N) $APP/Contents/Frameworks/*(N); do codesign --force -s - -o runtime $l; done
codesign --force -s - -o runtime --entitlements $WORK/Nimbus.entitlements $APP
codesign --verify --deep --strict $APP

# Comprobaciones: si algo falla, no hay DMG.
[[ "$(lipo -archs $APP/Contents/MacOS/Bob-0)" == *x86_64* && "$(lipo -archs $APP/Contents/MacOS/Bob-0)" == *arm64* ]] || fail "La app no es universal."
SIGN=$(codesign -dvv $APP 2>&1)
[[ "$SIGN" == *"Signature=adhoc"* && "$SIGN" == *"TeamIdentifier=not set"* ]] || fail "La firma no es local."
for f in GoogleSansFlex-Rounded.ttf OFL.txt LICENCIAS-cielo.md CONECTAR-GOOGLE.md; do [[ -s $APP/Contents/Resources/$f ]] || fail "Falta $f en la app."; done

cp -X LICENSE $STAGE/LICENCIA.txt
# La marca del principio es para que el acento se lea bien al abrirlo.
printf '\xef\xbb\xbf' > $STAGE/LÉEME.txt
cat >> $STAGE/LÉEME.txt <<TXT
Bob-0 $VERSION

Necesitas macOS 15 o posterior. Sirve para chip Apple y para Intel.
En un Mac con Intel de verdad no se ha probado.

INSTALAR
1. Arrastra Bob-0 a la carpeta Applications (Aplicaciones).
2. Expulsa este disco.
3. Abre Bob-0 desde Aplicaciones.

PRIMERA APERTURA
La app no está notarizada por Apple, así que macOS la bloquea la primera vez.
1. Abre Bob-0.
2. Cierra el aviso sin moverla a la Papelera.
3. Ve a Ajustes del Sistema > Privacidad y seguridad y baja hasta Seguridad.
4. Pulsa «Abrir igualmente», confirma en el aviso que vuelve a salir
   y escribe la contraseña de tu Mac.
Si no ves el botón, intenta abrir Bob-0 otra vez: solo aparece durante una hora,
más o menos.

PARA EMPEZAR
Puedes pulsar «Ver con un ejemplo» sin conectar nada.
Para usar tus cuentas necesitas las credenciales de un proyecto de Google tuyo.
Es el paso más largo. La guía está dentro de la app.

QUÉ NO LLEVA ESTA DESCARGA
No lleva los widgets. macOS solo los permite en una app firmada con un equipo de Apple.
Si compilas el código con tu certificado gratuito «Apple Development», los tienes.
Tampoco lleva la app de iPad: se compila desde el código (docs/IPAD.md).

AL CAMBIAR DE VERSIÓN
macOS puede pedirte la contraseña del llavero para que la versión nueva
lea lo que guardó la anterior.

CÓDIGO
https://github.com/YAGOHEHE/bob-0

LICENCIAS
Bob-0: PolyForm Noncommercial 1.0.0. Uso libre, pero no comercial (LICENCIA.txt).
Letra: Google Sans Flex (OFL 1.1).
Fotos: Poly Haven (CC0). Tiempo y lugares: Open-Meteo y GeoNames (CC BY 4.0).
TXT

# Los atributos extendidos también viajan en el DMG.
xattr -cr $STAGE

# Nada de quien compila: ni su carpeta, ni su usuario, ni correos que no sean de ejemplo.
# El usuario, con mayúsculas o sin ellas y también pegado a «_»; la carpeta y el usuario, además, en UTF-16.
ME=${USER:-$(id -un)}
FOUND=$({
  grep -rlaF -e "$HOME" -e "$PWD" $STAGE
  grep -rlaiE "(^|[^[:alnum:]])${ME//./\\.}([^[:alnum:]]|\$)" $STAGE
  find $STAGE -type f -exec perl -MEncode -0777 -ne 'BEGIN { @t = (encode("UTF-16LE", $ENV{HOME}), encode("UTF-16LE", lc $ARGV[0])); shift } print "$ARGV\n" if index($_, $t[0]) >= 0 || index(lc, $t[1]) >= 0' "$ME" {} +
} || true)
[[ -z "$FOUND" ]] || fail "Hay rutas o el nombre de usuario de quien compila en:
$FOUND"
MAILS=$(grep -rhaoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' $STAGE | grep -vE '@([A-Za-z0-9-]+\.)*example(\.(com|edu|org|net))?$' | sort -u || true)
[[ -z "$MAILS" ]] || fail "Hay correos que no son de ejemplo:
$MAILS"

ln -s /Applications $STAGE/Applications
# ULMO (lo abre macOS 15) solo si ahorra al menos un 15 %; si no, UDZO, que abre cualquiera.
for format in UDZO ULMO; do hdiutil create -quiet -volname Bob-0 -fs HFS+ -format $format -srcfolder $STAGE $WORK/$format.dmg; done
if (( $(stat -f %z $WORK/ULMO.dmg) * 100 <= $(stat -f %z $WORK/UDZO.dmg) * 85 )); then BEST=ULMO; else BEST=UDZO; fi
mv $WORK/$BEST.dmg $DMG
echo "Listo: $PWD/$DMG ($BEST, $(du -h $DMG | cut -f1 | tr -d ' '))"
echo "SHA-256:"
(cd build && shasum -a 256 ${DMG:t})
