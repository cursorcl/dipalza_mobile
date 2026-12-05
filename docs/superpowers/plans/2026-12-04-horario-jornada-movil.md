# Horario de jornada por vendedor (app móvil): agenda, bloqueo, avisos y registro de jornada — Plan de implementación

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** La app descarga la agenda del vendedor (hoy + 7 días) y con ella:
- bloquea la interfaz fuera de horario;
- avisa 1 h antes de la salida y a la hora de salida;
- registra el inicio, el término y la última actividad de la jornada;
- deja de enviar posiciones GPS fuera de horario.

Todo lo pendiente se sigue enviando aunque sea fuera de horario.

**Architecture:**
- **Código nuevo:** todo va en `lib/src/jornada/`.
- **Datos compartidos entre isolates:** la agenda, la cola de eventos y las marcas del día viven en una base sqlite propia (`jornada.db`), para que el isolate del servicio en segundo plano lea siempre lo último. `SharedPreferences` no sirve para esto: cachea por isolate y no hay `reload()`.
- **Isolate principal:**
  - `ControlJornada` (`ChangeNotifier`) evalúa cada 30 s si la app está habilitada;
  - un `Listener` en `MaterialApp.builder` detecta interacciones y superpone la pantalla de bloqueo;
  - `AvisosJornada` programa las notificaciones locales.
- **Isolate del servicio:**
  - en su tick de 30 s descarga la agenda cada hora;
  - registra el TERMINO a la hora de salida;
  - vacía la cola de eventos;
  - omite el envío de posiciones nuevas fuera de horario.

**Tech Stack:** Flutter (Dart), Dio (`ApiClient`), sqflite (`sqflite_common_ffi` en tests), `flutter_local_notifications` 18 (+ paquete nuevo `timezone`), `flutter_background_service`, Provider, mocktail.

**Spec:** `dipalza_server/docs/superpowers/specs/2026-12-02-horario-jornada-vendedor-design.md`, sección "Móvil", más las decisiones del usuario recogidas allí:
- la hora del teléfono se usa tal cual (los equipos son gestionados);
- la agenda se renueva cada hora;
- el registro es automático;
- lo pendiente se envía igual.

La API del server ya está en producción, mergeada en dipalza_server#142.

## Global Constraints

### API

- **`GET /api/jornada/agenda`** devuelve `[{ "fecha": "yyyy-MM-dd", "trabaja": bool, "entrada": "HH:mm" | null, "salida": "HH:mm" | null, "origen": "BASE"|"VENDEDOR"|"FERIADO"|"ESPECIAL" }]`, siempre con 8 elementos desde hoy. Un usuario sin vendedor recibe 404, y entonces la app no bloquea.
- **`POST /api/jornada/eventos`:**
  - cuerpo: `[{ "tipo": "INICIO"|"TERMINO"|"ULTIMA_ACTIVIDAD", "fechaHora": "<ISO-8601 con offset>", "latitud": double?, "longitud": double?, "sinSenal": bool }]`;
  - respuesta: 204;
  - es idempotente: el server guarda el inicio mínimo y el término y la última actividad máximos;
  - `fechaHora` **debe llevar offset**, por ejemplo `2026-12-04T09:07:00-03:00`; sin offset el server responde 400.
- **Login fuera de horario:**
  - `POST /auth/login` responde **403** con `{"message": "...", "codigo": "FUERA_DE_HORARIO", "proximaEntrada": "yyyy-MM-ddTHH:mm"|null}`;
  - la app muestra `message` tal cual;
  - el rechazo lo activa el server con `dipalza.horario.restringir-login`.

### Reglas

