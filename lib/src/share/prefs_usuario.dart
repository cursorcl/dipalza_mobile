import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/jwt_util.dart';

class PreferenciasUsuario {
  static final PreferenciasUsuario _instancia = PreferenciasUsuario._internal();

  factory PreferenciasUsuario() {
    return _instancia;
  }

  PreferenciasUsuario._internal();

  late SharedPreferences _prefs;
  final _storage = const FlutterSecureStorage();

  // --- VARIABLES EN MEMORIA (Para acceso rápido y síncrono) ---
  // Esto evita tener que poner 'await' en cada llamada a token en tu UI
  String _tokenInMemory = '';
  String _refreshTokenInMemory = '';
  String _passwordInMemory = '';
  String _userNameInMemory = '';
  // Vencimiento del access token en hora del teléfono (ms desde epoch), 0 si
  // no se conoce. Ver [guardarSesion].
  int _tokenVenceInMemory = 0;

  static const _margenVencimiento = Duration(seconds: 30);

  // --- INICIALIZACIÓN ---
  Future<void> initPrefs() async {
    _prefs = await SharedPreferences.getInstance();
    // SharedPreferences cachea por isolate: el servicio en segundo plano debe
    // ver lo que guardó la UI (p. ej. el vendedor tras un login nuevo).
    await _prefs.reload();

    // Leemos del almacenamiento seguro y cargamos en RAM al inicio
    _tokenInMemory = await _storage.read(key: 'token') ?? '';
    _refreshTokenInMemory = await _storage.read(key: 'refreshToken') ?? '';
    _passwordInMemory = await _storage.read(key: 'password') ?? '';
    _userNameInMemory = await _storage.read(key: 'userName') ?? '';
    _tokenVenceInMemory = int.tryParse(await _storage.read(key: 'tokenVence') ?? '') ?? 0;

    _migrarUrlServicioLegado();
  }

  /// Migra el valor legado 'urlServicio' ('host:puerto', siempre http) al
  /// nuevo almacenamiento separado (host/puerto/esquema), una sola vez.
  /// Preserva el comportamiento actual para dispositivos ya configurados:
  /// el esquema migrado siempre es 'http', nunca se fuerza https.
  void _migrarUrlServicioLegado() {
    if ((_prefs.getString('servidorHost') ?? '').isNotEmpty) return;
    final legado = _prefs.getString('urlServicio') ?? '';
    if (legado.isEmpty) return;

    final idx = legado.lastIndexOf(':');
    final host = idx == -1 ? legado : legado.substring(0, idx);
    final puerto = idx == -1 ? '' : legado.substring(idx + 1);

    _prefs.setString('servidorHost', host);
    _prefs.setString('servidorPuerto', puerto);
    _prefs.setString('servidorEsquema', 'http');
  }

  // =======================================================
  //  SECCIÓN SEGURA (FlutterSecureStorage + Memoria)
  // =======================================================

  String get access_token => _tokenInMemory;

  /// Asigna el token sin vencimiento conocido (se usará el `exp` del token).
  /// Para guardar una sesión recién recibida del server usar [guardarSesion].
  set access_token(String value) {
    _tokenInMemory = value; // Actualizamos memoria
    _tokenVenceInMemory = 0;
    _storage.write(
        key: 'token', value: value); // Guardamos seguro asíncronamente
    _storage.delete(key: 'tokenVence');
  }

