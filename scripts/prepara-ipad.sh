#!/bin/zsh
# Prepara este Mac para renovar Bob-0 en tu iPad. Uso: scripts/prepara-ipad.sh [--ipad "nombre del iPad"] [--activa]
# Guarda el equipo y el identificador del iPad fuera del repositorio (solo los lees tú), hace una copia fija de esta
# versión, crea la app «Renovar Bob-0» y escribe la tarea de launchd. Solo la carga con --activa.
set -euo pipefail
umask 077
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
repo=${0:A:h:h}
DATOS=${BOB0_DATOS:-$HOME/Library/Application Support/Bob-0 iPad}
APPS=${BOB0_APPS:-$HOME/Applications}
AGENTES=${BOB0_AGENTES:-$HOME/Library/LaunchAgents}
ETIQUETA=io.github.yagohehe.bob0.renovar
NOMBRE= ; ACTIVA=0
while (( $# )); do
  case $1 in
    --ipad) NOMBRE=${2:?Falta el nombre del iPad}; shift 2 ;;
    --activa) ACTIVA=1; shift ;;
    *) print -u2 'Uso: scripts/prepara-ipad.sh [--ipad "nombre del iPad"] [--activa]'; exit 2 ;;
  esac
done
para() { print -u2 -r -- "$1"; exit 1 }
mkdir -p "$DATOS"; chmod 700 "$DATOS"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# El equipo se lee del certificado de desarrollo, como en build.sh.
equipos() {
  local id
  for id in $(security find-identity -p codesigning -v | awk '/Apple Development/{print $2}'); do
    security find-certificate -a -Z -p -c "Apple Development" |
      awk -v id="$id" '/^SHA-1 hash:/{ok=($3==id)} ok&&/BEGIN CERT/{p=1} ok&&p{print} /END CERT/{p=0}' |
      openssl x509 -noout -subject -nameopt sep_multiline | sed -n 's/^ *OU=//p'
  done
}
EQUIPO=${BOB0_EQUIPO:-$(cat "$DATOS/equipo" 2>/dev/null || true)}
if [[ -z $EQUIPO ]]; then
  todos=(${(u)$(equipos || true)})
  (( $#todos )) || para "No hay certificado «Apple Development». Entra con tu cuenta en Xcode > Settings > Accounts y compila una vez."
  (( $#todos == 1 )) || para "Hay certificados de varios equipos. Di cuál: BOB0_EQUIPO=<equipo> scripts/prepara-ipad.sh"
  EQUIPO=$todos[1]
fi
[[ $EQUIPO =~ '^[A-Z0-9]{10}$' ]] || para "El equipo no tiene la forma esperada (10 letras y números)."

if [[ -n $NOMBRE || ! -s $DATOS/ipad ]]; then
  # La alarma, por si devicectl no contesta ni a su propio límite.
  perl -e 'alarm shift; exec @ARGV' ${BOB0_LIMITE:-60} xcrun devicectl list devices -t 40 -j "$TMP/aparatos.json" >/dev/null 2>&1 ||
    para "No he podido preguntar a Xcode por el iPad. Prueba otra vez."
  dato() { plutil -extract "result.devices.$1" raw "$TMP/aparatos.json" 2>/dev/null }
  ids=(); nombres=()
  for (( i = 0; i < $(plutil -extract result.devices raw "$TMP/aparatos.json"); i++ )); do
    [[ $(dato $i.hardwareProperties.deviceType) == iPad ]] || continue
    n=$(dato $i.deviceProperties.name || true)
    [[ -z $NOMBRE || $n == $NOMBRE ]] || continue
    ids+=("$(dato $i.identifier)"); nombres+=("$n")
  done
  (( $#ids )) || para "No encuentro ${${NOMBRE:+un iPad con ese nombre}:-ningún iPad}. Conéctalo por cable, acepta «Confiar» y activa el modo de desarrollador."
  (( $#ids == 1 )) || para "Hay varios iPad. Di cuál con --ipad: ${(j:, :)nombres}"
  # En otro iPad no hay nada que renovar todavía: ni vale la fecha del de antes ni lo compilado para él.
  [[ $(cat "$DATOS/ipad" 2>/dev/null || true) == $ids[1] ]] || rm -rf "$DATOS/caduca" "$DATOS/lista"
  print -r -- "$ids[1]" >"$DATOS/ipad"
fi
print -r -- "$EQUIPO" >"$DATOS/equipo"
chmod 600 "$DATOS/equipo" "$DATOS/ipad"
rm -f "$DATOS/xcode-fallo"     # puede que lo que fallaba fuera esto

# La copia que se renueva es la última instalada: volver a preparar no la cambia por otra que el iPad no ha visto.
if [[ -s $DATOS/caduca && -f $DATOS/version/project.yml && -f $DATOS/renovar-ipad.sh ]]; then
  print "Se sigue renovando la versión que tiene el iPad. Para cambiarla: scripts/renovar-ipad.sh --instala"
else
  /bin/zsh "$repo/scripts/renovar-ipad.sh" --copia "$repo"
  [[ -z $(git -C "$repo" status --porcelain 2>/dev/null) ]] || print "Ojo: la copia es la última versión confirmada; tus cambios sin confirmar no van."
fi
SCRIPT="$DATOS/renovar-ipad.sh"
[[ -f $SCRIPT ]] || para "La versión copiada no trae scripts/renovar-ipad.sh. Confirma los cambios y vuelve a probar."

# La app de un clic, para el Dock.
cadena() { local s=${1//\\/\\\\}; print -r -- "\"${s//\"/\\\"}\"" }
osacompile -o "$TMP/Renovar Bob-0.app" \
  -e 'display notification "Tarda unos minutos. Te aviso al acabar." with title "Renovando Bob-0"' \
  -e "do shell script \"BOB0_DATOS=\" & quoted form of $(cadena "$DATOS") & \" /bin/zsh \" & quoted form of $(cadena "$SCRIPT") & \" >/dev/null 2>&1 || true\"" 2>"$TMP/osacompile.txt" || para "No he podido crear la app: $(<"$TMP/osacompile.txt")"
mkdir -p "$APPS"; rm -rf "$APPS/Renovar Bob-0.app"; mv "$TMP/Renovar Bob-0.app" "$APPS/"

# La tarea de cada hora, al minuto 17; si el Mac dormía, al despertar.
PLIST="$DATOS/$ETIQUETA.plist"
plutil -create xml1 "$PLIST"
plutil -insert Label -string $ETIQUETA "$PLIST"
plutil -insert ProgramArguments -array "$PLIST"
for a in /bin/zsh "$SCRIPT" --si-toca; do plutil -insert ProgramArguments -string "$a" -append "$PLIST"; done
plutil -insert EnvironmentVariables -dictionary "$PLIST"
plutil -insert EnvironmentVariables.BOB0_DATOS -string "$DATOS" "$PLIST"
plutil -insert StartCalendarInterval -dictionary "$PLIST"
plutil -insert StartCalendarInterval.Minute -integer 17 "$PLIST"
plutil -insert ProcessType -string Background "$PLIST"

print "Listo. La app está en $APPS/Renovar Bob-0.app (arrástrala al Dock)."
if (( ACTIVA )); then
  mkdir -p "$AGENTES"; cp "$PLIST" "$AGENTES/$ETIQUETA.plist"
  launchctl bootout "gui/$(id -u)/$ETIQUETA" 2>/dev/null || true
  # Quitar la anterior tarda un momento, y mientras tanto no deja poner la nueva.
  for i in {1..6}; do
    launchctl bootstrap "gui/$(id -u)" "$AGENTES/$ETIQUETA.plist" 2>/dev/null && break
    (( i < 6 )) || para "No he podido cargar la tarea de launchd."
    sleep 1
  done
  print "Activado: desde 3 días antes de caducar, el Mac renueva solo."
else
  print "La renovación sola no está activada. Para activarla: scripts/prepara-ipad.sh --activa"
fi