- **Hora:** `DateTime.now()` del teléfono, sin corrección. Las fechas de la agenda son locales.
- **Dentro de horario:** `entrada <= ahora < salida` en el día de hoy, con la entrada inclusiva y la salida exclusiva. Un día con `trabaja = false`, o con entrada o salida null, está fuera de horario.
- **Sin agenda:** no se bloquea si no hay agenda guardada, si la guardada no contiene la fecha de hoy, si el usuario no tiene sesión o si el server respondió 404 (sin vendedor).
- **Lo que nunca se bloquea:**
  - el envío de ventas pendientes (`SincronizadorVentas`);
  - la precarga;
  - la cola de posiciones;
  - la cola de eventos;
  - la renovación de sesión;
  - la descarga de la agenda.
- **Renovación de la agenda:**
  - al iniciar sesión (login y `AuthGate` con sesión válida);
  - al volver la app a primer plano;
  - **cada 60 min** desde el tick del servicio en segundo plano;
  - un fallo de red conserva la agenda anterior.

### Avisos

- **Textos:**
  - "Tu jornada termina en 1 hora" (cuerpo `"Tu horario de hoy termina a las {HH:mm}."`), a la salida − 60 min;
  - "Tu jornada terminó" (cuerpo `"La app se bloqueó hasta tu próxima entrada."`), a la hora de salida.
- **Programación:**
  - se programan para los días de la agenda con salida futura;
  - el aviso de 1 h se omite si ya pasó;
  - se reprograman **cancelando antes** los ids del rango propio.
- **Ids:** `7000 + índiceDía * 2` para el de 1 h y `7001 + índiceDía * 2` para el de término, con índice 0..7.
- **Canal Android:** `dipalza_jornada_channel`, "Jornada laboral", importancia alta.
- **Modo:** `AndroidScheduleMode.inexactAllowWhileIdle`, porque el bloqueo no depende de la notificación. Zona horaria `tz.getLocation('America/Santiago')`.

### Pantalla de bloqueo

- Título "Fuera de tu horario de trabajo".
- Muestra el horario de hoy (`"Hoy: {HH:mm} a {HH:mm}"`, o `"Hoy no tienes jornada"`) y la próxima entrada (`"Tu próxima jornada: {dd-MM-yyyy} a las {HH:mm}"`, o `"Sin jornada en los próximos 7 días"`).
- Se superpone a toda la navegación, con `ModalBarrier` y `AbsorbPointer` sobre el `Navigator`.
- No se muestra en las pantallas de login, configuración de servidor ni cambio de clave obligatorio. Se evalúa solo si `refreshToken` no está vacío y `vendedor` no está vacío.

### Registro de jornada

Las marcas por día se guardan en la tabla `marcas(fecha TEXT, tipo TEXT, PRIMARY KEY(fecha, tipo))`.

- **INICIO:** primera interacción (`onPointerDown`) dentro del horario de hoy, si no existe la marca `INICIO` de hoy. Lleva la última posición conocida si está disponible (`Geolocator.getLastKnownPosition()`, con timeout de 2 s) y, si no, va sin posición.
- **ULTIMA_ACTIVIDAD:**
  - en cada interacción dentro del horario de hoy se guarda la hora en la tabla `marcas` (con escritura limitada a una por minuto);
  - se encola un evento con esa hora al pasar la app a segundo plano (`AppLifecycleState.paused`) y al bloquearse.
- **TERMINO:**
  - lo encola el **servicio en segundo plano**, en el primer tick con `ahora >= salida` de hoy, si hay marca `INICIO` y no hay marca `TERMINO` de hoy;
  - `fechaHora` = **la salida programada de hoy** (hoy + `salida`, con offset local), no la hora del tick;
  - se graba la marca `TERMINO`.
- **`sinSenal`:** es `true` si el evento no se pudo enviar en el primer intento. La cola guarda `intentos`; al enviar, `sinSenal = intentos > 0`.

### Cola de eventos

- Tabla `eventos` en `jornada.db`: `id`, `tipo`, `fechaHora`, `latitud`, `longitud`, `intentos`.
- Se envía en lotes de hasta 50, en orden de `id`. Un 2xx elimina el lote; cualquier otro resultado incrementa `intentos` y corta el ciclo.
- Tope de 1000 filas: si se supera, se descartan las más antiguas.

