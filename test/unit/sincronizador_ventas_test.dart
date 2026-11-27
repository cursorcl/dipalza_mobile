import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/provider/sin_conexion_exception.dart';
import 'package:dipalza_movil/src/ventas_locales/sincronizador_ventas.dart';
import 'package:dipalza_movil/src/ventas_locales/venta_local.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ventas_locales_repositorio_test.dart' show AlmacenEnMemoria, encabezado, linea;

void main() {
  late AlmacenEnMemoria almacen;
  late VentasLocalesRepositorio repo;
  late List<String> enviadas;
  late List<String> reportadas;
  late Future<VentaModel> Function(VentaLocal v) respuesta;
  late bool haySesion;
  late int reloj;
  late SincronizadorVentas sync;

  setUp(() {
    almacen = AlmacenEnMemoria();
    reloj = 1000;
    repo = VentasLocalesRepositorio(almacen: almacen, posicion: () async => null, ahoraEpochMs: () => reloj++);
    enviadas = [];
    reportadas = [];
    haySesion = true;
    respuesta = (v) async => v.venta;
    sync = SincronizadorVentas(
      repositorio: repo,
      enviar: (v, {required int envioEpochMs}) {
        enviadas.add(v.uuid);
        return respuesta(v);
      },
      reportar: (e, st, uuid) => reportadas.add(uuid),
      haySesion: () => haySesion,
      ahoraEpochMs: () => reloj,
    );
  });

  Future<String> pendiente() async {
    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea());
    await repo.finalizar(v.uuid);
    return v.uuid;
  }

  test('envía las pendientes en orden de finalización y las borra del teléfono', () async {
    final primera = await pendiente();
    final segunda = await pendiente();

    await sync.enviarPendientes();

    expect(enviadas, [primera, segunda]);
    expect(await repo.listar(), isEmpty);
  });

  test('ignora las ventas en curso (borrador)', () async {
    await repo.crearBorrador(encabezado());

    await sync.enviarPendientes();

    expect(enviadas, isEmpty);
    expect(await repo.listar(), hasLength(1));
  });

  test('sin conexión la deja pendiente, sin reportar ni contar intento', () async {
    final uuid = await pendiente();
    respuesta = (v) async => throw const SinConexionException();

    await sync.enviarPendientes();

    final v = await repo.leer(uuid);
    expect(v!.estado, EstadoVentaLocal.pendiente);
    expect(v.intentos, 0);
    expect(reportadas, isEmpty);
  });

  test('un error del server suma intento, guarda el error y lo reporta', () async {
    final uuid = await pendiente();
    respuesta = (v) async => throw Exception('Status: 500');

    await sync.enviarPendientes();

    final v = await repo.leer(uuid);
    expect(v!.estado, EstadoVentaLocal.pendiente);
    expect(v.intentos, 1);
    expect(v.ultimoError, contains('500'));
    expect(reportadas, [uuid]);
  });

  test('dos disparos al mismo tiempo envían la venta una sola vez', () async {
    await pendiente();
    final servidor = Completer<VentaModel>();
    respuesta = (v) => servidor.future;

    final a = sync.enviarPendientes();
    final b = sync.enviarPendientes();
    servidor.complete(encabezado());
    await Future.wait([a, b]);

    expect(enviadas, hasLength(1));
  });

  test('una venta finalizada durante un envío también se envía', () async {
    final primera = await pendiente();
    final servidor = Completer<VentaModel>();
    respuesta = (v) => v.uuid == primera ? servidor.future : Future.value(v.venta);

    final envio = sync.enviarPendientes();
    await Future<void>.delayed(Duration.zero);
    final segunda = await pendiente();
    final otroDisparo = sync.enviarPendientes();
    servidor.complete(encabezado());
    await Future.wait([envio, otroDisparo]);

    expect(enviadas, [primera, segunda]);
  });

  test('modificar una venta mientras se está enviando falla', () async {
    final uuid = await pendiente();
    final servidor = Completer<VentaModel>();
    respuesta = (v) => servidor.future;

    final envio = sync.enviarPendientes();
    await Future<void>.delayed(Duration.zero);

    expect(() => repo.volverABorrador(uuid), throwsStateError);
    servidor.complete(encabezado());
    await envio;
  });

  test('sin sesión no envía nada', () async {
    await pendiente();
    haySesion = false;

    await sync.enviarPendientes();

    expect(enviadas, isEmpty);
  });

  test('una DioException sin respuesta se trata como sin conexión', () async {
    final uuid = await pendiente();
    respuesta = (v) async => throw DioException(requestOptions: RequestOptions(path: '/'));

    await sync.enviarPendientes();

    expect((await repo.leer(uuid))!.intentos, 0);
  });

  test('tras un error del server espera antes de reintentar, cada vez más', () async {
    final uuid = await pendiente();
    respuesta = (v) async => throw Exception('Status: 500');

    await sync.enviarPendientes(); // falla 1: espera 1 min
    await sync.enviarPendientes(); // antes de 1 min: no se reintenta
    expect(enviadas, hasLength(1));

    reloj += 61 * 1000;
    await sync.enviarPendientes(); // falla 2: espera 2 min
    expect(enviadas, hasLength(2));
    reloj += 61 * 1000;
    await sync.enviarPendientes();
    expect(enviadas, hasLength(2));
    expect((await repo.leer(uuid))!.intentos, 2);
  });
}
