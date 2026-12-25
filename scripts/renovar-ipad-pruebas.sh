#!/bin/zsh
# Las decisiones de renovar-ipad.sh y prepara-ipad.sh con órdenes de mentira delante en el PATH: no compila nada,
# no toca el iPad, launchd ni los permisos de verdad. Uso: scripts/renovar-ipad-pruebas.sh
set -u
aqui=${0:A:h}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p $T/bin $T/repo/scripts $T/perfiles
export HOME=$T/casa BOB0_DATOS="$T/casa/Bob datos" BOB0_PERFILES=$T/perfiles BOB0_APPS=$T/apps BOB0_AGENTES=$T/agentes PRUEBA=$T
export PATH=$T/bin:$PATH
mkdir -p $HOME
EQUIPO_FALSO=ABCDE12345; IPAD_FALSO=00000000-1111-2222-3333-444444444444

falso() { print -r -- "#!/bin/zsh" > $T/bin/$1; cat >> $T/bin/$1; chmod +x $T/bin/$1 }
falso pmset <<'F'
print "Now drawing from '${CORRIENTE:-AC Power}'"; print " -InternalBattery-0 ${CARGA:-80}%;"
F
falso osascript <<'F'
print -r -- "${@[-1]}" >> $PRUEBA/avisos
F
falso security <<'F'
case $1 in
  cms) cat "${@[-1]}" ;;
  find-identity) print '  1) AAAA "Apple Development: ejemplo"' ;;
  find-certificate) print 'SHA-1 hash: AAAA'; print -- '-----BEGIN CERTIFICATE-----'; print -- '-----END CERTIFICATE-----' ;;
esac
F
falso openssl <<'F'
cat >/dev/null; print "    OU=ABCDE12345"
F
falso xcodegen <<'F'
exit 0
F
falso launchctl <<'F'
print -r -- "$*" >> $PRUEBA/launchctl
F
# permiso <archivo> <horas> <identificador>
falso permiso <<'F'
cat > $1 <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>ExpirationDate</key><date>$(date -u -v+$2H +%Y-%m-%dT%H:%M:%SZ)</date>
<key>Entitlements</key><dict><key>application-identifier</key><string>ABCDE12345.$3</string></dict></dict></plist>
P
F
falso xcodebuild <<'F'
print -r -- "$PWD" >> $PRUEBA/compilado
[[ -n ${ESPERA:-} ]] && { : > $PRUEBA/compilando; exec sleep $ESPERA }
[[ -n ${TARDA:-} ]] && { : > $PRUEBA/compilando; sleep $TARDA }
if [[ ${COMPILA:-bien} == mal ]]; then
  print "error: No profiles for team \"ABCDE12345\". Apple Development: persona@example.com (ZZZZZ99999) 00008103-0011223344556677"
  print 'error: Apple Development: Nombre Inventado (ZZZZZ99999). Device "Tableta de Nombre" is not in the team, including "Nombre".'
  exit 65
fi
d=${@[$@[(i)-derivedDataPath]+1]}/Build/Products/Release-iphoneos/Bob-0.app
mkdir -p $d/PlugIns/W.appex
permiso $d/embedded.mobileprovision ${HORAS:-168} io.github.yagohehe.bob0
permiso $d/PlugIns/W.appex/embedded.mobileprovision $(( ${HORAS:-168} - 1 )) io.github.yagohehe.bob0.widgets
F
falso xcrun <<'F'
print -r -- "$*" >> $PRUEBA/xcrun
[[ -n ${CUELGA:-} && "$*" == *"$CUELGA"* ]] && exec sleep 60
j=${@[$@[(i)-j]+1]}
case "$*" in
  *"list devices"*)
    d='{"identifier":"00000000-1111-2222-3333-444444444444","hardwareProperties":{"deviceType":"iPad"},"deviceProperties":{"name":"Tableta A"}}'
    [[ -n ${DOS:-} ]] && d="$d,${d//Tableta A/Tableta B}"
    print -r -- "{\"result\":{\"devices\":[{\"identifier\":\"x\",\"hardwareProperties\":{\"deviceType\":\"iPhone\"},\"deviceProperties\":{\"name\":\"Fono\"}},$d]}}" > $j ;;
  *lockState*) [[ ${IPAD:-bien} == bien ]] && print '{"info":{"outcome":"success"}}' > $j || exit 1 ;;
  *"install app"*) [[ ${INSTALA:-bien} == bien ]] && print '{"info":{"outcome":"success"}}' > $j || exit 1 ;;
