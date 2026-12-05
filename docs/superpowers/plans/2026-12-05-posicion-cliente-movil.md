# Posición del cliente (app móvil) — Plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** El vendedor registra la ubicación de un cliente con un botón en la lista de clientes y en el encabezado de la venta; la app marca qué clientes ya tienen ubicación y, sin señal, guarda el registro y lo envía después.

**Architecture:**
- Código nuevo en `lib/src/cliente_posicion/`.
- Base sqlite propia `cliente_posicion.db` con dos tablas: `registradas` (última ubicación conocida por cliente, para pintar el ícono) y `pendientes` (cola de envíos).
- `ColaPosicionesCliente` envía la cola al registrar, al abrir la lista de clientes y cuando vuelve la conexión (mismo patrón que `SincronizadorVentas.iniciar(ConnectivityService)`). No se toca el servicio en segundo plano. *(Decisión del plan: evita depender del isolate del servicio y de los cambios de la rama de horario en `onStart`.)*
- Un widget compartido `BotonUbicacionCliente` resuelve todo el flujo (confirmar reemplazo, GPS, precisión, mensajes) en las dos pantallas.

**Tech Stack:** Flutter, Dio (`ApiClient`), sqflite (`sqflite_common_ffi` en tests), geolocator, Provider, mocktail.

**Spec:** `dipalza_server/docs/superpowers/specs/2026-12-04-posicion-cliente-design.md`. **API:** `dipalza_server/docs/superpowers/plans/2026-12-05-posicion-cliente-server.md` (Global Constraints).

## Global Constraints

- **Registrar**: `PUT /api/clientes/{rut}/posicion?codigo={codigo}` con `{ latitud, longitud, precisionM, registradaEpochMs, envioEpochMs }` (`envioEpochMs` = hora del teléfono al enviar, como en las ventas sin señal). 2xx → se borra de la cola. **400 o 404** → se descarta de la cola con log (no se va a aceptar nunca). Otro error o sin red → queda en la cola, se reintenta.
- **Leer**: `GET /api/clientes/posiciones?codigoVendedor={PreferenciasUsuario().vendedor}` → `{ totalClientes, posiciones: [{ rut, codigo, registradaEn, ... }] }`. La respuesta **reemplaza** la tabla `registradas`, excepto los clientes que tienen un pendiente en la cola (esos conservan la marca local).
- **Clave de cliente**: `"${rut.trim()}|${codigo.trim()}"`.
- **GPS**: posición **nueva** (`Geolocator.getCurrentPosition`, `LocationAccuracy.high`, timeout 20 s), nunca la última conocida. Precisión aceptada: `accuracy <= 50` m.
- **Textos exactos**:
  - Tooltip del botón: `Registrar ubicación`.
  - Confirmación (si el cliente ya tiene ubicación): título `Ubicación del cliente`, cuerpo `Este cliente ya tiene ubicación registrada el {dd-MM-yyyy HH:mm}. ¿Reemplazarla?`, botones `Cancelar` / `Reemplazar`.
  - Mientras espera el GPS: `Obteniendo ubicación…`.
  - Precisión insuficiente: `La ubicación no es precisa (±{N} m). Acércate a un lugar abierto e inténtalo de nuevo.` con acción `Reintentar`.
  - GPS apagado o sin permiso: `Activa la ubicación del teléfono para registrar al cliente.`
  - Sin respuesta del GPS en 20 s: `No se pudo obtener la ubicación. Inténtalo de nuevo.`
  - Enviado: `Ubicación registrada`. Encolado (sin red o error de red): `Ubicación guardada; se enviará cuando haya conexión`.
- **Ícono**: `Icons.location_on` (color primario) si el cliente tiene ubicación; `Icons.add_location_alt_outlined` (gris) si no.
- **Cola**: tope 200 filas (descartar las más antiguas); por cliente queda solo el último pendiente (un nuevo registro reemplaza al pendiente anterior del mismo cliente).
- **Horario de jornada**: no requiere código: el bloqueo de jornada ya cubre los toques de toda la app.
- **Tests**: `flutter test`; sqlite con `sqflite_common_ffi` como `almacen_ventas_locales_test.dart`; mocktail para Dio y para el GPS (detrás de una función inyectable). `dart analyze` sin errores nuevos.
- **Rama y PR**: rama `feat/posicion-cliente` desde `origin/main` (no desde la de horario); PR contra `main`, título `feat: registrar la ubicación del cliente desde la lista y la venta`. Push/PR solo con autorización.

## Review Focus

