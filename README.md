<p align="center">
  <img src="docs/imagenes/icono.png" width="112" height="112" alt="Icono de Bob-0">
</p>

<h1 align="center">Bob-0</h1>

<h3 align="center"><b>Una app para Mac y iPad que junta tu calendario, tus clases y tu correo</b></h3>

<p align="center">
  Está pensada para quien estudia: te dice qué tienes hoy, qué vence y quién espera tu respuesta.<br>
  Lee Google Calendar, Classroom y Gmail. Es gratis, con el código a la vista y sin servidor propio.
</p>

<p align="center">
  <a href="LICENSE"><img src="docs/imagenes/ficha/licencia.svg" height="28" alt="Licencia: uso no comercial"></a>
  <a href="#novedades"><img src="docs/imagenes/ficha/version.svg" height="28" alt="Versión: 0.2.0"></a>
  <a href="#descargar-e-instalar"><img src="docs/imagenes/ficha/plataforma.svg" height="28" alt="Para Mac, con macOS 15 o posterior, y para iPad, con iPadOS 18 o posterior"></a>
  <a href="#información"><img src="docs/imagenes/ficha/precio.svg" height="28" alt="Precio: gratis"></a>
  <a href="#información"><img src="docs/imagenes/ficha/idioma.svg" height="28" alt="Idioma: español"></a>
</p>

<p align="center">
  <a href="https://github.com/YAGOHEHE/bob-0/releases/latest"><img src="docs/imagenes/ficha/descargar.svg" width="300" alt="Descargar para Mac"></a>
</p>

<p align="center">
  La descarga es solo para Mac. La app de iPad <a href="docs/IPAD.md">se compila con Xcode</a>.<br>
  Para usar tus cuentas hacen falta <a href="docs/CONECTAR-GOOGLE.md">unas credenciales de Google que creas tú</a>.
</p>

<p align="center">
  <img src="docs/imagenes/ficha/portada.webp" width="100%" align="top" alt="Portada: «Qué te necesita hoy.» junto a la cabeza de Bob-0 y la ventana de la app, con Física a las 15:30 y la tarea «Problemas del tema 7»">
</p>

<p align="center">
  <a href="docs/FUNCIONES.md#hoy"><img src="docs/imagenes/ficha/hoy.webp" width="33.33%" align="top" alt="Hoy: «Lo de hoy, y nada más.» Bob-0 asoma sobre la tarea «Problemas del tema 7», con el botón Empezar, y «Responder a García»"></a
  ><a href="docs/FUNCIONES.md#tiempo"><img src="docs/imagenes/ficha/tiempo.webp" width="33.33%" align="top" alt="Tiempo: «El cielo que vas a tener.» 19 grados, «Llueve al salir de Física», el recorrido del sol y Bob-0"></a
  ><a href="docs/FUNCIONES.md#preguntar"><img src="docs/imagenes/ficha/preguntar.webp" width="33.33%" align="top" alt="Preguntar: «Pregúntale qué hacer.» Bob-0 dice «¿Empezamos con el tema 7?», con Física a las 15:30 al lado y el campo para preguntar debajo"></a>
</p>

<p align="center">
  <a href="docs/FUNCIONES.md#semana"><img src="docs/imagenes/ficha/semana.webp" width="33.33%" align="top" alt="Semana: «Tu semana, día a día.» Siete columnas de lunes a domingo, Bob-0 mira la más alta y se lee «El jueves viene cargado»"></a
  ><a href="docs/FUNCIONES.md#cursos"><img src="docs/imagenes/ficha/cursos.webp" width="33.33%" align="top" alt="Cursos: «Lección a lección.» Álgebra lineal, 14 de 32 lecciones, con Bob-0 y el botón «Lección 15 hecha»"></a
  ><a href="docs/FUNCIONES.md#avisos-en-la-muesca-y-mascota"><img src="docs/imagenes/ficha/avisos.webp" width="33.33%" align="top" alt="Avisos: «Te avisa a tiempo.» Bob-0 con un globo que dice «Sal en 8 minutos. Historia, aula 3.»"></a>
