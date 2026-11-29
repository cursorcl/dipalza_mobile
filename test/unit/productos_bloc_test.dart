import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/bloc/productos_bloc.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:dipalza_movil/src/share/peso_promedio_guardado.dart';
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

ResponseBody json200(Object cuerpo) => ResponseBody.fromString(jsonEncode(cuerpo), 200,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final secureStorage = SecureStorageStub();

  setUp(() async {
    secureStorage.install();
    SharedPreferences.setMockInitialValues({});
    await PreferenciasUsuario().initPrefs();
  });

  tearDown(secureStorage.uninstall);

  void responder(Future<ResponseBody> Function(RequestOptions) r) => ProductsBloc().descarga =
      DescargaCondicional(dio: Dio(BaseOptions(baseUrl: 'http://servidor'))..httpClientAdapter = _Adaptador(r));

  test('catálogo y stock se juntan', () async {
    responder((o) async => o.path == '/api/productos/catalogo'
        ? json200([{'articulo': 'A', 'descripcion': 'QUESO', 'unidad': 'KG', 'ventaNeto': 5000}])
        : json200([{'articulo': 'A', 'stock': 3, 'pieces': 0, 'stockVentas': 0, 'piezasVentas': 0}]));

    await ProductsBloc().ensureFresh();

    expect(ProductsBloc().productList.single.stock, 3);
    expect(ProductsBloc().productList.single.ventaneto, 5000);
  });

  test('con un server viejo usa la lista completa', () async {
    responder((o) async => o.path == '/api/productos'
        ? json200([{'articulo': 'V', 'descripcion': 'VIEJO', 'unidad': 'KG', 'stock': 9}])
        : ResponseBody.fromString('', 404));

    await ProductsBloc().ensureFresh();

    expect(ProductsBloc().productList.single.articulo, 'V');
    expect(ProductsBloc().productList.single.stock, 9);
  });

  test('sin cambios no vuelve a emitir la lista', () async {
    var primera = true;
    responder((o) async {
      if (!primera) return ResponseBody.fromString('', 304);
      return o.path == '/api/productos/catalogo'
          ? ResponseBody.fromString(jsonEncode([{'articulo': 'A', 'descripcion': 'QUESO', 'unidad': 'KG'}]), 200,
              headers: {Headers.contentTypeHeader: [Headers.jsonContentType], 'etag': ['W/"c"']})
          : ResponseBody.fromString(jsonEncode([{'articulo': 'A', 'stock': 3}]), 200,
              headers: {Headers.contentTypeHeader: [Headers.jsonContentType], 'etag': ['W/"s"']});
    });
    await ProductsBloc().ensureFresh();
    primera = false;
    var emisiones = 0;
    final sub = ProductsBloc().productsStream.skip(1).listen((_) => emisiones++);

    await ProductsBloc().ensureFresh();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(emisiones, 0);
    expect(ProductsBloc().productList.single.stock, 3);
  });

  test('el peso promedio del stock queda guardado para vender numerados sin señal', () async {
    responder((o) async => o.path == '/api/productos/catalogo'
        ? json200([{'articulo': 'N', 'descripcion': 'JAMON', 'unidad': 'KG', 'numbered': true}])
        : json200([{'articulo': 'N', 'stock': 10, 'pieces': 4, 'pesoPromedio': 2.5}]));

    await ProductsBloc().ensureFresh();

    expect((await SharedPreferences.getInstance()).getDouble(clavePesoPromedio('N')), 2.5);
  });
}
