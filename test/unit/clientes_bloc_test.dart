import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/bloc/clientes_bloc.dart';
import 'package:dipalza_movil/src/model/clientes_model.dart';
import 'package:dipalza_movil/src/share/cached_list_store.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

class _Adaptador implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) responder;
  int pedidos = 0;
  _Adaptador(this.responder);
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) {
    pedidos++;
    return responder(o);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final secureStorage = SecureStorageStub();
  late _Adaptador adaptador;

  ClientesModel cliente(String codigo) => ClientesModel.fromJson({'codigo': codigo, 'razon': 'CLIENTE $codigo'});

  Future<void> guardar(List<ClientesModel> lista) => CachedListStore<ClientesModel>(
        key: 'cache_clientes_012',
        toJsonString: clientesModelToJson,
        fromJsonString: clientesModelFromJson,
      ).write(lista, etag: 'W/"1"');

  void responder(Future<ResponseBody> Function(RequestOptions) r) {
    adaptador = _Adaptador(r);
    ClientesBloc().descarga =
        DescargaCondicional(dio: Dio(BaseOptions(baseUrl: 'http://servidor'))..httpClientAdapter = adaptador);
  }

  setUp(() async {
    secureStorage.install();
    SharedPreferences.setMockInitialValues({'vendedor': '012'});
    await PreferenciasUsuario().initPrefs();
  });

  tearDown(secureStorage.uninstall);

  test('con lo guardado recién igual consulta al server', () async {
    await guardar([cliente('C1')]);
    responder((_) async => ResponseBody.fromString('', 304));

    await ClientesBloc().ensureFresh();

    expect(adaptador.pedidos, 1);
    expect(ClientesBloc().clientesList.map((c) => c.codigo), ['C1']);
  });

  test('sin señal, al cambiar de vendedor muestra los clientes guardados del nuevo', () async {
    await guardar([cliente('C1')]);
    responder((_) async => ResponseBody.fromString('', 304));
    await ClientesBloc().ensureFresh();

    SharedPreferences.setMockInitialValues({'vendedor': '013'});
    await PreferenciasUsuario().initPrefs();
    await CachedListStore<ClientesModel>(
      key: 'cache_clientes_013',
      toJsonString: clientesModelToJson,
      fromJsonString: clientesModelFromJson,
    ).write([cliente('C2')]);
    responder((o) async => throw DioException(requestOptions: o, type: DioExceptionType.connectionError));

    await ClientesBloc().ensureFresh();

    expect(ClientesBloc().clientesList.map((c) => c.codigo), ['C2']);
  });

  test('sin señal, un vendedor sin clientes guardados no ve los del anterior', () async {
    await guardar([cliente('C1')]);
    responder((_) async => ResponseBody.fromString('', 304));
    await ClientesBloc().ensureFresh();

    SharedPreferences.setMockInitialValues({'vendedor': '014'});
    await PreferenciasUsuario().initPrefs();
    responder((o) async => throw DioException(requestOptions: o, type: DioExceptionType.connectionError));

    await ClientesBloc().ensureFresh();

    expect(ClientesBloc().clientesList, isEmpty);
  });

  test('con cambios reemplaza la lista', () async {
    await guardar([cliente('C1')]);
    responder((_) async => ResponseBody.fromString(
        jsonEncode([cliente('C1').toJson(), cliente('C3').toJson()]), 200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType], 'etag': ['W/"2"']}));

    await ClientesBloc().ensureFresh();

    expect(ClientesBloc().clientesList.map((c) => c.codigo), ['C1', 'C3']);
  });

  test('sin cambios no vuelve a emitir la lista', () async {
    await guardar([cliente('C1')]);
    responder((_) async => ResponseBody.fromString('', 304));
    await ClientesBloc().ensureFresh();
    var emisiones = 0;
    final sub = ClientesBloc().clientesStream.skip(1).listen((_) => emisiones++);

    await ClientesBloc().ensureFresh();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(emisiones, 0);
  });
}
