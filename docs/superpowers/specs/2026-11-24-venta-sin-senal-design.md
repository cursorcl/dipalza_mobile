# Venta sin señal — diseño

Fecha: 2026-11-24 · Repos: `dipalza_mobile` (principal), `dipalza_server`, base Postgres.

## Intención

Los vendedores trabajan en zonas rurales sin cobertura o con señal intermitente. Hoy cada paso de una
venta (encabezado, cada producto, finalizar) va al server en el momento: **sin señal no se puede
registrar ninguna venta**. El vendedor tiene que poder vender siempre; la app envía la venta cuando
vuelve la señal, sin que él intervenga.

## Objetivos

- Crear una venta nueva completa (cliente, condición, productos, Finalizar) con o sin señal.
- Al Finalizar, la venta se envía **completa en una sola llamada**; sin señal queda "Pendiente de envío"
  y la app la reintenta sola hasta que el server la confirme.
- Nunca duplicar una venta por reintentos (señal débil: el server grabó pero la respuesta se perdió).
- Las horas y posiciones de la venta son las **del teléfono** (cuando ocurrió), no las de la llegada al server.

## No objetivos

- Modificar o eliminar sin señal ventas que ya están en el server (siguen funcionando como hoy, solo con señal).
- Operar sin señal en otras pantallas (metas, resumen, últimas ventas del cliente, etc.).
- Validar stock en el momento sin señal (hoy el stock tampoco bloquea la venta; es informativo).

## Anti-objetivos (sería un fracaso aunque "funcione")

- Que una venta finalizada en el teléfono se pierda (cierre de sesión, reinicio, desinstalación por MDM no cuenta).
- Que una venta llegue dos veces al server.
- Que una venta quede a medias en el server (encabezado sin productos).
- Que el vendedor tenga que hacer algo para que se envíe (más allá de tener señal en algún momento).

## Restricciones y hechos del dominio (confirmados por el usuario)

- El server **acepta siempre** una venta enviada desde el teléfono: cliente inactivo/bloqueado se factura
  igual, los productos no desaparecen (el vendedor actualiza el catálogo cada día) y la fecha de facturación
  no expira. Un rechazo solo puede ser técnico (bug, server caído) → se reintenta y se reporta a Crashlytics.
- La fecha de facturación de la venta es la que el vendedor tenía elegida al crearla.
- Clientes, productos y condiciones de venta ya se guardan en el teléfono (`CachedListStore`, TTL).
- El server registra hoy inicio/fin/hora venta lista con su propio reloj (`VentaPosicionService`,
  `fechaHoraLista` en `crearVenta`/`cambiarEstado`).

## Enfoques considerados

- **A. Dos caminos según haya señal al empezar** (con señal como hoy; sin señal, local y envío posterior por
  los endpoints actuales). Descartado: dos caminos que mantener y no resuelve el caso más común, la señal que
  se corta a mitad de una venta.
- **B. Cola de operaciones** (cada paso a una cola local, enviada en orden; id provisorio → id real). Cubre el
  corte a mitad de venta sin tocar el server, pero es lo más complejo y si un paso falla la venta queda a medias.
- **C. La venta nueva se arma siempre en el teléfono y se envía completa al Finalizar** — **elegido por el
  usuario**. Un solo camino con o sin señal, atómico (queda completa o no queda), idempotente por un
  identificador generado en el teléfono. Costo: endpoint nuevo + columna nueva; mientras la venta está abierta,
  la oficina no la ve ni descuenta su stock (solo desde que se finaliza).

## Diseño

### Ciclo de vida de una venta nueva (teléfono)

```
BORRADOR ──Finalizar──▶ PENDIENTE ──envío OK──▶ ENVIADA (se borra del teléfono; ya está en el server)
   ▲                        │
   └────── Modificar ───────┘   (solo mientras no se envió)
```

- **BORRADOR:** la venta está abierta en el teléfono (encabezado + productos). Se puede agregar, modificar
  y quitar productos, y cambiar cliente/condición, sin señal.
- **PENDIENTE:** el vendedor tocó Finalizar. Se intenta enviar de inmediato; si no hay señal (o falla), queda
  pendiente y se reintenta sola. Se puede abrir; "Modificar" la devuelve a BORRADOR (mientras no se haya enviado).
- **ENVIADA:** el server la confirmó. Se elimina del almacenamiento local; a partir de ahí es una venta normal
  del server (con su id real) y se modifica como hoy, solo con señal.

### Almacenamiento local

- SQLite (`sqflite`, ya es dependencia), tabla de ventas locales con: `uuid` (PK, generado en el teléfono),
  estado (BORRADOR/PENDIENTE), datos del encabezado (cliente, rut, ruta, condición, vendedor, tipo, fecha de
  facturación), productos (JSON del detalle), horas y posiciones de inicio/fin, intentos, último error.
- Se escribe en cada cambio (sobrevive a que Android cierre la app, que en los moto g35 pasa varias veces al día).
- **Persistencia (requisito del usuario):** las ventas locales sobreviven a que el teléfono se apague (batería,
  apagado manual) o se reinicie, porque están en SQLite en el almacenamiento interno y cada cambio se escribe en
  una transacción (o queda completo o no queda). Solo se pierden si se desinstala la app, se borran sus datos o
  se restablece el teléfono; eso se bloquea por MDM.

### Pantallas