### GPS

- En el tick del servicio, si la agenda cubre hoy y la hora está fuera de horario, **no se pide posición nueva**: se registra `'Fuera de horario, sin posición'` en `_registrarBG`.
- Igual se vacían `PosicionQueueDB` y la cola de eventos.

### Varios

- **Cierre de sesión:** `borrarCredenciales` vacía `agenda` y `marcas`, pero **no** la cola de eventos, que se envía cuando haya sesión. También cancela los avisos del rango 7000–7015.
- **Tests:** `flutter test` (todos) o `flutter test test/unit/<archivo>`. Usar `sqflite_common_ffi` como `almacen_ventas_locales_test.dart`, mocktail para Dio y las dependencias inyectables (reloj, almacén, plugin de notificaciones detrás de una interfaz propia).
- **Análisis:** `dart analyze` sin errores nuevos.
- **Rama y PR:**
  - rama `feat/horario-jornada-movil`, creada desde `origin/main` (avisar antes de cambiar de rama);
  - PR contra `main`, título `feat: bloqueo de la app fuera del horario de trabajo y registro de jornada`.
- **Fuera de alcance:** la posición del cliente va en otra rama. No se toca nada de ese feature aquí.

## Review Focus

1. **App abierta a las 18:23 → 18:24:** la pantalla de bloqueo aparece sola, sin tocar nada, porque `ControlJornada` reevalúa con un timer. Una venta a medio hacer sigue en su pantalla debajo. Lo cubren `control_pasaABloqueadoEnSalida` (Task 4) y `overlay_seSuperponeSinPerderRuta` (Task 5).
2. **Instalación nueva o teléfono sin señal desde ayer:** si la agenda no cubre hoy, no se bloquea. Lo cubre `control_agendaSinHoy_noBloquea` (Task 4).
3. **Teléfono apagado de 17:00 a 22:00:** al encender, el TERMINO va con `fechaHora` = 18:24 de hoy, no 22:00, y una sola vez. Lo cubre `termino_detectadoTarde_usaSalidaProgramadaUnaVez` (Task 7).
4. **Envío fallido de eventos:** el lote queda, `intentos` sube y el siguiente envío marca `sinSenal = true`. Nada se pierde ni se duplica en el server. Lo cubre `cola_falloLuegoExito_marcaSinSenal` (Task 3).
5. **Cierre de sesión con eventos en cola:** la cola se conserva y se envía con la siguiente sesión; los avisos se cancelan. Lo cubre `cierreSesion_conservaColaYCancelaAvisos` (Task 8).

---

### Task 0: Rama (manual)

- [ ] **Step 1: Avisar al usuario y crear la rama.** Ejecutar `git fetch origin && git switch -c feat/horario-jornada-movil origin/main && git branch --unset-upstream`. La rama actual es `fix/ruta-sin-conduccion`, ya mergeada.
- [ ] **Step 2: Commitear este plan.** Mensaje: `docs: plan del horario de jornada en la app`.

### Task 1: Modelo de agenda y reglas de horario

**Files:**
- Create: `lib/src/jornada/agenda_jornada.dart`
- Test: `test/unit/agenda_jornada_test.dart`

**Interfaces:**
- Produces:
  - `class DiaAgenda { final DateTime fecha /*solo fecha local*/; final bool trabaja; final String? entrada; final String? salida; final String origen; factory DiaAgenda.fromJson(Map<String,dynamic>); Map<String,dynamic> toJson(); DateTime? inicio(); DateTime? fin(); bool get tieneTramo; }`. Los métodos `inicio()` y `fin()` combinan la fecha con `HH:mm` en hora local, y devuelven null si no hay tramo.
  - `class AgendaJornada { final List<DiaAgenda> dias; AgendaJornada(this.dias); factory AgendaJornada.fromJsonList(List<dynamic>); List<Map<String,dynamic>> toJsonList(); DiaAgenda? diaDe(DateTime fecha); bool cubre(DateTime fecha); bool dentroDeHorario(DateTime ahora); DateTime? proximaEntrada(DateTime ahora); }`
    - `proximaEntrada` devuelve el primer `inicio() > ahora` de la lista;
    - `dentroDeHorario` aplica la regla de Global Constraints.
  - `String formatearHoraAgenda(DateTime)` → `HH:mm` y `String formatearFechaAgenda(DateTime)` → `dd-MM-yyyy`.

