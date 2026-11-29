# Venta sin señal — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** que el vendedor cree ventas nuevas con o sin señal; la venta se arma en el teléfono y se envía completa al Finalizar, sin duplicarse, con la hora corregida por el server.

**Architecture:** la app guarda cada venta nueva en SQLite (BORRADOR → PENDIENTE) y un sincronizador la envía en una sola llamada a `POST /api/ventas/completa`. El server la graba en una transacción (venta FINISHED + detalles + `venta_posicion`), es idempotente por `uuid_movil` y corrige las horas del teléfono con la diferencia de relojes medida al enviar.

**Tech Stack:** Flutter (sqflite, dio, provider, firebase_crashlytics) · Spring Boot 3 + JPA (Postgres `dbo`) · JUnit 5 + Mockito.

**Spec:** `docs/superpowers/specs/2026-11-24-venta-sin-senal-design.md` (dipalza_mobile).

## Global Constraints

- Prerrequisito mobile: PR #79 (`fix/sesion-sin-senal`) mergeado; la rama `feat/venta-sin-senal` se rebasa sobre `main` antes de la tarea M1 (usa `SinConexionException`, `ErrorCarga`, `RecargaAlVolverConexion`).
- Server en rama nueva `feat/venta-completa-movil` desde `main` de dipalza_server; PR con título `feat:`.
- Todo en español (código, mensajes, commits). Commits terminan con `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Solo ventas **nuevas** se arman localmente; modificar/eliminar ventas del server sigue igual (`/encabezado`, `/detalleVenta`, `/updateEstadoVenta`).
- El server **acepta siempre** la venta completa: no aplica `verificarClienteActivo`; faltan datos maestros → error técnico (5xx/404), no 409.
- Horas del teléfono en epoch ms; el server las corrige: `hora = toLocal(evento) + (ahoraServer − toLocal(envio))`, nunca después de `ahoraServer`, zona del `Clock` del server (America/Santiago).
- Migrar la BD antes de desplegar el server. Orden de despliegue: BD → server → app.
- Lista de estados locales: `BORRADOR` ("En curso"), `PENDIENTE` ("Pendiente de envío").

## Review Focus

1. Dos disparos del envío al mismo tiempo (vuelve la señal + timer) → la venta se envía una sola vez (test en M4).
2. Android mata la app entre que el server grabó y que se borra la venta local → el reenvío devuelve la misma venta, no crea otra (test en S3).
3. Reloj del teléfono adelantado/atrasado horas → hora corregida a la del server; nunca en el futuro (test en S2).
4. El vendedor cambia la fecha de facturación después de crear la venta → la venta conserva la fecha con que se creó (test en M2).
5. El vendedor toca "Modificar" en una PENDIENTE mientras se está enviando → se rechaza con mensaje, no queda en BORRADOR algo ya enviado (test en M4).

---

## Server (dipalza_server)

### Task S1: Columna `uuid_movil` y búsqueda por uuid

**Files:**
- Create: `base_de_datos/archive/migration/migration_20261124_venta_uuid_movil.sql`
- Modify: `dipalza/src/main/java/cl/eos/dipalza/entity/Venta.java` (campo + getter/setter)
- Modify: `dipalza/src/main/java/cl/eos/dipalza/repository/VentaRepository.java`

**Interfaces:**
- Produces: `Venta.getUuidMovil()/setUuidMovil(String)` (`@Column(name = "uuid_movil", length = 36)`); `Optional<Venta> VentaRepository.findByUuidMovil(String uuidMovil)`.

- [ ] **Step 1:** migración idempotente: `ALTER TABLE dbo.venta ADD COLUMN IF NOT EXISTS uuid_movil varchar(36);` y `CREATE UNIQUE INDEX IF NOT EXISTS ux_venta_uuid_movil ON dbo.venta (uuid_movil) WHERE uuid_movil IS NOT NULL;` con comentario de propósito como en `migration_20261121_posicion_ventas.sql`.
- [ ] **Step 2:** ejecutarla en PRUEBAS (192.168.100.102) y verificar con `\d dbo.venta` que existe la columna y el índice.
- [ ] **Step 3:** agregar el campo a `Venta` y el método al repositorio.
- [ ] **Step 4:** `./mvnw -o test` → toda la suite verde.
- [ ] **Step 5:** commit `feat: columna uuid_movil en venta para ventas enviadas desde el teléfono`.

### Task S2: Corrección de la hora del teléfono

**Files:**
- Create: `dipalza/src/main/java/cl/eos/dipalza/service/HoraTelefono.java`
- Test: `dipalza/src/test/java/cl/eos/dipalza/service/HoraTelefonoTest.java`

**Interfaces:**
- Produces: `static LocalDateTime HoraTelefono.corregir(long eventoEpochMs, long envioEpochMs, Clock reloj)`.

- [ ] **Step 1: tests** (reloj fijo `2026-11-24T15:00:00` America/Santiago):
  - `telefonoAdelantadoSieteMinutos`: envío = ahora+7 min, evento = envío−60 min → `14:00:00`.
  - `telefonoAtrasadoTresHoras`: envío = ahora−3 h, evento = envío−30 min → `14:30:00`.
  - `nuncaDespuesDeAhora`: evento > envío (reloj cambiado) → `15:00:00`.
  - `relojCorrecto`: envío = ahora, evento = ahora−90 s → `14:58:30`.
- [ ] **Step 2:** `./mvnw -o test -Dtest=HoraTelefonoTest` → FAIL (clase no existe).
- [ ] **Step 3:** implementar: `ahora = LocalDateTime.now(reloj)`; `diferencia = ahora − ofEpochMilli(envio) en zona del reloj`; resultado = `ofEpochMilli(evento) + diferencia`, limitado a `ahora`.
- [ ] **Step 4:** test → PASS.
- [ ] **Step 5:** commit `feat: corrige la hora del teléfono con la diferencia de relojes al enviar`.

### Task S3: `crearVentaCompleta` idempotente

**Files:**
- Create: `dipalza/src/main/java/cl/eos/dipalza/model/venta/VentaCompletaDTO.java`
- Create: `dipalza/src/main/java/cl/eos/dipalza/model/venta/VentaCompletaResultado.java`
- Modify: `dipalza/src/main/java/cl/eos/dipalza/service/VentaService.java`
- Test: `dipalza/src/test/java/cl/eos/dipalza/service/VentaCompletaServiceTest.java`

**Interfaces:**
- Consumes: S1 (`findByUuidMovil`, `setUuidMovil`), S2 (`HoraTelefono.corregir`).
- Produces:
  - `record VentaCompletaDTO(String uuid, VentaDTO venta, Long inicioEpochMs, Double inicioLat, Double inicioLon, Long finEpochMs, Double finLat, Double finLon, Long envioEpochMs)`.
  - `record VentaCompletaResultado(VentaDTO venta, boolean nueva, LocalDateTime inicio, Double inicioLat, Double inicioLon, LocalDateTime fin, Double finLat, Double finLon)`.
  - `VentaCompletaResultado VentaService.crearVentaCompleta(VentaCompletaDTO dto)`.

- [ ] **Step 1: tests** (Mockito, mismo estilo que `VentaServiceTest`):
  - `uuidYaRegistradoDevuelveLaVentaSinGrabar`: `findByUuidMovil` presente → `nueva == false`, `ventaRepository.save` nunca.
  - `creaVentaFinishedConDetallesYUuid`: guarda una `Venta` con estado FINISHED, `uuidMovil`, 2 detalles con `producto` resuelto por `productoRepository`, y totales recalculados (neto 2.000, IVA 380, total 2.380 para 2 líneas de 1×1.000 al 19%).
  - `fechaHoraListaEsElFinCorregido`: `fechaHoraLista == HoraTelefono.corregir(fin, envio, reloj)`.
  - `aceptaClienteInactivo`: cliente con `isActivo() == false` → se graba igual.
  - `respetaLaFechaDeFacturacionEnviada`: `venta.fecha` = la del DTO, no la de hoy.
  - `productoInexistenteEsErrorTecnico`: → `EntityNotFoundException`.
  - `carreraPorUuidDevuelveLaExistente`: `save` lanza `DataIntegrityViolationException` y luego `findByUuidMovil` la encuentra → `nueva == false`.
- [ ] **Step 2:** correr → FAIL.
- [ ] **Step 3:** implementar reutilizando las búsquedas de `crearVenta` (cliente, vendedor, ruta, condición) **sin** el chequeo de cliente activo, `VentaMapper.toVentaEntity`, `setProducto` por detalle como en `grabarVentaDetalle`, `recalcularTotalesVenta`, `@Transactional`.
- [ ] **Step 4:** test → PASS; `./mvnw -o test` verde.
- [ ] **Step 5:** commit `feat: crea una venta completa enviada desde el teléfono, sin duplicarla`.

### Task S4: Posición con horas del teléfono

**Files:**
- Modify: `dipalza/src/main/java/cl/eos/dipalza/service/VentaPosicionService.java`
- Test: `dipalza/src/test/java/cl/eos/dipalza/service/VentaPosicionServiceTest.java`

**Interfaces:**
- Produces: `void VentaPosicionService.registrarCompleta(Long ventaId, LocalDateTime inicio, Double inicioLat, Double inicioLon, LocalDateTime fin, Double finLat, Double finLon)`.

- [ ] **Step 1: tests:** `registrarCompletaCreaLaFilaConLasHorasDadas` (no usa el reloj del server); `registrarCompletaNoPisaUnaFilaExistente`; `registrarCompletaAvisaAlMapaDespuesDelCommit` (evento con `fecha = fin.toLocalDate()`); `registrarCompletaNoLanzaSiFallaLaBD`.
- [ ] **Step 2:** FAIL. **Step 3:** implementar con `ejecutar(...)` + `avisarAlMapa` como `registrarFin`. **Step 4:** PASS.
- [ ] **Step 5:** commit `feat: registra la posición de una venta completa con las horas del teléfono`.

### Task S5: Endpoint `POST /api/ventas/completa`

**Files:**
- Modify: `dipalza/src/main/java/cl/eos/dipalza/controller/VentaController.java`
- Test: `dipalza/src/test/java/cl/eos/dipalza/controller/VentaControllerTest.java`

**Interfaces:**
- Consumes: S3, S4.
- Produces: `POST /api/ventas/completa` body `VentaCompletaDTO` → 200 `VentaDTO`; 400 si falta `uuid` o `envioEpochMs`.

- [ ] **Step 1: tests:** `completaNuevaRegistraPosicion` (llama `registrarCompleta` con las horas del resultado); `completaRepetidaNoRegistraPosicion`; `completaSinUuidEs400`.
- [ ] **Step 2:** FAIL. **Step 3:** implementar. **Step 4:** PASS; suite completa verde.
- [ ] **Step 5:** commit; verificar contra PRUEBAS con `curl` dos veces el mismo uuid → una sola fila en `dbo.venta` con ese `uuid_movil` y una en `dbo.venta_posicion`.
- [ ] **Step 6:** PR `feat: recibe ventas completas desde el teléfono (venta sin señal)`.

---

## App (dipalza_mobile)

### Task M1: Almacén SQLite de ventas locales

**Files:**
- Create: `lib/src/ventas_locales/venta_local.dart`
- Create: `lib/src/ventas_locales/almacen_ventas_locales.dart`
- Modify: `pubspec.yaml` (dev: `sqflite_common_ffi`)
- Test: `test/unit/almacen_ventas_locales_test.dart`

**Interfaces:**
- Produces:
  - `enum EstadoVentaLocal { borrador, pendiente }`
  - `class VentaLocal { String uuid; EstadoVentaLocal estado; VentaModel venta; int inicioEpochMs; double? inicioLat, inicioLon; int? finEpochMs; double? finLat, finLon; int intentos; String? ultimoError; }` con `toJson()/fromJson()` y `copyWith`.
  - `abstract class AlmacenVentasLocales { Future<void> guardar(VentaLocal v); Future<VentaLocal?> leer(String uuid); Future<List<VentaLocal>> listar(); Future<void> eliminar(String uuid); }`
  - `class AlmacenVentasLocalesSqlite implements AlmacenVentasLocales` (archivo `VentasLocales.db`, tabla `venta_local(uuid TEXT PRIMARY KEY, estado TEXT, datos TEXT, actualizado INTEGER)`, `listar` por `inicioEpochMs` ascendente).

- [ ] **Step 1: tests** (sqflite ffi, archivo en directorio temporal): `guardaYLeeLaMismaVenta` (incluye detalles); `listarOrdenaPorInicio`; `eliminarLaQuita`; `sobreviveACerrarYReabrirLaBase` (cerrar, abrir un almacén nuevo sobre el mismo archivo, la venta sigue).
- [ ] **Step 2:** FAIL. **Step 3:** implementar (cada `guardar` en una transacción, `ConflictAlgorithm.replace`). **Step 4:** PASS.
- [ ] **Step 5:** commit `feat: almacén local de ventas nuevas en SQLite`.

### Task M2: Repositorio de ventas locales

**Files:**
- Create: `lib/src/ventas_locales/ventas_locales_repositorio.dart`
- Create: `lib/src/ventas_locales/totales_venta.dart`
- Test: `test/unit/ventas_locales_repositorio_test.dart`, `test/unit/totales_venta_test.dart`

**Interfaces:**
- Consumes: M1; `PosicionActualService.obtener()` (`PosicionVenta?`).
- Produces:
  - `VentaModel recalcularTotales(VentaModel v)` (misma fórmula que `VentaService.recalcularTotalesVenta`: neto = PU×cant×(1−desc%), IVA e ILA sobre neto, total = neto+IVA+ILA, 2 decimales).
  - `class VentasLocalesRepositorio({AlmacenVentasLocales? almacen, Future<PosicionVenta?> Function()? posicion, int Function()? ahoraEpochMs, String Function()? nuevoUuid})` singleton `VentasLocalesRepositorio.instancia`, con:
    `Future<VentaLocal> crearBorrador(VentaModel encabezado)`, `Future<VentaLocal> actualizarEncabezado(String uuid, VentaModel encabezado)`, `Future<VentaModel> guardarDetalle(String uuid, VentaDetalleModel d)`, `Future<VentaModel> eliminarDetalle(String uuid, int idDetalle)`, `Future<VentaLocal> finalizar(String uuid)`, `Future<VentaLocal> volverABorrador(String uuid)`, `Future<void> eliminar(String uuid)`, `Future<List<VentaLocal>> listar()`, `Stream<void> get cambios`.
  - `VentaModel` gana `String? uuidLocal` (null = venta del server) y `EstadoVentaLocal? estadoLocal`; `VentaLocal.venta` los trae puestos.

- [ ] **Step 1: tests:** `crearBorradorGuardaHoraYPosicionDeInicio`; `crearBorradorConservaLaFechaDeFacturacion` (cambiar `prefs.fechaFacturacion` después no la altera); `guardarDetalleNuevoLeAsignaIdLocalYRecalcula` (id −1 → 1, 2, …); `guardarDetalleExistenteLoReemplaza`; `eliminarDetalleRecalcula`; `finalizarPasaAPendienteConHoraYPosicionDeFin`; `volverABorradorDesdePendiente`; `cadaCambioEmiteEnCambios`; `nuevoUuidEsV4` (formato 36 caracteres). Totales: 2 líneas 1×1.000 al 19% → neto 2.000, IVA 380, total 2.380; con 10% de descuento → neto 900 por línea.
- [ ] **Step 2:** FAIL. **Step 3:** implementar (uuid v4 con `Random.secure()`, sin dependencias nuevas). **Step 4:** PASS.
- [ ] **Step 5:** commit `feat: repositorio de ventas nuevas en el teléfono`.

### Task M3: Envío de la venta completa

**Files:**
- Modify: `lib/src/provider/venta_provider.dart`
- Test: `test/unit/venta_provider_completa_test.dart`

**Interfaces:**
- Consumes: M1 (`VentaLocal`).
- Produces: `Future<VentaModel> VentaProvider.enviarVentaCompleta(VentaLocal v, {required int envioEpochMs})` → `POST /api/ventas/completa`; lanza `SinConexionException` sin respuesta del server, `Exception` con el status en otro error.

- [ ] **Step 1: tests** (adaptador HTTP falso como en `api_client_sin_senal_test.dart`): `envioArmaElCuerpoEsperado` (claves `uuid`, `venta` con `id: -1` y detalles con `id: -1`, `inicioEpochMs`, `inicioLat`, `inicioLon`, `finEpochMs`, `finLat`, `finLon`, `envioEpochMs`); `sinRedLanzaSinConexion`; `error500LanzaException`.
- [ ] **Step 2:** FAIL. **Step 3:** implementar. **Step 4:** PASS.
- [ ] **Step 5:** commit `feat: envía la venta completa al server`.

### Task M4: Sincronizador

**Files:**
- Create: `lib/src/ventas_locales/sincronizador_ventas.dart`
- Modify: `lib/main.dart` (disparadores)
- Test: `test/unit/sincronizador_ventas_test.dart`

**Interfaces:**
- Consumes: M2, M3.
- Produces: `class SincronizadorVentas({VentasLocalesRepositorio? repositorio, Future<VentaModel> Function(VentaLocal, {required int envioEpochMs})? enviar, void Function(Object, StackTrace, String uuid)? reportar})`, singleton `instancia`, `Future<void> enviarPendientes()`, `bool estaEnviando(String uuid)`. `VentasLocalesRepositorio.volverABorrador` lanza `StateError('La venta se está enviando')` si `estaEnviando(uuid)`.

- [ ] **Step 1: tests:** `enviaLasPendientesEnOrdenYLasBorra`; `ignoraLosBorradores`; `sinConexionLaDejaPendienteSinReportar`; `errorDelServerSumaIntentoGuardaErrorYReporta`; `dosLlamadasSimultaneasEnvianUnaSolaVez` (Review Focus 1); `volverABorradorMientrasSeEnviaFalla` (Review Focus 5).
- [ ] **Step 2:** FAIL. **Step 3:** implementar (un solo envío a la vez; `envioEpochMs` = ahora al momento de cada envío; `reportar` por defecto = `FirebaseCrashlytics.recordError(..., fatal: false)` con clave `uuid_venta`). Disparadores en `MyApp`: al iniciar, cuando `ConnectivityService` pasa a online, `Timer.periodic(2 min)` mientras `listar()` tenga pendientes.
- [ ] **Step 4:** PASS; suite completa verde.
- [ ] **Step 5:** commit `feat: envía solas las ventas pendientes al volver la señal`.

### Task M5: Flujo de venta nueva sobre el borrador local

**Files:**
- Modify: `lib/src/page/ventas/venta.encabezado.edicion.page.dart`
- Modify: `lib/src/page/ventas/listado.detalle.de.una.venta.dart`
- Modify: `lib/src/page/ventas/venta.item.detalle.edicion.dart`
- Test: `test/widget/venta_local_flujo_test.dart`

**Interfaces:**
- Consumes: M2 (`VentaModel.uuidLocal`), M4 (`SincronizadorVentas.instancia.enviarPendientes()`).

- [ ] **Step 1: tests** (repositorio y sincronizador falsos inyectados por constructor opcional): `detalleLocalCargaLosProductosDelTelefono` (sin llamar a `VentaProvider`); `finalizarLocalPasaAPendienteYDisparaElEnvio`; `eliminarProductoLocalNoUsaElServer`.
- [ ] **Step 2:** FAIL. **Step 3:** implementar: venta **nueva** (sin `ventaEnEdicion`) → "Detalle Venta" llama `crearBorrador` (o `actualizarEncabezado` si ya tiene `uuidLocal`); detalle/ítem: si `venta.uuidLocal != null` usan el repositorio, si no, el flujo de hoy. Finalizar local: `finalizar` → `enviarPendientes()` sin esperar → `popUntilFirst`. Sin "Grabando..." en el camino local.
- [ ] **Step 4:** PASS. **Step 5:** commit `feat: la venta nueva se arma en el teléfono`.

### Task M6: Lista de ventas con las locales

**Files:**
- Modify: `lib/src/page/ventas/listado.de.ventas.page.dart`
- Test: `test/widget/listado_ventas_locales_test.dart`

- [ ] **Step 1: tests:** `muestraLasLocalesPrimeroConSuEstado` ("En curso" / "Pendiente de envío"); `sinConexionMuestraLasLocalesYElAvisoDeLasDelServer`; `recargaCuandoElRepositorioCambia`.
- [ ] **Step 2:** FAIL. **Step 3:** implementar: tocar una local abre el detalle en edición; menú Modificar → `volverABorrador` (si falla por envío en curso, snackbar "La venta se está enviando, intenta en un momento"); Eliminar → confirmación + `eliminar`. Las del server no cambian.
- [ ] **Step 4:** PASS. **Step 5:** commit `feat: la lista de ventas muestra las ventas en curso y pendientes de envío`.

### Task M7: Stock sin señal, peso promedio y cierre de sesión

**Files:**
- Modify: `lib/src/page/ventas/venta.item.detalle.edicion.dart`, `lib/src/provider/productos_provider.dart`, `lib/src/page/config/preferences.page.dart`, `lib/src/page/rutas/rutas.page.dart`
- Test: `test/unit/peso_promedio_cache_test.dart`

- [ ] **Step 1: tests:** `pesoPromedioSeGuardaConSenalYSeUsaSinSenal` (SharedPreferences mock + adaptador sin red); `sinGuardadoPreviaDevuelveCero`.
- [ ] **Step 2:** FAIL. **Step 3:** implementar: peso promedio en SharedPreferences `peso_promedio_<codigo>`; sin señal el stock muestra `producto.stock − producto.stockVentas` del producto guardado con la etiqueta "(sin conexión)"; "Cerrar sesión" con ventas locales → diálogo "Tienes N ventas sin enviar. Conéctate para enviarlas antes de cerrar sesión." y no cierra.
- [ ] **Step 4:** PASS; `dart analyze` sin issues nuevos; `flutter test` verde.
- [ ] **Step 5:** commit `feat: stock y peso promedio sin señal; no cerrar sesión con ventas sin enviar`.

### Task M8: Verificación en dispositivo

- [ ] Server de PRUEBAS con S1–S5, app release en el DOOGEE.
- [ ] Modo avión → crear venta con 2 productos → Finalizar → aparece "Pendiente de envío" → apagar el teléfono y encenderlo → sigue pendiente.
- [ ] Cambiar la hora del teléfono +10 min antes de volver la red (solo prueba) → quitar modo avión → se envía sola en ≤ 2 min → en la web la venta aparece con la hora real (no +10) y en el mapa.
- [ ] Forzar reenvío (misma venta dos veces vía cortar la respuesta) → una sola venta en `dbo.venta` para ese `uuid_movil`.
- [ ] Venta con señal: mismo flujo, se envía al Finalizar.
- [ ] PR `feat: venta sin señal` con lo anterior en "Pruebas".
