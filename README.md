<p align="center">
  <img src="docs/imagenes/icono.png" width="128" height="128" alt="Icono de Bob-0">
</p>

# Bob-0

Una app para Mac que junta tu calendario, tus tareas de clase y tu correo, y te dice qué te necesita hoy.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/imagenes/hoy-oscuro.webp">
    <img src="docs/imagenes/hoy-claro.webp" width="800" alt="Pantalla Hoy: Física a las 15:30 en el aula 12, la tarea «Problemas del tema 7» con el botón Empezar, una pregunta de García que espera respuesta, el personaje y el campo para preguntar">
  </picture>
</p>

<p align="center"><em>Los datos de todas las capturas son inventados.</em></p>

<p align="center"><a href="#descargar-e-instalar">Descargar para Mac</a> · macOS 15 o posterior · <a href="docs/CONECTAR-GOOGLE.md">Conectar con Google</a></p>

Lee Google Calendar, Classroom y Gmail. Es gratis, no tiene servidor propio y solo escribe en tu cuenta cuando pulsas «Enviar» en una respuesta de correo. La interfaz está en español.

**Antes de descargar:** para usarla con tus cuentas hacen falta unas credenciales de un proyecto de Google tuyo. Las creas tú, una vez, siguiendo [la guía](docs/CONECTAR-GOOGLE.md). Es el paso más largo. Sin eso puedes verla con datos de ejemplo.

## Qué hace

Vive en la barra de menús como dos puntos, que cambian de postura según cómo va el día. Al pulsarlos se abre la ventana; mientras está abierta, la app sale también en el Dock. Con el botón derecho puedes actualizar, silenciar una hora, esconder la mascota, abrir Ajustes o salir.

### Hoy

Lo siguiente que tienes, la tarea que toca y quién espera tu respuesta. Pulsa «Empezar» para hacer la tarea con su tiempo y «Hecho» al acabar (o botón derecho sobre la tarjeta). «Hecho» se apunta solo en Bob-0: en Classroom la entregas tú. También puedes responder el correo. La respuesta sale tras 5 segundos en los que puedes deshacer.

### Semana

Los siete días, con lo que vence y lo que se pisa. Si le pides que planifique la semana, propone ratos para las entregas. Los ratos reservados se quedan en Bob-0: no se crean en Google Calendar.

<p align="center">
  <img src="docs/imagenes/semana.webp" width="800" alt="Pantalla Semana: de lunes a domingo con las clases, ratos propuestos con borde discontinuo, un choque el jueves con el botón Resolver y abajo los botones Quitar y Reservar">
</p>

### Cursos

Los cursos que haces por tu cuenta, con sus lecciones. El avance lo apuntas tú. Si el curso tiene fecha, te dice cuántas lecciones hacen falta para llegar. Si en tu calendario sale una fecha de Coursera de un curso que no tienes apuntado, te pregunta si lo añades.

<p align="center">
  <img src="docs/imagenes/cursos.webp" width="800" alt="Pantalla Cursos: Álgebra lineal en grande, con 14 de 32 lecciones y el botón «Lección 15 hecha», y otros dos cursos al lado">
</p>

### Tiempo

El cielo de tu ciudad, hora a hora y los próximos días. Cruza la previsión con tu calendario y avisa de cosas como «Llueve al salir». Arrastra el sol para ver otra hora.

<p align="center">
  <img src="docs/imagenes/tiempo.webp" width="800" alt="Cuatro vistas de la pantalla Tiempo: 19 grados con nubes y claros, 13 grados de noche, 3 bajo cero con nieve y 9 grados con niebla, cada una con una frase y los próximos días">
</p>

<p align="center"><em>El tiempo de esta imagen es inventado: no son datos de Open-Meteo.</em></p>

### Preguntar

Escribe en «Pregúntame algo», en Hoy, o pulsa el personaje (⌘K).

Las preguntas que propone la propia pantalla, como «¿Qué hago ahora?», las contesta Bob-0 con reglas fijas, sin IA.

Para preguntar con tus palabras o pedir un borrador de respuesta hace falta conectar una IA: **Claude** o **MiniMax**. Tú pones la clave de API y tú pagas lo que gaste, directamente a la empresa. Hay un tope al mes (5 USD si no lo cambias) y tú marcas qué datos puede ver.