- [ ] **Step 1: Escribir los tests que fallan.**
  - `fromJson_feriado_sinTramo`
  - `dentro_bordes`: 09:00 → true, 18:23:59 → true, 18:24 → false, 08:59 → false
  - `dentro_diaSinTrabajo_false`
  - `dentro_fechaNoCubierta_false`
  - `cubre_hoySiNo`
  - `proximaEntrada_viernesTarde_lunes0900`
  - `proximaEntrada_antesDeEntradaHoy_hoy`
  - `proximaEntrada_sinMas_null`
  - `roundtrip_json`
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/unit/agenda_jornada_test.dart`.
- [ ] **Step 3: Implementar.**
- [ ] **Step 4: Correr los tests y verificar que pasan.** Mismo comando. Esperado: PASS.
- [ ] **Step 5: Commit.** Mensaje: `feat: modelo de agenda de jornada y reglas de horario`.

### Task 2: Almacén `jornada.db` (agenda y marcas) y proveedor HTTP de la agenda

**Files:**
- Create: `lib/src/jornada/almacen_jornada.dart`
- Create: `lib/src/jornada/agenda_provider.dart`
- Test: `test/unit/almacen_jornada_test.dart`
- Test: `test/unit/agenda_provider_test.dart`

**Interfaces:**
- Produces `abstract class AlmacenJornada` con estos métodos:
  - `Future<AgendaJornada?> leerAgenda()`
  - `Future<void> guardarAgenda(AgendaJornada a, DateTime descargadaEn)`
  - `Future<DateTime?> agendaDescargadaEn()`
  - `Future<bool> tieneMarca(String fecha, String tipo)`
  - `Future<void> marcar(String fecha, String tipo, {String? valor})`
  - `Future<String?> valorMarca(String fecha, String tipo)`
  - `Future<void> borrarAgendaYMarcas()`
- Produces `class AlmacenJornadaSqlite implements AlmacenJornada`:
  - constructor `({String? rutaArchivo, DatabaseFactory? fabrica})`, como `AlmacenVentasLocalesSqlite`;
  - un singleton `AlmacenJornadaSqlite.instancia` que abre el archivo `jornada.db` en el directorio de bases de datos;
  - tablas `agenda(id INTEGER PRIMARY KEY CHECK(id = 1), json TEXT, descargada_en TEXT)`, `marcas(fecha, tipo, valor, PRIMARY KEY(fecha, tipo))` y `eventos` (definida en Task 3, pero creada aquí en `onCreate`, versión 1).
- Produces `class AgendaProvider { AgendaProvider({Dio? dio}); Future<AgendaJornada?> descargar(); }`:
  - usa `ApiClient().dio` por defecto;
  - un 404 devuelve `null`, que significa "sin vendedor, no bloquear";
  - otros errores **lanzan** la excepción, para que el que llama conserve la agenda anterior.

- [ ] **Step 1: Escribir los tests que fallan.**
  - Almacén:
    - `guardarYLeerAgenda`
    - `leerSinAgenda_null`
    - `marcas_porFechaYTipo`
    - `valorMarca_actualiza`
    - `borrarAgendaYMarcas_noTocaEventos`
  - Provider (Dio mockeado):
    - `descargar_ok_parsea8Dias`
    - `descargar_404_null`
    - `descargar_500_lanza`
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/unit/almacen_jornada_test.dart test/unit/agenda_provider_test.dart`.
- [ ] **Step 3: Implementar.**
- [ ] **Step 4: Correr los tests y verificar que pasan.** Mismo comando. Esperado: PASS.
- [ ] **Step 5: Commit.** Mensaje: `feat: almacén local de la agenda de jornada y su descarga`.

