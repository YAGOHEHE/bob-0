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
- [IA.md](IA.md), [TIEMPO.md](TIEMPO.md), [ATOLL.md](ATOLL.md): detalles de cada parte.