La IA contesta y propone: un borrador, un rato para estudiar, marcar algo como hecho o aceptar o rechazar una invitación (que respondes en Google Calendar). No envía nada por su cuenta. Lee cada propuesta antes de fiarte. Más en [docs/IA.md](docs/IA.md).

<p align="center">
  <img src="docs/imagenes/preguntar.webp" width="800" alt="Pantalla Preguntar: la IA dice «Te propongo un rato para el informe» y debajo hay tres propuestas con los botones Reservar, Revisar y Marcar, y el coste aproximado">
</p>

### Avisos en la muesca y mascota

Avisos breves cuando hay que salir, vence una entrega, llega un correo que te necesita, te cabe una lección o hay que volver a conectar, y uno que dice cómo ha acabado un envío. También un saludo al volver. Por defecto callan de 22:30 a 7:30. Si tienes [Atoll](https://github.com/Ebullioscopic/Atoll) abierto, salen por él (se cambia en Ajustes > Avisos). Si no, o si Atoll no puede, los dice la mascota cuando está a la vista y, si tampoco, salen en una ventana propia: en la muesca o, en un Mac sin ella, arriba en el centro ([detalles](docs/ATOLL.md)).

<p align="center">
  <img src="docs/imagenes/muesca.webp" width="432" alt="Tres avisos en la muesca: «Sal en 10 minutos», «Entrega a las 23:59» y «Buenos días, Alex»">
</p>

La mascota es Bob-0 suelto por el escritorio. La arrastras donde quieras y se asoma por encima de la ventana de delante. Sale cuando has conectado una cuenta o estás viendo el ejemplo, y se esconde mientras tienes delante la ventana de Bob-0. Se apaga en Ajustes o con el botón derecho.

<p align="center">
  <img src="docs/imagenes/mascota.webp" width="360" alt="La mascota de Bob-0 en el escritorio con un globo que dice «Sal en 8 minutos. Física, aula 12»">
</p>

### Doce widgets

**No van en la descarga.** macOS solo deja que funcionen en una app firmada con un equipo de Apple. Si compilas Bob-0 con tu certificado gratuito «Apple Development», [los tienes](#compilar-desde-el-código).

Son: Lo siguiente, Hueco libre, Tu día, Alguien te espera, Entrega, Cuenta atrás, Bob-0, Tiempo, Pregúntame, Hoy, Curso y Semana. Desde «Curso» apuntas la lección sin abrir la app. Ninguno envía nada ni pregunta a la IA.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/imagenes/widgets-oscuro.webp">
    <img src="docs/imagenes/widgets-claro.webp" width="800" alt="Los doce widgets de Bob-0: próxima clase, hueco libre, el día, quién espera respuesta, entrega de hoy, 12 días para un examen, el personaje, el tiempo, preguntar, el resumen de hoy, un curso y la semana">
  </picture>
</p>

Atajos: ⌘1 a ⌘4 cambian de pantalla, ⌘K pregunta, ⌘R actualiza y ⌘, abre Ajustes.

## Descargar e instalar

Necesitas **macOS 15 o posterior**. La descarga vale para Mac con chip Apple y con Intel. Solo se ha probado en macOS 15 con chip Apple. En versiones posteriores y en Intel, no.

1. Descarga `Bob-0-0.1.0.dmg` desde [la página de versiones](https://github.com/YAGOHEHE/bob-0/releases/latest).
2. Ábrelo y arrastra Bob-0 a la carpeta Aplicaciones.
3. Abre Bob-0.

### La primera apertura

La app no está notarizada por Apple, así que macOS la bloquea la primera vez. En macOS 15:

1. Abre Bob-0. Sale un aviso: ciérralo **sin moverla a la Papelera**.
2. Abre Ajustes del Sistema > Privacidad y seguridad y baja hasta Seguridad.
3. Pulsa **Abrir igualmente**, confirma en el aviso que vuelve a salir y escribe la contraseña del Mac. Si no ves el botón, intenta abrir Bob-0 otra vez: solo aparece durante una hora, más o menos.

Si cambias de versión, puede que macOS pida la contraseña del llavero para que la nueva lea lo que guardó la anterior.

## Primeros pasos

1. **Ver con un ejemplo.** En la pantalla de inicio. Enseña la app con datos inventados, sin conectar nada. Para salir, pulsa «Quitar» arriba.
2. **Conectar Google.** Sigue [la guía](docs/CONECTAR-GOOGLE.md), que también va dentro de la app (botón «Cómo conseguirlo»). Al final eliges el archivo descargado y pulsas «Conectar Google». Si la cuenta es de un colegio, una universidad o el trabajo, quien la administra puede impedirlo.
3. **IA, si quieres.** En Ajustes, pestaña IA.
4. **Ciudad.** En Ajustes, pestaña Tiempo, o en la pantalla Tiempo. También puedes usar la ubicación del Mac.
5. **Cursos.** En la pestaña Cursos, «Añadir un curso». Con cursos ya puestos, en Ajustes, pestaña Cursos.
6. **Que se abra sola.** Bob-0 no se abre al encender el Mac hasta que marques Ajustes > General > «Abrir al iniciar sesión».

## Privacidad

- Al conectar solo pide permisos de lectura. El de enviar correo se pide aparte, la primera vez que pulsas «Enviar».
- No hay servidor propio, ni estadísticas, ni registros. La app habla con Google, con la IA que conectes, con Open-Meteo para el tiempo y, si usas tu ubicación, con Apple.
- Las claves y los permisos van al llavero. Lo leído se guarda en tu Mac.
- A la IA solo se le envía algo cuando preguntas o le pides un borrador (y «Hola» al comprobar la clave).
- Con Atoll abierto, también recibe el texto de cada aviso.

Todo el detalle en [docs/PRIVACIDAD.md](docs/PRIVACIDAD.md), y [cómo quitar la app del todo](docs/PRIVACIDAD.md#para-quitarla-del-todo).

## Qué no hace todavía

- No escribe correos nuevos ni reenvía, no adjunta archivos, no responde a todos.
- No crea ni cambia eventos y no entrega tareas.
- Una sola cuenta de Google.
- Coursera no tiene API para alumnos: no hay progreso automático ni entregas. Las fechas llegan si tienes su calendario en Google Calendar.
- No se puede crear ni importar un plan de estudio desde la app.
- Sin probar: solo se ha probado en macOS 15 con chip Apple; en versiones posteriores y en Intel, no. Tampoco la mascota con varias pantallas o con VoiceOver.

## Compilar desde el código

El código usa el nombre interno «Nimbus». Necesitas un Mac con chip Apple, Xcode 16, [Homebrew](https://brew.sh/) y un certificado «Apple Development».

```sh
git clone https://github.com/YAGOHEHE/bob-0 && cd bob-0
brew install xcodegen
scripts/install.sh      # compila, firma y la deja en Aplicaciones
```

Para poner los widgets, abre Bob-0 una vez, haz clic derecho en el escritorio > «Editar widgets» y busca Bob-0.

Para hacer el instalador sin certificado, y sin widgets, `scripts/publicar.sh`.

Las pruebas, `--render` (dibuja las pantallas en PNG sin abrir ventanas) y `--sample` (arranca con datos de ejemplo) están en [docs/DESARROLLO.md](docs/DESARROLLO.md).

## Créditos y licencia

El código tiene licencia [MIT](LICENSE). La letra y las fotos del cielo tienen la suya, y el tiempo viene de [Open-Meteo](https://open-meteo.com/). Todo en [docs/CREDITOS.md](docs/CREDITOS.md). Bob-0 es independiente de Google, Coursera, Anthropic, MiniMax y Atoll.

## In English

Bob-0 is a free macOS 15 menu bar app that reads Google Calendar, Classroom and Gmail and tells you what needs you today. The interface is in Spanish only. To use it with your own accounts you must create your own Google Cloud OAuth credentials ([guide, in Spanish](docs/CONECTAR-GOOGLE.md)); you can try it with sample data first. The AI features are optional and use your own Claude or MiniMax API key, which you pay for. The download is not notarized, does not include the widgets and has not been tested on a real Intel Mac. MIT license for the code.
