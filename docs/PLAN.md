# Bob-0 0.1

Asistente personal para macOS 15, uso personal, una cuenta de Google. Vive en la barra de menús. Lo único que escribe en las cuentas es una respuesta de correo, y solo al pulsar «Enviar». No borra nada.

Este es el documento interno de diseño: el código usa el nombre «Nimbus». Para usar la app, mira el [README](../README.md).

## Normas para todo el código
- Identificadores en inglés, comentarios en español y solo donde expliquen un porqué. Textos de la interfaz en español de España, de tú, frases cortas y literales, sin emojis ni guiones largos. Nunca «bienvenido/a» ni nada que suponga el género de quien lo usa.
- Sin dependencias externas. Swift 5 mode, macOS 15, SwiftUI y AppKit. Los tipos de `Kit/Sources/*/Model`, `DayPlan.swift`, `Notice.swift`, `Storing.swift`, `Contracts.swift` y la parte pública de `AppModel.swift` son el contrato: no se cambian sin avisarlo.
- Privacidad: ningún registro (`print`, `os_log`, errores) lleva tokens, asuntos, nombres, direcciones ni títulos. Los tokens solo en el llavero. El cuerpo de los correos no se pide, y el extracto (`MailItem.snippet`) vive solo en memoria: nunca en `snapshot.json` ni en `widget.json`.
- Honestidad: no se afirma lo que no se sabe. Si una fuente no se ha podido leer, se dice; un calendario vacío o una fuente caída nunca se presentan como «no tienes nada». Los datos de ejemplo llevan siempre la etiqueta «Ejemplo».
- La hora y el calendario se inyectan (`now`, `Calendar`): nada de `Date()` dentro de las reglas.

## Núcleo (`NimbusCore`)
- `DayPlanner: DayPlanning`. Fuera los eventos rechazados. Los marcados como disponibles se ven pero no ocupan. Huecos de 30 min o más entre la hora actual (o las 8:00) y las 22:00, uniendo eventos solapados. `next`: el siguiente evento con hora que no haya empezado.
- `attention`, de más a menos urgente: entrega que vence hoy, entrega pasada sin entregar (hasta 7 días), entrega en 48 h, correo que te necesita, invitación sin responder. Las fechas de Coursera son orientativas: no entran ahí, ni ocupan ni chocan.
- La tarea de Hoy es una sola: primero la que aún llega a tiempo (hoy o en 48 h), después la vencida más reciente, luego el resto por fecha y al final las que no tienen.
- Correo que te necesita: directo, no masivo, el último mensaje del hilo no es tuyo, sin leer o importante, 14 días como mucho, y remitente que no sea `no-reply` o similar.
- `headline` y `detail`: una frase cada uno. Ejemplos: «2 cosas te necesitan» / «Luego, Física a las 15:30.»; «Nada te necesita» / «Libre hasta las 18:00.» Con una fuente caída, el detalle lo dice: «No he podido leer Classroom.» Singular y plural correctos.
- `suggestion`: el primer curso sin pausar cuya lección cabe en el hueco actual, solo si hoy no vence nada sin entregar.
- `pose`: `offline` si ninguna fuente responde, `needsYou` si hay algo de hoy o pasado, `calm` en otro caso.
- `GreetingRule` y `ReturnDetector`: siguen la lógica y todas las pruebas de `docs/diseno/avisos-demo.swift` (`saludo`, `Regreso`, `--logica`). El día empieza a las 5:00.
- `NoticeDecider: NoticeDeciding`. Un aviso como mucho, y 10 min entre avisos salvo «sal ya». Nada en horas de silencio ni con `mutedUntil` en el futuro (el saludo tampoco). Tipos: salir en 10 min (evento ocupado que empieza en 1 a 10 min), entrega (por la mañana del día y 3 h antes), correo nuevo que te necesita (solo el más reciente), curso que cabe en el hueco (una vez al día como mucho), fuente que pide reconectar (una vez). El `id` incluye la etapa. Saludo con nombre si lo hay: «Buenos días, Alex».
- `FileStore: Storing`: JSON en una carpeta que se le pasa, escritura atómica, permisos 0600, archivo corrupto = como si no existiera. Guarda también `WidgetDeck`.
- `SampleData.snapshot(now:calendar:)` y `SampleData.courses`: un día creíble con García, Cálculo, Física y varios cursos de matemáticas inventados.

