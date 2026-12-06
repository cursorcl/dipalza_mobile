import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/cliente_posicion/almacen_posicion_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/cola_posiciones_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/posicion_cliente_provider.dart';
import 'package:dipalza_movil/src/cliente_posicion/registro_posicion_cliente.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockProvider extends Mock implements PosicionClienteProvider {}

Position posicion(double accuracy) => Position(
      latitude: -32.88,
      longitude: -71.25,
      timestamp: DateTime(2026, 12, 5, 10),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

void main() {
  late Directory dir;
  late AlmacenPosicionClienteSqlite almacen;
  late MockProvider provider;
  late ColaPosicionesCliente cola;

  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(PendientePosicionCliente(
        rut: '', codigo: '', latitud: 0, longitud: 0, registradaEn: DateTime(2026)));
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('registro_posicion');
    almacen = AlmacenPosicionClienteSqlite(
        rutaArchivo: '${dir.path}/cliente_posicion.db', fabrica: databaseFactoryFfi);
    provider = MockProvider();
    cola = ColaPosicionesCliente(
        almacen: almacen,
        provider: provider,
        registrarLog: (_) async {},
        vendedor: () => 'V1',
        haySesion: () => true);
  });

  tearDown(() async {
    await almacen.cerrar();
    await dir.delete(recursive: true);
  });

  RegistroPosicionCliente registro({
    Future<Position> Function()? pos,
    bool gps = true,
    Duration espera = const Duration(seconds: 20),
  }) =>
      RegistroPosicionCliente(
        cola: cola,
        almacen: almacen,
        posicionActual: pos ?? () async => posicion(10),
        gpsDisponible: () async => gps,
        reloj: () => DateTime(2026, 12, 5, 10, 5),
        tiempoEspera: espera,
      );

  test('registro_precision60_noEncola', () async {
    final r = await registro(pos: () async => posicion(60)).registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.precisionInsuficiente);
    expect(r.precision, 60);
    expect(await almacen.pendientes(), isEmpty);
    expect(await almacen.registradas(), isEmpty);
  });

  test('registro_precision30_marcaYEnvía', () async {
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenAnswer((_) async {});
    final r = await registro(pos: () async => posicion(30)).registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.enviado);
    expect((await almacen.registradas()).keys, ['1-9|C1']);
    expect(await almacen.pendientes(), isEmpty);
  });

  test('registro_sinRed_encolado', () async {
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenThrow(DioException(
            requestOptions: RequestOptions(path: ''), type: DioExceptionType.connectionError));
    final r = await registro().registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.encolado);
    expect((await almacen.registradas()).keys, ['1-9|C1']);
    expect(await almacen.pendientes(), hasLength(1));
  });

  test('registro_gpsApagado_sinGps', () async {
    final r = await registro(gps: false).registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.sinGps);
    expect(await almacen.pendientes(), isEmpty);
  });

  test('registro_timeout_sinRespuestaGps', () async {
    final r = await registro(
      pos: () => Completer<Position>().future,
      espera: const Duration(milliseconds: 50),
    ).registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.sinRespuestaGps);
    expect(await almacen.pendientes(), isEmpty);
  });

  test('registro_servicioDeUbicaciónApagadoAlPedirPosición_sinGps', () async {
    final r = await registro(pos: () => throw const LocationServiceDisabledException())
        .registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.sinGps);
  });

  test('registro_permisoDenegadoAlPedirPosición_sinGps', () async {
    final r = await registro(pos: () => throw const PermissionDeniedException('no'))
        .registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.sinGps);
  });

  test('registro_rechazado_404_muestraMensajeYQuitaMarca', () async {
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenThrow(DioException(
      requestOptions: RequestOptions(path: ''),
      response: Response(requestOptions: RequestOptions(path: ''), statusCode: 404),
      type: DioExceptionType.badResponse,
    ));
    final r = await registro().registrar('1-9', 'C1');
    expect(r.resultado, ResultadoRegistro.rechazado);
    expect(await almacen.pendientes(), isEmpty);
    expect(await almacen.registradas(), isEmpty); // el ícono no queda lleno
  });

  test('registro_rutConEspacios_envíaSinRecortarYClaveRecortada', () async {
    final enviados = <PendientePosicionCliente>[];
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenAnswer((i) async => enviados.add(i.positionalArguments[0] as PendientePosicionCliente));
    final r = await registro().registrar('1-9 ', 'C1  ');
    expect(r.resultado, ResultadoRegistro.enviado);
    expect(enviados.single.rut, '1-9 ');
    expect(enviados.single.codigo, 'C1  ');
    expect((await almacen.registradas()).keys, ['1-9|C1']);
  });
}
