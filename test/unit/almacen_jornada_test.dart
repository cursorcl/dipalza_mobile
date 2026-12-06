import 'dart:io';

import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FabricaQueFallaUnaVez extends Mock implements DatabaseFactory {
  int llamadas = 0;

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) {
    llamadas++;
    if (llamadas == 1) throw Exception('archivo bloqueado');
    return databaseFactoryFfi.openDatabase(path, options: options);
  }
}

AgendaJornada _agenda() => AgendaJornada([
      DiaAgenda(
          fecha: DateTime(2026, 12, 4),
          trabaja: true,
          entrada: '09:00',
          salida: '18:24',
          origen: 'BASE'),
      DiaAgenda(
          fecha: DateTime(2026, 12, 5),
          trabaja: false,
          origen: 'FERIADO'),
    ]);

void main() {
  late Directory dir;
  late AlmacenJornadaSqlite almacen;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('jornada');
    almacen = AlmacenJornadaSqlite(
        rutaArchivo: '${dir.path}/jornada.db', fabrica: databaseFactoryFfi);
  });

  tearDown(() async {
    await almacen.cerrar();
    await dir.delete(recursive: true);
  });

  test('guardarYLeerAgenda', () async {
    final cuando = DateTime(2026, 12, 4, 8, 30);
    await almacen.guardarAgenda(_agenda(), cuando);
    final leida = (await almacen.leerAgenda())!;
    expect(leida.dias.length, 2);
    expect(leida.dias[0].entrada, '09:00');
    expect(leida.dias[0].salida, '18:24');
    expect(leida.dias[1].trabaja, isFalse);
    expect(leida.dias[1].entrada, isNull);
    expect(leida.dias[1].origen, 'FERIADO');
    expect(await almacen.agendaDescargadaEn(), cuando);
  });

  test('leerSinAgenda_null', () async {
    expect(await almacen.leerAgenda(), isNull);
    expect(await almacen.agendaDescargadaEn(), isNull);
  });

  test('marcas_porFechaYTipo', () async {
    expect(await almacen.tieneMarca('2026-12-04', 'INICIO'), isFalse);
    await almacen.marcar('2026-12-04', 'INICIO');
    expect(await almacen.tieneMarca('2026-12-04', 'INICIO'), isTrue);
    expect(await almacen.tieneMarca('2026-12-04', 'TERMINO'), isFalse);
    expect(await almacen.tieneMarca('2026-12-05', 'INICIO'), isFalse);
  });

  test('valorMarca_actualiza', () async {
    expect(await almacen.valorMarca('2026-12-04', 'ULTIMA_ACTIVIDAD'), isNull);
    await almacen.marcar('2026-12-04', 'ULTIMA_ACTIVIDAD', valor: '10:00');
    await almacen.marcar('2026-12-04', 'ULTIMA_ACTIVIDAD', valor: '10:05');
    expect(await almacen.valorMarca('2026-12-04', 'ULTIMA_ACTIVIDAD'), '10:05');
  });

  test('borrarAgendaYMarcas_noTocaEventos', () async {
    await almacen.guardarAgenda(_agenda(), DateTime(2026, 12, 4));
    await almacen.marcar('2026-12-04', 'INICIO');
    final db = await almacen.database;
    await db.insert('eventos',
        {'tipo': 'INICIO', 'fecha_hora': '2026-12-04T09:07:00-03:00'});

    await almacen.borrarAgendaYMarcas();

    expect(await almacen.leerAgenda(), isNull);
    expect(await almacen.tieneMarca('2026-12-04', 'INICIO'), isFalse);
    expect((await db.query('eventos')).length, 1);
  });

  test('aperturaFallida_siguienteAccesoReintenta', () async {
    final fabrica = _FabricaQueFallaUnaVez();
    final otro = AlmacenJornadaSqlite(
        rutaArchivo: '${dir.path}/reintento.db', fabrica: fabrica);
    await expectLater(otro.leerAgenda(), throwsException);
    expect(await otro.leerAgenda(), isNull);
    expect(fabrica.llamadas, 2);
    await otro.cerrar();
  });
}
