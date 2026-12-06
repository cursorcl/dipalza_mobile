import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/avisos_jornada.dart';
import 'package:flutter_test/flutter_test.dart';

class _Llamada {
  final String tipo;
  final int id;
  final String? titulo;
  final String? cuerpo;
  final DateTime? cuando;
  _Llamada(this.tipo, this.id, [this.titulo, this.cuerpo, this.cuando]);
}

class _ProgramadorFalso implements ProgramadorNotificaciones {
  final llamadas = <_Llamada>[];
  Object? errorAlCancelar;

  @override
  Future<void> cancelar(int id) async {
    if (errorAlCancelar != null) throw errorAlCancelar!;
    llamadas.add(_Llamada('cancelar', id));
  }

  @override
  Future<void> programar(
      int id, String titulo, String cuerpo, DateTime cuandoLocal) async {
    llamadas.add(_Llamada('programar', id, titulo, cuerpo, cuandoLocal));
  }

  List<_Llamada> get cancelaciones =>
      llamadas.where((l) => l.tipo == 'cancelar').toList();
  List<_Llamada> get programaciones =>
      llamadas.where((l) => l.tipo == 'programar').toList();
}

DiaAgenda _dia(DateTime fecha,
        {bool trabaja = true, String? entrada = '09:00', String? salida = '18:00'}) =>
    DiaAgenda(
        fecha: fecha,
        trabaja: trabaja,
        entrada: trabaja ? entrada : null,
        salida: trabaja ? salida : null,
        origen: 'BASE');

AgendaJornada _agenda(DateTime hoy, List<bool> trabaja) => AgendaJornada([
      for (var i = 0; i < trabaja.length; i++)
        _dia(DateTime(hoy.year, hoy.month, hoy.day + i), trabaja: trabaja[i]),
    ]);

void main() {
  final hoy = DateTime(2026, 12, 4);

  test('reprogramar_cancelaRangoYProgramaFuturos', () async {
    final p = _ProgramadorFalso();
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 10));
    await avisos.reprogramar(_agenda(hoy, List.filled(8, true)));

    // Cancela 7000..7015 antes de programar nada.
    expect(p.cancelaciones.map((l) => l.id).toList(),
        List.generate(16, (i) => 7000 + i));
    final primeraProgramacion = p.llamadas.indexWhere((l) => l.tipo == 'programar');
    expect(primeraProgramacion, 16);
    expect(p.programaciones.length, 16);
  });

  test('avisoUnaHora_yaPasado_seOmiteYQuedaElDeTermino', () async {
    final p = _ProgramadorFalso();
    // 17:30: el aviso de las 17:00 ya pasó, la salida 18:00 no.
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 17, 30));
    await avisos.reprogramar(_agenda(hoy, [true]));

    expect(p.programaciones.map((l) => l.id).toList(), [7001]);
    expect(p.programaciones.single.cuando, DateTime(2026, 12, 4, 18));
  });

  test('diaPasado_noProgramaNada', () async {
    final p = _ProgramadorFalso();
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 19));
    await avisos.reprogramar(_agenda(hoy, [true]));
    expect(p.programaciones, isEmpty);
  });

  test('diaSinTrabajo_noProgramaNada', () async {
    final p = _ProgramadorFalso();
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 10));
    await avisos.reprogramar(_agenda(hoy, [false, false]));
    expect(p.programaciones, isEmpty);
  });

  test('ids_porIndiceDeDia', () async {
    final p = _ProgramadorFalso();
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 10));
    // Hoy y el día 3 trabajan; el índice sale de la posición en la agenda.
    await avisos.reprogramar(_agenda(hoy, [true, false, false, true]));

    expect(p.programaciones.map((l) => l.id).toList(),
        [7000, 7001, 7006, 7007]);
    expect(p.programaciones[2].cuando, DateTime(2026, 12, 7, 17));
    expect(p.programaciones[3].cuando, DateTime(2026, 12, 7, 18));
  });

  test('ultimoDia_indice7_usaIds7014y7015', () async {
    final p = _ProgramadorFalso();
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 10));
    await avisos.reprogramar(
        _agenda(hoy, [false, false, false, false, false, false, false, true]));
    expect(p.programaciones.map((l) => l.id).toList(), [7014, 7015]);
  });

  test('textos_exactos', () async {
    final p = _ProgramadorFalso();
    final avisos = AvisosJornada(p, reloj: () => DateTime(2026, 12, 4, 10));
    await avisos.reprogramar(AgendaJornada([_dia(hoy, salida: '18:24')]));

    final unaHora = p.programaciones[0];
    expect(unaHora.titulo, 'Tu jornada termina en 1 hora');
    expect(unaHora.cuerpo, 'Tu horario de hoy termina a las 18:24.');
    expect(unaHora.cuando, DateTime(2026, 12, 4, 17, 24));
    final termino = p.programaciones[1];
    expect(termino.titulo, 'Tu jornada terminó');
    expect(termino.cuerpo, 'La app se bloqueó hasta tu próxima entrada.');
    expect(termino.cuando, DateTime(2026, 12, 4, 18, 24));
  });

  test('cancelarTodos_rango7000a7015', () async {
    final p = _ProgramadorFalso();
    await AvisosJornada(p).cancelarTodos();
    expect(p.cancelaciones.map((l) => l.id).toList(),
        List.generate(16, (i) => 7000 + i));
    expect(p.programaciones, isEmpty);
  });

  test('reprogramar_nuncaLanza_yRegistraElError', () async {
    final p = _ProgramadorFalso()..errorAlCancelar = StateError('plugin roto');
    final errores = <String>[];
    final avisos = AvisosJornada(p,
        reloj: () => DateTime(2026, 12, 4, 10),
        registrarError: (metodo, e) => errores.add('$metodo: $e'));

    await avisos.reprogramar(_agenda(hoy, [true]));
    await avisos.cancelarTodos();

    expect(errores.length, 2);
    expect(errores.first, contains('plugin roto'));
  });
}
