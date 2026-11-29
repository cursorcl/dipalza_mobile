# Datos maestros livianos y al día — plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** que el teléfono tenga clientes, productos (catálogo + stock) y condiciones de venta al día gastando pocos datos: compresión, ETag/304, stock separado y revisión cada 5 min con señal.

**Architecture:** el server comprime todo y pone ETag débil (`ShallowEtagHeaderFilter`) solo a las consultas de datos maestros; agrega `/api/productos/catalogo` y `/api/productos/stock`. La app guarda el ETag junto a cada lista (`CachedListStore`), pide con `If-None-Match` mediante una pieza única (`DescargaCondicional`), junta catálogo y stock por `articulo`, y `PrecargaDatosVenta` revisa cada 5 min con señal.

**Tech Stack:** Spring Boot 3.5.4 (MockMvc/@WebMvcTest, JUnit 5, Mockito) · Flutter/Dart (Dio, shared_preferences, flutter_test).

**Spec:** `docs/superpowers/specs/2026-11-28-datos-maestros-livianos-design.md`

## Global Constraints

- Todo en español: código nuevo, comentarios, commits, PRs.
- `GET /api/productos` y demás consultas existentes responden igual que hoy (la web y apps instaladas las usan).
- Un 304, un error o falta de señal **nunca** borran lo guardado en el teléfono.
- El catálogo nuevo **no incluye `costo`**.
- Revisión periódica: **cada 5 minutos**, solo con sesión y `ServerStatus.online`.
- ETag **débil** (`W/"..."`) y solo en: `/api/clientes/vendedor`, `/api/productos`, `/api/productos/catalogo`, `/api/productos/stock`, `/api/condicionventa`, `/api/rutas`, `/api/vendedores/*/*/rutas`.
- Ramas: server `feat/datos-maestros-livianos` desde `main`; mobile `feat/datos-maestros-livianos` desde `feat/venta-sin-senal` (usa `PrecargaDatosVenta`). Nunca push a main; PR con título `feat:`.
- El checkout de `dipalza_server` lo usa el IntelliJ del usuario (hoy en `feat/venta-completa-movil`): **avisar al usuario antes de cambiar de rama** en ese repo.
- Despliegue: server antes que la app.

## Review Focus

1. Hay ETag guardado pero la lista guardada se perdió o está corrupta → la app **no** debe mandar `If-None-Match` (si no, un 304 la deja sin datos). Test en Task 3.
2. Producto del catálogo sin fila de stock → stock 0; fila de stock de un producto que no está en el catálogo → se ignora. Test en Task 5.
3. App nueva contra server viejo (`/api/productos/catalogo` → 404) → usa `GET /api/productos`. Test en Task 5.
4. Sin señal en la revisión de 5 min → no se dispara (estado distinto de online) y no toca lo guardado. Test en Task 6.
5. `/api/productos/catalogo` y `/stock` no deben caer en `/{articulo}` (sería "Producto no encontrado"). Test en Task 2.

---

### Task 1 (server): compresión + ETag en consultas de datos maestros

**Files:**
- Create: `dipalza/src/main/java/cl/eos/dipalza/config/EtagConfig.java`
- Modify: `dipalza/src/main/resources/application.yml` (bloque `server:`)
- Test: `dipalza/src/test/java/cl/eos/dipalza/config/EtagConfigTest.java`

**Interfaces:**
- Produces: bean `FilterRegistrationBean<ShallowEtagHeaderFilter> filtroEtagDatosMaestros()` con los patrones de Global Constraints, `setWriteWeakETag(true)`, orden `Ordered.LOWEST_PRECEDENCE` (corre después de Spring Security).

- [ ] **Step 1: Test que falla.** `@WebMvcTest(value = {ProductoController.class, PingController.class}, excludeAutoConfiguration = SecurityAutoConfiguration.class)` + `@Import(EtagConfig.class)`, servicios con `@MockBean` (seguir el estilo de `ProductoControllerTest`).
  - `listaProductosLlevaEtagDebil`: `GET /api/productos` → 200 y header `ETag` que empieza con `W/"`.
  - `mismoEtagResponde304SinCuerpo`: segundo `GET /api/productos` con `If-None-Match` = ETag anterior → 304 y cuerpo vacío.
  - `consultaFueraDeLaListaNoLlevaEtag`: `GET /ping` → 200 sin header `ETag`.
