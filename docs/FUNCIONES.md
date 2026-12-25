# Qué hace Bob-0

Aquí está lo que hace cada parte de la app, con sus límites. Los datos de las imágenes son inventados. Para instalarla, ve a [Descargar e instalar](../README.md#descargar-e-instalar). Lo que sigue es la app del Mac; lo que cambia en el iPad está [al final](#en-el-ipad).

Bob-0 está en la barra de menús como dos puntos, que cambian de postura según cómo va el día. Al pulsarlos se abre la ventana; mientras está abierta, la app sale también en el Dock. Con el botón derecho puedes actualizar, silenciar una hora, esconder la mascota, abrir Ajustes o salir.

## Hoy

Lo siguiente que tienes, la tarea que toca y quién espera tu respuesta. Pulsa «Empezar» para hacer la tarea con su tiempo y «Hecho» al acabar (o botón derecho sobre la tarjeta). «Hecho» se apunta solo en Bob-0: en Classroom la entregas tú. También puedes responder el correo. La respuesta sale tras 5 segundos en los que puedes deshacer.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="imagenes/hoy-oscuro.webp">
    <img src="imagenes/hoy-claro.webp" width="800" alt="Pantalla Hoy: Física a las 15:30 en el aula 12, la tarea «Problemas del tema 7» con el botón Empezar, una pregunta de García que espera respuesta, el personaje y el campo para preguntar">
  </picture>
</p>

## Semana

Los siete días, con lo que vence y lo que se pisa. Si le pides que planifique la semana, propone ratos para las entregas. Los ratos reservados se quedan en Bob-0: no se crean en Google Calendar.

<p align="center">
  <img src="imagenes/semana.webp" width="800" alt="Pantalla Semana: de lunes a domingo con las clases, ratos propuestos con borde discontinuo, un choque el jueves con el botón Resolver y abajo los botones Quitar y Reservar">
</p>

## Cursos

Los cursos que haces por tu cuenta, con sus lecciones. El avance lo apuntas tú. Si el curso tiene fecha, te dice cuántas lecciones hacen falta para llegar. Si en tu calendario sale una fecha de Coursera de un curso que no tienes apuntado, te pregunta si lo añades.

<p align="center">
  <img src="imagenes/cursos.webp" width="800" alt="Pantalla Cursos: Álgebra lineal en grande, con 14 de 32 lecciones y el botón «Lección 15 hecha», y otros dos cursos al lado">
</p>

## Tiempo

El cielo de tu ciudad, hora a hora y los próximos días. Cruza la previsión con tu calendario y avisa de cosas como «Llueve al salir». Arrastra el sol para ver otra hora.

<p align="center">
  <img src="imagenes/tiempo.webp" width="800" alt="Cuatro vistas de la pantalla Tiempo: 19 grados con nubes y claros, 13 grados de noche, 3 bajo cero con nieve y 9 grados con niebla, cada una con una frase y los próximos días">
</p>

<p align="center"><em>El tiempo de esta imagen es inventado: no son datos de Open-Meteo.</em></p>

## Preguntar

Escribe en «Pregúntame algo», en Hoy, o pulsa el personaje (⌘K).

Las preguntas que propone la propia pantalla, como «¿Qué hago ahora?», las contesta Bob-0 con reglas fijas, sin IA.

Para preguntar con tus palabras o pedir un borrador de respuesta hace falta conectar una IA: **Claude** o **MiniMax**. Tú pones la clave de API y tú pagas lo que gaste, directamente a la empresa. Hay un tope al mes (5 USD si no lo cambias) y tú marcas qué datos puede ver.

La IA contesta y propone: un borrador, un rato para estudiar, marcar algo como hecho o aceptar o rechazar una invitación (que respondes en Google Calendar). No envía nada por su cuenta. Lee cada propuesta antes de fiarte. Más en [IA.md](IA.md): cómo conseguir la clave, qué se envía y cuánto cuesta.

<p align="center">
  <img src="imagenes/preguntar.webp" width="800" alt="Pantalla Preguntar: la IA dice «Te propongo un rato para el informe» y debajo hay tres propuestas con los botones Reservar, Revisar y Marcar, y el coste aproximado">
</p>

## Avisos en la muesca y mascota

Bob-0 te avisa cuando hay que salir, vence una entrega, llega un correo que te necesita, te cabe una lección o hay que volver a conectar. También te dice cómo ha acabado un envío y te saluda al volver. El aviso de salir llega cuando faltan 10 minutos para el evento: no calcula cuánto tardas en llegar. Por defecto no hay avisos de 22:30 a 7:30.

Si tienes abierta [Atoll](https://github.com/Ebullioscopic/Atoll), otra app que usa la muesca, los avisos salen por ella (se cambia en Ajustes > Avisos). Si no, o si Atoll no puede, los dice la mascota cuando está a la vista. Si tampoco, salen en una ventana propia: en la muesca o, en un Mac sin ella, arriba en el centro ([detalles](ATOLL.md)).

<p align="center">
  <img src="imagenes/muesca.webp" width="432" alt="Tres avisos en la muesca: «Sal en 10 minutos», «Entrega a las 23:59» y «Buenos días, Alex»">
</p>

La mascota es Bob-0 suelto por el escritorio. La arrastras donde quieras y se asoma por encima de la ventana de delante. Sale cuando has conectado una cuenta o estás viendo el ejemplo, y se esconde mientras tienes delante la ventana de Bob-0. Se apaga en Ajustes o con el botón derecho.

<p align="center">
  <img src="imagenes/mascota.webp" width="360" alt="La mascota de Bob-0 en el escritorio con un globo que dice «Sal en 8 minutos. Física, aula 12»">
</p>

## Doce widgets

**No van en la descarga.** macOS solo deja que funcionen en una app firmada con una cuenta de desarrollo de Apple. Para tenerlos, [compila Bob-0](../README.md#compilar-desde-el-código) con un certificado gratuito «Apple Development».

Son: Lo siguiente, Hueco libre, Tu día, Alguien te espera, Entrega, Cuenta atrás, Bob-0, Tiempo, Pregúntame, Hoy, Curso y Semana. Desde «Curso» apuntas la lección sin abrir la app. Ninguno envía nada ni pregunta a la IA.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="imagenes/widgets-oscuro.webp">
    <img src="imagenes/widgets-claro.webp" width="800" alt="Los doce widgets de Bob-0: próxima clase, hueco libre, el día, quién espera respuesta, entrega de hoy, 12 días para un examen, el personaje, el tiempo, preguntar, el resumen de hoy, un curso y la semana">
  </picture>
</p>

## Atajos

⌘1 a ⌘4 cambian de pantalla, ⌘K pregunta, ⌘R actualiza y ⌘, abre Ajustes.

## En el iPad

Es la misma app: Hoy, Semana, Cursos, Tiempo, Preguntar y las respuestas de correo, en vertical y en apaisado. No se descarga: se compila siguiendo [IPAD.md](IPAD.md). Ahí está también [qué se ha probado](IPAD.md#qué-se-ha-probado).

<p align="center">
  <img src="imagenes/ipad/preguntar.webp" width="360" alt="Preguntar en el iPad: Bob-0 responde «El jueves, tras Historia.» y propone reservar un rato para el informe de laboratorio">
</p>

Lo que hace distinto del Mac:

- **No hay** barra de menús, muesca, mascota suelta, Atoll ni abrir al iniciar sesión.
- **Gestos.** Deslizando a los lados se cambia de pantalla, menos en Tiempo, donde se arrastra el sol. Deslizando los ojos hacia arriba en Hoy se abre Preguntar. Deslizando hacia abajo en Hoy se actualiza.
- **Ajustes.** Se abren desde Preguntar, con el botón de ajustes de arriba, al lado de la X.
- **Avisos.** Son notificaciones de iPadOS y vienen apagados: se activan en Ajustes > Avisos. Avisan 10 minutos antes de un evento, el día de cada entrega, cuando te cabe una lección y dos días antes de que caduque la app. De correo nuevo no hay avisos: se ve al abrir Bob-0.
- **Lectura.** Lee al abrir la app. Con ella cerrada, iPadOS decide si la deja leer y cuándo.
- **Respuestas.** Si sales de la app durante los 5 segundos para deshacer, la respuesta no sale. Al volver te lo dice.
- **Modo reloj.** Entra solo con la app abierta a pantalla completa y el iPad apaisado y enchufado. Sin enchufar, con el botón «Modo reloj», que sale en Hoy con el iPad apaisado. Enseña la hora y lo siguiente. Con una tarea en marcha enseña lo que queda, con una de dos caras: cada tarea nueva usa la otra. No deja que la pantalla se apague, y en las horas de silencio baja el brillo. Se sale con «Salir» (toca la pantalla para verlo), girando el iPad o, si entró solo, desenchufando.
- **Widgets.** Los mismos doce, en la pantalla de inicio.
- **Plan de estudio.** Si un curso tiene uno, llega con lo que traes del Mac. No se puede crear ni importar desde la app, ni en el Mac ni en el iPad.