esac
F

# Un repositorio de mentira con los dos scripts de verdad.
cp $aqui/renovar-ipad.sh $aqui/prepara-ipad.sh $T/repo/scripts/
print 'targets:\n  BobPad:\n    settings:\n      base:\n        PRODUCT_BUNDLE_IDENTIFIER: io.github.yagohehe.bob0' > $T/repo/project.yml
print uno > $T/repo/version.txt
git -C $T/repo init -q; git -C $T/repo add .
g() { git -C $T/repo -c user.name=p -c user.email=p@example.com commit -qam "$1" }
g uno

MAL=0; CASO=
caso() { CASO=$1; rm -rf $T/avisos $T/compilado $T/xcrun $T/compilando "$BOB0_DATOS"/{avisado,xcode-fallo,lista} }
hace() { print -r -- $(( $(date +%s) - $1 * 3600 )) > "$BOB0_DATOS/xcode-fallo" }
es() { if eval "$1"; then :; else print "FALLA  $CASO: $1"; MAL=1; [[ -n ${VER:-} ]] && tail -n 5 $T/salida $T/avisos; fi }
R() { /bin/zsh "$BOB0_DATOS/renovar-ipad.sh" "$@" > $T/salida 2>&1 }
P() { /bin/zsh $T/repo/scripts/prepara-ipad.sh "$@" > $T/salida 2>&1 }
avisos() { [[ -f $T/avisos ]] && wc -l < $T/avisos | tr -d ' ' || echo 0 }
veces() { [[ -f $T/xcrun ]] && grep -c -- "$1" $T/xcrun; [[ -f $T/xcrun ]] || echo 0 }
compilas() { [[ -f $T/compilado ]] && wc -l < $T/compilado | tr -d ' ' || echo 0 }
quedan() { date -u -v+$1H +%Y-%m-%dT%H:%M:%SZ > "$BOB0_DATOS/caduca" }
perfiles() { rm -f $T/perfiles/*(N); permiso $T/perfiles/a.mobileprovision 20 io.github.yagohehe.bob0
  permiso $T/perfiles/w.mobileprovision 20 io.github.yagohehe.bob0.widgets; permiso $T/perfiles/otra.mobileprovision 20 com.example.otra }
export PATH

caso "mira sin preparar"
/bin/zsh $aqui/renovar-ipad.sh --mira > $T/salida
es '[[ $(<$T/salida) == *"No sé cuándo"* && ! -e $BOB0_DATOS ]]'

caso "preparar con dos iPad pide cuál"
DOS=1 P; es '(( $? )) && grep -q "Tableta A, Tableta B" $T/salida && [[ ! -e $BOB0_DATOS/ipad ]]'
DOS=1 P --ipad "Tableta B"; es '(( ! $? )) && [[ -s $BOB0_DATOS/ipad ]]'

caso "preparar"
rm -rf "$BOB0_DATOS"; P
es '(( ! $? ))'
es '[[ $(<$BOB0_DATOS/ipad) == $IPAD_FALSO && $(<$BOB0_DATOS/equipo) == $EQUIPO_FALSO ]]'
es '[[ $(stat -f %Lp "$BOB0_DATOS/ipad" "$BOB0_DATOS/equipo" "$BOB0_DATOS" | tr "\n" " ") == "600 600 700 " ]]'
es '! grep -qE "$EQUIPO_FALSO|$IPAD_FALSO" $T/salida'
es '[[ -d "$BOB0_APPS/Renovar Bob-0.app" && -f $BOB0_DATOS/version/project.yml && -x $BOB0_DATOS/version/scripts/renovar-ipad.sh ]]'
es 'plutil -lint -s "$BOB0_DATOS/io.github.yagohehe.bob0.renovar.plist"'
es '[[ $(osadecompile "$BOB0_APPS/Renovar Bob-0.app") == *"quoted form of \"$BOB0_DATOS/renovar-ipad.sh\""* ]]'
es '[[ ! -e $BOB0_AGENTES && ! -e $T/launchctl ]]'
es '[[ -z $(git -C $T/repo status --porcelain) ]]'
caso "preparar con un nombre que no existe"
P --ipad "Tableta Z"; es '(( $? )) && [[ $(<$T/salida) == "No encuentro un iPad con ese nombre. "* ]]'

caso "preparar y devicectl no contesta"
t=$SECONDS; CUELGA="list devices" BOB0_LIMITE=1 P --ipad "Tableta A"
es '(( $? && SECONDS - t < 20 )) && [[ $(<$T/salida) == "No he podido preguntar"* && $(<$BOB0_DATOS/ipad) == $IPAD_FALSO ]]'

caso "activar"
P --activa; es '[[ -f $BOB0_AGENTES/io.github.yagohehe.bob0.renovar.plist ]] && grep -q "^bootstrap " $T/launchctl'

caso "faltan más de 3 días"
perfiles; quedan 100; R --si-toca
es '[[ ! -e $T/compilado && ! -e $T/xcrun && $(avisos) == 0 ]]'

caso "batería baja"
quedan 50; CORRIENTE="Battery Power" CARGA=10 R --si-toca
es '[[ ! -e $T/compilado && $(avisos) == 0 ]]'
quedan 10; CORRIENTE="Battery Power" CARGA=10 R --si-toca; CORRIENTE="Battery Power" CARGA=10 R --si-toca
es '[[ ! -e $T/compilado && $(avisos) == 1 ]]'
quedan 50; CORRIENTE="Battery Power" CARGA=40 R --si-toca
es '[[ -e $T/compilado ]]'
rm -f $T/compilado; quedan 50; CARGA=10 R --si-toca
es '[[ -e $T/compilado ]]'

caso "el iPad no está"
perfiles; quedan 50; IPAD=no R --si-toca
es '[[ ! -e $T/compilado && $(avisos) == 0 && -f $T/perfiles/a.mobileprovision ]]'
quedan 10; IPAD=no R --si-toca; IPAD=no R --si-toca
es '(( ! $? ))'
es '[[ $(avisos) == 1 ]]'
IPAD=no R; es '(( $? ))'
es '[[ $(avisos) == 2 ]]'
IPAD=no R --instala $T/repo; es '(( $? ))'

caso "renueva"
perfiles; quedan 50; antes=$(<"$BOB0_DATOS/caduca"); R --si-toca
es '[[ $(veces "install app") == 1 && $(veces uninstall) == 0 && $(avisos) == 1 ]]'
es '[[ $(<$BOB0_DATOS/caduca) > $antes && $(<$T/avisos) == "Renovado. Vale hasta el "* ]]'
es '[[ $(<$T/compilado) == */version ]]'
es '[[ ! -e $T/perfiles/a.mobileprovision && -f $T/perfiles/otra.mobileprovision && ! -e $BOB0_DATOS/compilado ]]'
es '! grep -qE "$EQUIPO_FALSO|$IPAD_FALSO" $T/salida "$BOB0_DATOS/registro.txt" $T/avisos'
rm -f $T/compilado; R --si-toca
es '[[ ! -e $T/compilado ]]'

