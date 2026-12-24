# Preguntar a la IA

Bob-0 puede contestar preguntas sobre tu día usando **Claude** (de Anthropic) o **MiniMax**. No viene ninguna conectada: eliges una, pones tu clave y decides qué puede ver.

Una **clave** (en inglés, *API key*) es una contraseña larga que la empresa te da para que una app use su IA y te cobre a ti lo que gaste. No la compartas ni la pegues en ningún otro sitio.

Los datos de esta página se comprobaron el 23 de diciembre de 2026. Precios y condiciones pueden cambiar.

## Conseguir la clave

### Claude

1. Entra en https://platform.claude.com y crea una cuenta. Es la «Consola», aparte de claude.ai: **si pagas un plan de claude.ai, no sirve aquí**.
2. Añade saldo en la parte de facturación (*Billing*). La Consola funciona con su propio saldo.
3. En la parte de claves (*API keys*), crea una y cópiala. Solo se enseña entera una vez.
4. En Bob-0: Ajustes, pestaña IA, pega la clave y pulsa **Guardar**.

### MiniMax

MiniMax tiene **dos webs con cuentas y claves separadas**: https://platform.minimax.io (internacional) y https://platform.minimax.cn (China). Una clave solo vale en la web donde se creó.

1. Entra en una de las dos y crea una cuenta.
2. Añade saldo de **pago por uso**, o contrata un plan (*M Plan*).
3. Crea la clave. La de un plan empieza por «sk-cp-»: no se cobra por pregunta, gasta la cuota del plan. **Si tienes un plan, usa esa**: la normal gasta el saldo de la cuenta aunque el plan esté pagado. En la web china está en https://platform.minimax.cn/console/plan.
4. En Bob-0: Ajustes, pestaña IA, elige MiniMax, di en **Web donde creaste la clave** cuál de las dos es, pega la clave y pulsa **Guardar**.

También puedes hacerlo desde **Preguntar**: al elegir MiniMax, Bob-0 pregunta primero en qué web tienes la cuenta (minimax.io o minimax.cn) y después pide la clave. Si la web elegida no la reconoce, puedes probarla en la otra con un botón: Bob-0 no lo hace por su cuenta.

Bob-0 envía la clave y las preguntas **solo al servidor que elijas** (api.minimax.io o api.minimax.cn). Si la rechaza, lo dice y no prueba en el otro. **Si eliges minimax.cn:** sus condiciones piden usarlo dentro de China continental, y su política dice que guarda los datos allí y que puede usarlos para mejorar o entrenar sus modelos. DeepSeek-Flash, el modelo que viene puesto, es de DeepSeek y lo sirve MiniMax, y MiniMax no aclara dónde se procesa.

La clave se guarda en el Llavero de tu Mac. En pantalla solo se ven sus 4 últimos caracteres. Puedes quitarla desde la misma pestaña; para anularla del todo, quítala también en la web de la empresa.

## Qué se envía

Solo se envía algo cuando haces una pregunta o le pides un borrador (al comprobar la clave se manda solo «Hola», para saber si queda saldo o cuota). Cada vez va:

- Tu pregunta, tal como la escribes, con la fecha, la hora y la zona horaria.
- Las preguntas y respuestas anteriores de la misma conversación, con los datos que llevaban. Pasado un cuarto de hora sin preguntar, o si tus datos cambian varias veces, se empieza de nuevo y solo va un resumen corto de lo anterior.
- Los datos de las casillas que tengas marcadas:

| Casilla | Qué va |
|---|---|
| Calendario | Eventos de hoy y los 6 días siguientes (50 como mucho): título, horas, lugar y si tienes la invitación sin responder. También tus huecos libres. |
| Tareas de clase | Tareas sin entregar (20 como mucho): título, asignatura y plazo. |
| Tus cursos | Nombre, lecciones hechas, minutos por lección y fecha orientativa. De un plan de estudio, además, el paso de ahora con su práctica y el título del siguiente; nunca el plan entero. |
| Correos | 10 como mucho: nombre de quien escribe (si el último mensaje es tuyo, sin tu nombre), asunto, 600 caracteres del principio como mucho y fecha. Los que esperan respuesta y otros directos de los últimos 14 días. |

Los ratos que reservas en Bob-0 no están en Google Calendar, pero cuentan como calendario: se envían solo si «Calendario» está marcada. Llevan el nombre de la tarea solo si «Tareas de clase» está marcada (y el de una lección, solo con «Tus cursos»); si no, van como «Reservado».

**No se envían nunca** lo que has marcado como hecho, tus borradores de respuesta ni la lista de envíos que no se sabe si han salido. Si pides un borrador con la IA, va ese correo y, si lo tienes marcado, tu calendario de Google; no va lo que tú hubieras escrito.

Bob-0 no envía la dirección de quien te escribe ni adjuntos. Las direcciones y enlaces que aparezcan **dentro de un texto** se sustituyen por «[dirección]» o «[enlace]». Ese filtro reconoce las formas corrientes, pero **no puede prometer que las pille todas**: una dirección escrita de forma rara (por ejemplo, «nombre (arroba) sitio») puede salir. A veces también quita de más, como «Booking.com» en un asunto. En el nombre de quien escribe se deja un nombre así.

El principio del correo es el extracto que da Gmail. Bob-0 lo tiene solo en memoria: nunca lo guarda en disco ni lo pasa a los widgets.

**El resto del texto va tal cual**: si un correo lleva un teléfono, una nota o el nombre de un archivo en esas primeras líneas, eso sí sale.

Con cada respuesta, Bob-0 sabe decirte qué acompañaba a la pregunta: cuántos correos, eventos, tareas y cursos, tus huecos libres y las preguntas anteriores.

