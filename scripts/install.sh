#!/bin/zsh
# Compila, firma y deja la app en /Applications. No deja otra copia registrada: con dos, macOS puede abrir la vieja. Uso: scripts/install.sh
set -euo pipefail
cd "${0:A:h}/.."
scripts/build.sh Release
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
TO=/Applications/Bob-0.app
# Se le pide que salga: si está enviando una respuesta, termina antes.
if pgrep -x Bob-0 >/dev/null; then
  osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSRunningApplication.runningApplicationsWithBundleIdentifier("local.nimbus.app").js.forEach(app => app.terminate)' >/dev/null
  for _ in {1..40}; do pgrep -x Bob-0 >/dev/null || break; sleep 0.25; done
  pgrep -x Bob-0 >/dev/null && { echo "Bob-0 sigue abierto. Ciérralo y vuelve a probar."; exit 1; }
fi
rm -rf "$TO"; ditto build/Bob-0.app "$TO"; codesign --verify --deep --strict "$TO"
for copy in build/Bob-0.app build/dd/Build/Products/*/Bob-0.app(N); do "$LS" -u "$PWD/$copy" >/dev/null 2>&1 || true; rm -rf "$copy"; done
"$LS" -f "$TO"
echo "Instalada en $TO"
