import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/share/cached_list_store.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adaptador implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) responder;
  final pedidos = <RequestOptions>[];
  _Adaptador(this.responder);
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) {
    pedidos.add(o);
    return responder(o);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody ok(Object cuerpo, {String? etag}) => ResponseBody.fromString(jsonEncode(cuerpo), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      if (etag != null) 'etag': [etag],
    });

ResponseBody noCambio() => ResponseBody.fromString('', 304);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  CachedListStore<String> store() => CachedListStore<String>(
        key: 'prueba',
        toJsonString: (l) => jsonEncode(l),
        fromJsonString: (s) => (jsonDecode(s) as List).cast<String>(),
      );

  late _Adaptador adaptador;
  DescargaCondicional descarga(Future<ResponseBody> Function(RequestOptions) responder) {
    adaptador = _Adaptador(responder);
    final dio = Dio(BaseOptions(baseUrl: 'http://servidor'))..httpClientAdapter = adaptador;
    return DescargaCondicional(dio: dio);
  }

  Future<List<String>> pedir(DescargaCondicional d) =>
      d.lista<String>(ruta: '/api/x', store: store(), desdeJson: (m) => m['n'] as String);

  test('la primera vez no manda If-None-Match y guarda el etag', () async {
    final d = descarga((_) async => ok([{'n': 'a'}], etag: 'W/"1"'));

    expect(await pedir(d), ['a']);
    expect(adaptador.pedidos.single.headers.containsKey('If-None-Match'), isFalse);
    expect((await store().read())!.etag, 'W/"1"');
  });

  test('con etag guardado y 304 devuelve lo guardado', () async {
    await store().write(['a'], etag: 'W/"1"');
    final d = descarga((_) async => noCambio());

    expect(await pedir(d), ['a']);
    expect(adaptador.pedidos.single.headers['If-None-Match'], 'W/"1"');
  });

  test('etag sin lista válida no manda If-None-Match', () async {
    SharedPreferences.setMockInitialValues({
      'prueba_data': 'no es json',
      'prueba_savedAt': DateTime.now().toIso8601String(),
      'prueba_etag': 'W/"1"',
    });
    final d = descarga((_) async => ok([{'n': 'b'}], etag: 'W/"2"'));

    expect(await pedir(d), ['b']);
    expect(adaptador.pedidos.single.headers.containsKey('If-None-Match'), isFalse);
  });

  test('sin señal relanza y no toca lo guardado', () async {
    await store().write(['a'], etag: 'W/"1"');
    final d = descarga((o) async => throw DioException(requestOptions: o, type: DioExceptionType.connectionError));

    await expectLater(pedir(d), throwsA(isA<DioException>()));
    final guardado = await store().read();
    expect(guardado!.items, ['a']);
    expect(guardado.etag, 'W/"1"');
  });

  test('listaSiCambio devuelve null cuando el server responde 304', () async {
    await store().write(['a'], etag: 'W/"1"');
    final d = descarga((_) async => noCambio());

    expect(await d.listaSiCambio<String>(ruta: '/api/x', store: store(), desdeJson: (m) => m['n'] as String), isNull);
  });
}
