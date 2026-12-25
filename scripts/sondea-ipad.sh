#!/bin/zsh
# Repaso rápido para iPad, sin enlazar: compila Kit y pasa el compilador por TODOS los archivos de la app y de los widgets,
# para ver los errores de todos de una vez. Uso: scripts/sondea-ipad.sh [carpeta de salida]; por defecto, build/sondeo.
# Deja Kit.log, app.errores y widgets.errores.
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
repo=${0:A:h:h}; out=${1:-$repo/build/sondeo}; out=${out:A}; dd=$out/dd-kit
mkdir -p $out && cd $repo || exit 1
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path); T=arm64-apple-ios18.0-simulator
( cd Kit && nice swift build --triple $T --sdk $sdk --scratch-path $dd -j 4 ) > $out/Kit.log 2>&1 || { print "Kit no compila: $out/Kit.log"; exit 1; }
M=($dd/$T/debug/Modules(N) $dd/arm64-apple-ios-simulator/debug/Modules(N) $dd/debug/Modules(N)); M=$M[1]
repasa() { # nombre, módulo, archivos...
  local n=$1 m=$2; shift 2
  nice xcrun swiftc -typecheck -continue-building-after-errors -swift-version 5 -parse-as-library -D DEBUG -target $T -sdk $sdk -I $M -module-name $m "$@" > $out/$n.log 2>&1
  local st=$?
  grep -E '^/.*: error:' $out/$n.log | sed "s|$repo/||" | sort -u > $out/$n.errores
  print "$n: $# archivos, $(wc -l < $out/$n.errores | tr -d ' ') errores (swiftc: $st)"
  return $st
}
setopt extendedglob null_glob
# Lo mismo que deja fuera `project.yml`.
fuera='(Shell/(main|AppDelegate|Render|RenderFixtures|StatusIcon)|Window/MainWindow).swift'
app=(iPad/**/*.swift App/**/*.swift Widgets/Vistas/**/*.swift); app=(${app:#App/${~fuera}}); app=(${app:#App/(Notch|Mascot)/*}); app=(${app:#*(RenderCases|+Mac).swift})
wid=(Widgets/Vistas/**/*.swift Widgets/Extension/**/*.swift App/Window/Theme.swift App/Window/Persona/Persona{,Canvas,Frame,Motion,Palette,Pose}.swift)
repasa app Nimbus $app & a=$!
repasa widgets BobPadWidgets $wid & w=$!
st=0; wait $a || st=1; wait $w || st=1
exit $st