- [ ] **Step 2:** `./mvnw -o test -Dtest=EtagConfigTest` → FAIL (no hay ETag).
- [ ] **Step 3:** Implementar `EtagConfig`. En `application.yml` agregar `server.compression.enabled: true`, `mime-types: application/json,text/html,text/css,application/javascript,text/plain`, `min-response-size: 1KB`.
- [ ] **Step 4:** `./mvnw -o test -Dtest=EtagConfigTest` → PASS; suite completa `./mvnw -o test` → verde.
- [ ] **Step 5:** commit `feat: compresión y ETag en las consultas de datos maestros`.

### Task 2 (server): `/api/productos/catalogo` y `/api/productos/stock`

**Files:**
- Create: `model/ProductoCatalogoDTO.java`, `model/ProductoStockDTO.java`
- Modify: `service/ProductoService.java`, `mapper/ProductoMapper.java`, `controller/ProductoController.java`
- Test: `ProductoControllerTest.java`, `service/ProductoServiceTest.java` (crear si no existe)

**Interfaces:**
- Produces (JSON con las mismas claves que `ProductoDTO`):
  - `ProductoCatalogoDTO`: `articulo, descripcion, ventaNeto, precioLista2, porcIla, porcCarne, unidad, numbered, codigoila, lastUpdate` (sin `costo`, sin stock, sin `numerados`).
  - `ProductoStockDTO`: `articulo, stock, pieces, stockVentas, piezasVentas`.
  - `ProductoService.getCatalogo(): List<ProductoCatalogoDTO>`, `ProductoService.getStock(): List<ProductoStockDTO>`.
  - `GET /api/productos/catalogo`, `GET /api/productos/stock`.

- [ ] **Step 1: Tests que fallan.**
  - controller `catalogoNoIncluyeCostoNiStock`: `$[0].articulo == "ART001"`, `$[0].costo` no existe, `$[0].stock` no existe.
  - controller `stockSoloTraeCodigoYCantidades`: `$[0].stock == 100.00`, `$[0].descripcion` no existe.
  - controller `catalogoNoSeConfundeConArticulo`: `GET /api/productos/catalogo` no llama a `findProductoById`.
  - service `catalogoYStockSalenDeTodosLosProductos`: con 2 entidades en el repo mockeado, ambos métodos devuelven 2 filas con el `articulo` de cada una.
- [ ] **Step 2:** `./mvnw -o test -Dtest='ProductoControllerTest,ProductoServiceTest'` → FAIL.
- [ ] **Step 3:** Implementar DTOs (records), mapeos y endpoints.
- [ ] **Step 4:** mismos tests → PASS; suite completa verde.
- [ ] **Step 5:** commit `feat: consultas de catálogo y stock de productos por separado`.

### Task 3 (mobile): ETag en `CachedListStore` + `DescargaCondicional`

**Files:**
- Modify: `lib/src/share/cached_list_store.dart`
- Create: `lib/src/share/descarga_condicional.dart`
- Test: `test/unit/cached_list_store_test.dart`, `test/unit/descarga_condicional_test.dart`

**Interfaces:**
- Produces:
  - `CachedListEntry<M>` agrega `final String? etag`.
  - `CachedListStore.write(List<M> items, {String? etag})` (guarda ETag en clave `${key}_etag`; sin etag la borra); `Future<void> marcarRevisado()` (actualiza solo `savedAt`).
  - `class DescargaCondicional { DescargaCondicional({Dio? dio}); Future<List<M>> lista<M>({required String ruta, Map<String, dynamic>? query, required CachedListStore<M> store, required M Function(Map<String, dynamic>) desdeJson}); }` — default `ApiClient().dio`.
  - Comportamiento: lee el store; manda `If-None-Match` solo si hay entrada válida **con** etag; acepta 200 y 304 (`validateStatus`); 304 → `marcarRevisado()` y devuelve lo guardado; 200 → parsea, `write(items, etag: header ETag)`, devuelve; cualquier error → `rethrow` sin tocar el store.

