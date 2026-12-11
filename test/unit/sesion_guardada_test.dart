import 'dart:convert';

import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

String _jwt(Map<String, Object> payload) {
  String b64(Object o) => base64Url.encode(utf8.encode(json.encode(o))).replaceAll('=', '');
  return '${b64({'alg': 'HS256'})}.${b64(payload)}.firma';
}

int _seg(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final storage = SecureStorageStub();
  late PreferenciasUsuario prefs;

  // Hora del teléfono en que llega la sesión.
  final llegada = DateTime(2026, 12, 11, 10, 0, 0);
  // El server la emite con su propia hora, una hora adelante del teléfono:
  // dura 10 minutos igual.
  final emitidoServer = llegada.add(const Duration(hours: 1));
  final accessDiezMinutos = _jwt({
    'iat': _seg(emitidoServer),
    'exp': _seg(emitidoServer.add(const Duration(minutes: 10))),
  });

  setUp(() async {
    storage.install();
    SharedPreferences.setMockInitialValues({});
    prefs = PreferenciasUsuario();
    await prefs.initPrefs();
  });

  tearDown(() async {
    await prefs.borrarCredenciales();
    storage.uninstall();
  });

  group('guardarSesion', () {
    test('el vencimiento se cuenta desde la llegada, no desde la hora del server', () async {
      await prefs.guardarSesion(accessToken: accessDiezMinutos, refreshToken: 'R', ahora: llegada);

      expect(prefs.sesionPorVencer(ahora: llegada.add(const Duration(minutes: 5))), isFalse);
      // A 20 s del vencimiento ya está dentro del margen de 30 s.
      expect(prefs.sesionPorVencer(ahora: llegada.add(const Duration(minutes: 9, seconds: 40))), isTrue);
    });

    test('al terminar, la sesión ya quedó en el almacenamiento compartido', () async {
      await prefs.guardarSesion(accessToken: accessDiezMinutos, refreshToken: 'R', ahora: llegada);

      expect(storage.leer('token'), accessDiezMinutos);
      expect(storage.leer('refreshToken'), 'R');
      expect(storage.leer('tokenVence'), isNotNull);
    });
  });

  group('releerSesion', () {
    test('toma la sesión que guardó la otra hebra, con su vencimiento', () async {
      await prefs.guardarSesion(accessToken: accessDiezMinutos, refreshToken: 'R1', ahora: llegada);
      // La otra hebra renovó: su sesión vence 3 minutos después de la llegada.
      storage.escribir('token', 'A2');
      storage.escribir('refreshToken', 'R2');
      storage.escribir('tokenVence', '${llegada.add(const Duration(minutes: 3)).millisecondsSinceEpoch}');

      await prefs.releerSesion();

      expect(prefs.access_token, 'A2');
      expect(prefs.refreshToken, 'R2');
      expect(prefs.sesionPorVencer(ahora: llegada.add(const Duration(minutes: 4))), isTrue);
    });
  });

  group('sesionPorVencer sin vencimiento guardado', () {
    test('usa el exp del token (sesiones guardadas antes de esta versión)', () async {
      final ahora = DateTime.now();
      prefs.access_token = _jwt({'exp': _seg(ahora.add(const Duration(hours: 1)))});
      expect(prefs.sesionPorVencer(), isFalse);

      prefs.access_token = _jwt({'exp': _seg(ahora.subtract(const Duration(minutes: 1)))});
      expect(prefs.sesionPorVencer(), isTrue);
    });

    test('asignar el token directo descarta el vencimiento de la sesión anterior', () async {
      await prefs.guardarSesion(accessToken: accessDiezMinutos, refreshToken: 'R', ahora: DateTime.now());

      prefs.access_token = _jwt({'exp': _seg(DateTime.now().subtract(const Duration(minutes: 1)))});

      expect(prefs.sesionPorVencer(), isTrue);
    });
  });
}