1. **Registrar sin señal y luego con señal**: el ícono se marca al instante y el envío ocurre al volver la conexión, una vez. Test `cola_sinRed_luegoConexion_envíaUnaVez` (Task 2).
2. **Registrar dos veces el mismo cliente sin señal**: solo viaja la última. Test `cola_mismoCliente_reemplazaPendiente` (Task 2).
3. **Recarga del server mientras hay pendientes**: no borra la marca local de los pendientes. Test `refrescar_conservaMarcaDePendientes` (Task 1).
4. **Cliente con código en blanco**: la clave y la URL funcionan (`?codigo=`). Test `provider_codigoEnBlanco_envíaParámetroVacío` (Task 1).
5. **Usuario cancela la confirmación de reemplazo**: no se pide GPS ni se encola nada. Test `boton_cancelaReemplazo_noHaceNada` (Task 3).

---

### Task 0: Rama (manual)

- [ ] `git fetch origin && git switch -c feat/posicion-cliente origin/main && git branch --unset-upstream` (la rama de horario queda intacta); commitear este plan: `docs: plan de la posición del cliente en la app`.

### Task 1: Almacén local y proveedor HTTP

**Files:**
- Create: `lib/src/cliente_posicion/almacen_posicion_cliente.dart`, `lib/src/cliente_posicion/posicion_cliente_provider.dart`
- Test: `test/unit/almacen_posicion_cliente_test.dart`, `test/unit/posicion_cliente_provider_test.dart`

**Interfaces:**
- Produces:
  - `class PendientePosicionCliente { int? id; String rut; String codigo; double latitud; double longitud; double? precisionM; DateTime registradaEn; }`
  - `abstract class AlmacenPosicionCliente`: `Future<Map<String, DateTime>> registradas()`, `Future<void> marcarRegistrada(String rut, String codigo, DateTime en)`, `Future<void> reemplazarRegistradas(Map<String, DateTime> delServer)` (conserva las claves con pendiente), `Future<void> encolar(PendientePosicionCliente p)`, `Future<List<PendientePosicionCliente>> pendientes()`, `Future<void> borrarPendiente(int id)`.
  - `AlmacenPosicionClienteSqlite({String? rutaArchivo, DatabaseFactory? fabrica})` + `static instancia` (archivo `cliente_posicion.db`; si la apertura falla, el siguiente acceso reintenta, como `AlmacenJornadaSqlite`).
  - `String clienteKey(String rut, String codigo)`.
  - `class PosicionClienteProvider({Dio? dio})`: `Future<void> enviar(PendientePosicionCliente p, {required int envioEpochMs})` (lanza `DioException`) y `Future<Map<String, DateTime>> registradasDelVendedor(String codigoVendedor)`.

- [ ] **Step 1: Tests que fallan:** `marcarYLeerRegistradas`, `encolar_mismoCliente_reemplazaPendiente`, `encolar_tope200_descartaAntiguos`, `refrescar_conservaMarcaDePendientes`, `provider_enviar_armaCuerpoYUrl`, `provider_codigoEnBlanco_envíaParámetroVacío`, `provider_registradas_parsea`.
- [ ] **Step 2:** `flutter test test/unit/almacen_posicion_cliente_test.dart test/unit/posicion_cliente_provider_test.dart` → FAIL.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** Mismo comando → PASS.
- [ ] **Step 5:** Commit `feat: almacén local y proveedor de la posición del cliente`.

### Task 2: Cola de envío y registro con GPS