- [ ] **Step 1: Tests que fallan** (adaptador Dio falso como en `test/unit/peso_promedio_cache_test.dart`, Dio propio inyectado, `SharedPreferences.setMockInitialValues({})`):
  - store `writeConEtagLoDevuelveAlLeer`.
  - `primeraVezNoMandaIfNoneMatchYGuardaEtag`: request sin header; responde 200 + `ETag: W/"a"` → devuelve items, store con etag `W/"a"`.
  - `conEtagGuardadoY304DevuelveLoGuardado`: request con `If-None-Match: W/"a"`; 304 → mismos items.
  - `etagSinListaValidaNoMandaIfNoneMatch` (Review Focus 1): `_etag` guardado pero `_data` corrupto → request sin `If-None-Match`.
  - `sinSenalRelanzaYNoTocaLoGuardado`: `DioExceptionType.connectionError` → lanza; store intacto.
- [ ] **Step 2:** `flutter test test/unit/cached_list_store_test.dart test/unit/descarga_condicional_test.dart` → FAIL.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** mismos tests → PASS; `flutter test` verde.
- [ ] **Step 5:** commit `feat: descarga condicional con ETag para listas guardadas en el teléfono`.

### Task 4 (mobile): clientes y condiciones con descarga condicional

**Files:**
- Modify: `lib/src/bloc/clientes_bloc.dart`, `lib/src/bloc/condicion_venta_bloc.dart`
- Test: `test/unit/clientes_bloc_test.dart` (crear), `test/unit/condicion_venta_bloc_test.dart`

**Interfaces:**
- Consumes: `DescargaCondicional.lista` (Task 3).
- Produces:
  - `ClientesBloc.ensureFresh()`: emite lo guardado y **siempre** consulta (sin TTL) `'/api/clientes/vendedor'` con `{'codigoVendedor': vendedor}`. Inyección para tests: setter `@visibleForTesting set descarga(DescargaCondicional d)` (el bloc es singleton por factory).
  - `CondicionVentaBloc({DescargaCondicional? descarga, CachedListStore? store})` reemplaza `obtener`; `ensureFresh()` igual que hoy (memoria no vacía → devuelve); nuevo `Future<List<CondicionVentaModel>> refrescar()` que siempre consulta `'/api/condicionventa'` y ante error usa lo guardado.

- [ ] **Step 1: Tests que fallan.**
  - clientes `conCacheVigenteIgualConsultaAlServer`: cache escrita hace 1 min; `ensureFresh()` → el adaptador recibió 1 request.
  - clientes `sinSenalMantieneLosGuardados`: connectionError → `clientesList` = guardados.
  - condiciones: adaptar los 3 tests existentes a `descarga:` y agregar `refrescarTraeCambiosAunqueHayaEnMemoria` (1ª respuesta `[01]`, 2ª `[01, 02]` → `refrescar()` devuelve 2).
- [ ] **Step 2:** `flutter test test/unit/clientes_bloc_test.dart test/unit/condicion_venta_bloc_test.dart` → FAIL.
- [ ] **Step 3:** Implementar. `ClientesProvider.obtenerListaClientes` queda (otros usos); el bloc deja de usarlo.
- [ ] **Step 4:** PASS; `flutter test` verde.
- [ ] **Step 5:** commit `feat: clientes y condiciones de venta se revisan con ETag`.

### Task 5 (mobile): productos = catálogo + stock

**Files:**
- Create: `lib/src/model/producto_stock_model.dart`, `lib/src/bloc/unir_catalogo_stock.dart`
- Modify: `lib/src/bloc/productos_bloc.dart`
- Test: `test/unit/unir_catalogo_stock_test.dart`, `test/unit/productos_bloc_test.dart` (crear)