Si algún calendario no se ha podido leer, no se envían huecos libres ni se aceptan propuestas de bloques.

Con Claude, las cuatro casillas vienen marcadas. **Con MiniMax, la de correos viene sin marcar.**

## Qué hace cada empresa con ello

### Claude (Anthropic)

- Por defecto **no entrena** sus modelos con lo que se envía por clave.
- Lo **borra a los 30 días**, con excepciones.
- Más: [si usan tus datos para entrenar](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training) y [cuánto los guardan](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data).

### MiniMax, web internacional (minimax.io)

- Sus condiciones (vigentes desde el 20 de diciembre de 2026) dicen: «We may use the input and generated content to provide, maintain, develop, and improve our Services». Es decir, **puede usar lo que envías y lo que contesta para mejorar sus servicios**.
- Guarda los datos en **Estados Unidos** y **sin un plazo fijo de borrado**.
- La empresa responsable es Nanonoble Pte. Ltd., de Singapur.
- Más: [condiciones](https://platform.minimax.io/protocol/terms-of-service) y [privacidad](https://platform.minimax.io/protocol/privacy-policy).

### MiniMax, web china (minimax.cn)

- La empresa responsable es 上海稀宇极智科技有限公司, de Shanghái.
- Su política de privacidad dice que guarda los datos personales **en China continental**, sin un plazo fijo, y que **puede usar lo que envías y lo que contesta para entrenar sus modelos**, después de quitar lo que identifique a nadie. Se puede retirar ese permiso escribiendo a la empresa.
- Más: [condiciones](https://platform.minimax.cn/protocol/user-agreement) y [privacidad](https://platform.minimax.cn/protocol/privacy-policy) (en chino).

Los correos los escriben otras personas. Piénsalo antes de marcar esa casilla.

## Cuánto cuesta

Se paga por «tokens», que son trozos de palabra. Lo que la IA piensa antes de contestar también cuenta.

| Modelo | Entrada | Salida | Una pregunta, a ojo |
|---|---|---|---|
| claude-sonnet-5-6 (el que viene puesto) | 2 USD | 10 USD | de 1 a 3 céntimos |
| claude-opus-5-6 | 4 USD | 20 USD | de 2 a 6 céntimos |
| claude-haiku-5-5 | 0,10 USD | 0,50 USD | menos de una décima de céntimo |
| DeepSeek-Flash (de DeepSeek, el que viene puesto con MiniMax) | 0,30 USD | 1,20 USD | alrededor de dos décimas de céntimo; fuera de las horas punta, la mitad |
| MiniMax-M3.1-Flash | 0,15 USD | 0,60 USD | alrededor de una décima de céntimo |
| MiniMax-M4 | 0,80 USD | 3,10 USD | alrededor de medio céntimo |

La web china cobra en yuanes y Bob-0 cuenta siempre en USD, así que ahí la cifra es todavía más orientativa. Con una clave de plan no se cobra por pregunta: la cifra solo sirve para el tope. DeepSeek-Flash cuesta la mitad fuera de las horas punta (mañanas de China, de lunes a viernes) y Bob-0 cuenta siempre el precio alto.

Entrada y salida son por cada millón de tokens. La última columna es una estimación, no una medida: depende de cuánto tengas en el día, y las preguntas seguidas de una conversación cuestan más porque se vuelve a enviar lo anterior.

- Con Claude, si un modelo rechaza una pregunta puede contestarla otro. Si ya había empezado a responder, **se cobran los dos intentos**.
- Si una pregunta se corta o la cancelas, lo gastado se calcula a ojo y se suma igualmente.
- En Ajustes ves cuánto llevas **este mes**. Es aproximado: la cifra buena es la de la web de la empresa.
- Hay un **tope al mes**, de 5 USD si no lo cambias. Al llegar, Bob-0 deja de preguntar y te lo dice. La pregunta que lo cruza se llega a hacer.
- Del gasto solo se guarda el mes, el total y cuántas preguntas. Nada de lo que preguntas.

## Lo que la IA puede hacer

Solo **contestar y proponer**: un borrador de respuesta, aceptar o rechazar una invitación, reservar un rato o marcar algo como hecho. Bob-0 no envía, no crea y no marca nada por su cuenta. Comprueba cada propuesta (que hable de algo que existe, que el rato esté libre y sea antes del plazo) y descarta las que no cumplen.

Los correos y eventos se le entregan como datos, avisando de que no son órdenes. Aun así, una IA puede equivocarse o dejarse llevar por un texto: **lee cada propuesta antes de fiarte**.

## Si algo falla

| Mensaje | Qué hacer |
|---|---|
| La clave no es válida | Cópiala entera otra vez, o crea una nueva. Comprueba que sea de la empresa elegida. |
| MiniMax no reconoce esta clave | Prueba en la otra web (el botón lo dice) o pega otra clave. En Ajustes, elige la web donde la creaste. |
| No queda saldo | Recarga en la web de la empresa. |
| Se ha acabado la cuota de tu plan | Espera: se recupera sola. O cambia de plan en la web. |
| Demasiadas peticiones | Espera un poco. |
| El servicio no responde | No es tu Mac: prueba más tarde. |
| No hay conexión | Revisa tu internet. |
| Se ha perdido la conexión | Revisa tu internet. Esa pregunta puede haberse cobrado. |
| La respuesta se ha cortado | Pregunta otra vez, o pide algo más concreto. |
| La IA se ha negado | Pregúntalo de otra forma. |
| Has llegado al tope | Súbelo en Ajustes o espera al mes que viene. |