  /// Guarda una sesión recién recibida del server y espera a que quede en el
  /// almacenamiento compartido, para que la otra hebra (pantalla o servicio
  /// GPS) la vea al releer.
  ///
  /// El vencimiento se cuenta desde [ahora] (hora del teléfono al llegar) más
  /// lo que dura el token según el server (`exp - iat`): así no importa si el
  /// reloj del teléfono está adelantado o atrasado respecto del server.
  Future<void> guardarSesion({
    required String accessToken,
    String? refreshToken,
    DateTime? ahora,
  }) async {
    final duracion = duracionJwt(accessToken);
    final vence = duracion == null ? 0 : (ahora ?? DateTime.now()).add(duracion).millisecondsSinceEpoch;

    _tokenInMemory = accessToken;
    _tokenVenceInMemory = vence;
    if (refreshToken != null) {
      _refreshTokenInMemory = refreshToken;
      await _storage.write(key: 'refreshToken', value: refreshToken);
    }
    await _storage.write(key: 'tokenVence', value: '$vence');
    await _storage.write(key: 'token', value: accessToken);
  }

  /// Relee del almacenamiento compartido solo la sesión (tokens y
  /// vencimiento): lo que haya guardado la otra hebra pasa a memoria. Más
  /// liviano que [initPrefs], pensado para antes de cada solicitud.
  Future<void> releerSesion() async {
    final valores = await Future.wait([
      _storage.read(key: 'token'),
      _storage.read(key: 'refreshToken'),
      _storage.read(key: 'tokenVence'),
    ]);
    _tokenInMemory = valores[0] ?? '';
    _refreshTokenInMemory = valores[1] ?? '';
    _tokenVenceInMemory = int.tryParse(valores[2] ?? '') ?? 0;
  }

  /// El access token en memoria venció o vence dentro de los próximos 30 s.
  /// Sin vencimiento guardado (sesiones de antes de [guardarSesion]) usa el
  /// `exp` del token contra la hora del teléfono.
  bool sesionPorVencer({DateTime? ahora}) {
    if (_tokenVenceInMemory == 0) {
      return isJwtExpired(_tokenInMemory, skew: _margenVencimiento);
    }
    final vence = DateTime.fromMillisecondsSinceEpoch(_tokenVenceInMemory);
    return !(ahora ?? DateTime.now()).isBefore(vence.subtract(_margenVencimiento));
  }

  String get refreshToken => _refreshTokenInMemory;

  set refreshToken(String value) {
    _refreshTokenInMemory = value;
    _storage.write(key: 'refreshToken', value: value);
  }

  String get password => _passwordInMemory;

  set password(String value) {
    _passwordInMemory = value;
    _storage.write(key: 'password', value: value);
  }

  String get userName => _userNameInMemory;

  set userName(String value) {
    _userNameInMemory = value;
    _storage.write(key: 'userName', value: value);
  }

  // Método para borrar datos sensibles al hacer Logout
  Future<void> borrarCredenciales() async {
    _tokenInMemory = '';
    _refreshTokenInMemory = '';
    _passwordInMemory = '';
    _userNameInMemory = '';
    _tokenVenceInMemory = 0;
    await _storage.deleteAll();
  }

  // =======================================================
  //  SECCIÓN PREFERENCIAS (SharedPreferences - Se mantienen igual)
  // =======================================================

  String get vendedor {
    return _prefs.getString('vendedor') ?? '';
  }

  set vendedor(String value) {
    _prefs.setString('vendedor', value);
  }

  String get tipo {
    return _prefs.getString('tipo') ?? '';
  }

  set tipo(String value) {
    _prefs.setString('tipo', value);
  }

  String get name {
    return _prefs.getString('name') ?? "";
  }

  set name(String value) {
    _prefs.setString('name', value);
  }

  String get urlServicio {
    return _prefs.getString('urlServicio') ?? '';
  }

  set urlServicio(String value) {
    _prefs.setString('urlServicio', value);
  }

  String get servidorHost {
    return _prefs.getString('servidorHost') ?? '';
  }

  set servidorHost(String value) {
    _prefs.setString('servidorHost', value);
  }

  String get servidorPuerto {
    return _prefs.getString('servidorPuerto') ?? '';
  }

  set servidorPuerto(String value) {
    _prefs.setString('servidorPuerto', value);
  }

