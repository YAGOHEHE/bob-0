# Privacidad

No hay servidor propio, ni estadísticas, ni registros. La app habla con Google, con la IA que conectes en Ajustes y, si eliges una ciudad o usas tu ubicación, con Open-Meteo para el tiempo. Con tu ubicación, también con Apple para saber el nombre de la ciudad ([detalle](TIEMPO.md)).

## Google

- Al conectar solo pide permisos de lectura. El de enviar (`gmail.compose`) se pide aparte, la primera vez que pulsas «Enviar».
- Lo único que escribe es la respuesta que envías: un borrador en su hilo, enviado una sola vez tras 5 segundos para deshacer. Solo borra ese borrador si sabe que no ha salido. No toca el calendario ni Classroom.
- El cuerpo de los correos no se pide: remitente, asunto, cabeceras y el extracto que da Gmail. El extracto se queda en memoria: no se escribe en disco ni llega a los widgets, y la IA solo lo recibe si le das permiso para ver los correos.

## Lo que se guarda en tu Mac

- Los tokens, la dirección de la cuenta, tu archivo de credenciales y la clave de la IA van al llavero.
- Lo leído y los ajustes van en archivos que solo puede leer tu usuario, dentro del contenedor de la app.
- Lo que decides en la ventana (tareas hechas, reservas, borradores) no sale del Mac.

## Widgets

Solo existen si compilas la app con tu certificado; la descarga no los lleva.

Reciben aparte, en la carpeta del grupo de la app, lo que enseñan (puede incluir asuntos y títulos), sin enlaces, direcciones ni identificadores de Google, extractos ni borradores. También las fotos del cielo y, hasta que la app las apunta, las lecciones pulsadas. Al desconectar, lo de la cuenta se quita de ahí al momento.

## IA

Es opcional. Solo se envía algo cuando haces una pregunta o pides un borrador (al comprobar la clave se manda «Hola»). Va al proveedor que hayas elegido, con los datos de las casillas que tengas marcadas. Con MiniMax, la de correos viene sin marcar. Qué se envía exactamente y qué hace cada empresa con ello: [IA.md](IA.md).

## Atoll

Si [Atoll](https://github.com/Ebullioscopic/Atoll) está abierto en tu Mac, se le da el texto de cada aviso (nunca el asunto ni el texto de un correo). Mientras el aviso está puesto, Atoll lo guarda sin cifrar y lo difunde por el sistema. En Ajustes puedes elegir que los avisos salgan sin él. Detalle en [ATOLL.md](ATOLL.md).

## Borrar

«Desconectar y borrar datos» retira el permiso y borra los tokens y lo leído. También borra lo que hayas decidido en la ventana. Se quedan tus ajustes, tus cursos, la ciudad del tiempo, el archivo de credenciales y la clave de la IA. Si Google no confirma la retirada, la app te lo dice y puedes quitarlo en <https://myaccount.google.com/permissions>.

## Para quitarla del todo

1. En Ajustes > General, desmarca «Abrir al iniciar sesión» si lo tenías marcado.
2. En Ajustes > Cuentas, pulsa «Desconectar y borrar datos».
3. En Ajustes > IA, pulsa «Quitar…» en la clave de cada IA que hayas conectado.
4. Sal de Bob-0 y lleva la app a la Papelera.
5. En el llavero quedan tus credenciales de Google (el archivo que elegiste). Ábrelo con «Acceso a Llaveros», busca `local.nimbus` y borra lo que salga.
6. En la carpeta de la app quedan los ajustes, los cursos y la ciudad del tiempo. En el Finder, Ir > Ir a la carpeta, `~/Library/Containers`, y borra la de Bob-0 (`local.nimbus.app`). Si la compilaste con widgets, borra también la suya y, en `~/Library/Group Containers`, la que acaba en `.local.nimbus`.
