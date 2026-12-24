# El tiempo (`NimbusWeather`)

Fuente: [Open-Meteo](https://open-meteo.com/). Sin clave ni cuenta, gratis solo para uso no comercial. Documentación leída entera el 23-12-2026: [previsión](https://open-meteo.com/en/docs), [buscador de ciudades](https://open-meteo.com/en/docs/geocoding-api), [condiciones](https://open-meteo.com/en/terms) y [licencia](https://open-meteo.com/en/licence).

## Qué se envía y a quién

| Cuándo | Destino | Qué |
|---|---|---|
| Al buscar una ciudad | `geocoding-api.open-meteo.com` | El texto escrito (2 letras o más, 100 como mucho), `count=10`, `language=es` |
| Al leer el tiempo | `api.open-meteo.com` | Coordenadas de la ciudad con 2 decimales, su zona horaria y la lista de variables |

Como en cualquier conexión, el servidor ve la dirección IP. Las cabeceras son genéricas (`User-Agent: weather-client/1.0`, `Accept-Language: es`), sin cookies. No se envía el nombre de la app, nada de la persona ni nada del calendario: el cruce con los eventos se hace en el Mac. La ubicación del Mac solo se usa si se activa «Usar mi ubicación» (ver abajo).

Según sus condiciones, el servicio gratuito puede recoger la IP y guarda registros que pueden incluir coordenadas. No los comparte y los borra a los 90 días.

## Con «Usar mi ubicación»

Apagado de fábrica. El permiso solo se pide al pulsar un botón de Ajustes > Tiempo.

| Cuándo | Destino | Qué |
|---|---|---|
| Al ubicar | Servicios de localización de macOS | Lo gestiona el sistema, que puede consultar a Apple para situar el Mac; la app no lo controla |
| Al buscar el nombre: la primera vez, al moverse más de 5 km o mientras siga sin nombre | Apple (`CLGeocoder`) | Coordenadas con 2 decimales e idioma `es_ES` |
| Al leer el tiempo | `api.open-meteo.com` | Coordenadas con 2 decimales, zona horaria y la lista de variables. No el nombre |

Se ubica cada 30 minutos como mucho y al volver del reposo (mínimo 1 minuto), nunca con la pantalla bloqueada. Una búsqueda cancelada cuenta: la siguiente, a la media hora o al pulsar el botón. Sin permiso o con la localización apagada no se ubica; se comprueba cada minuto si ya se puede y, si el sistema avisa de que ha cambiado el permiso, al momento.

En `location.json` (permisos 0600) quedan la última ciudad automática y la última elegida, sin historial. En modo manual no se ubica. Al apagar la ubicación sigue la ciudad elegida antes o, si no la había, la encontrada, con sus coordenadas de 2 decimales; si no llegó a tener nombre, ninguna. «Quitar» borra las dos.

Claves de `Info.plist`: `NSLocationUsageDescription` es la de macOS; `NSLocationWhenInUseUsageDescription` la pide la página de `requestWhenInUseAuthorization()`. El aviso solo sale con la app delante, por eso se activa antes de pedirlo.

## Cada cuánto

- Sin ciudad elegida ni ubicación activada no hay ninguna petición.
- Una lectura cada 30 minutos como mucho, falle o no, también tras cerrar y abrir. No cuentan un intento sin conexión, uno cortado a medias ni una primera lectura que se quedó sin acabar al cerrar la app.
- Ante un 429 se espera lo que pida `Retry-After` en segundos (24 h como mucho) o, si no lo dice, 30 minutos. También si se cambia de ciudad: el motivo se conserva para poder enseñarlo.
- Cambiar de ciudad cancela lo que estuviera en marcha y lee enseguida. Una respuesta de la elección anterior se tira, aunque se haya vuelto a la misma ciudad.
- `WeatherStore` no tiene reloj propio: lee cuando se llama a `refresh(now:)`.
- El buscador del Kit no tiene freno. La pantalla (`CitySearch`) busca al pulsar Intro o «Buscar», no en cada tecla, y no repite la misma búsqueda mientras está en marcha.

## Licencia y cómo citarla

La previsión tiene licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Su página dice: «You must include a link next to any location Open-Meteo data are displayed». Hacen falta tres cosas:

1. Un enlace a `https://open-meteo.com/` **junto a los datos**, en cada sitio donde salgan: `WeatherCredit.text` con `WeatherCredit.url`.
2. Un enlace a la licencia: `WeatherCredit.licence` con `WeatherCredit.licenceURL`.
3. Decir que se han cambiado, porque aquí se agrupan los códigos en siete cielos y se escriben frases: `WeatherCredit.changes`.

Dónde va hoy: en la pantalla Tiempo y en Ajustes, con los tres; en Hoy, cuando sale una frase del tiempo, con los enlaces a Open-Meteo y a la licencia; en el widget Tiempo, el texto «Open-Meteo», sin enlace propio (al pulsar el widget se abre la pantalla Tiempo).

No se puede dar a entender que Open-Meteo respalda la app. Las ciudades salen de [GeoNames](https://www.geonames.org/), también CC BY: en la pantalla de elegir ciudad van `WeatherCredit.places`, `WeatherCredit.source` y la licencia, cada uno con su enlace.

## Límites del servicio

Menos de 10.000 llamadas al día, 5.000 por hora y 600 por minuto (300.000 al mes). Se cuentan por dirección IP y por aplicación, así que en una red compartida se puede llegar antes. Se reservan bloquear sin avisar a quien abuse. Con anuncios, suscripción o uso comercial hace falta un plan de pago.

## Reglas de las frases (`DayWeather`)

- Llueve en una hora si caen **0,2 mm o más** y la probabilidad es **50 % o más**. Sin probabilidad decide la cantidad; sin cantidad no llueve.
- Con **70 % o más** se afirma: «Llueve», «Nieva», «Hay tormenta». Por debajo, o sin probabilidad: «Puede llover», «Puede nevar», «Puede haber tormenta».
- «al salir de X»: llueve en la hora en que acaba, o en la que hay 15 minutos después, y no llovía en la hora en que empieza. Los 15 minutos son por las clases que acaban a menos diez.
- «durante X»: en los demás casos con lluvia dentro del evento.
- Un título de una palabra va tal cual («de Física»). Los de varias, los que empiezan en minúscula y los que acaban en «ar», «er» o «ir» van entre comillas: «durante «Cena con Ana»», «de «Estudiar»». Sin título: «al salir del evento».
- `note` es lo mismo sin el título («Llueve al salir»), para la fila del propio evento.
- Un rato de lluvia sin parar se avisa una vez, no en cada evento seguido. Se vuelve a avisar si es otro rato, si empeora a nieve o tormenta, o si pasa de posible a probable.
- Fuera: eventos de todo el día, rechazados, ya terminados y los que no son de hoy. Los marcados como disponibles, los de Coursera y los que tienen un enlace como lugar llevan cielo y grados, sin frase.
- Un evento en curso se mira desde ahora. Uno que sigue mañana se mira hasta medianoche; si acaba antes de las 6:00, entero.
- Con una lectura de más de 6 horas, o hecha con el reloj adelantado, no se dice nada.

## Límites que conviene saber

- Lluvia, probabilidad **y los códigos de lluvia** son de la hora que acaba en cada marca; nubes, niebla y temperatura, de ese instante. Por eso el cielo se pide con `Forecast.conditions(at:)` y no mirando la fila más cercana. La precisión es de una hora.
- La probabilidad sale de 30 simulaciones con celdas de unos 27 km y es la de superar 0,1 mm.
- El cielo de un evento puede ser «Lluvia» sin frase: el código lo dice, pero no llega a los umbrales.
- Se piden horas `unixtime` porque las horas en texto llevan un desfase fijo que ignora el cambio de hora. En una semana con cambio, las máximas y mínimas diarias se agrupan con el desfase del día de la petición (una hora corrida).
- Los días son los de la ciudad. «Hoy» es `Forecast.today(now:)`, no `days.first`, y las fechas se escriben con `place.calendar`.
- En la noche polar y con sol de medianoche el servicio pone el amanecer y el ocaso a las 0:00: se quedan vacíos.
- El cielo de un día es el peor de sus 24 horas: una hora de lluvia basta para marcar lluvia.
- Una videollamada sin enlace en el lugar no se distingue de una clase presencial.
- La respuesta se corta a partir de 512 KB (la normal ronda 6 KB). Espera máxima: 15 s sin datos, 30 s en total.
- Se guarda en `weather.json` (permisos 0600): ciudad, última previsión, hora del último intento y último fallo. Al quitar la ciudad solo queda, si la hay, la espera pedida por el servidor.

## Comprobado con el servicio real (23-12-2026)

- Previsión de Madrid, Katmandú (zona de 5:45), Longyearbyen (noche polar) y McMurdo (sol de medianoche). La de Madrid, recortada, en `Fixtures/madrid.json`.
- Buscador: «León» y «Vilanova» (`Fixtures/leon.json` y `vilanova.json`) y una búsqueda sin resultados, que responde solo `generationtime_ms`. `Fixtures/ciudades.json` está hecho a mano, con filas rotas a propósito.
- **Sin comprobar**: qué manda de verdad ante un 429, y los umbrales contra el tiempo que hace.