**Files:**
- Create: `lib/src/cliente_posicion/cola_posiciones_cliente.dart`, `lib/src/cliente_posicion/registro_posicion_cliente.dart`
- Modify: `lib/main.dart` (`ColaPosicionesCliente.instancia.iniciar(context.read<ConnectivityService>())` junto a `SincronizadorVentas.instancia.iniciar`)
- Test: `test/unit/cola_posiciones_cliente_test.dart`, `test/unit/registro_posicion_cliente_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `ColaPosicionesCliente({required AlmacenPosicionCliente almacen, required PosicionClienteProvider provider, int Function()? ahoraEpochMs})`: `Future<void> enviarPendientes()` (no lanza; envíos simultáneos comparten el Future en curso; 400/404 descartan con `creaLogError`), `void iniciar(ConnectivityService c)`, `Future<void> refrescarRegistradas()` (no lanza), `static instancia`.
  - `enum ResultadoRegistro { enviado, encolado, precisionInsuficiente, sinGps, sinRespuestaGps }` y `class RegistroPosicionCliente({required ColaPosicionesCliente cola, required AlmacenPosicionCliente almacen, Future<Position> Function()? posicionActual, Future<bool> Function()? gpsDisponible, DateTime Function()? reloj})` con `Future<({ResultadoRegistro resultado, double? precision})> registrar(String rut, String codigo)`: verifica GPS/permiso → pide posición (timeout 20 s) → si `accuracy > 50` devuelve `precisionInsuficiente` con la precisión → si no, `marcarRegistrada` + `encolar` + `enviarPendientes()`; devuelve `enviado` si la cola quedó sin ese pendiente, si no `encolado`.

- [ ] **Step 1: Tests que fallan:** `cola_ok_borraPendiente`, `cola_400_descartaConLog`, `cola_errorDeRed_conserva`, `cola_sinRed_luegoConexion_envíaUnaVez`, `cola_mismoCliente_reemplazaPendiente`, `cola_envíosSimultáneos_compartenFuture`, `registro_precision60_noEncola`, `registro_precision30_marcaYEnvía`, `registro_sinRed_encolado`, `registro_gpsApagado_sinGps`, `registro_timeout_sinRespuestaGps`.
- [ ] **Step 2:** `flutter test test/unit/cola_posiciones_cliente_test.dart test/unit/registro_posicion_cliente_test.dart` → FAIL.
- [ ] **Step 3:** Implementar e integrar en `main.dart`.
- [ ] **Step 4:** Mismo comando → PASS; `flutter test` completo y `dart analyze`.
- [ ] **Step 5:** Commit `feat: cola y registro con GPS de la posición del cliente`.

### Task 3: Botón en la lista de clientes

**Files:**
- Create: `lib/src/cliente_posicion/boton_ubicacion_cliente.dart`
- Modify: `lib/src/page/cliente/clientes.page.dart` (cargar `registradas()` al abrir + `refrescarRegistradas()` y `enviarPendientes()` en segundo plano; el botón va en `_creaCard` antes del botón de historial, en todos los modos de la pantalla)
- Test: `test/widget/boton_ubicacion_cliente_test.dart`

**Interfaces:**
- Consumes: Task 2.
- Produces: `class BotonUbicacionCliente extends StatelessWidget { final String rut; final String codigo; final DateTime? registradaEn; final RegistroPosicionCliente registro; final VoidCallback alRegistrar; }` — muestra el ícono de Global Constraints, el diálogo de confirmación si `registradaEn != null`, un SnackBar `Obteniendo ubicación…` mientras espera y el mensaje del resultado (con acción `Reintentar` en precisión insuficiente). `alRegistrar` avisa a la pantalla para refrescar las marcas.

- [ ] **Step 1: Tests que fallan:** `boton_sinUbicacion_iconoVacío`, `boton_conUbicacion_iconoLleno`, `boton_cancelaReemplazo_noHaceNada`, `boton_reemplaza_registra`, `boton_precisión_muestraMensajeYReintentar`, `boton_encolado_muestraMensaje`, `boton_textosExactos`.
- [ ] **Step 2:** `flutter test test/widget/boton_ubicacion_cliente_test.dart` → FAIL.
- [ ] **Step 3:** Implementar e integrar en `clientes.page.dart`. El botón no debe disparar el `onTap` de la tarjeta (selección de cliente).
- [ ] **Step 4:** Mismo comando → PASS; `flutter test` completo y `dart analyze`.
- [ ] **Step 5:** Commit `feat: botón para registrar la ubicación en la lista de clientes`.

### Task 4: Botón en el encabezado de la venta

**Files:**
- Modify: `lib/src/page/ventas/venta.encabezado.edicion.page.dart` (junto al campo de cliente, visible solo con `_clienteSeleccionado != null`)
- Test: agregar `encabezado_conCliente_muestraBotonUbicacion` y `encabezado_sinCliente_noMuestraBoton` (archivo de test del encabezado si existe; si no, `test/widget/venta_encabezado_ubicacion_test.dart`)

- [ ] **Step 1:** Tests que fallan. **Step 2:** correrlos → FAIL. **Step 3:** Implementar (reutiliza `BotonUbicacionCliente`; la marca se lee de `AlmacenPosicionClienteSqlite.instancia.registradas()` al elegir cliente). **Step 4:** `flutter test` completo y `dart analyze` → PASS. **Step 5:** Commit `feat: botón para registrar la ubicación del cliente desde la venta`.

### Task 5: Prueba manual y PR

- [ ] En un teléfono contra el server de pruebas (con la rama del server desplegada allí, si el usuario lo autoriza): registrar un cliente desde la lista y otro desde una venta; repetir sin señal (modo avión) y verificar el envío al volver la red; verificar el reemplazo con confirmación; verificar en la web la capa Clientes y la distancia de una venta terminada.
- [ ] Push y PR solo con autorización.