## Google (`NimbusGoogle`)
- `ClientFile`: lee el JSON de tipo «Desktop app» (clave `installed`). Si es de tipo `web`, lo explica.
- `GoogleAuth: TokenProviding` (actor): PKCE S256, `state`, escucha en 127.0.0.1 con puerto libre solo mientras se da el permiso, una petición válida, 5 min de tope, cancelable, página de vuelta en español. Abrir el navegador se inyecta. Renovación única aunque la pidan varios a la vez. `invalid_grant` pide reconectar. `disconnect` retira el permiso en Google y borra del llavero aunque no haya red. Llavero detrás de un protocolo para probarlo.
- `MailSender`: lo único que escribe. Borrador en el hilo y `drafts.send`, que se llama una vez como mucho por envío; `gmail.compose` se pide con `GoogleAuth.authorizeSending()`, nunca al conectar.
- `GoogleReader: GoogleReading`: Calendar (calendarios visibles, desde el lunes y 14 días adelante, `singleEvents`), Classroom (cursos activos, tareas y su estado; las fechas vienen en UTC), Gmail (hilos de la bandeja de los últimos 14 días, sin promociones, redes, foros ni avisos de Classroom, máximo 40, formato `metadata` con las cabeceras justas). Paginación, reintento con espera ante 429 y 5xx, un solo reintento tras 401. Distingue permiso no concedido, API sin activar, sin conexión y permiso caducado. Coursera: evento cuyo calendario, enlace o descripción apunta a coursera.org.

## App
- Icono de la barra: los dos puntos según `pose`, monocromos (template), sin texto salvo «ahora mismo» algo en 10 min.
- Ventana normal, sin título y a sangre: Hoy, Semana, Cursos, Tiempo y el personaje, que pregunta y responde. Lo que enseña lo deciden y lo redactan las funciones puras de `NimbusCore/Board`; `WindowModel` lo junta con lo que hace la persona, y las vistas (`App/Window`) solo dibujan. Lo decidido en la ventana (hecho, reservas, borradores) va a `work.json` y no sale del Mac, salvo al llevarlo al iPad (los borradores, ni entonces).
- Curso nuevo: un evento de Coursera («… -- Nombre») de un curso sin apuntar lo propone en Cursos (`CourseProposal`); los apuntados y los descartados van a `settledCourses` (100 como mucho), que se vacía al desconectar.
- Ajustes: tu nombre, nombre del personaje, saludo y horas, avisos en la muesca, horas de silencio, cuentas y su estado, cursos (varios, ordenables), abrir al iniciar sesión, la mascota, borrar datos.
- Muesca: los avisos salen por Atoll si está abierto y deja (`docs/ATOLL.md`). Si no, los dice la mascota si está a la vista. Si tampoco, o si en Ajustes se elige «La muesca, sin Atoll», salen en la ventana propia portada de `docs/diseno/avisos-demo.swift`; sin muesca o en otra pantalla, pegada arriba al centro.
- iPad: lo suyo va en `iPad/` y lo que solo existe en el Mac, en los archivos `+Mac` y en las carpetas que `project.yml` deja fuera de `BobPad`. Lo demás de `App`, `Kit` y `Widgets` es común.
- Mascota (`App/Mascot`): `MascotController` es su ventana y `MascotLink` la conecta con la app. No sale sin cuenta y sin ejemplo. Ánimo: preocupada si el permiso ya no vale o no se ha podido leer nada; dormida en silencio; contenta si todo está leído y nada te necesita hoy (las clases que queden no cuentan); si no, despierta. Sin comprobar en pantalla: el globo en vivo, la mirada hacia la muesca, VoiceOver, varios escritorios y pantallas, ⌘H y el gasto con la app entera.
- Widgets: doce (Lo siguiente, Hueco libre, Tu día, Alguien te espera, Entrega, Cuenta atrás, Bob-0, Tiempo, Pregúntame, Hoy, Curso y Semana). Solo minutos u horas, nunca segundos. Dicen «Leído a las…» si lo leído tiene más de 2 h.
  - La app decide y escribe (`WidgetDeckMaker`, `WidgetPublisher`): un `WidgetDeck` con lo de cada hora hasta el final de mañana, el cielo ya revelado, y recarga solo los que cambian. El widget elige y dibuja (`Widgets/`).
  - «Lección hecha» deja un archivo en `pulsaciones/` y avisa con una notificación Darwin vacía; la app lo apunta (ajustes, deck con su id en `applied`, borrar el archivo).
  - Enlaces: solo `WidgetLink` (`nimbus://panel/…`). Los puede abrir cualquiera, así que solo llevan a un sitio.

## Comprobar sin molestar
Nunca se ponen ventanas en la pantalla de la persona. Para ver la interfaz: `Bob-0 --render <carpeta> [prefijo]` dibuja cada vista en PNG desde una ventana que no se muestra. Se ejecuta el binario de `build/dd/Build/Products/Debug` (sin sandbox).

## IA
- `Kit/Sources/NimbusAI`, la pestaña «IA» de Ajustes y la pantalla de preguntar: clave de API de Claude o de MiniMax en el llavero, permisos por fuente, tope al mes. Detalles en `docs/IA.md`.
- `AppEnvironment.aiStore` y `aiKeys` son únicos: Ajustes y las preguntas usan los mismos.
- La conversación se olvida (`reset()`) al desconectar Google y al entrar o salir del ejemplo. Al aceptar una propuesta se vuelve a comprobar con `Proposal.holds(in:courses:taken:now:calendar:)`.
- Las pruebas usan respuestas simuladas.