### Task 3: Cola de eventos de jornada

**Files:**
- Create: `lib/src/jornada/cola_eventos_jornada.dart`
- Test: `test/unit/cola_eventos_jornada_test.dart`

**Interfaces:**
- Consumes: la base de datos de `AlmacenJornadaSqlite` (Task 2). Expone `Future<Database> get database` para que la cola use la misma conexión.
- Produces:
  - `enum TipoEventoJornada { INICIO, TERMINO, ULTIMA_ACTIVIDAD }`
  - `class EventoJornada { int? id; TipoEventoJornada tipo; DateTime fechaHora; double? latitud; double? longitud; int intentos; Map<String,dynamic> toApi(); }`, donde `toApi` usa `fechaHoraConOffset(fechaHora)` y `sinSenal: intentos > 0`
  - `String fechaHoraConOffset(DateTime local)`: `2026-12-04T09:07:00-03:00`, con la zona horaria del teléfono
  - `class ColaEventosJornada` con:
    - constructor `({required Future<Database> Function() abrir, required Future<void> Function(List<Map<String,dynamic>>) enviarLote})`;
    - `Future<void> encolar(EventoJornada e)`;
    - `Future<int> pendientes()`;
    - `Future<bool> enviarPendientes()`: `true` si quedó vacía; aplica las reglas de Global Constraints (lotes de 50, intentos, tope 1000);
    - `static ColaEventosJornada instancia`, que usa `ApiClient().dio.post('/api/jornada/eventos', data: lote)`.

- [ ] **Step 1: Escribir los tests que fallan.**
  - `fechaHoraConOffset_formato`: verifica el patrón con regex `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$`
  - `encolarYEnviar_ok_vacia`
  - `cola_falloLuegoExito_marcaSinSenal`: el primer `enviarLote` lanza, el segundo captura el lote con `sinSenal = true`
  - `lotesDe50_enOrden`
  - `tope1000_descartaAntiguos`
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/unit/cola_eventos_jornada_test.dart`.
- [ ] **Step 3: Implementar.**
- [ ] **Step 4: Correr los tests y verificar que pasan.** Mismo comando. Esperado: PASS.
- [ ] **Step 5: Commit.** Mensaje: `feat: cola persistente de eventos de jornada`.

### Task 4: `ControlJornada`: estado habilitado o bloqueado, renovación de agenda e interacciones

**Files:**
- Create: `lib/src/jornada/control_jornada.dart`
- Test: `test/unit/control_jornada_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 2 y 3.
- Produces `class ControlJornada extends ChangeNotifier` con:
  - constructor `({required AlmacenJornada almacen, required AgendaProvider provider, required ColaEventosJornada cola, required bool Function() haySesion, DateTime Function()? reloj, Future<Position?> Function()? ultimaPosicion, AvisosJornada? avisos})`, más `static ControlJornada instancia`;
  - `bool get bloqueado` y `DiaAgenda? get hoy` y `DateTime? get proximaEntrada`;
  - `Future<void> iniciar()`: carga la agenda guardada, evalúa y arranca un `Timer.periodic(30 s, evaluar)`;
  - `Future<void> renovarAgenda()`: llama a `provider.descargar()`. Si devuelve una agenda, la guarda y reprograma los avisos; si devuelve `null` (404), borra la agenda guardada; si falla, conserva la anterior. Siempre termina con `evaluar()`;
  - `void evaluar()`:
    - `bloqueado = haySesion() && agenda != null && agenda.cubre(hoy) && !agenda.dentroDeHorario(ahora)`;
    - notifica solo si el valor cambió;
    - al pasar de habilitado a bloqueado encola `ULTIMA_ACTIVIDAD` con la última actividad guardada de hoy (si existe) e intenta `cola.enviarPendientes()`;
  - `Future<void> alInteractuar()`: si está dentro del horario de hoy, registra el INICIO (una vez por día, con `ultimaPosicion()` y timeout de 2 s) y actualiza la marca `ULTIMA_ACTIVIDAD` (una escritura por minuto como máximo);
  - `Future<void> alPasarASegundoPlano()`: encola `ULTIMA_ACTIVIDAD` con la marca de hoy, si existe, e intenta enviar;
  - `void detener()`.