caso "falla al compilar: un aviso al día y los permisos vuelven"
perfiles; quedan 50; antes=$(<"$BOB0_DATOS/caduca"); COMPILA=mal R --si-toca; hace 7; COMPILA=mal R --si-toca
es '[[ $(compilas) == 2 && $(avisos) == 1 && $(veces "install app") == 0 && -f $T/perfiles/a.mobileprovision && -f $T/perfiles/w.mobileprovision ]]'
es '[[ $(<$BOB0_DATOS/caduca) == $antes && -f $BOB0_DATOS/ultimo-fallo.txt && ! -e $BOB0_DATOS/compilado ]]'
es '! grep -qE "$EQUIPO_FALSO|persona@|Nombre|ZZZZZ99999|0011223344556677" "$BOB0_DATOS/ultimo-fallo.txt"'
es 'grep -q "No profiles for team" "$BOB0_DATOS/ultimo-fallo.txt"'
COMPILA=mal R
es '[[ $(avisos) == 2 ]]'
print -r -- "xcode 2000-01-01" > "$BOB0_DATOS/avisado"; hace 7; COMPILA=mal R --si-toca
es '[[ $(avisos) == 3 ]]'

caso "si Xcode no puede, no lo repite cada hora"
quedan 50; for i in 1 2 3; do COMPILA=mal R --si-toca; done
es '[[ $(compilas) == 1 ]]'
hace 4; R --si-toca; es '[[ $(compilas) == 1 ]]'
quedan 20; COMPILA=mal R --si-toca; es '[[ $(compilas) == 2 ]]'
R; es '(( ! $? )) && [[ $(compilas) == 3 && ! -e $BOB0_DATOS/xcode-fallo && ! -e $BOB0_DATOS/ultimo-fallo.txt ]]'

