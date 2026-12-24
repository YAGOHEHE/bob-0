# Avisos por Atoll

Atoll es una app de la muesca. Si está abierta y deja, los avisos salen por ella; si no, o si la app de delante está a pantalla completa, los dice la mascota y, si no está a la vista, salen en la ventana propia. Lo mismo si algo la tapa antes de la mitad del aviso. En Ajustes > Avisos se puede elegir la muesca sin Atoll: entonces van siempre a la ventana propia. Código en `App/Notch/Atoll`, `App/Notch/NoticeRouter.swift` y `App/Mascot`.

## Qué se le manda
WebSocket local `ws://127.0.0.1:9020`, JSON-RPC 2.0: `atoll.requestAuthorization`, `presentLiveActivity`, `updateLiveActivity`, `dismissLiveActivity`. Por cada aviso: título, detalle, el dato corto o la cuenta atrás y el icono de los ojos.

De un correo solo va el remitente («<remitente> te ha escrito»). **Nunca el asunto ni el texto.** El resto va tal cual, con los nombres de eventos, entregas y cursos. Atoll lo guarda sin cifrar y lo difunde por el sistema mientras está puesto.

La cuenta atrás de «Sal en N minutos» se queda hasta que empieza el evento, se abre la ventana, llega otro aviso o el evento cambia. Lo que quede de una vez anterior se limpia al arrancar y al salir; si Atoll no está o no contesta, se reintenta cada minuto y al abrirse Atoll.

El permiso se pide una sola vez (y al pulsar «Enseñar uno de prueba»): retirado en Atoll, los avisos salen sin él (mascota o ventana propia).

## Medidas
C = muesca física + 4; T = lo que mide la derecha (tope `20 + C * 0.6`). Con música, ancho = 8 + 20 + C + T + 8; sin música, 8 + 44 + C + max(44, T) + 8. Alto 32, y 64 con la frase (5 s, hasta 9 si no cabe). Si la frase no cabe ni en 9 s, se acortan los nombres. Los ojos son una ventana nuestra, a la izquierda y encima de la portada, solo mientras se ve la frase; no salen si el puntero está donde Atoll despliega su panel (640 × 212).

Atoll no dice qué está enseñando: con música y Concentración (o un temporizador o recordatorio suyo) no ensancha por nuestra actividad y los ojos asoman fuera de su negro. Tampoco se detecta un Atoll abierto con el teclado.

## Qué romperá si Atoll cambia
- El puerto, los métodos, los códigos de error o la forma del descriptor: los avisos salen sin Atoll (mascota o ventana propia).
- Las medidas o la forma en que ensancha la muesca: los ojos y la zona que se pulsa quedan descolocados. Se mide de nuevo con fotos.
- Que solo `present` saque la frase, y que se corte con uno de 0,05 s.
- El identificador `com.Ebullioscopic.Atoll`.

## Pantalla completa
Atoll se esconde siempre, nunca o (de fábrica) solo si la app a pantalla completa es la que suena, y desde fuera no se sabe: su ventana sigue ahí. Por eso ahí no se usa Atoll: lo dice la mascota si está a la vista (nunca en la pantalla que está a pantalla completa) y, si no, la ventana propia, que tapa lo que él enseñe. En un Mac con muesca la tira negra de arriba sigue contando como barra de menús (capa 24); se reconoce porque no hay iconos (capa 25) y una ventana llega hasta abajo.
