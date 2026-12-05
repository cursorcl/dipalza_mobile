import 'dart:async';
import 'dart:io';

import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:dipalza_movil/src/jornada/cola_eventos_jornada.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

EventoJornada _evento(int i,
        {TipoEventoJornada tipo = TipoEventoJornada.ULTIMA_ACTIVIDAD}) =>
    EventoJornada(
        tipo: tipo,
        fechaHora: DateTime(2026, 12, 4, 9, 0).add(Duration(minutes: i)));

void main() {
  late Directory dir;
  late AlmacenJornadaSqlite almacen;
  late List<List<Map<String, dynamic>>> lotes;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cola_jornada');
    almacen = AlmacenJornadaSqlite(
        rutaArchivo: '${dir.path}/jornada.db', fabrica: databaseFactoryFfi);
    lotes = [];
  });

  tearDown(() async {
    await almacen.cerrar();
    await dir.delete(recursive: true);
  });

  ColaEventosJornada cola(
          Future<void> Function(List<Map<String, dynamic>>) enviar) =>
      ColaEventosJornada(abrir: () => almacen.database, enviarLote: enviar);

  test('fechaHoraConOffset_formato', () {
    final f = DateTime(2026, 12, 4, 9, 7);
    final s = fechaHoraConOffset(f);
    expect(
        RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$')
            .hasMatch(s),
        isTrue);
    expect(s.startsWith('2026-12-04T09:07:00'), isTrue);
    final off = f.timeZoneOffset;
    final signo = off.isNegative ? '-' : '+';
    final a = off.abs();
    final esperado =
        '$signo${a.inHours.toString().padLeft(2, '0')}:${(a.inMinutes % 60).toString().padLeft(2, '0')}';
    expect(s.endsWith(esperado), isTrue);
  });

  test('encolarYEnviar_ok_vacia', () async {
    final c = cola((l) async => lotes.add(l));
    await c.encolar(_evento(0, tipo: TipoEventoJornada.INICIO));
    expect(await c.pendientes(), 1);
    expect(await c.enviarPendientes(), isTrue);
    expect(await c.pendientes(), 0);
    expect(lotes.single.single['tipo'], 'INICIO');
    expect(lotes.single.single['sinSenal'], false);
    expect(lotes.single.single.containsKey('latitud'), isTrue);
  });

  test('cola_falloLuegoExito_marcaSinSenal', () async {
    var llamada = 0;
    final c = cola((l) async {
      llamada++;
      if (llamada == 1) throw Exception('sin red');
      lotes.add(l);
    });
    await c.encolar(_evento(0));
    expect(await c.enviarPendientes(), isFalse);
    expect(await c.pendientes(), 1);
    expect(await c.enviarPendientes(), isTrue);
    expect(lotes.single.single['sinSenal'], true);
    expect(await c.pendientes(), 0);
  });

  test('fallo_soloIncrementaIntentosDelLoteFallido', () async {
    var llamada = 0;
    final c = cola((l) async {
      llamada++;
      if (llamada == 2) throw Exception('sin red');
      lotes.add(l);
    });
    for (var i = 0; i < 60; i++) {
      await c.encolar(_evento(i));
    }
    expect(await c.enviarPendientes(), isFalse);
    expect(lotes.length, 1);
    expect(await c.pendientes(), 10);
    final db = await almacen.database;
    final filas = await db.query('eventos');
    expect(filas.every((f) => f['intentos'] == 1), isTrue);
  });

  test('filaCorrupta_seDescartaConLogYSigueConLasDemas', () async {
    final errores = <String>[];
    final c = ColaEventosJornada(
      abrir: () => almacen.database,
      enviarLote: (l) async => lotes.add(l),
      registrarError: (m, e) => errores.add('$m: $e'),
    );
    await c.encolar(_evento(0, tipo: TipoEventoJornada.INICIO));
    final db = await almacen.database;
    await db.insert('eventos',
        {'tipo': 'DESCONOCIDO', 'fecha_hora': '2026-12-04T09:01:00', 'intentos': 0});
    await db.insert('eventos',
        {'tipo': 'TERMINO', 'fecha_hora': 'no-es-fecha', 'intentos': 0});
    await c.encolar(_evento(3, tipo: TipoEventoJornada.TERMINO));

    expect(await c.enviarPendientes(), isTrue);
    expect(await c.pendientes(), 0);
    expect(lotes.single.map((e) => e['tipo']), ['INICIO', 'TERMINO']);
    expect(errores, hasLength(2));
  });

  test('loteSoloConFilasCorruptas_lasBorraYVacia', () async {
    final c = cola((l) async => lotes.add(l));
    final db = await almacen.database;
    await db.insert('eventos',
        {'tipo': 'DESCONOCIDO', 'fecha_hora': '2026-12-04T09:01:00', 'intentos': 0});
    expect(await c.enviarPendientes(), isTrue);
    expect(await c.pendientes(), 0);
    expect(lotes, isEmpty);
  });

  test('lotesDe50_enOrden', () async {
    final c = cola((l) async => lotes.add(l));
    for (var i = 0; i < 120; i++) {
      await c.encolar(_evento(i));
    }
    expect(await c.enviarPendientes(), isTrue);
    expect(lotes.map((l) => l.length), [50, 50, 20]);
    final horas = lotes.expand((l) => l).map((e) => e['fechaHora']).toList();
    final ordenadas = [...horas]..sort();
    expect(horas, ordenadas);
  });

  test('tope1000_descartaAntiguos', () async {
    final c = cola((l) async => lotes.add(l));
    final db = await almacen.database;
    final batch = db.batch();
    for (var i = 0; i < 1000; i++) {
      batch.insert('eventos', {
        'tipo': 'ULTIMA_ACTIVIDAD',
        'fecha_hora': DateTime(2026, 12, 4, 9, 0)
            .add(Duration(minutes: i))
            .toIso8601String(),
      });
    }
    await batch.commit(noResult: true);
    await c.encolar(_evento(2000));
    expect(await c.pendientes(), 1000);
    final min = await db.rawQuery('SELECT MIN(id) m FROM eventos');
    expect(min.first['m'], 2);
  });

  test('enviarPendientes_concurrente_compartePeticion', () async {
    final completer = Completer<void>();
    var envios = 0;
    final c = cola((l) async {
      envios++;
      await completer.future;
    });
    await c.encolar(_evento(0));
    final a = c.enviarPendientes();
    final b = c.enviarPendientes();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    completer.complete();
    expect(await a, isTrue);
    expect(await b, isTrue);
    expect(envios, 1);
  });
}
