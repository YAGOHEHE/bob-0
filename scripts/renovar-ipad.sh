#!/bin/zsh
# Renueva Bob-0 en el iPad: permiso nuevo de 7 días e instalación encima, sin borrar nada. Vale por cable o por wifi.
# Antes, una vez: scripts/prepara-ipad.sh
#   renovar-ipad.sh                  renueva ahora (el botón «Renovar Bob-0»)
#   renovar-ipad.sh --si-toca        solo si quedan 3 días o menos (launchd, cada hora)
#   renovar-ipad.sh --mira           no cambia nada: dice las horas que quedan y si el iPad está a mano
#   renovar-ipad.sh --instala [repo] instala una versión nueva y, si entra, es la que se renovará desde entonces
#   renovar-ipad.sh --copia [repo]   solo guarda la copia fija, sin tocar el iPad (lo usa prepara-ipad.sh)
# Siempre compila la copia fija guardada con los datos, nunca el repositorio en el que se esté trabajando.
# Sale con 0 si ha hecho lo pedido; con --si-toca, también si no tocaba o no se podía todavía.
set -uo pipefail
zmodload zsh/system zsh/zselect zsh/datetime
umask 077
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"   # launchd trae un PATH corto y ahí no está xcodegen
# Aquí, y no en el repositorio, van el identificador del iPad, el equipo, la fecha de la última vez y la copia.
DATOS=${BOB0_DATOS:-$HOME/Library/Application Support/Bob-0 iPad}
PERFILES=${BOB0_PERFILES:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}
MODO=${1:-}; REPO=${2:-${0:A:h:h}}
case $MODO in
  ''|--si-toca|--mira|--instala|--copia) ;;
  *) print -u2 "Uso: renovar-ipad.sh [--si-toca | --mira | --instala [repo] | --copia [repo]]"; exit 2 ;;
esac