- [ ] **Step 1: Escribir los tests que fallan** (reloj y dependencias falsos).
  - `control_sinSesion_noBloquea`
  - `control_agendaSinHoy_noBloquea`
  - `control_404_borraAgendaYNoBloquea`
  - `control_renovarFalla_conservaAnterior`
  - `control_pasaABloqueadoEnSalida`: reloj de 18:23:30 → 18:24:00 → `evaluar` → `bloqueado` y una notificación del `ChangeNotifier`
  - `control_alBloquear_encolaUltimaActividad`
  - `interaccion_dentro_registraInicioUnaVez`
  - `interaccion_fuera_noRegistra`
  - `ultimaActividad_limitadaAUnaPorMinuto`
  - `segundoPlano_encolaUltimaActividad`
  - `renovar_reprogramaAvisos` (con avisos falsos)
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/unit/control_jornada_test.dart`.
- [ ] **Step 3: Implementar.** Las fechas de las marcas usan `yyyy-MM-dd` local.
- [ ] **Step 4: Correr los tests y verificar que pasan.** Mismo comando. Esperado: PASS.
- [ ] **Step 5: Commit.** Mensaje: `feat: control de jornada que habilita o bloquea la app según la agenda`.

### Task 5: Pantalla de bloqueo, integración en `MyApp`, login y ciclo de vida

**Files:**
- Create: `lib/src/jornada/pantalla_bloqueo.dart`
- Modify: `lib/main.dart`:
  - `MaterialApp.builder` con `Listener(onPointerDown: (_) => ControlJornada.instancia.alInteractuar())` y `Stack[child, if bloqueado → PantallaBloqueo]`, escuchando `ControlJornada.instancia` con `AnimatedBuilder`;
  - `iniciar()` en `initState` (post-frame), junto a `SincronizadorVentas`.
- Modify: `lib/src/page/login/login.page.dart` (después del login OK y de `notificarCredencialesActualizadas`) y `lib/src/page/login/auth_gate.dart` (sesión válida): `await ControlJornada.instancia.renovarAgenda()` sin bloquear la navegación si falla.
- Modify: `lib/src/page/home/home.page.dart` `didChangeAppLifecycleState`:
  - `resumed` → `renovarAgenda()`;
  - `paused` → `alPasarASegundoPlano()`.
- Modify: `lib/src/provider/vendedor_provider.dart`: verificar que el 403 muestre `data['message']`; si cae en una rama genérica, agregar `case 403` con `message`.
- Test: `test/widget/pantalla_bloqueo_test.dart`
- Test: agregar `login_403FueraDeHorario_muestraMensajeServer` en el test del provider de login existente, o crear `test/unit/vendedor_provider_403_test.dart`

**Interfaces:**
- Produces `class PantallaBloqueo extends StatelessWidget { final DiaAgenda? hoy; final DateTime? proximaEntrada; }`, con los textos exactos de Global Constraints. También muestra el ícono `Icons.lock_clock` y el nombre del vendedor (`PreferenciasUsuario().nombre` o el equivalente existente).
- La condición de no mostrar el bloqueo en login, servidor y cambio de clave se cumple con `haySesion`. Si alguna de esas pantallas puede verse con sesión activa (por ejemplo, el cambio de clave obligatorio), excluirla comparando la ruta actual vía `HomeNavigatorObserver` o el `AppNavigator` existente, y dejarlo explicado en el reporte.

- [ ] **Step 1: Escribir los tests que fallan.**
  - `pantalla_textosHoyYProxima`
  - `pantalla_sinJornadaHoy_texto`
  - `pantalla_sinProxima_texto`
  - `overlay_seSuperponeSinPerderRuta`: `MaterialApp` de prueba con el mismo `builder`, empuja una ruta, bloquea, verifica la pantalla y que la ruta sigue montada; al desbloquear, la ruta sigue ahí
  - `overlay_absorbeToques`
  - `login_403FueraDeHorario_muestraMensajeServer`
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/widget/pantalla_bloqueo_test.dart`.
- [ ] **Step 3: Implementar la pantalla y las integraciones.**
- [ ] **Step 4: Verificar.** Ejecutar `flutter test` (todo) y `dart analyze`. Esperado: PASS y sin errores nuevos.
- [ ] **Step 5: Commit.** Mensaje: `feat: pantalla de bloqueo fuera de horario e integración con login y ciclo de vida`.