</p>

<p align="center"><em>Los datos de todas las imágenes son inventados.</em></p>

> [!IMPORTANT]
> Antes de descargar:
>
> - **Para usar tus cuentas hacen falta credenciales de un proyecto de Google tuyo.** Las creas una vez, siguiendo [la guía](docs/CONECTAR-GOOGLE.md). Es el paso más largo. Sin ellas puedes ver la app con datos de ejemplo.
> - **macOS bloquea la app la primera vez que la abres**, porque no está notarizada: Apple no la ha comprobado. Mira [cómo abrirla](#la-primera-apertura).
> - **La app de iPad no se descarga.** Se compila con Xcode y con tu cuenta de Apple: [cómo ponerla](docs/IPAD.md).
> - **La IA es opcional y se paga aparte.** Lo demás es gratis.
> - **Los widgets del Mac no van en la descarga.**

## Así es por dentro

<table>
<tr>
<td width="50%" valign="top">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/imagenes/hoy-oscuro.webp">
  <img src="docs/imagenes/hoy-claro.webp" width="100%" alt="Pantalla Hoy: Física a las 15:30 en el aula 12, la tarea «Problemas del tema 7» con el botón Empezar, una pregunta de García que espera respuesta, el personaje y el campo para preguntar">
</picture>
<br><b>Hoy.</b> Lo siguiente que tienes, la tarea que toca y quién espera tu respuesta.
</td>
<td width="50%" valign="top">
<img src="docs/imagenes/semana.webp" width="100%" alt="Pantalla Semana: de lunes a domingo con las clases, ratos propuestos con borde discontinuo, un choque el jueves con el botón Resolver y abajo los botones Quitar y Reservar">
<br><b>Semana.</b> Lo que vence y lo que se pisa en los siete días. Si se lo pides, propone ratos para las entregas.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/imagenes/cursos.webp" width="100%" alt="Pantalla Cursos: Álgebra lineal en grande, con 14 de 32 lecciones y el botón «Lección 15 hecha», y otros dos cursos al lado">
<br><b>Cursos.</b> Los cursos que haces por tu cuenta, con las lecciones que vas apuntando.
</td>
<td width="50%" valign="top">
<img src="docs/imagenes/tiempo.webp" width="100%" alt="Cuatro vistas de la pantalla Tiempo: 19 grados con nubes y claros, 13 grados de noche, 3 bajo cero con nieve y 9 grados con niebla, cada una con una frase y los próximos días">
<br><b>Tiempo.</b> La previsión de tu ciudad. La cruza con tu calendario y avisa de cosas como «Llueve al salir».
<br><em>El tiempo de esta imagen es inventado: no son datos de Open-Meteo.</em>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/imagenes/preguntar.webp" width="100%" alt="Pantalla Preguntar: la IA dice «Te propongo un rato para el informe» y debajo hay tres propuestas con los botones Reservar, Revisar y Marcar, y el coste aproximado">
<br><b>Preguntar.</b> Contesta sin IA a las preguntas que te propone. Para escribir las tuyas, conectas Claude o MiniMax con tu clave.
</td>
<td width="50%" valign="top">
<div align="center"><img src="docs/imagenes/muesca.webp" width="94%" alt="Tres avisos en la muesca: «Sal en 10 minutos», «Entrega a las 23:59» y «Buenos días, Alex»"></div>
<b>Avisos.</b> Te dicen cuándo salir, qué vence y qué correo te necesita. Salen en la muesca de la pantalla o los dice la mascota.
</td>
</tr>
</table>

### Doce widgets

**No van en la descarga.** Para tenerlos hay que [compilar la app](#compilar-desde-el-código) con un certificado gratuito «Apple Development».

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/imagenes/widgets-oscuro.webp">
    <img src="docs/imagenes/widgets-claro.webp" width="100%" alt="Los doce widgets de Bob-0: próxima clase, hueco libre, el día, quién espera respuesta, entrega de hoy, 12 días para un examen, el personaje, el tiempo, preguntar, el resumen de hoy, un curso y la semana">
  </picture>
</p>

En [docs/FUNCIONES.md](docs/FUNCIONES.md) está todo lo que hace cada pantalla, con sus límites.

## En el iPad

<p align="center">
  <img src="docs/imagenes/ipad/hoy.webp" width="24%" align="top" alt="Hoy en el iPad, en vertical: Física a las 15:30, la tarea «Problemas del tema 7» con el botón Empezar y una pregunta de García con el botón Responder">
  <img src="docs/imagenes/ipad/semana.webp" width="24%" align="top" alt="Semana en el iPad: los días de arriba abajo, con las clases, ratos propuestos con borde discontinuo y los botones Quitar, Reservar y Resolver">
  <img src="docs/imagenes/ipad/cursos.webp" width="24%" align="top" alt="Cursos en el iPad: Álgebra lineal, 14 de 32 lecciones con el botón «Lección 15 hecha», y debajo otros dos cursos">
  <img src="docs/imagenes/ipad/tiempo.webp" width="24%" align="top" alt="Tiempo en el iPad: Madrid, 19 grados, «Llueve al salir de Física» y los próximos cuatro días">
</p>

<p align="center">
  <img src="docs/imagenes/ipad/reloj.webp" width="32%" align="top" alt="Modo reloj: las 13:05 en grande, los ojos de Bob-0 y «Física a las 15:30 en el aula 12»">
  <img src="docs/imagenes/ipad/concentracion-cara.webp" width="32%" align="top" alt="Tarea en marcha, con una de las dos caras: quedan 18 minutos de «Problemas del tema 7», con los ojos de Bob-0 y el botón Hecho">
  <img src="docs/imagenes/ipad/concentracion-bloques.webp" width="32%" align="top" alt="Tarea en marcha, con la otra cara: quedan 55 minutos de «Problemas del tema 7» sobre un bloque naranja que va bajando, con el botón Hecho">
</p>

<p align="center"><em>El tiempo de estas imágenes es inventado: no son datos de Open-Meteo.</em></p>

**No hay descarga para el iPad: la app la compilas tú.** Los pasos están en [docs/IPAD.md](docs/IPAD.md).

Tiene Hoy, Semana, Cursos, Tiempo, Preguntar, respuestas de correo, avisos y doce widgets, en vertical y en apaisado. Con la app abierta, el iPad apaisado y enchufado pasa a modo reloj; si hay una tarea en marcha, enseña lo que queda. Tus cosas se traen del Mac con AirDrop y un código, o se empieza sin ellas.

Hace falta un iPad con iPadOS 18 o posterior, un Mac con Xcode 16 y una cuenta de Apple. Con una cuenta gratuita, la app instalada vale 7 días y hay que renovarla desde el Mac. Para leer tus cuentas, además, un identificador de Google para el iPad.

- **Probado:** en el simulador de un iPad Pro de 11" con iOS 18.3, con datos inventados; la entrada en Google y la IA, con respuestas simuladas. En un iPad Pro de 11" de 4.ª generación con iPadOS 27.3 se ha instalado, se abre y no se cierra sola.
- **Sin probar en un iPad de verdad:** Google y la IA con cuentas reales, el traspaso por AirDrop, los widgets, los avisos con la app cerrada, el modo reloj con el cargador, la renovación, VoiceOver y la batería.

## Novedades

**0.2.0**

- App para iPad. Se compila desde el código.
- En el Mac, un apartado «iPad» en Ajustes > Cuentas, para llevar tus cosas. Lo demás hace lo mismo que la 0.1.1.

**0.1.1**: cambia la licencia. El uso es libre, pero no comercial. La app hace lo mismo que la 0.1.0.

**0.1.0**, primera versión:

- Hoy, Semana, Cursos, Tiempo y Preguntar.
- Respuestas de correo, con 5 segundos para deshacer.
- Avisos en la muesca y mascota de escritorio.
- IA opcional, con Claude o MiniMax.

## Descargar e instalar

Esto es para el Mac. Para el iPad, ve a [docs/IPAD.md](docs/IPAD.md).

Necesitas **macOS 15 o posterior**. La descarga vale para Mac con chip Apple y con Intel, pero solo se ha probado en macOS 15 con chip Apple.

1. Descarga `Bob-0-0.2.0.dmg` desde [la página de versiones](https://github.com/YAGOHEHE/bob-0/releases/latest).
2. Ábrelo y arrastra Bob-0 a la carpeta Aplicaciones.
3. Abre Bob-0 con los pasos de [la primera apertura](#la-primera-apertura). Después está en la barra de menús: son dos puntos, y al pulsarlos se abre la ventana.

### La primera apertura

La app no está notarizada por Apple, así que macOS la bloquea la primera vez. En macOS 15:

1. Abre Bob-0. Sale un aviso: ciérralo **sin moverla a la Papelera**.
2. Abre Ajustes del Sistema > Privacidad y seguridad y baja hasta Seguridad.
3. Pulsa **Abrir igualmente**, confirma en el aviso que vuelve a salir y escribe la contraseña del Mac. Si no ves el botón, intenta abrir Bob-0 otra vez: solo aparece durante una hora, más o menos.

Si cambias de versión, puede que macOS pida la contraseña del llavero para que la nueva lea lo que guardó la anterior.

## Primeros pasos

En el Mac:

1. **Ver con un ejemplo.** Es un botón de la pantalla de inicio. Enseña la app con datos inventados, sin conectar nada. Para salir, pulsa «Quitar» arriba.
2. **Conectar Google.** Sigue [la guía](docs/CONECTAR-GOOGLE.md), que también va dentro de la app (botón «Cómo conseguirlo»). Al final eliges el archivo descargado y pulsas «Conectar Google». Si la cuenta es de un colegio, una universidad o el trabajo, quien la administra puede impedirlo.
3. **IA, si quieres.** Se conecta en Ajustes, pestaña IA. Necesitas una clave de Claude o de MiniMax: [cómo conseguirla](docs/IA.md#conseguir-la-clave).
4. **Ciudad.** Se elige en Ajustes, pestaña Tiempo, o en la pantalla Tiempo. También puedes usar la ubicación del Mac.
5. **Cursos.** En la pantalla Cursos, pulsa «Añadir un curso». Si ya tienes alguno, los demás se añaden en Ajustes, pestaña Cursos.
6. **Que se abra sola.** Bob-0 no se abre al encender el Mac hasta que marques Ajustes > General > «Abrir al iniciar sesión».

## Privacidad de la app

- Al conectar solo pide permisos de lectura. El de enviar correo se pide aparte, la primera vez que pulsas «Enviar» en una respuesta. Esa respuesta es lo único que escribe en tu cuenta.
- No hay servidor propio, ni estadísticas, ni registros. La app habla con Google, con la IA que conectes, con Open-Meteo para el tiempo y, si usas tu ubicación, con Apple.
- Las claves y los permisos van al llavero. Lo leído se guarda en tu Mac o en tu iPad.
- Si pasas tus cosas al iPad, van en un archivo cifrado por AirDrop, sin servidor. Los permisos de Google no viajan.
- A la IA solo se le envía algo cuando preguntas o le pides un borrador (y «Hola» al comprobar la clave).
- Si tienes abierta [Atoll](https://github.com/Ebullioscopic/Atoll), otra app que usa la muesca, también recibe el texto de cada aviso.

Todo el detalle está en [docs/PRIVACIDAD.md](docs/PRIVACIDAD.md). Ahí se explica también [cómo quitar la app del todo](docs/PRIVACIDAD.md#para-quitarla-del-todo).

## Qué no hace todavía

- No escribe correos nuevos, no reenvía, no adjunta archivos y no responde a todos.
- No crea ni cambia eventos y no entrega tareas.
- Solo admite una cuenta de Google.
- Coursera no tiene API para estudiantes, así que no hay progreso automático ni entregas. Las fechas llegan si tienes su calendario en Google Calendar.
- No se puede crear ni importar un plan de estudio desde la app.
- El Mac y el iPad no se igualan solos. Volver a llevar tus cosas desde el Mac las junta con las del iPad; del iPad al Mac no se lleva nada.
- En el iPad no hay avisos de correo nuevo: se ve al abrir Bob-0.
- Parte de la app de iPad [está sin probar en un iPad de verdad](#en-el-ipad).
- Sin probar en el Mac: versiones de macOS posteriores a la 15, Mac con Intel, y la mascota con varias pantallas o con VoiceOver.

## Información

<table>
<tr><td><b>Precio</b></td><td>Gratis. La IA es opcional y se paga aparte, a Anthropic o a MiniMax.</td></tr>
<tr><td><b>Tamaño</b></td><td>En el Mac: la descarga, unos 15 MB. Instalada, unos 52 MB.</td></tr>
<tr><td><b>Categoría</b></td><td>Productividad</td></tr>
<tr><td><b>Compatibilidad</b></td><td>Mac: macOS 15 o posterior, chip Apple o Intel (<a href="#descargar-e-instalar">dónde se ha probado</a>). iPad: iPadOS 18 o posterior, compilando la app (<a href="#en-el-ipad">dónde se ha probado</a>).</td></tr>
<tr><td><b>Idioma</b></td><td>Español</td></tr>
<tr><td><b>Licencia</b></td><td><a href="LICENSE">PolyForm Noncommercial 1.0.0</a>: uso libre, pero no comercial</td></tr>
<tr><td><b>Código</b></td><td><a href="https://github.com/YAGOHEHE/bob-0">github.com/<wbr>YAGOHEHE/<wbr>bob-0</a></td></tr>
</table>

## Compilar desde el código

El código usa el nombre interno «Nimbus». Necesitas un Mac con chip Apple, Xcode 16, [Homebrew](https://brew.sh/) y un certificado «Apple Development».

```sh
git clone https://github.com/YAGOHEHE/bob-0 && cd bob-0
brew install xcodegen
scripts/install.sh      # compila, firma y la deja en Aplicaciones
```

Para poner los widgets, abre Bob-0 una vez, haz clic derecho en el escritorio > «Editar widgets» y busca Bob-0.

La app de iPad se compila con el mismo código. Antes hay que cambiar su identificador, y se instala con dos scripts o desde Xcode: [docs/IPAD.md](docs/IPAD.md).

Para hacer el instalador sin certificado y sin widgets, usa `scripts/publicar.sh`.

Las pruebas, `--render` (dibuja las pantallas en PNG sin abrir ventanas) y `--sample` (arranca con datos de ejemplo) están en [docs/DESARROLLO.md](docs/DESARROLLO.md).

## Créditos y licencia

Puedes usar Bob-0, cambiarlo y compartirlo gratis para cualquier fin que no sea comercial. Lo dice su licencia, [PolyForm Noncommercial 1.0.0](LICENSE), que está en inglés. La versión 0.1.0, ya retirada, salió con licencia MIT.

La letra y las fotos del cielo tienen la suya, y el tiempo viene de [Open-Meteo](https://open-meteo.com/). Todo está en [docs/CREDITOS.md](docs/CREDITOS.md). Bob-0 es independiente de Google, Coursera, Anthropic, MiniMax y Atoll.

## In English

Bob-0 is a free macOS 15 menu bar app, now with an iPad version, that reads Google Calendar, Classroom and Gmail and tells you what needs you today. The interface is in Spanish only. To use it with your own accounts you must create your own Google Cloud OAuth credentials ([guide, in Spanish](docs/CONECTAR-GOOGLE.md)); you can try it with sample data first. The iPad app (iPadOS 18 or later) is not downloadable: you build it yourself with Xcode and your own Apple account ([guide, in Spanish](docs/IPAD.md)), and most of it has only been tested in the simulator. The AI features are optional and use your own Claude or MiniMax API key, which you pay for. The download is not notarized, does not include the widgets and has not been tested on a real Intel Mac. Free for noncommercial use under the [PolyForm Noncommercial License 1.0.0](LICENSE); version 0.1.0 was released under the MIT license.
