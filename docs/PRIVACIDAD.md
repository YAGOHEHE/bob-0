# Privacidad

No hay servidor propio, ni estadísticas, ni registros. La app habla con Google, con la IA que conectes en Ajustes y, si eliges una ciudad o usas tu ubicación, con Open-Meteo para el tiempo. Con tu ubicación, también con Apple para saber el nombre de la ciudad ([detalle](TIEMPO.md)).

## Google

- Al conectar solo pide permisos de lectura. El de enviar (`gmail.compose`) se pide aparte, la primera vez que pulsas «Enviar».
- Lo único que escribe es la respuesta que envías: un borrador en su hilo, enviado una sola vez tras 5 segundos para deshacer. Solo borra ese borrador si sabe que no ha salido. No toca el calendario ni Classroom.
- El cuerpo de los correos no se pide: remitente, asunto, cabeceras y el extracto que da Gmail. El extracto se queda en memoria: no se escribe en disco ni llega a los widgets, y la IA solo lo recibe si le das permiso para ver los correos.

## Lo que se guarda en tu Mac

- Los tokens, la dirección de la cuenta, tu archivo de credenciales y la clave de la IA van al llavero.
- Lo leído y los ajustes van en archivos que solo puede leer tu usuario, dentro del contenedor de la app.
- Lo que decides en la ventana (tareas hechas, reservas, borradores) no sale del Mac, salvo si llevas tus cosas a tu iPad. Los borradores no van ni entonces.

## Llevar a tu iPad

Solo pasa cuando pulsas «Llevar a mi iPad». No hay servidor: el Mac hace un archivo `.bob0` y lo manda por AirDrop.

- **Cómo va cifrado.** AES-256, con una clave nueva cada vez. La clave no va en el archivo: está solo en el código QR, que el iPad lee con la cámara y que se quita al pulsar «Ya está» o a los 5 minutos. Antes de enseñarlo, el Mac necesita el identificador de iOS de tu proyecto de Google.
- **El archivo** se borra en el Mac cuando AirDrop responde, si cancelas, si cierras la ventana o la app, o a los 5 minutos; y en el iPad, nada más abrirlo.
- **Qué viaja.** Cursos y lo que llevas de cada uno; lo marcado como hecho, pospuesto, visto o contestado; los envíos que se intentaron (sin su texto); las reservas (con el título de la tarea); algunos ajustes (tu nombre, horas, aspecto), la ciudad del tiempo si la has elegido a mano, los ajustes de la IA, la dirección de la cuenta, el identificador de iOS y una segunda clave, distinta de la del QR, reservada para igualar los dos aparatos más adelante. Las dos partes guardan esa clave en el llavero.
- **La clave de la IA** solo viaja si marcas «Llevar también la clave de la IA», que viene sin marcar.
- **Qué no viaja.** Los permisos y tokens de Google (el iPad pide los suyos), el archivo de credenciales del Mac, los correos, eventos y entregas leídos, los borradores y los envíos que no han salido, el gasto de la IA, y lo que es solo del Mac (muesca, mascota, Atoll).
- En el iPad, traer un segundo archivo junta las dos cosas, no pisa. Si allí hay cosas de otra cuenta, no se importa. Si el Mac no tenía ninguna cuenta de Google conectada, el archivo no dice de quién es y se junta igual. El Mac y el iPad anotan en `sync.json` cuándo cambió cada cosa (también lo borrado, 30 días) para juntarlo bien.

**«He perdido el iPad»** retira el permiso de Google (afecta también al Mac, que te pedirá conectarlo otra vez) y cambia la segunda clave. No borra nada del Mac, ni puede borrar lo que ya está en el iPad. Si se llevó la clave de la IA, hay que quitarla en la web de tu proveedor. El Mac tiene que estar conectado a Google: si no lo está, te lo dice y puedes quitar el permiso en <https://myaccount.google.com/permissions>.

