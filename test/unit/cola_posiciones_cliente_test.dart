import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/cliente_posicion/almacen_posicion_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/cola_posiciones_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/posicion_cliente_provider.dart';
import 'package:dipalza_movil/src/log/log_model.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockProvider extends Mock implements PosicionClienteProvider {}

PendientePosicionCliente pend(String rut, String codigo, {double lat = -32.88}) =>
    PendientePosicionCliente(
      rut: rut,
      codigo: codigo,
      latitud: lat,
      longitud: -71.25,
      precisionM: 10,
      registradaEn: DateTime(2026, 12, 5, 10),
    );

DioException errorHttp(int status) => DioException(
      requestOptions: RequestOptions(path: ''),
      response: Response(requestOptions: RequestOptions(path: ''), statusCode: status),
      type: DioExceptionType.badResponse,
    );

DioException errorRed() => DioException(
      requestOptions: RequestOptions(path: ''),
      type: DioExceptionType.connectionError,
    );

void main() {
  late Directory dir;
  late AlmacenPosicionClienteSqlite almacen;
  late MockProvider provider;
  late List<LogModel> logs;
  late ColaPosicionesCliente cola;

  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(pend('1-9', 'x'));
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cola_posicion');
    almacen = AlmacenPosicionClienteSqlite(
        rutaArchivo: '${dir.path}/cliente_posicion.db', fabrica: databaseFactoryFfi);
    provider = MockProvider();
    logs = [];
    cola = ColaPosicionesCliente(
      almacen: almacen,
      provider: provider,
      ahoraEpochMs: () => 9000,
      registrarLog: (l) async => logs.add(l),
      vendedor: () => 'V1',
      haySesion: () => true,
    );
  });

  tearDown(() async {
    await almacen.cerrar();
    await dir.delete(recursive: true);
  });

  void envioOk() => when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
      .thenAnswer((_) async {});

  test('cola_ok_borraPendiente', () async {
    envioOk();
    await almacen.encolar(pend('1-9', 'C1'));
    await cola.enviarPendientes();
    expect(await almacen.pendientes(), isEmpty);
    verify(() => provider.enviar(any(), envioEpochMs: 9000)).called(1);
  });

  for (final status in [400, 404]) {
    test('cola_${status}_descartaConLog', () async {
      when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
          .thenThrow(errorHttp(status));
      await almacen.encolar(pend('1-9', 'C1'));
      await cola.enviarPendientes();
      expect(await almacen.pendientes(), isEmpty);
      expect(logs, hasLength(1));
      expect(logs.single.tipo, 'ERROR');
    });
  }

  for (final error in [errorRed(), errorHttp(403), errorHttp(500)]) {
    test('cola_errorDeRed_conserva_${error.response?.statusCode ?? 'sinRed'}', () async {
      when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
          .thenThrow(error);
      await almacen.encolar(pend('1-9', 'C1'));
      await cola.enviarPendientes();
      expect(await almacen.pendientes(), hasLength(1));
      expect(logs, isEmpty);
    });
  }

  test('cola_sinRed_luegoConexion_envíaUnaVez', () async {
    var llamadas = 0;
    var hayRed = false;
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenAnswer((_) async {
      llamadas++;
      if (!hayRed) throw errorRed();
    });
    final conexion = ConnectivityService()..fijarEstado(ServerStatus.offline);
    await almacen.encolar(pend('1-9', 'C1'));
    cola.iniciar(conexion);
    await cola.dispararInicial(); // intento al entrar a Home, sin red
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(llamadas, 1);
    expect(await almacen.pendientes(), hasLength(1));

    hayRed = true;
    conexion.fijarEstado(ServerStatus.online);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(llamadas, 2);
    expect(await almacen.pendientes(), isEmpty);
    cola.detener();
  });

  test('cola_mismoCliente_reemplazaPendiente', () async {
    final enviados = <double>[];
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenAnswer((i) async => enviados.add((i.positionalArguments[0] as PendientePosicionCliente).latitud));
    await almacen.encolar(pend('1-9', 'C1', lat: -1));
    await almacen.encolar(pend('1-9', 'C1', lat: -2));
    await cola.enviarPendientes();
    expect(enviados, [-2]);
  });

  test('cola_envíosSimultáneos_compartenFuture', () async {
    final gate = Completer<void>();
    var llamadas = 0;
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenAnswer((_) async {
      llamadas++;
      await gate.future;
    });
    await almacen.encolar(pend('1-9', 'C1'));
    final a = cola.enviarPendientes();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final b = cola.enviarPendientes();
    expect(identical(a, b), isTrue);
    gate.complete();
    await Future.wait([a, b]);
    expect(llamadas, 1);
  });

  test('refrescar_reemplazaRegistradas', () async {
    when(() => provider.registradasDelVendedor('V1'))
        .thenAnswer((_) async => {'1-9|C1': DateTime(2026, 1, 1)});
    await cola.refrescarRegistradas();
    expect((await almacen.registradas()).keys, ['1-9|C1']);
  });

  test('refrescar_errorDeFormato_noRompeNiBorra', () async {
    await almacen.marcarRegistrada('1-9', 'C1', DateTime(2026, 1, 1));
    when(() => provider.registradasDelVendedor(any())).thenThrow(TypeError());
    await cola.refrescarRegistradas();
    expect((await almacen.registradas()).keys, ['1-9|C1']);
  });

  test('refrescar_vendedorVacío_noConsultaNiBorra', () async {
    final sinVendedor = ColaPosicionesCliente(
        almacen: almacen,
        provider: provider,
        registrarLog: (_) async {},
        vendedor: () => '',
        haySesion: () => true);
    await almacen.marcarRegistrada('1-9', 'C1', DateTime(2026, 1, 1));
    await sinVendedor.refrescarRegistradas();
    verifyNever(() => provider.registradasDelVendedor(any()));
    expect((await almacen.registradas()).keys, ['1-9|C1']);
  });

  test('refrescar_carreraConRegistro_conservaLaMarca', () async {
    final gate = Completer<Map<String, DateTime>>();
    when(() => provider.registradasDelVendedor('V1')).thenAnswer((_) => gate.future);
    when(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')))
        .thenAnswer((_) async {});
    final refresco = cola.refrescarRegistradas(); // el GET sale antes del registro
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await cola.registrarUbicacion(pend('1-9', 'C1'));
    await cola.enviarPendientes(); // el PUT termina y borra el pendiente
    gate.complete({}); // el GET vuelve sin el cliente
    await refresco;
    expect((await almacen.registradas()).keys, ['1-9|C1']);
  });

  test('cola_sinSesion_noEnvíaNiConsulta', () async {
    envioOk();
    when(() => provider.registradasDelVendedor(any())).thenAnswer((_) async => {});
    final sinSesion = ColaPosicionesCliente(
      almacen: almacen,
      provider: provider,
      registrarLog: (_) async {},
      vendedor: () => 'V1', // borrarCredenciales() no borra el vendedor
      haySesion: () => false,
    );
    await almacen.encolar(pend('1-9', 'C1'));
    final conexion = ConnectivityService()..fijarEstado(ServerStatus.offline);
    sinSesion.iniciar(conexion);
    conexion.fijarEstado(ServerStatus.online);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await sinSesion.dispararInicial();
    await sinSesion.enviarPendientes();
    await sinSesion.refrescarRegistradas();
    verifyNever(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')));
    verifyNever(() => provider.registradasDelVendedor(any()));
    expect(await almacen.pendientes(), hasLength(1));
    sinSesion.detener();
  });

  test('iniciar_conConnecting_noDisparaHastaHome', () async {
    envioOk();
    when(() => provider.registradasDelVendedor(any())).thenAnswer((_) async => {});
    await almacen.encolar(pend('1-9', 'C1'));
    final conexion = ConnectivityService()..fijarEstado(ServerStatus.connecting);
    cola.iniciar(conexion);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // connecting -> online llega ms después de arrancar, antes de que AuthGate termine.
    conexion.fijarEstado(ServerStatus.online);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    verifyNever(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs')));
    verifyNever(() => provider.registradasDelVendedor(any()));

    await cola.dispararInicial(); // lo llama Home
    verify(() => provider.enviar(any(), envioEpochMs: any(named: 'envioEpochMs'))).called(1);
    verify(() => provider.registradasDelVendedor('V1')).called(1);
    expect(await almacen.pendientes(), isEmpty);
    cola.detener();
  });
}
