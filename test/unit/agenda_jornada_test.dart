import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 2026-12-04 es viernes; 2026-12-05 y 06 fin de semana; 2026-12-07 lunes.
  Map<String, dynamic> dia(String fecha,
          {bool trabaja = true,
          String? entrada = '09:00',
          String? salida = '18:24',
          String origen = 'BASE'}) =>
      {
        'fecha': fecha,
        'trabaja': trabaja,
        'entrada': trabaja ? entrada : null,
        'salida': trabaja ? salida : null,
        'origen': origen,
      };

  AgendaJornada agenda() => AgendaJornada.fromJsonList([
        dia('2026-12-04'),
        dia('2026-12-05', trabaja: false),
        dia('2026-12-06', trabaja: false),
        dia('2026-12-07'),
      ]);

  test('fromJson_feriado_sinTramo', () {
    final d = DiaAgenda.fromJson(
        dia('2026-12-08', trabaja: false, origen: 'FERIADO'));
    expect(d.fecha, DateTime(2026, 12, 8));
    expect(d.trabaja, false);
    expect(d.tieneTramo, false);
    expect(d.inicio(), isNull);
    expect(d.fin(), isNull);
    expect(d.origen, 'FERIADO');
  });

  test('dentro_bordes', () {
    final a = agenda();
    expect(a.dentroDeHorario(DateTime(2026, 12, 4, 9, 0)), true);
    expect(a.dentroDeHorario(DateTime(2026, 12, 4, 18, 23, 59)), true);
    expect(a.dentroDeHorario(DateTime(2026, 12, 4, 18, 24)), false);
    expect(a.dentroDeHorario(DateTime(2026, 12, 4, 8, 59)), false);
  });

  test('dentro_diaSinTrabajo_false', () {
    expect(agenda().dentroDeHorario(DateTime(2026, 12, 5, 12, 0)), false);
  });

  test('dentro_fechaNoCubierta_false', () {
    final a = agenda();
    expect(a.dentroDeHorario(DateTime(2026, 12, 20, 12, 0)), false);
    expect(a.diaDe(DateTime(2026, 12, 20)), isNull);
  });

  test('cubre_hoySiNo', () {
    final a = agenda();
    expect(a.cubre(DateTime(2026, 12, 6, 23, 59)), true);
    expect(a.cubre(DateTime(2026, 12, 3, 12, 0)), false);
    expect(a.cubre(DateTime(2026, 12, 8, 0, 0)), false);
  });

  test('proximaEntrada_viernesTarde_lunes0900', () {
    expect(agenda().proximaEntrada(DateTime(2026, 12, 4, 19, 0)),
        DateTime(2026, 12, 7, 9, 0));
  });

  test('proximaEntrada_antesDeEntradaHoy_hoy', () {
    expect(agenda().proximaEntrada(DateTime(2026, 12, 4, 7, 0)),
        DateTime(2026, 12, 4, 9, 0));
  });

  test('proximaEntrada_sinMas_null', () {
    expect(agenda().proximaEntrada(DateTime(2026, 12, 7, 10, 0)), isNull);
  });

  test('roundtrip_json', () {
    final lista = [
      dia('2026-12-04'),
      dia('2026-12-05', trabaja: false, origen: 'FERIADO'),
    ];
    final a = AgendaJornada.fromJsonList(lista);
    expect(a.toJsonList(), lista);
  });

  test('formatos', () {
    expect(formatearHoraAgenda(DateTime(2026, 12, 4, 9, 5)), '09:05');
    expect(formatearFechaAgenda(DateTime(2026, 12, 4)), '04-12-2026');
  });
}