**Interfaces:**
- Consumes: `DescargaCondicional.lista` (Task 3), endpoints de Task 2.
- Produces:
  - `class ProductoStockModel {articulo, stock, pieces, stockVentas, piezasVentas}` con `fromJson/toJson` (claves del DTO).
  - `List<ProductosModel> unirCatalogoYStock(List<ProductosModel> catalogo, List<ProductoStockModel> stock)` — producto sin stock → stock/pieces/stockVentas/piezasVentas = 0; stock sin catálogo → ignorado; orden del catálogo.
  - `ProductsBloc.ensureFresh()`: emite lo guardado (`cache_productos_catalogo` + `cache_productos_stock`, unidos) y siempre consulta ambos; si catálogo responde **404** → `GET /api/productos` (store actual `cache_productos_list`) como hoy. Inyección: setter `@visibleForTesting set descarga(...)`.

- [ ] **Step 1: Tests que fallan.**
  - `unir`: `productoSinStockQuedaEnCero`, `stockSinProductoSeIgnora`, `stockSeAsignaPorArticulo` (A stock 5, B stock 7 → A=5, B=7).
  - bloc `catalogoYStockSeJuntan`: catálogo `[A]`, stock `[A:3]` → `productList[0].stock == 3`.
  - bloc `serverViejoUsaListaCompleta` (Review Focus 3): catálogo 404, `/api/productos` 200 → lista de `/api/productos`.
- [ ] **Step 2:** `flutter test test/unit/unir_catalogo_stock_test.dart test/unit/productos_bloc_test.dart` → FAIL.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** PASS; `flutter test` verde.
- [ ] **Step 5:** commit `feat: productos se bajan como catálogo y stock por separado`.

### Task 6 (mobile): revisión cada 5 minutos con señal

**Files:**
- Modify: `lib/src/ventas_locales/precarga_datos_venta.dart`
- Test: `test/unit/precarga_datos_venta_test.dart`

**Interfaces:**
- Consumes: `CondicionVentaBloc.refrescar()` (Task 4) en la carga por defecto de condiciones (en vez de `ensureFresh`).
- Produces: `static const intervalo = Duration(minutes: 5)`; `iniciar(conexion)` arranca además un `Timer.periodic(intervalo)` que llama `precargar()` solo si `conexion.status == ServerStatus.online`. Constructor acepta `Duration? intervalo` para tests.

- [ ] **Step 1: Tests que fallan** (`fakeAsync` o intervalo corto):
  - `cadaIntervaloConSenalVuelveADescargar`: online, avanza 2 intervalos → 2 rondas.
  - `sinSenalElTimerNoDescarga` (Review Focus 4): offline, avanza 1 intervalo → 0.
- [ ] **Step 2:** `flutter test test/unit/precarga_datos_venta_test.dart` → FAIL.
- [ ] **Step 3:** Implementar.
- [ ] **Step 4:** PASS; `flutter test` y `dart analyze` (mismos 8 issues previos).
- [ ] **Step 5:** commit `feat: datos maestros se revisan cada 5 minutos con señal`.

### Task 7: verificación contra PRUEBAS y en el teléfono

- [ ] `curl -s -D - -o /dev/null -H 'Accept-Encoding: gzip' -H "Authorization: Bearer $TOKEN" http://localhost:8080/api/productos/catalogo` → `Content-Encoding: gzip` y `ETag: W/"…"`. Repetir con `-H 'If-None-Match: <etag>'` → `304`. Igual para `/stock`, `/api/clientes/vendedor?codigoVendedor=…`, `/api/condicionventa`. Sin token → 401 sin ETag.
- [ ] Medir bytes de cada respuesta sin y con gzip (`curl -w '%{size_download}'`) y anotarlos en el PR.
- [ ] Teléfono: con señal 10 min sin cambios → en el log del server las revisiones devuelven 304; cambiar stock de un producto en PRUEBAS → ≤5 min después se ve en la app; sin señal se arma una venta con lo guardado.
- [ ] Push de ambas ramas y PRs `feat: datos maestros livianos …` (server primero). Merge solo con aprobación del usuario.