caso "fecha vieja"
perfiles; quedan 50; HORAS=50 R --si-toca
es '[[ $(veces "install app") == 0 && -f $T/perfiles/a.mobileprovision ]] && grep -q "fecha vieja" $T/avisos'

caso "el iPad no acepta"
perfiles; quedan 50; antes=$(<"$BOB0_DATOS/caduca"); INSTALA=mal R --si-toca
es '[[ $(<$BOB0_DATOS/caduca) == $antes && -f $T/perfiles/a.mobileprovision ]] && grep -q "no ha aceptado" $T/avisos'

caso "si no acepta, lo compilado sirve para la siguiente"
perfiles; quedan 50; for i in 1 2 3; do INSTALA=mal R --si-toca; done
es '[[ $(compilas) == 1 && $(veces "install app") == 3 && $(avisos) == 1 && -d $BOB0_DATOS/lista/Bob-0.app ]]'
R --si-toca; es '[[ $(compilas) == 1 && $(<$BOB0_DATOS/caduca) > $antes && ! -e $BOB0_DATOS/lista ]]'
quedan 50; INSTALA=mal R --si-toca; permiso $BOB0_DATOS/lista/Bob-0.app/embedded.mobileprovision 130 io.github.yagohehe.bob0
R --si-toca; es '[[ $(compilas) == 3 && ! -e $BOB0_DATOS/lista ]]'
quedan 50; INSTALA=mal R; INSTALA=mal R; es '[[ $(compilas) == 4 && ! -e $BOB0_DATOS/lista ]]'

caso "una orden que no contesta se corta"
quedan 50; t=$SECONDS; CUELGA=lockState BOB0_LIMITE=5 R --mira
es '(( SECONDS - t < 20 )) && [[ $(<$T/salida) == *"no está a mano."* ]]'
CUELGA="install app" BOB0_LIMITE=5 R --si-toca; es '(( SECONDS - t < 40 )) && [[ -d $BOB0_DATOS/lista/Bob-0.app ]]'
rm -rf "$BOB0_DATOS/lista"; perfiles; ESPERA=60.0731 BOB0_LIMITE=5 R --si-toca
es '(( SECONDS - t < 60 )) && grep -q "dos horas" $T/avisos && [[ -f $T/perfiles/a.mobileprovision ]]'

