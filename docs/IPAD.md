# Bob-0 en tu iPad

La app de iPad no se descarga. La compilas tú, en un Mac, y la instalas en tu iPad con tu cuenta de Apple. Lo que hace está en [FUNCIONES.md](FUNCIONES.md#en-el-ipad). Antes de empezar, mira [qué se ha probado](#qué-se-ha-probado).

## Qué necesitas

- Un iPad con **iPadOS 18 o posterior**. Solo iPad, no iPhone.
- Un Mac con chip Apple y **Xcode 16**.
- [Homebrew](https://brew.sh/), para instalar XcodeGen.
- Una cuenta de Apple. Vale la gratuita.
- Un proyecto de Google Cloud tuyo, si quieres leer tus cuentas. Sin él puedes ver la app con un ejemplo.

```sh
git clone https://github.com/YAGOHEHE/bob-0 && cd bob-0
brew install xcodegen
```

## 1. Cambia el identificador

El identificador `io.github.yagohehe.bob0` ya está registrado con otra cuenta de Apple: con la tuya no se puede instalar. Elige uno tuyo, por ejemplo `com.tunombre.bob0`, y cambia en `project.yml` estas dos líneas:

- En el apartado `BobPad:`, `PRODUCT_BUNDLE_IDENTIFIER: com.tunombre.bob0`
- En el apartado `BobPadWidgets:`, `PRODUCT_BUNDLE_IDENTIFIER: com.tunombre.bob0.widgets`

El segundo es el primero terminado en `.widgets`. Lo demás del archivo se queda igual, aunque salga el nombre de antes.

Guarda el cambio en git. Los scripts solo instalan lo confirmado: sin este paso compilan con el identificador de antes.

```sh
git commit -am "Mi identificador"
```

Ese mismo identificador, sin `.widgets`, es el que vas a poner en Google.

## 2. Prepara Xcode y el iPad

1. En Xcode, abre **Settings > Components** e instala la plataforma iOS si no está.
2. En **Settings > Accounts**, entra con tu cuenta. En **Manage Certificates**, crea un certificado «Apple Development» si no tienes ninguno.
3. Conecta el iPad al Mac por cable. Si el iPad pregunta si confías en el ordenador, pulsa **Confiar**.
4. En el iPad, activa **Ajustes > Privacidad y seguridad > Modo de desarrollador**. Se reinicia y te pide confirmarlo. Si no ves la opción, abre Xcode con el iPad conectado y vuelve a mirar.

## 3. Instala

Hay dos caminos. Con los scripts, además, el Mac puede renovar la app solo.

### Con los scripts

```sh
scripts/prepara-ipad.sh                # una vez
scripts/renovar-ipad.sh --instala      # compila e instala
scripts/prepara-ipad.sh --activa       # opcional: que el Mac renueve solo
```

- `prepara-ipad.sh` guarda tu equipo de Apple, el identificador del iPad y una copia del proyecto en `~/Library/Application Support/Bob-0 iPad`, y crea la app «Renovar Bob-0» en `~/Applications`. Si tienes varios iPad, añade `--ipad "nombre del iPad"`. Si tienes certificados de varios equipos, te dice cómo elegir.
- `renovar-ipad.sh --instala` compila la última versión confirmada y la instala. Tarda unos minutos.
- `prepara-ipad.sh --activa` hace que el Mac mire cada hora y renueve cuando quedan 3 días o menos.

Si sale «No he podido renovar. Abre Xcode y mira si tu cuenta sigue dentro.», puede ser cualquier fallo de Xcode. Comprueba primero que has cambiado y confirmado el identificador. El motivo está en `ultimo-fallo.txt`, en la carpeta de los datos. Antes de enseñárselo a alguien, mira que no lleve tu nombre.

### Desde Xcode

```sh
xcodegen generate
open Nimbus.xcodeproj
```

Elige el esquema **BobPad** y tu iPad. En **Signing & Capabilities**, elige tu equipo en **BobPad** y en **BobPadWidgets**. Pulsa el botón de ejecutar. Cada `xcodegen generate` borra la elección del equipo.

Si tu iPad lleva un iPadOS más nuevo que tu Xcode, puede que Xcode no te deje usarlo. En ese caso, prueba con los scripts, que instalan con otra herramienta (`devicectl`).

### La primera vez que la abres

Si el iPad dice que el desarrollador no es de confianza, ve a **Ajustes > General > VPN y gestión de dispositivos**, pulsa tu cuenta y confía en ella.

## 4. Crea el identificador de Google para el iPad

El del Mac no le vale. Si aún no tienes proyecto de Google, haz antes las partes 1 y 2 de [CONECTAR-GOOGLE.md](CONECTAR-GOOGLE.md). Los nombres de la consola van en inglés.

1. Abre <https://console.cloud.google.com/auth/clients> con la cuenta de Google que quieres que lea Bob-0.
2. Elige arriba ese proyecto. Si también usas Bob-0 en el Mac, tiene que ser **el mismo**.
3. Pulsa **Create client**.
4. En **Application type**, elige **iOS**. Vale para el iPad.
5. En **Name**, escribe `Bob-0 iPad`.
6. En **Bundle ID**, pon tu identificador del paso 1, sin `.widgets`. Si la ayuda del Mac enseña otro, usa el tuyo.
7. Deja vacíos **App Store ID** y **Team ID**, y las casillas sin marcar.
8. Pulsa **Create** y copia el **Client ID**. Acaba en `.apps.googleusercontent.com`.

Si no encuentras el proyecto, ábrelo desde <https://console.cloud.google.com/auth/overview/personal>.

## 5. Pon tus cosas en el iPad

### Desde el Mac

Hace falta Bob-0 0.2.0 o posterior en el Mac.

1. En el Mac, abre **Ajustes > Cuentas > iPad**, pega el Client ID en **Identificador de iOS** y pulsa **Llevar a mi iPad**.
2. Si tienes una clave de IA y quieres llevarla, marca **Llevar también la clave de la IA**. Pulsa **Enviar por AirDrop** y elige el iPad.
3. En el iPad, acepta el archivo y deja usar la cámara. Apúntala al código que enseña el Mac. El código dura 5 minutos: si se pasan, o si cierras la cámara, vuelve a enviarlo.
4. En el Mac, pulsa **Ya está**.
5. En el iPad, pulsa **Conectar Google**, elige la misma cuenta y deja marcados todos los permisos.

Qué viaja, qué no y cómo va cifrado: [PRIVACIDAD.md](PRIVACIDAD.md#llevar-a-tu-ipad).

### Empezar sin el Mac

1. En la primera pantalla del iPad, pulsa **Empezar sin el Mac**.
2. Copia tu Client ID y pulsa **Pegar**. Si no lo tienes, **Ver cómo** enseña los pasos para crearlo desde el iPad, con tu Bundle ID.
3. Pulsa **Conectar Google** y deja marcados todos los permisos.

### Si algo falla

- **Ese no es.** Has pegado otra cosa o el identificador cortado. Copia el Client ID entero.
- **Google da un error**, por ejemplo `invalid_client`. Has pegado un identificador que no es de tipo iOS, como el del Mac. Cierra la página y pulsa **Cambiar el identificador**.
- **Google dice `client_user_mismatch`.** Has elegido otra cuenta. Tiene que ser la que creó el proyecto.

## Caduca a los 7 días

Con una cuenta gratuita, lo instalado vale **7 días** y caben 3 apps propias en el iPad ([límites de Apple](https://developer.apple.com/help/account/basics/about-your-developer-account/)). Renovar es instalar encima. **No borres la app:** perderías tus cosas y los widgets puestos.

La fecha sale en Bob-0, en **Ajustes > Este iPad**. Desde dos días antes, también lo dice la pantalla Hoy.

Para renovar, con el iPad en la misma wifi que el Mac o por cable:

- Abre «Renovar Bob-0» en el Mac, o ejecuta `scripts/renovar-ipad.sh`.
- Si usaste `--activa`, el Mac lo hace solo. No lo intenta si no encuentra el iPad, ni si el Mac está sin enchufar con menos del 25 % de batería.
- Si instalaste desde Xcode, vuelve a pulsar el botón de ejecutar cuando haya caducado. Antes de esa fecha, Xcode puede usar otra vez el permiso que ya tenía, y la app caduca el mismo día.

Para ver las horas que quedan sin cambiar nada: `scripts/renovar-ipad.sh --mira`. Lo ocurrido queda en `registro.txt`, en la carpeta de los datos.

Para pasar a una versión nueva: `git pull --rebase` (así se conserva tu cambio de identificador) y `scripts/renovar-ipad.sh --instala`.

Para dejar de renovar solo:

```sh
launchctl bootout gui/$(id -u)/io.github.yagohehe.bob0.renovar
rm ~/Library/LaunchAgents/io.github.yagohehe.bob0.renovar.plist
```

## Modo reloj

Con Bob-0 abierto a pantalla completa, el iPad apaisado y enchufado, entra solo. Sin cargador, pon el iPad apaisado y pulsa **Modo reloj** en Hoy. Para salir, toca la pantalla y pulsa **Salir**. Después no vuelve a entrar solo hasta que gires o desenchufes el iPad.

Si quieres que Bob-0 se abra al enchufar el iPad, puedes crear una automatización en la app Atajos de Apple: activador **Cargador**, **Está conectado**, que se ejecute sin preguntar, y la acción **Abrir app** con Bob-0. No se ha probado, y tampoco qué pasa con el iPad bloqueado.

## Desconectar y quitar

Los Ajustes de Bob-0 se abren desde Preguntar, con el botón de ajustes de arriba, al lado de la X.

- **Ajustes > Este iPad > Desconectar este iPad** borra de ese iPad lo leído, las tareas hechas, las reservas y los borradores. El Mac se queda igual.
- Al revés no es así: si desconectas Google en el Mac, también se desconecta el iPad.
- Si pierdes el iPad, en el Mac pulsa **Ajustes > Cuentas > iPad > He perdido el iPad**. Mira [qué hace](PRIVACIDAD.md#llevar-a-tu-ipad).
- Para quitar la app: desconecta el iPad, quita la clave de la IA en **Ajustes > Pienso con** si la pusiste, borra la app y deja de renovar. En ese orden, porque el llavero del iPad se conserva al borrar la app.

## Qué se ha probado

**Probado:** en el simulador de un iPad Pro de 11" con iOS 18.3, con datos inventados. La entrada en Google y la IA, con respuestas simuladas. En un iPad Pro de 11" de 4.ª generación con iPadOS 27.3 se ha instalado, se abre y no se cierra sola.

**Sin probar en un iPad de verdad:**

- Google y la IA con cuentas reales.
- El traspaso por AirDrop.
- Los widgets.
- Los avisos con la app cerrada.
- El modo reloj con el cargador.
- La renovación, a mano o sola.
- VoiceOver y la batería.

Con otro identificador, la app compila. No se ha probado instalarla con otra cuenta de Apple, ni desde la ventana de Xcode. Lo que decide el script de renovar solo se ha comprobado con órdenes simuladas.

## Fallos leves conocidos

- La primera vez que entras en Tiempo hay una parada corta.
- Si empiezas a deslizar sobre la hora grande de Hoy, se atenúa un instante.
- En Ajustes, si deslizas dentro del bloque «Avisos» y sueltas dentro, se abre.
- En Semana, al elegir un día futuro queda un hueco abajo.
- En Tiempo apaisado, el punto de un evento puede rozar el «°», y a veces no sale la hora de la lluvia.
- En Ajustes > Ciudad, en apaisado, con resultados a la vista, hay que desplazar para ver «Usar mi ubicación».
- Si conectas un teclado físico con el de pantalla abierto, una tira de iPadOS tapa parte del campo.
- El color de una clase puede cambiar cuando entra la primera tarea de otra. En el Mac pasa igual.
