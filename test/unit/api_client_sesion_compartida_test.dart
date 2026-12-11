import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/services/api_client.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

/// La pantalla y el servicio GPS son hebras (isolates) separadas: cada una con
/// su `ApiClient` y su copia en memoria de la sesión, y el almacenamiento
/// seguro como lo único compartido. Acá la "otra hebra" se simula escribiendo
/// directo en el almacenamiento.

class _Adaptador implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) responder;
  _Adaptador(this.responder);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) =>
      responder(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object cuerpo) => ResponseBody.fromString(json.encode(cuerpo), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });

/// JWT de 10 minutos emitido en [emitido].
String _jwt(String nombre, DateTime emitido) {
  String b64(Object o) => base64Url.encode(utf8.encode(json.encode(o))).replaceAll('=', '');
  final iat = emitido.millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256'})}.${b64({'sub': nombre, 'iat': iat, 'exp': iat + 600})}.firma';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final storage = SecureStorageStub();
  late PreferenciasUsuario prefs;
  late ApiClient api;

  final hace20Minutos = DateTime.now().subtract(const Duration(minutes: 20));
  final vencido = DateTime.now().subtract(const Duration(minutes: 1));

  // Server de pruebas: GET de ventas responde 200 solo con [accessValido];
  // con cualquier otro token, 403 (como Spring con un JWT vencido).
  late String accessValido;
  late List<String> ventasPedidas;
  late List<String> refrescosPedidos;
  late String accessQueEntregaRefresh;

  setUp(() async {
    storage.install();
    SharedPreferences.setMockInitialValues({
      'servidorHost': 'servidor',
      'servidorPuerto': '8080',
      'servidorEsquema': 'http',
    });
    prefs = PreferenciasUsuario();
    await prefs.initPrefs();
    api = ApiClient();
    api.resetEstadoRefresh();

    ventasPedidas = [];
    refrescosPedidos = [];
    accessQueEntregaRefresh = _jwt('A-nuevo', DateTime.now());
    accessValido = accessQueEntregaRefresh;

    api.dio.httpClientAdapter = _Adaptador((o) async {
      final auth = o.headers['Authorization'] as String;
      ventasPedidas.add(auth);
      return auth == 'Bearer $accessValido' ? _json(200, {'ok': true}) : _json(403, {});
    });
    api.dioRefresh.httpClientAdapter = _Adaptador((o) async {
      final cuerpo = o.data is String ? json.decode(o.data as String) : o.data;
      refrescosPedidos.add(cuerpo['refreshToken'] as String);
      return _json(200, {'accessToken': accessQueEntregaRefresh, 'refreshToken': 'R-nuevo'});
    });
  });

  tearDown(() async {
    await prefs.borrarCredenciales();
    storage.uninstall();
  });

  void otraHebraGuarda(String access, String refresh, DateTime vence) {
    storage.escribir('token', access);
    storage.escribir('refreshToken', refresh);
    storage.escribir('tokenVence', '${vence.millisecondsSinceEpoch}');
  }

  test('usa la sesión que renovó la otra hebra, sin pasar por un 403', () async {
    await prefs.guardarSesion(accessToken: _jwt('A1', hace20Minutos), refreshToken: 'R1', ahora: hace20Minutos);
    final a2 = _jwt('A2', DateTime.now());
    otraHebraGuarda(a2, 'R2', DateTime.now().add(const Duration(minutes: 10)));
    accessValido = a2;

    final r = await api.dio.get('/api/ventas');

    expect(r.statusCode, 200);
    expect(ventasPedidas, ['Bearer $a2']);
    expect(refrescosPedidos, isEmpty);
  });

  test('con la sesión guardada vencida, renueva antes de enviar y la solicitud sale al primer intento', () async {
    await prefs.guardarSesion(accessToken: _jwt('A1', hace20Minutos), refreshToken: 'R1', ahora: hace20Minutos);

    final r = await api.dio.get('/api/ventas');

    expect(r.statusCode, 200);
    expect(refrescosPedidos, ['R1']);
    expect(ventasPedidas, ['Bearer $accessQueEntregaRefresh']);
    expect(storage.leer('refreshToken'), 'R-nuevo');
  });

  test('hueco del #53: si la otra hebra renovó pero su sesión ya venció, renueva con el refresh guardado', () async {
    await prefs.guardarSesion(accessToken: _jwt('A1', hace20Minutos), refreshToken: 'R1', ahora: hace20Minutos);
    otraHebraGuarda(_jwt('A2', hace20Minutos), 'R2', vencido);

    final resultado = await api.renovarToken();

    expect(resultado.exitoso, isTrue);
    expect(refrescosPedidos, ['R2']);
    expect(prefs.access_token, accessQueEntregaRefresh);
  });

  test('sin sesión abierta (cerró sesión), no renueva antes de enviar', () async {
    await prefs.guardarSesion(accessToken: _jwt('A1', hace20Minutos), refreshToken: 'R1', ahora: hace20Minutos);
    prefs.access_token = '';
    api.dio.httpClientAdapter = _Adaptador((o) async => _json(200, {'ok': true}));

    await api.dio.get('/api/publico');

    expect(refrescosPedidos, isEmpty);
  });
}
