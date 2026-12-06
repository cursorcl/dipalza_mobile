import 'dart:io';

import 'package:dipalza_movil/src/cliente_posicion/almacen_posicion_cliente.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

PendientePosicionCliente pendiente(String rut, String codigo, {double lat = -32.88}) =>
    PendientePosicionCliente(
      rut: rut,
      codigo: codigo,
      latitud: lat,
      longitud: -71.25,
      precisionM: 12.5,
      registradaEn: DateTime(2026, 12, 5, 10, 0),
    );

void main() {
  late Directory dir;
  late AlmacenPosicionClienteSqlite almacen;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cliente_posicion');
    almacen = AlmacenPosicionClienteSqlite(
        rutaArchivo: '${dir.path}/cliente_posicion.db', fabrica: databaseFactoryFfi);
  });

  tearDown(() async {
    await almacen.cerrar();
    await dir.delete(recursive: true);
  });

  test('clienteKey recorta rut y código', () {
    expect(clienteKey(' 77252432-3 ', ' '), '77252432-3|');
  });

  test('marcarYLeerRegistradas', () async {
    final en = DateTime(2026, 12, 5, 9, 59);
    await almacen.marcarRegistrada('77252432-3', 'C1', en);
    await almacen.marcarRegistrada('11111111-1', '', en);
    final r = await almacen.registradas();
    expect(r, {'77252432-3|C1': en, '11111111-1|': en});
  });

  test('encolar_mismoCliente_reemplazaPendiente', () async {
    await almacen.encolar(pendiente('1-9', 'A', lat: -1));
    await almacen.encolar(pendiente('2-7', 'B'));
    await almacen.encolar(pendiente('1-9', 'A', lat: -2));
    final p = await almacen.pendientes();
    expect(p.length, 2);
    expect(p.firstWhere((x) => x.rut == '1-9').latitud, -2);
    expect(p.every((x) => x.id != null), isTrue);
    expect(p.first.registradaEn, DateTime(2026, 12, 5, 10, 0));
    expect(p.first.precisionM, 12.5);
  });

  test('encolar_tope200_descartaAntiguos', () async {
    for (var i = 0; i < 205; i++) {
      await almacen.encolar(pendiente('$i-1', 'C'));
    }
    final p = await almacen.pendientes();
    expect(p.length, 200);
    expect(p.first.rut, '5-1');
    expect(p.last.rut, '204-1');
  });

  test('borrarPendiente quita solo esa fila', () async {
    await almacen.encolar(pendiente('1-9', 'A'));
    await almacen.encolar(pendiente('2-7', 'B'));
    final p = await almacen.pendientes();
    await almacen.borrarPendiente(p.first.id!);
    expect((await almacen.pendientes()).map((x) => x.rut), ['2-7']);
  });

  test('refrescar_conservaMarcaDePendientes', () async {
    final local = DateTime(2026, 12, 5, 11, 0);
    final viejo = DateTime(2026, 1, 1);
    await almacen.marcarRegistrada('1-9', 'A', local);
    await almacen.marcarRegistrada('3-5', 'Z', viejo);
    await almacen.encolar(pendiente('1-9', 'A'));
    await almacen.reemplazarRegistradas({
      '1-9|A': DateTime(2026, 12, 1),
      '2-7|B': DateTime(2026, 12, 2),
    });
    expect(await almacen.registradas(), {
      '1-9|A': local,
      '2-7|B': DateTime(2026, 12, 2),
    });
  });

  test('si la apertura falla, el siguiente acceso reintenta', () async {
    final bloqueo = File('${dir.path}/bloqueo');
    await bloqueo.writeAsString('no es carpeta');
    final malo = AlmacenPosicionClienteSqlite(
        rutaArchivo: '${dir.path}/bloqueo/x.db', fabrica: databaseFactoryFfi);
    await expectLater(malo.registradas(), throwsA(anything));
    await bloqueo.delete();
    expect(await malo.registradas(), isEmpty);
    await malo.cerrar();
  });

  test('descartarPendiente_quitaPendienteYMarca', () async {
    await almacen.registrarUbicacion(pendiente('1-9', 'A'));
    final p = (await almacen.pendientes()).single;
    await almacen.descartarPendiente(p);
    expect(await almacen.pendientes(), isEmpty);
    expect(await almacen.registradas(), isEmpty);
  });

  test('descartarPendiente_conPendienteMásNuevo_conservaMarca', () async {
    await almacen.registrarUbicacion(pendiente('1-9', 'A', lat: -1));
    final viejo = (await almacen.pendientes()).single;
    await almacen.registrarUbicacion(pendiente('1-9', 'A', lat: -2)); // se registró de nuevo
    await almacen.descartarPendiente(viejo);
    expect((await almacen.pendientes()).single.latitud, -2);
    expect((await almacen.registradas()).keys, ['1-9|A']);
  });

  test('encolar_guardaRutYCodigoTalCual_claveRecortada', () async {
    await almacen.encolar(pendiente(' 1-9 ', 'A '));
    final p = (await almacen.pendientes()).single;
    expect(p.rut, ' 1-9 ');
    expect(p.codigo, 'A ');
    await almacen.encolar(pendiente('1-9', 'A')); // misma clave: reemplaza
    expect(await almacen.pendientes(), hasLength(1));
  });
}