# Ninguna orden puede dejar esto colgado: pasado su tiempo, se corta. Va detrás para atender enseguida una señal, y
# se cuentan vueltas y no la hora para que dormir el Mac a mitad no gaste el tiempo.
HIJO=; TOPE=${BOB0_LIMITE:-7200}   # las pruebas lo bajan
hasta() {  # segundos, orden...
  local vueltas=$(( ($1 < TOPE ? $1 : TOPE) * 5 )) r; shift
  "$@" & HIJO=$!
  while kill -0 $HIJO 2>/dev/null; do
    (( vueltas-- > 0 )) || { corta; return 124 }
    zselect -t 20
  done
  wait $HIJO; r=$?; HIJO=; return $r
}
corta() {
  [[ -n $HIJO ]] || return 0
  kill $HIJO 2>/dev/null
  repeat 25; do kill -0 $HIJO 2>/dev/null || break; zselect -t 20; done
  kill -KILL $HIJO 2>/dev/null; HIJO=
}
di() { print -r -- "$(date '+%d/%m %H:%M') $1" | tee -a "$DATOS/registro.txt" }
notifica() { hasta 20 osascript -e 'on run a' -e 'display notification (item 1 of a) with title "Bob-0 en el iPad"' -e 'end run' "$1" >/dev/null 2>&1 }
avisa() { di "$1"; notifica "$1" }
# Un fallo: a mano se dice siempre; lo que se repite solo cada hora, una vez al día.
falla() {  # clave, frase
  local marca="$1 $(date +%F)"
  if [[ $MODO == --si-toca ]] && grep -qxF "$marca" "$DATOS/avisado" 2>/dev/null; then di "$2"; return; fi
  print -r -- "$marca" >>"$DATOS/avisado"; avisa "$2"
}
# Lo que ha dicho Xcode, sin nombres, equipo, cuenta ni identificadores: se puede enseñar para pedir ayuda.
guarda_fallo() {
  tail -n 400 "$1" | LC_ALL=C sed -E -e "s/$EQUIPO/(equipo)/g" -e "s|$HOME|~|g" -e 's/[[:alnum:]._%+-]+@[[:alnum:]._-]+/(cuenta)/g' \
    -e 's/((Apple|iPhone) (Development|Distribution|Developer): )[^("]*/\1/g' \
    -e 's/([Dd]evice |teams?, including )("[^"]*"|“[^”]*”)/\1"(nombre)"/g' \
    -e 's/\([A-Z0-9]{10}\)/(certificado)/g' -e 's/[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}/(id)/g' \
    -e 's/[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}/(id)/g' >"$DATOS/ultimo-fallo.txt"
}
caduca_de() { security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null }   # 2026-12-31T15:04:40Z
# La app y sus widgets llevan cada uno su permiso: manda el que caduque antes, y uno sin fecha no vale.
fecha_de() { local m; for m in "$1/embedded.mobileprovision" "$1"/PlugIns/*.appex/embedded.mobileprovision(N); do print -r -- "$(caduca_de "$m")"; done | sort | head -1 }
segundos() { date -juf '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null || echo 0 }
faltan() { echo $(( $(segundos "$(cat "$DATOS/caduca" 2>/dev/null)") - EPOCHSECONDS )) }      # segundos; negativo si no se sabe
es_nueva() { (( $(segundos "$1") - EPOCHSECONDS > 6 * 86400 )) }
a_mano() {
  [[ -n $IPAD ]] || return 1
  hasta 40 xcrun devicectl device info lockState --device "$IPAD" -t 25 -j "$TMP/estado.json" >/dev/null 2>&1
  [[ $(plutil -extract info.outcome raw "$TMP/estado.json" 2>/dev/null) == success ]]
}
# La versión confirmada del repositorio (lo que está a medias no entra). Sin git, la carpeta sin lo compilado.
copia() {  # repositorio, destino
  [[ -f $1/project.yml ]] || return 1
  rm -rf "$2"; mkdir -p "$2" || return 1
  # Con los permisos de siempre: lo que se compila acaba dentro de la app.
  if [[ $(git -C "$1" rev-parse --show-toplevel 2>/dev/null) == ${1:A} ]]; then
    git -C "$1" archive HEAD | (umask 022; tar -x -C "$2")
  else
    (umask 022; rsync -a --exclude=.git --exclude=build --exclude=.build --exclude='*.xcodeproj' "$1/" "$2/")
  fi
}
# La copia nueva pasa a ser la buena, y con ella el script que llaman launchd y la app. Si algo falla, queda la de antes.
asienta() {
  rm -rf "$DATOS/version.vieja" "$DATOS/lista"
  [[ ! -e $DATOS/version ]] || mv "$DATOS/version" "$DATOS/version.vieja" || return 1
  mv "$DATOS/version.nueva" "$DATOS/version" || { mv "$DATOS/version.vieja" "$DATOS/version"; return 1 }
  rm -rf "$DATOS/version.vieja"
  if [[ -f $DATOS/version/scripts/renovar-ipad.sh ]]; then
    cp "$DATOS/version/scripts/renovar-ipad.sh" "$DATOS/renovar-ipad.sh.nuevo" && mv -f "$DATOS/renovar-ipad.sh.nuevo" "$DATOS/renovar-ipad.sh"
  fi
}
en_fuente() { cd "$FUENTE" && umask 022 && exec nice "$@" }

[[ $MODO == --si-toca ]] && (( $(faltan) > 3 * 86400 )) && exit 0
TMP=$(mktemp -d) || exit 1; HECHO=0; COMPILANDO=0; A_MEDIAS=
# Pase lo que pase: se corta lo que esté en marcha y, si no se ha renovado, los permisos apartados vuelven a su sitio.
limpia() {
  corta
  local antes=("$TMP"/antes/*.mobileprovision(N))
  (( HECHO || ! $#antes )) || mv -n $antes "$PERFILES/"
  [[ -z $A_MEDIAS ]] || rm -rf "$A_MEDIAS"             # la copia nueva que no ha llegado a entrar
  (( ! COMPILANDO )) || rm -rf "$DATOS/compilado"      # sus registros llevan el equipo
  rm -rf "$TMP"
}
trap limpia EXIT; trap 'exit 130' INT TERM HUP
IPAD=$(cat "$DATOS/ipad" 2>/dev/null); EQUIPO=$(cat "$DATOS/equipo" 2>/dev/null)

if [[ $MODO == --mira ]]; then
  s=$(faltan)
  if [[ ! -s $DATOS/caduca ]]; then print "No sé cuándo caduca: todavía no he renovado ninguna vez."
  elif (( s > 0 )); then print "Bob-0 caduca en $(( s / 3600 )) horas."
  else print "Bob-0 ha caducado."; fi
  if a_mano; then print "El iPad está a mano."; else print "El iPad no está a mano."; fi
  exit 0
fi

mkdir -p "$DATOS" && chmod 700 "$DATOS" || exit 1
# Un cerrojo del sistema: se suelta solo aunque el proceso muera.
: >>"$DATOS/cerrojo"
if ! zsystem flock -t 0 -f CERROJO "$DATOS/cerrojo" 2>/dev/null; then
  [[ $MODO == --si-toca ]] && exit 0
  avisa "Ya se está renovando Bob-0. Espera a que termine."; exit 1
fi
[[ -f $DATOS/registro.txt ]] && (( $(wc -l <"$DATOS/registro.txt") > 600 )) && { tail -n 300 "$DATOS/registro.txt" >"$TMP/registro" && cp "$TMP/registro" "$DATOS/registro.txt" }

if [[ $MODO == --copia ]]; then
  A_MEDIAS="$DATOS/version.nueva"
  copia "$REPO" "$A_MEDIAS" && asienta || { print -u2 "No he podido copiar el proyecto de Bob-0."; exit 1 }
  exit 0
fi

# Mientras se esperaba, otra vuelta puede haber renovado.
S=$(faltan)
[[ $MODO == --si-toca ]] && (( S > 3 * 86400 )) && exit 0
# Con más de un día por delante, lo que se arregla solo (enchufar, acercar el iPad) no merece aviso.
con_margen() { [[ $MODO == --si-toca ]] && (( S > 86400 )) }
no_se_puede() { [[ $MODO == --si-toca ]]; exit }     # solo es un error si alguien lo ha pedido

# Si Xcode no ha podido, repetirlo cada hora no lo arregla: se espera 6 horas, o 2 si queda menos de un día.
FALLO=$(cat "$DATOS/xcode-fallo" 2>/dev/null)
if [[ $MODO == --si-toca && $FALLO == <-> ]]; then
  con_margen && espera=21600 || espera=7200
  (( EPOCHSECONDS >= FALLO && EPOCHSECONDS - FALLO < espera - 300 )) && exit 0
fi

BATERIA=$(pmset -g batt)
if [[ $BATERIA == *"Battery Power"* ]]; then
  CARGA=$(print -r -- "$BATERIA" | grep -oE '[0-9]+%' | head -1)
  if [[ -n $CARGA ]] && (( ${CARGA%\%} < 25 )); then
    con_margen || falla bateria "Enchufa el Mac para renovar Bob-0 en el iPad."
    no_se_puede
  fi
fi

[[ -n $IPAD && -n $EQUIPO ]] || { falla preparar "Falta preparar la renovación: ejecuta scripts/prepara-ipad.sh."; exit 1 }
if ! a_mano; then
  con_margen || falla ipad "No encuentro el iPad. Ponlo en la misma wifi o conéctalo por cable."
  no_se_puede
fi

if [[ $MODO == --instala ]]; then
  FUENTE="$DATOS/version.nueva"; A_MEDIAS=$FUENTE
  copia "$REPO" "$FUENTE" || { falla copia "No encuentro el proyecto de Bob-0 que hay que instalar."; exit 1 }
  [[ -z $(git -C "$REPO" status --porcelain 2>/dev/null) ]] || print "Ojo: se instala la última versión confirmada; tus cambios sin confirmar no van."
else
  FUENTE="$DATOS/version"
  [[ -f $FUENTE/project.yml ]] || { falla copia "Falta la copia de Bob-0: ejecuta scripts/prepara-ipad.sh."; exit 1 }
fi

# Lo compilado que el iPad no aceptó la vez anterior sirve mientras su permiso siga siendo nuevo.
HECHAS=("$DATOS"/lista/*.app(N)); NUEVA=${HECHAS[1]:-}; FECHA=
[[ $MODO == --instala || -z $NUEVA ]] || FECHA=$(fecha_de "$NUEVA")
if ! es_nueva "$FECHA"; then
  # El identificador lo manda el proyecto: cada cual puede haberlo cambiado por el suyo.
  APP=$(awk '/^  BobPad:/{dentro=1} dentro && $1=="PRODUCT_BUNDLE_IDENTIFIER:"{print $2; exit}' "$FUENTE/project.yml")
  APP=${APP:-io.github.yagohehe.bob0}
  no_compila() { print -r -- $EPOCHSECONDS >"$DATOS/xcode-fallo"; falla "$1" "$2"; exit 1 }
  COMPILANDO=1; rm -rf "$DATOS/compilado"
  hasta 300 en_fuente xcodegen generate --quiet >"$TMP/xcodegen.txt" 2>&1 ||
    { guarda_fallo "$TMP/xcodegen.txt"; no_compila xcodegen "No he podido preparar el proyecto. Comprueba que XcodeGen sigue instalado." }

  # Con el permiso de antes guardado, Xcode lo reutiliza con su fecha vieja: se aparta para que pida otro.
  mkdir "$TMP/antes"
  for p in "$PERFILES"/*.mobileprovision(N); do
    quien=$(security cms -D -i "$p" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null)
    [[ ${quien#*.} == $APP || ${quien#*.} == $APP.widgets ]] && mv "$p" "$TMP/antes/"
  done

  hasta 7200 en_fuente xcodebuild -project Nimbus.xcodeproj -scheme BobPad -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath "$DATOS/compilado" -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    DEVELOPMENT_TEAM="$EQUIPO" build -quiet >"$TMP/xcode.txt" 2>&1; r=$?
  if (( r )); then
    guarda_fallo "$TMP/xcode.txt"
    (( r == 124 )) && no_compila xcode "No he podido renovar: Xcode lleva dos horas sin terminar. Ábrelo y mira si pide algo."
    no_compila xcode "No he podido renovar. Abre Xcode y mira si tu cuenta sigue dentro."
  fi

  HECHAS=("$DATOS"/compilado/Build/Products/Release-iphoneos/*.app(N))
  (( $#HECHAS == 1 )) || no_compila xcode "No he podido renovar: la compilación no ha dejado la app."
  NUEVA=$HECHAS[1]; FECHA=$(fecha_de "$NUEVA")
  es_nueva "$FECHA" || no_compila fecha "Apple ha dado un permiso con la fecha vieja. No he cambiado nada en el iPad."
  rm -f "$DATOS/xcode-fallo"
fi

# Encima de la que hay: nunca se borra la app, que se llevaría los datos y los widgets puestos.
hasta 330 xcrun devicectl device install app --device "$IPAD" "$NUEVA" -t 300 -j "$TMP/instala.json" >/dev/null 2>&1
if [[ $(plutil -extract info.outcome raw "$TMP/instala.json" 2>/dev/null) != success ]]; then
  # Queda guardada para probar otra vez sin compilar. La de una versión nueva no: aún no es la que se renueva.
  if (( COMPILANDO )) && [[ $MODO != --instala ]]; then
    rm -rf "$DATOS/lista"; mkdir "$DATOS/lista" && mv "$NUEVA" "$DATOS/lista/"
  elif [[ -z $MODO ]]; then rm -rf "$DATOS/lista"; fi     # ni pidiéndolo a mano: la próxima, desde cero
  falla instala "El iPad no ha aceptado la instalación. Desbloquéalo y prueba otra vez."; exit 1
fi
HECHO=1
print -r -- "$FECHA" >"$DATOS/caduca"
[[ $MODO == --instala ]] && { asienta || falla copia "Instalado, pero no he podido guardar la copia de esta versión." }
rm -rf "$DATOS/lista"; rm -f "$DATOS/ultimo-fallo.txt" "$DATOS/xcode-fallo"
avisa "Renovado. Vale hasta el $(LC_ALL=es_ES.UTF-8 date -r $(segundos "$FECHA") '+%-d de %B a las %H:%M')."
