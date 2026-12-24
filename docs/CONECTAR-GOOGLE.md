# Conectar Bob-0 con tu cuenta de Google

Bob-0 lee tu calendario, tus tareas de Classroom y tu correo. Para eso, Google pide que crees tu propio «proyecto» y le des a Bob-0 un archivo con sus credenciales. Se hace una vez.

Al conectar, Bob-0 solo pide permisos de lectura. Para responder correos hace falta uno más, que no se pide hasta la primera vez que pulsas **Enviar** (mira «Enviar respuestas»).

Los nombres de botones y pantallas van en inglés, como salen en la documentación de Google (consultada el 23 de diciembre de 2026). Si tu consola está en otro idioma, los verás traducidos: las traducciones no están comprobadas.

## Antes de empezar

- Usa **la misma cuenta de Google** que quieres que lea Bob-0. En modo personal, ninguna otra cuenta podrá dar el permiso.
- Si es una cuenta del colegio, la universidad o el trabajo, quien la administra puede impedirlo. Mira «Si algo falla».

## Parte 1. Crear el proyecto y el archivo (modo personal)

El modo «Personal» está pensado para apps que solo usas tú: no pide revisión de Google, no muestra el aviso de app sin verificar y el permiso no caduca a los 7 días. Fuente: [Quick setup for personal use](https://support.google.com/cloud/answer/15544987#personal-mode-onboarding).

1. Abre <https://console.cloud.google.com/auth/overview/personal> y entra con tu cuenta. Si es la primera vez, puede que Google te pida aceptar sus condiciones.
2. Elige proyecto. Si no tienes ninguno en modo personal, se crea uno solo (por defecto, `personal-mode-app`) al continuar. Si ya tienes alguno, elígelo o pulsa **Create a new project**.
3. En el tipo de aplicación (**Application type**), elige **Desktop app**. No elijas «Web application»: Bob-0 no lo admite.
4. Si aparece la casilla **Use this client for an AI-powered agent**, déjala sin marcar.
5. Marca la casilla para aceptar las condiciones del servicio.
6. Pulsa **Continue**.
7. En la ventana **OAuth client created**, pulsa **Download JSON**. Hazlo ahora: al cerrar esa ventana, Google ya no deja ver ni descargar la clave completa.
8. Apunta el nombre del proyecto. Lo necesitas en la parte 2.

El modo personal se elige una sola vez y no se puede cambiar después. Si no te deja usar esa página, ve a «Si no tienes el modo personal».

## Parte 2. Activar las tres API

Haz esto **en el mismo proyecto**. El proyecto elegido aparece en la barra superior de la consola: compruébalo en cada enlace. Fuente: [Enable Google Workspace APIs](https://developers.google.com/workspace/guides/enable-apis).

1. [Activar Google Calendar API](https://console.cloud.google.com/apis/enableflow;apiid=calendar-json.googleapis.com). Confirma el proyecto y pulsa **Enable**.
2. [Activar Google Classroom API](https://console.cloud.google.com/apis/enableflow;apiid=classroom.googleapis.com). Igual.
3. [Activar Gmail API](https://console.cloud.google.com/apis/enableflow;apiid=gmail.googleapis.com). Igual.

También puedes buscarlas en **Menu > APIs & Services > Library > Google Workspace**.

## Parte 3. Dárselo a Bob-0

La app son **los dos puntos** de la barra de menús, arriba a la derecha. Al pulsarlos se abre su ventana. Si la barra está llena y no caben, la app se queda en el Dock.

1. En la ventana, pulsa **Elegir archivo** y elige el archivo JSON que has descargado. Elegirlo no conecta todavía.
2. En la misma ventana, pulsa **Conectar Google**.
3. Se abre el navegador. Elige la misma cuenta del proyecto.
4. Google enseña los permisos, quizá con casillas. **Márcalas todas.** Si dejas alguna sin marcar, Bob-0 no podrá leer esa parte.
5. Cuando la página diga «Permiso recibido», vuelve a Bob-0. Tienes 5 minutos; si se pasan, pulsa otra vez.
6. La primera lectura tarda un poco. Al terminar, la ventana enseña tu día.
7. Bob-0 guarda las credenciales en el llavero. Puedes borrar el JSON descargado. No lo envíes a nadie ni lo subas a internet.

Lo mismo se puede hacer en **Ajustes > Cuentas**: **Elegir archivo…** (o **Cambiar…**, si ya hay uno) y, junto a **Cuenta**, **Conectar Google**.

## Enviar respuestas

Bob-0 puede mandar tu respuesta a un correo, en el mismo hilo. Solo al pulsar **Enviar**, después de 5 segundos en los que puedes deshacer, y una sola vez: si algo falla no lo reintenta solo.

El permiso de más es `https://www.googleapis.com/auth/gmail.compose`. Google lo describe como «Manage drafts and send emails» (gestionar borradores y enviar correo) y lo clasifica como restringido ([permisos de Gmail](https://developers.google.com/workspace/gmail/api/auth/scopes)). Es más amplio que lo que Bob-0 hace con él: crear un borrador con tu respuesta, enviarlo y, si el envío no llega a salir, borrar ese borrador.

### Añadirlo en Google Cloud

En el mismo proyecto de la parte 1:

1. Abre **Menu > Google Auth platform > Data Access**.
2. Pulsa **Add or Remove Scopes**.
3. Marca `https://www.googleapis.com/auth/gmail.compose`. Si no sale en la lista, pégalo en la casilla para añadir permisos a mano.
4. Guarda con **Save** ([guía](https://developers.google.com/workspace/guides/configure-oauth-consent)).

No hace falta activar ninguna API nueva: es la de Gmail de la parte 2. Con el modo personal, no está comprobado que este paso sea necesario.

### Darlo

1. La primera vez que pulses **Enviar**, tras los 5 segundos Bob-0 dice «Falta el permiso para enviar.». No ha salido nada.
2. Pulsa **Dar permiso**. Se abre el navegador.
3. Elige **la misma cuenta** que ya tienes conectada. Si eliges otra, no se cambia nada.
4. Google vuelve a pedir todos los permisos juntos: no admite añadir uno suelto en apps de escritorio ([apps instaladas](https://developers.google.com/identity/protocols/oauth2/native-app)). **Déjalos todos marcados.**
5. Vuelve a Bob-0. Empiezan otra vez los 5 segundos para deshacer y, si no lo haces, la respuesta sale.

Si dices que no, o dejas alguna casilla sin marcar, no se envía nada y Bob-0 sigue leyendo como antes. Para quitar solo este permiso hay que retirar el acceso entero en <https://myaccount.google.com/permissions> y volver a conectar.

## Si no tienes el modo personal

Fuentes: [Manage App Audience](https://support.google.com/cloud/answer/15549945), [Configure the OAuth consent screen](https://developers.google.com/workspace/guides/configure-oauth-consent), [Create access credentials](https://developers.google.com/workspace/guides/create-credentials), [cuándo no hace falta verificación](https://support.google.com/cloud/answer/13464323).

1. Crea un proyecto en **Menu > IAM & Admin > Create a Project**: escribe un nombre y pulsa **Create** ([guía](https://developers.google.com/workspace/guides/create-project)).
2. Con ese proyecto elegido, haz la parte 2.
3. Abre **Menu > Google Auth platform > Branding** y pulsa **Get Started**.
4. En **App Information**, pon el nombre que quieras y tu correo de ayuda. Pulsa **Next**.
5. En **Audience**, elige:
   - **Internal**, si sale disponible. Solo existe si tu cuenta es de una organización, y sirve solo para cuentas de ella.
   - Si no, **External**.
6. Pulsa **Next**, pon tu correo de contacto, pulsa **Next**, acepta la política de datos, pulsa **Continue** y después **Create**.
7. Solo con **External**: abre **Audience** y pulsa **Publish app** para pasar a **In production**. No lo dejes en **Testing**: en ese estado el permiso caduca a los 7 días y tendrías que volver a conectar cada semana.
8. Abre **Menu > Google Auth platform > Clients**, pulsa **Create Client**, elige **Application type > Desktop app**, ponle nombre y pulsa **Create**.
9. Descarga el JSON en la ventana que aparece al crearlo. El botón suele llamarse **Download JSON** (*sin confirmar en la documentación para esta pantalla*). Si cierras sin descargarlo, crea otro cliente.
10. Sigue con la parte 3.

Con **External** sin verificar, al dar el permiso Google mostrará un aviso de app sin verificar. Para un uso propio no hace falta verificarla. Para continuar suele haber que pulsar **Advanced** y después el enlace para ir a la app, marcado como no seguro (*nombres sin confirmar en la documentación consultada*). Hazlo solo si el proyecto es el tuyo.

## Si algo falla

- **`client_user_mismatch`**: has elegido una cuenta distinta de la que creó el proyecto.
- **`org_internal`**: la cuenta no pertenece a la organización del proyecto.
- **`admin_policy_enforced`** o un aviso de que la app está bloqueada: la administración de tu cuenta no permite esos permisos. Pídeselo a quien la administra ([cómo controlan las apps](https://support.google.com/a/answer/7281227)). Bob-0 no puede saltárselo.
- **No puedes crear proyectos** con tu cuenta del colegio o trabajo: crea el proyecto con una cuenta personal siguiendo «Si no tienes el modo personal» con **External**, y da el permiso con la otra cuenta. La administración también puede bloquearlo.
- **Bob-0 dice que falta activar Calendar, Classroom o Gmail**: repite la parte 2 comprobando el proyecto. Puede tardar unos minutos.
- **Bob-0 dice que el archivo es de tipo web**: crea un cliente **Desktop app** y descarga su JSON.
- **Bob-0 pide volver a conectar**: el permiso caducó o se retiró. Pasa, por ejemplo, si cambias la contraseña (por el permiso de Gmail), si lo retiras, o tras seis meses sin usarlo ([motivos](https://developers.google.com/identity/protocols/oauth2#expiration)).
- **Google te avisa de que va a borrar un cliente sin usar**: borra los que llevan seis meses inactivos ([detalle](https://support.google.com/cloud/answer/15549257)). Usar Bob-0 lo evita.

## Desconectar

En Bob-0, abre **Ajustes > Cuentas** y pulsa **Desconectar y borrar datos…**. Borra de este Mac el permiso, lo leído y lo que has decidido en la ventana (tareas hechas, reservas y borradores), y pide a Google que retire el permiso. En tu cuenta de Google no se borra nada. El archivo de credenciales se queda en el llavero, para poder volver a conectar. Sin conexión se borran igual, pero el permiso sigue en tu cuenta: retíralo en <https://myaccount.google.com/permissions>.
