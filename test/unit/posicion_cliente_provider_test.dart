import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/cliente_posicion/almacen_posicion_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/posicion_cliente_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockDio extends Mock implements Dio {}

PendientePosicionCliente pendiente(String codigo) => PendientePosicionCliente(
      rut: '77252432-3',
      codigo: codigo,
      latitud: -32.88,
      longitud: -71.25,
      precisionM: null,
      registradaEn: DateTime.fromMillisecondsSinceEpoch(1000),
    );

void main() {
  late MockDio dio;
  late PosicionClienteProvider provider;

  setUp(() {
    dio = MockDio();
    provider = PosicionClienteProvider(dio: dio);
  });

  Response<dynamic> ok(dynamic data) =>
      Response(requestOptions: RequestOptions(path: ''), statusCode: 200, data: data);

  test('provider_enviar_armaCuerpoYUrl', () async {
    when(() => dio.put<dynamic>(any(),
        data: any(named: 'data'),
        queryParameters: any(named: 'queryParameters'))).thenAnswer((_) async => ok({}));

    await provider.enviar(pendiente('C1'), envioEpochMs: 5000);

    final v = verify(() => dio.put<dynamic>(captureAny(),
        data: captureAny(named: 'data'),
        queryParameters: captureAny(named: 'queryParameters')))
      ..called(1);
    expect(v.captured[0], '/api/clientes/77252432-3/posicion');
    expect(v.captured[1], {
      'latitud': -32.88,
      'longitud': -71.25,
      'precisionM': null,
      'registradaEpochMs': 1000,
      'envioEpochMs': 5000,
    });
    expect(v.captured[2], {'codigo': 'C1'});
  });

  test('provider_codigoEnBlanco_envíaParámetroVacío', () async {
    when(() => dio.put<dynamic>(any(),
        data: any(named: 'data'),
        queryParameters: any(named: 'queryParameters'))).thenAnswer((_) async => ok({}));

    await provider.enviar(pendiente('  '), envioEpochMs: 5000);

    final v = verify(() => dio.put<dynamic>(any(),
        data: any(named: 'data'),
        queryParameters: captureAny(named: 'queryParameters')));
    expect(v.captured.single, {'codigo': ''});
  });

  test('provider_enviar_propagaDioException', () async {
    when(() => dio.put<dynamic>(any(),
        data: any(named: 'data'),
        queryParameters: any(named: 'queryParameters'))).thenThrow(DioException(
        requestOptions: RequestOptions(path: ''),
        response: Response(requestOptions: RequestOptions(path: ''), statusCode: 403)));
    expect(provider.enviar(pendiente('C1'), envioEpochMs: 1), throwsA(isA<DioException>()));
  });

  test('provider_registradas_parsea', () async {
    when(() => dio.get<dynamic>(any(), queryParameters: any(named: 'queryParameters')))
        .thenAnswer((_) async => ok({
              'totalClientes': 2,
              'posiciones': [
                {'rut': '1-9 ', 'codigo': 'A', 'registradaEn': '2026-12-05T09:59:00'},
                {'rut': '2-7', 'codigo': null, 'registradaEn': '2026-12-04T08:00:00'},
              ],
            }));

    final r = await provider.registradasDelVendedor('010');

    expect(r, {
      '1-9|A': DateTime(2026, 12, 5, 9, 59),
      '2-7|': DateTime(2026, 12, 4, 8, 0),
    });
    verify(() => dio.get<dynamic>('/api/clientes/posiciones',
        queryParameters: {'codigoVendedor': '010'})).called(1);
  });

  test('provider_enviar_noRecortaRutNiCodigo', () async {
    when(() => dio.put<dynamic>(any(),
        data: any(named: 'data'),
        queryParameters: any(named: 'queryParameters'))).thenAnswer((_) async => ok({}));

    await provider.enviar(
        PendientePosicionCliente(
          rut: '77252432-3 ',
          codigo: 'C1  ',
          latitud: -32.88,
          longitud: -71.25,
          registradaEn: DateTime.fromMillisecondsSinceEpoch(1000),
        ),
        envioEpochMs: 5000);

    final v = verify(() => dio.put<dynamic>(captureAny(),
        data: any(named: 'data'),
        queryParameters: captureAny(named: 'queryParameters')));
    expect(v.captured[0], '/api/clientes/${Uri.encodeComponent('77252432-3 ')}/posicion');
    expect(v.captured[1], {'codigo': 'C1  '});
  });
}