### Task 6: Avisos locales de fin de jornada

**Files:**
- Modify: `pubspec.yaml`, para agregar `timezone` (la versión compatible con `flutter_local_notifications` 18)
- Create: `lib/src/jornada/avisos_jornada.dart`
- Modify: `lib/main.dart`, para que al iniciar la app se ejecute `tz.initializeTimeZones()` y se cree el canal `dipalza_jornada_channel` junto al canal existente
- Test: `test/unit/avisos_jornada_test.dart`

**Interfaces:**
- Produces:
  - `abstract class ProgramadorNotificaciones { Future<void> cancelar(int id); Future<void> programar(int id, String titulo, String cuerpo, DateTime cuandoLocal); }`
  - `class ProgramadorFlnp implements ProgramadorNotificaciones`, que usa `zonedSchedule` con `tz.TZDateTime.from(cuando, tz.getLocation('America/Santiago'))`, `inexactAllowWhileIdle` y el canal de Global Constraints
  - `class AvisosJornada { AvisosJornada(ProgramadorNotificaciones p, {DateTime Function()? reloj}); Future<void> reprogramar(AgendaJornada agenda); Future<void> cancelarTodos(); }`, con ids y textos según Global Constraints

- [ ] **Step 1: Escribir los tests que fallan** (programador falso que registra las llamadas).
  - `reprogramar_cancelaRangoYProgramaFuturos`
  - `avisoUnaHora_yaPasado_seOmiteYQuedaElDeTermino`
  - `diaSinTrabajo_noProgramaNada`
  - `ids_porIndiceDeDia`
  - `textos_exactos`
  - `cancelarTodos_rango7000a7015`
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/unit/avisos_jornada_test.dart`.
- [ ] **Step 3: Implementar.** Conectar `AvisosJornada` a `ControlJornada.instancia` (Task 4).
- [ ] **Step 4: Verificar.** Ejecutar `flutter test` y `dart analyze`. Esperado: PASS.
- [ ] **Step 5: Commit.** Mensaje: `feat: avisos locales una hora antes y al término de la jornada`.

### Task 7: Servicio en segundo plano: agenda horaria, TERMINO, cola de eventos y GPS fuera de horario

**Files:**
- Create: `lib/src/jornada/tick_jornada.dart`
- Modify: `lib/main.dart` (`onStart`, dentro del tick de 30 s y de su `try`)
- Test: `test/unit/tick_jornada_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 2 y 3.
- Produces `class TickJornada` con:
  - constructor `({required AlmacenJornada almacen, required AgendaProvider provider, required ColaEventosJornada cola, required bool Function() haySesion, DateTime Function()? reloj})`;
  - `Future<bool> alTick()`, que devuelve **si se debe pedir posición GPS en este tick** y hace, en orden:
    1. si hay sesión y la agenda se descargó hace ≥ 60 min o no existe, descarga y guarda (404 → borra; error → conserva);
    2. si la agenda cubre hoy, la marca `INICIO` de hoy existe, la marca `TERMINO` de hoy no existe y `ahora >= fin()` de hoy, encola `TERMINO` con `fechaHora = fin()` y graba la marca;
    3. `cola.enviarPendientes()`;
    4. devuelve `false` si la agenda cubre hoy y está fuera de horario, y `true` en cualquier otro caso.