- **Lista de ventas:** muestra primero las ventas locales (BORRADOR "En curso", PENDIENTE "Pendiente de envío",
  con ícono distinto) y después las del server. Sin señal, las locales se ven igual; las del server muestran
  el aviso de sin conexión con Reintentar.
- **Nueva venta / Detalle Venta:** el botón ya no graba en el server; crea/actualiza el BORRADOR local
  (sin "Grabando...", es instantáneo).
- **Detalle de la venta local:** Agregar / Modificar / Eliminar producto operan sobre el BORRADOR.
  **Finalizar** pasa a PENDIENTE, guarda hora y posición de fin y dispara el envío.
- **Producto:** busca en la lista local como hoy. Stock: con señal se consulta como hoy; sin señal se muestra
  el último valor conocido marcado "sin conexión". El peso promedio de los numerados se guarda en el teléfono
  al consultarlo con señal y se usa sin señal.
- **Cerrar sesión** con ventas BORRADOR o PENDIENTE: se bloquea con un aviso (se perderían).

### Envío (sincronización)

- Un servicio en el isolate principal envía las PENDIENTE, una por una, en orden de finalización:
  al Finalizar, al volver la señal (`ConnectivityService` pasa a online), al abrir la app y cada pocos minutos
  mientras haya pendientes.
- Éxito (200, incluido "ya existía"): se borra la venta local y se recarga la lista.
- Falla de red: queda PENDIENTE, sin mensaje al vendedor más allá del estado en la lista.
- Respuesta de error del server (no debería ocurrir): queda PENDIENTE con el error, se reintenta con
  espera creciente y se reporta a Crashlytics (no fatal) con el uuid, para revisarlo desde Firebase.

### Server

- **Endpoint nuevo** `POST /api/ventas/completa` (nombre a criterio del builder) que recibe la venta completa:
  `uuid`, encabezado, detalles, `fecha` de facturación, `inicioHora/Lat/Lon`, `finHora/Lat/Lon` y
  `horaTelefonoEnvio` (ver "Horas").
  En una sola transacción crea la venta en estado FINISHED con sus detalles, `fechaHoraLista = finHora`, y
  la fila de `venta_posicion` con las horas y posiciones del teléfono; publica el evento del mapa como hoy.
- **Idempotente:** si ya existe una venta con ese `uuid`, responde 200 con la venta existente sin crear otra.
- **No rechaza** por cliente inactivo (decisión del usuario); faltantes de datos maestros sí son error técnico.
- Los totales del encabezado (neto, IVA, ILA, descuento, total) se calculan en el server a partir de los
  detalles, con la misma lógica que hoy usa `grabarVentaDetalle`, para que una venta enviada completa quede
  idéntica a una armada paso a paso.
- **Migración:** columna `venta.uuid_movil` (varchar/uuid, nullable, índice único parcial donde no es null),
  idempotente. Migrar la BD **antes** de desplegar el server.

### Horas: el momento lo marca el teléfono, la hora la manda el server

- Inicio = cuando se crea el BORRADOR; fin = cuando se toca Finalizar (si se vuelve a BORRADOR y se finaliza
  de nuevo, el fin es el último).
- El reloj del teléfono puede estar mal (adelantado, atrasado, otra zona). Por eso **la hora la manda el server**
  (decisión del usuario): el teléfono envía, junto con la venta, **su hora al momento del envío**
  (`horaTelefonoEnvio`). El server calcula `diferencia = ahoraServer − horaTelefonoEnvio` y graba
  `inicio + diferencia` y `fin + diferencia` (en hora de Chile, `Clock` del server).
- Resguardo: ninguna hora corregida puede quedar después de `ahoraServer` (se limita a ese valor).
- Caso no cubierto: que alguien cambie la hora del teléfono entre la venta y el envío. Se evita forzando
  **fecha y hora automáticas por MDM** en los teléfonos (tarea operativa, fuera del código).
- El teléfono guarda sus horas sin zona (epoch ms) para que el cálculo no dependa de la zona configurada.
- El tiempo de venta del mapa se calcula igual que hoy con esas horas (sin reaperturas: una venta local no
  tiene reaperturas en el server).

## Decisiones mías (a revisar por el usuario)

- El envío corre en la app (isolate principal), no en el servicio GPS de segundo plano: una venta pendiente
  se envía al abrir la app o mientras está abierta. Los vendedores la abren a menudo; enviar desde el servicio
  GPS agrega riesgo (dos procesos enviando) por poco beneficio.
- Resumen de ventas, metas y "últimas ventas del cliente" cuentan solo ventas ya enviadas; la web ("Ventas por
  facturar", mapa) las ve desde que llegan al server, con sus horas reales.
- Las ventas iniciadas con el flujo antiguo (abiertas en el server al momento del despliegue) se terminan con
  el flujo antiguo.

## Lo que queda a criterio del builder

- Nombre exacto del endpoint y del DTO; esquema de la tabla SQLite; intervalo de reintento.
- Cómo se reutiliza `VentaMapper`/`crearVenta` en el server.
- Texto exacto de los estados en la lista.

## Compatibilidad y despliegue

- Las ventas que hoy se crean y modifican con el flujo antiguo siguen funcionando (modificar una venta del
  server sigue usando `/encabezado`, `/detalleVenta`, `/updateEstadoVenta`).
- Orden: migración BD → server → app. Una app antigua sigue funcionando con el server nuevo.