Google retira el permiso a los dos aparatos a la vez. Por eso, una vez que has llevado algo a un iPad, «Desconectar y borrar datos» en el Mac avisa antes de que también desconecta el iPad. En cambio, si solo cambias de archivo de credenciales o de cuenta en el Mac, el permiso de antes se borra de aquí pero no se retira en Google, para no dejar fuera al iPad sin decirlo. Si no lo quieres, quítalo en esa misma página.

## Lo que se guarda en tu iPad

- Las claves y tokens van al llavero del iPad; lo demás, a archivos dentro de la app.
- Lo que enseñan los widgets (puede incluir asuntos y títulos, pero no claves ni cuerpos de correo) se copia al grupo compartido del llavero del iPad.
- Los avisos programados (títulos de eventos y tareas, sin asuntos de correo) quedan en iPadOS. Si los avisos están encendidos se decide en cada aparato.
- Para instalar y renovar la app, `scripts/prepara-ipad.sh` guarda en tu Mac, en `~/Library/Application Support/Bob-0 iPad` (solo tu usuario), tu equipo de Apple, el identificador del iPad, una copia del proyecto, la fecha de caducidad y un registro. No sale del Mac salvo lo que Xcode pide a Apple al firmar.

## Widgets

Solo existen si compilas la app con tu certificado; la descarga no los lleva.

En el Mac reciben aparte, en la carpeta del grupo de la app, lo que enseñan (puede incluir asuntos y títulos), sin enlaces, direcciones ni identificadores de Google, extractos ni borradores. También las fotos del cielo y, hasta que la app las apunta, las lecciones pulsadas. Al desconectar, lo de la cuenta se quita de ahí al momento.

## IA

Es opcional. Solo se envía algo cuando haces una pregunta o pides un borrador (al comprobar la clave se manda «Hola»). Va al proveedor que hayas elegido, con los datos de las casillas que tengas marcadas. Con MiniMax, la de correos viene sin marcar. Qué se envía exactamente y qué hace cada empresa con ello: [IA.md](IA.md).

## Atoll

Si [Atoll](https://github.com/Ebullioscopic/Atoll) está abierto en tu Mac, se le da el texto de cada aviso (nunca el asunto ni el texto de un correo). Mientras el aviso está puesto, Atoll lo guarda sin cifrar y lo difunde por el sistema. En Ajustes puedes elegir que los avisos salgan sin él. Detalle en [ATOLL.md](ATOLL.md).

## Borrar

«Desconectar y borrar datos» retira el permiso y borra los tokens y lo leído. También borra lo que hayas decidido en la ventana. Se quedan tus ajustes, tus cursos, la ciudad del tiempo, el archivo de credenciales y la clave de la IA. Si Google no confirma la retirada, la app te lo dice y puedes quitarlo en <https://myaccount.google.com/permissions>.

En el iPad es «Desconectar este iPad», en Ajustes > Este iPad. Borra de ese iPad los tokens, lo leído y lo decidido, y no retira el permiso en Google. Se quedan los ajustes, los cursos, la ciudad, el identificador de Google y la clave de la IA. Lo que hay en el llavero del iPad no se borra al borrar la app: quita antes la clave de la IA en Ajustes > Pienso con.

## Para quitarla del todo

En el Mac:

1. En Ajustes > General, desmarca «Abrir al iniciar sesión» si lo tenías marcado.
2. En Ajustes > Cuentas, pulsa «Desconectar y borrar datos».
3. En Ajustes > IA, pulsa «Quitar…» en la clave de cada IA que hayas conectado.
4. Sal de Bob-0 y lleva la app a la Papelera.
5. En el llavero quedan tus credenciales de Google (el archivo que elegiste). Ábrelo con «Acceso a Llaveros», busca `local.nimbus` y borra lo que salga.
6. En la carpeta de la app quedan los ajustes, los cursos y la ciudad del tiempo. En el Finder, Ir > Ir a la carpeta, `~/Library/Containers`, y borra la de Bob-0 (`local.nimbus.app`). Si la compilaste con widgets, borra también la suya y, en `~/Library/Group Containers`, la que acaba en `.local.nimbus`.
