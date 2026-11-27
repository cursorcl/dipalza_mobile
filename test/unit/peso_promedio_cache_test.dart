import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/provider/productos_provider.dart';
import 'package:dipalza_movil/src/services/api_client.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

class _Adaptador implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) responder;
  _Adaptador(this.responder);
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) => responder(o);
  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final secureStorage = SecureStorageStub();
  late HttpClientAdapter original;

  setUp(() async {
    secureStorage.install();
    SharedPreferences.setMockInitialValues(
        {'servidorHost': 'servidor', 'servidorPuerto': '8080', 'servidorEsquema': 'http'});
    await PreferenciasUsuario().initPrefs();
    original = ApiClient().dio.httpClientAdapter;
  });

  tearDown(() {
    ApiClient().dio.httpClientAdapter = original;
    secureStorage.uninstall();
  });

  ProductosProvider provider() => ProductosProvider.productosProvider;

  void conSenal(String peso) => ApiClient().dio.httpClientAdapter = _Adaptador((o) async =>
      ResponseBody.fromString(peso, 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      }));

  void sinSenal() => ApiClient().dio.httpClientAdapter = _Adaptador((o) async =>
      throw DioException(requestOptions: o, type: DioExceptionType.connectionError));

  test('el peso promedio se guarda con señal y se usa sin señal', () async {
    conSenal('6.25');
    expect(await provider().obtenerPesoPromedioProducto('QUE01'), 6.25);

    sinSenal();

    expect(await provider().obtenerPesoPromedioProducto('QUE01'), 6.25);
  });

  test('sin señal y sin peso guardado devuelve 0', () async {
    sinSenal();

    expect(await provider().obtenerPesoPromedioProducto('OTRO'), 0);
  });
}
