import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/provider/vendedor_provider.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

class _Adaptador implements HttpClientAdapter {
  final int estado;
  final String cuerpo;
  _Adaptador(this.estado, this.cuerpo);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(cuerpo, estado, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final secureStorage = SecureStorageStub();

  setUp(() async {
    secureStorage.install();
    SharedPreferences.setMockInitialValues({});
    await PreferenciasUsuario().initPrefs();
  });

  tearDown(secureStorage.uninstall);

  test('login_403FueraDeHorario_muestraMensajeServer', () async {
    final dio = Dio()
      ..httpClientAdapter = _Adaptador(
          403,
          '{"message":"Fuera de tu horario de trabajo. Tu próxima jornada es '
          'el 05-12-2026 a las 09:00.","codigo":"FUERA_DE_HORARIO",'
          '"proximaEntrada":"2026-12-05T09:00"}');

    final resp = await VenderdorProvider(dio: dio).loginUsuario('u', 'p');

    expect(resp.status, 403);
    expect(resp.detalle['error'],
        'Fuera de tu horario de trabajo. Tu próxima jornada es el 05-12-2026 a las 09:00.');
  });
}
