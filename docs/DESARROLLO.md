# Compilar y probar

El código usa el nombre interno «Nimbus»; la app se llama Bob-0.

Hace falta un Mac con chip Apple, Xcode 16 y [XcodeGen](https://github.com/yonaskolb/XcodeGen). El proyecto de Xcode se genera desde `project.yml`.

```sh
git clone https://github.com/YAGOHEHE/bob-0 && cd bob-0
brew install xcodegen
```

## Con widgets

Hace falta un certificado «Apple Development», que es gratuito (Xcode > Settings > Accounts).

```sh
scripts/build.sh            # o scripts/build.sh Debug
```

Deja la app firmada en `build/Bob-0.app`. El equipo se lee del certificado; no se escribe en el repositorio. `scripts/install.sh` compila, firma y la deja en `/Applications`.

## Widgets

- Para ponerlos, abre Bob-0 una vez, haz clic derecho en el escritorio > «Editar widgets» y busca Bob-0.
- Cambian solos a su hora aunque la app esté cerrada.
- En «Cuenta atrás» y «Curso», la fecha o el curso se eligen con «Editar widget» (botón derecho sobre el widget).

## Instalador sin certificado

```sh
scripts/publicar.sh
```

Compila para chip Apple e Intel, firma en local, quita los widgets y deja el `.dmg` en `build/`.

Al sacar una versión, cambia el número en `project.yml` (`MARKETING_VERSION`) y en el README, y rehaz su etiqueta con `python3 scripts/etiquetas.py 0.2.0` (necesita fontTools: `pip3 install fonttools`).

## El iPad

Los esquemas son `BobPad` y `BobPadWidgets`. Cómo cambiar el identificador, instalar y renovar está en [IPAD.md](IPAD.md). De los scripts:

- `scripts/prepara-ipad.sh` guarda el equipo, el identificador del iPad y una copia fija del proyecto (lo confirmado en git) en `~/Library/Application Support/Bob-0 iPad`, crea «Renovar Bob-0» en `~/Applications` y escribe la tarea de launchd, que solo se carga con `--activa`.
- `scripts/renovar-ipad.sh` compila siempre esa copia, nunca el repositorio en el que estés trabajando, y lee de su `project.yml` el identificador. `--instala` la cambia por la versión confirmada del repositorio: un cambio sin confirmar, como el del identificador, no entra. Las órdenes largas (XcodeGen, Xcode y `devicectl`) tienen un tiempo máximo.
- Si el iPad no acepta la instalación, a la hora siguiente se prueba otra vez con lo ya compilado. Si falla Xcode, se espera 6 horas (2 en el último día). El botón no espera.
- `scripts/renovar-ipad-pruebas.sh` comprueba las decisiones con órdenes simuladas.
- `scripts/sondea-ipad.sh` pasa el compilador por los archivos de la app y de los widgets para iPad, sin enlazar.

## Probar

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
(cd Kit && swift test)                 # reglas, permiso y lectura, con respuestas simuladas
xcodegen generate
xcodebuild -project Nimbus.xcodeproj -scheme Nimbus -destination 'platform=macOS,arch=arm64' -derivedDataPath build/dd test
xcodebuild -project Nimbus.xcodeproj -scheme Nimbus -destination 'platform=macOS,arch=arm64' -derivedDataPath build/dd build
build/dd/Build/Products/Debug/Bob-0.app/Contents/MacOS/Bob-0 --render /tmp/bob-png
```

La compilación sin firmar no tiene sandbox ni widgets.

Para compilar la app de iPad sin instalarla, con la plataforma iOS puesta en Xcode (Settings > Components):

```sh
xcodebuild -project Nimbus.xcodeproj -scheme BobPad -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd-ipad build
```

## Opciones

- `--render <carpeta> [prefijo]` dibuja las vistas en PNG sin enseñar ninguna ventana ni tocar disco de la app, llavero o red.
- `--sample` arranca con datos de ejemplo, etiquetados como «Ejemplo». No se leen las cuentas mientras se ven.

## Cuentas propias

Para conectar tu cuenta necesitas las credenciales de un proyecto de Google tuyo: sigue [CONECTAR-GOOGLE.md](CONECTAR-GOOGLE.md) (va también dentro de la app) y elige el archivo en Ajustes > Cuentas.

## Límites de las reglas

- Lo que te necesita sale de reglas fijas, no de un modelo de lenguaje.
- No detecta alias de correo para saber si un mensaje va dirigido a ti.
- Una entrega antes de las 8:00 cuyas 3 horas previas caen en las horas de silencio no genera aviso.

## Más

- [PLAN.md](PLAN.md): normas del código y cómo se reparte.
- Los comentarios del código citan a veces bocetos y notas de diseño (`MEDIDAS.md`, archivos `.html` o `.png`) que no están en el repositorio.
- [IA.md](IA.md), [TIEMPO.md](TIEMPO.md), [ATOLL.md](ATOLL.md): detalles de cada parte.