  String get servidorEsquema {
    return _prefs.getString('servidorEsquema') ?? 'https';
  }

  set servidorEsquema(String value) {
    _prefs.setString('servidorEsquema', value);
  }

  /// URL base lista para usar ('esquema://host[:puerto]'), o '' si no hay
  /// servidor configurado. Fuente única de verdad para armar cualquier
  /// request al backend.
  String get urlBase {
    final host = servidorHost;
    if (host.isEmpty) return '';
    final puerto = servidorPuerto;
    return puerto.isEmpty
        ? '$servidorEsquema://$host'
        : '$servidorEsquema://$host:$puerto';
  }

  /// Hora del último ciclo del servicio GPS en segundo plano. Se persiste en
  /// cada ciclo para detectar, al reiniciarse el servicio, cuánto tiempo
  /// estuvo detenido (ver DiagnosticoGps).
  DateTime? get ultimoCicloGps {
    final valor = _prefs.getString('ultimoCicloGps');
    return valor == null ? null : DateTime.tryParse(valor);
  }

  set ultimoCicloGps(DateTime? value) {
    if (value == null) {
      _prefs.remove('ultimoCicloGps');
    } else {
      _prefs.setString('ultimoCicloGps', value.toIso8601String());
    }
  }

  /// Estado del proceso (importancia, servicio en primer plano) en el último
  /// ciclo del servicio GPS, para informarlo si el siguiente arranque
  /// detecta un corte (ver DiagnosticoGps).
  Map<String, Object> get estadoProcesoUltimoCiclo {
    final valor = _prefs.getString('estadoProcesoUltimoCiclo');
    if (valor == null) return const {};
    try {
      return Map<String, Object>.from(jsonDecode(valor) as Map);
    } catch (_) {
      return const {};
    }
  }

  set estadoProcesoUltimoCiclo(Map<String, Object> value) {
    _prefs.setString('estadoProcesoUltimoCiclo', jsonEncode(value));
  }

  /// Momento del último cierre de la app informado a Crashlytics (ver
  /// InformeCierres), para no repetirlo en cada arranque.
  DateTime? get ultimoCierreInformado {
    final ms = _prefs.getInt('ultimoCierreInformado');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  set ultimoCierreInformado(DateTime? value) {
    if (value == null) {
      _prefs.remove('ultimoCierreInformado');
    } else {
      _prefs.setInt('ultimoCierreInformado', value.millisecondsSinceEpoch);
    }
  }

  String get ruta {
    return _prefs.getString('ruta') ?? '';
  }

  set ruta(String value) {
    _prefs.setString('ruta', value);
  }

  List<String> get rutasAsignadas {
    return _prefs.getStringList('rutasAsignadas') ?? [];
  }

  set rutasAsignadas(List<String> value) {
    _prefs.setStringList('rutasAsignadas', value);
  }

  int get reporte {
    return _prefs.getInt('reporte') ?? 300000;
  }

  set reporte(int value) {
    _prefs.setInt('reporte', value);
  }

  List<String> get recentEndpoints {
    return _prefs.getStringList('serviceHistory') ?? [];
  }

  set recentEndpoints(List<String> value) {
    _prefs.setStringList('serviceHistory', value);
  }

  DateTime get fechaFacturacion {
    final fechaGuardada = _prefs.getString('fechaFacturacion');
    if (fechaGuardada == null) {
      return DateTime.now().add(const Duration(days: 1));
    }
    return DateTime.tryParse(fechaGuardada) ??
        DateTime.now().add(const Duration(days: 1));
  }

  set fechaFacturacion(DateTime value) {
    _prefs.setString('fechaFacturacion', value.toIso8601String());
  }

  double get iva {
    return _prefs.getDouble('iva') ?? 19.0;
  }

  set iva(double value) {
    _prefs.setDouble('iva', value);
  }

  deleteAll() {
    _prefs.clear();
    _storage.deleteAll();
  }
}