- **Integración en `onStart`:** el tick crea un `TickJornada`, llama `alTick()` al comienzo y, si devuelve `false`, registra `'Fuera de horario, sin posición'`, llama `_vaciarColaPendiente(apiClient)` (posiciones) y hace `return` antes de pedir la posición. Los errores de `alTick()` se capturan y registran sin cortar el tick (el GPS sigue como hoy).
- Al guardar una agenda nueva en el isolate del servicio, invocar `service.invoke('agendaJornadaActualizada')`. En la UI, `ControlJornada` escucha `FlutterBackgroundService().on('agendaJornadaActualizada')` para recargar la agenda guardada, reprogramar los avisos y evaluar.

- [ ] **Step 1: Escribir los tests que fallan.**
  - `tick_descargaCada60Min`: sin descarga a los 59 min, con descarga a los 60
  - `tick_errorDescarga_conservaAgenda`
  - `termino_aLaSalida_encolaUnaVez`
  - `termino_detectadoTarde_usaSalidaProgramadaUnaVez`
  - `termino_sinInicio_noEncola`
  - `tick_fueraDeHorario_devuelveFalse`
  - `tick_sinAgendaHoy_devuelveTrue`
  - `tick_siempreEnviaCola`
- [ ] **Step 2: Correr los tests y ver que fallan.** Comando: `flutter test test/unit/tick_jornada_test.dart`.
- [ ] **Step 3: Implementar e integrar.**
- [ ] **Step 4: Verificar.** Ejecutar `flutter test` y `dart analyze`. Esperado: PASS.
- [ ] **Step 5: Commit.** Mensaje: `feat: el servicio en segundo plano renueva la agenda, registra el término y no envía GPS fuera de horario`.

### Task 8: Cierre de sesión y verificación manual

**Files:**
- Modify: `lib/src/share/prefs_usuario.dart` `borrarCredenciales()`, o `lib/src/ventas_locales/cierre_sesion.dart` si el cierre de sesión pasa por ahí. Debe llamar a `AlmacenJornadaSqlite.instancia.borrarAgendaYMarcas()` y `AvisosJornada.cancelarTodos()`, y evaluar el `ControlJornada` (sin sesión → desbloqueado).
- Test: `test/unit/cierre_sesion_jornada_test.dart`

- [ ] **Step 1: Escribir el test que falla.** `cierreSesion_conservaColaYCancelaAvisos`.
- [ ] **Step 2: Implementar.**
- [ ] **Step 3: Verificar.** Ejecutar `flutter test` y `dart analyze`. Esperado: PASS.
- [ ] **Step 4: Commit.** Mensaje: `feat: el cierre de sesión limpia la agenda y los avisos sin perder eventos pendientes`.
- [ ] **Step 5: Prueba manual en un dispositivo o emulador contra el server de pruebas**, con un usuario con vendedor.
  - Darle al vendedor, en la web, un horario especial de hoy que termine en 5 minutos.
  - Verificar el aviso de 1 h, si cabe en la ventana, o al menos el aviso de término.
  - Verificar que la pantalla de bloqueo aparece con la app abierta.
  - Verificar que la venta en curso sigue al desbloquear con un nuevo especial.
  - Verificar el registro en la pestaña Jornadas: entrada, salida `BLOQUEO` y última actividad.
  - Verificar que no se envían posiciones fuera de horario (en la pantalla de logs: "Fuera de horario, sin posición").
- [ ] **Step 6: Push y PR, solo con la autorización del usuario.**
