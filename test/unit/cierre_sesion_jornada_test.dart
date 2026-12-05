import 'dart:io';

import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:dipalza_movil/src/jornada/cierre_sesion_jornada.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late AlmacenJornadaSqlite almacen;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cierre_jornada');
    almacen = AlmacenJornadaSqlite(
        rutaArchivo: '${dir.path}/jornada.db', fabrica: databaseFactoryFfi);
  });

  tearDown(() async {
    await almacen.cerrar();
    await dir.delete(recursive: true);
  });

  test('cierreSesion_conservaColaYCancelaAvisos', () async {
    await almacen.guardarAgenda(
        AgendaJornada([
          DiaAgenda(
              fecha: DateTime(2026, 12, 4),
              trabaja: true,
              entrada: '09:00',
              salida: '18:24',
              origen: 'BASE'),
        ]),
        DateTime(2026, 12, 4, 8));
    await almacen.marcar('2026-12-04', 'INICIO');
    final db = await almacen.database;
    await db.insert('eventos', {
      'tipo': 'TERMINO',
      'fecha_hora': '2026-12-04T18:24:00-03:00',
    });
    var avisosCancelados = 0;
    var controlReiniciado = 0;

    await cerrarSesionJornada(
      almacen: almacen,
      cancelarAvisos: () async => avisosCancelados++,
      reiniciarControl: () async => controlReiniciado++,
    );

    expect(await almacen.leerAgenda(), isNull);
    expect(await almacen.tieneMarca('2026-12-04', 'INICIO'), isFalse);
    expect(await db.query('eventos'), hasLength(1));
    expect(avisosCancelados, 1);
    expect(controlReiniciado, 1);
  });

  test('cierreSesion_noPropagaErrores', () async {
    await cerrarSesionJornada(
      almacen: almacen,
      cancelarAvisos: () async => throw Exception('x'),
      reiniciarControl: () async => throw Exception('y'),
    );
  });
}