caso "dos a la vez"
perfiles; quedan 50; TARDA=3 /bin/zsh "$BOB0_DATOS/renovar-ipad.sh" --si-toca >/dev/null 2>&1 &
for i in {1..100}; do [[ -e $T/compilando ]] && break; sleep 0.1; done
R --si-toca; es '[[ $(avisos) == 0 ]]'
R; es 'grep -q "Ya se está renovando" $T/avisos'
R --copia $T/repo; es '(( $? ))'
wait
es '[[ $(wc -l < $T/compilado | tr -d " ") == 1 && $(veces "install app") == 1 ]]'

caso "cortado a medias: los permisos vuelven"
perfiles; quedan 50; ESPERA=60.0731 /bin/zsh "$BOB0_DATOS/renovar-ipad.sh" >/dev/null 2>&1 &
p=$!; for i in {1..100}; do [[ -e $T/compilando ]] && break; sleep 0.1; done
t=$SECONDS; kill -TERM $p; wait $p
es '(( SECONDS - t < 10 )) && [[ ! -e $BOB0_DATOS/compilado ]] && ! pgrep -f "sleep 60.0731" >/dev/null'
es '[[ -f $T/perfiles/a.mobileprovision && -f $T/perfiles/w.mobileprovision && $(veces "install app") == 0 ]]'

caso "mira no cambia nada"
quedan 143; antes=$(ls -lTR "$BOB0_DATOS" $T/perfiles); R --mira
es '[[ $(<$T/salida) == *"caduca en 14"[23]" horas"*"El iPad está a mano."* ]]'
es '[[ $(ls -lTR "$BOB0_DATOS" $T/perfiles) == $antes && ! -e $T/compilado && $(avisos) == 0 ]]'

caso "a medias no entra"
print a-medias > $T/repo/version.txt; quedan 50; R
es '[[ $(<$BOB0_DATOS/version/version.txt) == uno ]]'
g dos; quedan 50; R
es '[[ $(<$BOB0_DATOS/version/version.txt) == uno ]]'

caso "instalar una versión nueva"
COMPILA=mal R --instala $T/repo
es '[[ $(<$BOB0_DATOS/version/version.txt) == uno && ! -e $BOB0_DATOS/version.nueva ]]'
INSTALA=mal R --instala $T/repo
es '[[ $(<$BOB0_DATOS/version/version.txt) == uno ]]'
quedan 160; R --instala $T/repo
es '[[ $(<$BOB0_DATOS/version/version.txt) == a-medias && ! -e $BOB0_DATOS/version.nueva && $(veces "install app") == 2 ]]'

caso "instalar otra versión no aprovecha lo compilado de la de antes"
quedan 50; INSTALA=mal R --si-toca; print tres > $T/repo/version.txt; g tres; INSTALA=mal R --instala $T/repo
es '[[ $(compilas) == 2 && -d $BOB0_DATOS/lista && $(<$BOB0_DATOS/version/version.txt) == a-medias ]]'
R --instala $T/repo; es '[[ $(compilas) == 3 && ! -e $BOB0_DATOS/lista && $(<$BOB0_DATOS/version/version.txt) == tres ]]'

caso "volver a preparar no cambia la versión que tiene el iPad"
print cuatro > $T/repo/version.txt; g cuatro; P
es '(( ! $? )) && [[ $(<$BOB0_DATOS/version/version.txt) == tres && -s $BOB0_DATOS/caduca ]]'
print -r -- otro > "$BOB0_DATOS/ipad"; P --ipad "Tableta A"
es '[[ $(<$BOB0_DATOS/version/version.txt) == cuatro && ! -e $BOB0_DATOS/caduca ]]'

(( MAL )) && { print "Hay fallos."; exit 1 }
print "Todo bien."
