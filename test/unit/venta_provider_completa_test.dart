import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/model/venta_detalle_model.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/provider/sin_conexion_exception.dart';
import 'package:dipalza_movil/src/provider/venta_provider.dart';
import 'package:dipalza_movil/src/services/api_client.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:dipalza_movil/src/ventas_locales/venta_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

class _Adaptador implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions, String cuerpo) responder;
  _Adaptador(this.responder);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    final bytes = requestStream == null ? <int>[] : await requestStream.expand((b) => b).toList();
    return responder(options, utf8.decode(bytes));
  }

  @override
  void close({bool force = false}) {}
}

const _respuestaOk = '{"id":99,"fecha":"2026-11-23","rutCliente":"R","codigoCliente":"C1",'
    '"nombreCliente":"X","codigoVendedor":"010","tipoVendedor":"0","nombreVendedor":"V",'
    '"codigoRuta":"R1","nombreRuta":"R","codigoCondicionVenta":"001","nombreCondicionVenta":"C",'
    '"totalNeto":1000,"total":1190,"totalDescuento":0,"totalIla":0,"totalIva":190,'
    '"detalles":[],"estadoVenta":"FINISHED"}';

VentaLocal ventaLocal() => VentaLocal(
      uuid: 'u-1',
      estado: EstadoVentaLocal.pendiente,
      venta: VentaModel(
        fecha: DateTime(2026, 11, 23),
        rutCliente: 'R', codigoCliente: 'C1', codigoVendedor: '010', tipoVendedor: '0',
        codigoRuta: 'R1', codigoCondicionVenta: '001',
        detalles: [
          VentaDetalleModel(
              id: 3, ventaId: -1, idProducto: 'P1', nombreProducto: 'Queso', cantidad: 1,
              precioUnitario: 1000, porcentajeDescuento: 0, porcentajeIva: 19, porcentajeIla: 0,
              totalLinea: 1000, totalDescuento: 0, totalIva: 190, totalIla: 0, piezas: 0, unidad: 'un'),
        ],
      )..uuidLocal = 'u-1',
      inicioEpochMs: 1000,
      inicioLat: -32.8,
      inicioLon: -71.2,
      finEpochMs: 2000,
      finLat: -32.9,
      finLon: -71.3,
    );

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

  VentaProvider provider() => VentaProvider.ventaProvider;

  test('arma el cuerpo esperado y lo envía a /api/ventas/completa', () async {
    late String ruta;
    late Map<String, dynamic> cuerpo;
    ApiClient().dio.httpClientAdapter = _Adaptador((o, c) async {
      ruta = o.path;
      cuerpo = jsonDecode(c);
      return ResponseBody.fromString(_respuestaOk, 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    });

    final venta = await provider().enviarVentaCompleta(ventaLocal(), envioEpochMs: 3000);

    expect(venta.id, 99);
    expect(ruta, '/api/ventas/completa');
    expect(cuerpo['uuid'], 'u-1');
    expect(cuerpo['venta']['id'], -1);
    expect(cuerpo['venta']['detalles'][0]['id'], -1);
    expect(cuerpo['venta']['detalles'][0]['idProducto'], 'P1');
    expect(cuerpo['inicioEpochMs'], 1000);
    expect(cuerpo['inicioLat'], -32.8);
    expect(cuerpo['inicioLon'], -71.2);
    expect(cuerpo['finEpochMs'], 2000);
    expect(cuerpo['finLat'], -32.9);
    expect(cuerpo['finLon'], -71.3);
    expect(cuerpo['envioEpochMs'], 3000);
  });

  test('sin red lanza SinConexionException', () async {
    ApiClient().dio.httpClientAdapter = _Adaptador((o, _) async =>
        throw DioException(requestOptions: o, type: DioExceptionType.connectionError));

    await expectLater(provider().enviarVentaCompleta(ventaLocal(), envioEpochMs: 3000),
        throwsA(isA<SinConexionException>()));
  });

  test('un error del server lanza Exception con el status', () async {
    ApiClient().dio.httpClientAdapter =
        _Adaptador((o, _) async => ResponseBody.fromString('{"message":"boom"}', 500, headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            }));

    await expectLater(provider().enviarVentaCompleta(ventaLocal(), envioEpochMs: 3000),
        throwsA(predicate((e) => e is Exception && e is! SinConexionException && '$e'.contains('500'))));
  });
}
