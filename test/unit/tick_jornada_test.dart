import 'dart:async';

import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/agenda_provider.dart';
import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:dipalza_movil/src/jornada/cola_eventos_jornada.dart';
import 'package:dipalza_movil/src/jornada/tick_jornada.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProvider extends Mock implements AgendaProvider {}

class _MockCola extends Mock implements ColaEventosJornada {}

class _AlmacenMemoria implements AlmacenJornada {
  AgendaJornada? agenda;
  DateTime? descargadaEn;
  final marcas = <String, String?>{};

  @override
  Future<AgendaJornada?> leerAgenda() async => agenda;
  @override
  Future<void> guardarAgenda(AgendaJornada a, DateTime d) async {
    agenda = a;
    descargadaEn = d;
  }

  @override
  Future<DateTime?> agendaDescargadaEn() async => descargadaEn;
  @override
  Future<bool> tieneMarca(String f, String t) async =>
      marcas.containsKey('$f|$t');
  @override
  Future<void> marcar(String f, String t, {String? valor}) async =>
      marcas['$f|$t'] = valor;
  @override
  Future<String?> valorMarca(String f, String t) async => marcas['$f|$t'];
  @override
  Future<void> borrarAgendaYMarcas() async {
    agenda = null;
    descargadaEn = null;
    marcas.clear();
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
          trabaja: true,
          entrada: '09:00',
          salida: '18:24',
          origen: 'BASE'),
    ]);

void main() {
  late _AlmacenMemoria almacen;
  late _MockProvider provider;
  late _MockCola cola;
  late DateTime ahora;
  late List<EventoJornada> encolados;
  late int avisosUi;
  late List<String> errores;

  setUpAll(() {
    registerFallbackValue(EventoJornada(
        tipo: TipoEventoJornada.INICIO, fechaHora: DateTime(2026)));
  });

  setUp(() {
    almacen = _AlmacenMemoria();
    provider = _MockProvider();
    cola = _MockCola();
    ahora = DateTime(2026, 12, 4, 10, 0);
    encolados = [];
    avisosUi = 0;
    errores = [];
    when(() => cola.encolar(any())).thenAnswer((i) async {
      encolados.add(i.positionalArguments.first as EventoJornada);
    });
    when(() => cola.enviarPendientes()).thenAnswer((_) async => true);
    when(() => provider.descargar()).thenAnswer((_) async => _agenda());
  });

  TickJornada tick({bool sesion = true}) => TickJornada(
        almacen: almacen,
        provider: provider,
        cola: cola,
        haySesion: () => sesion,
        reloj: () => ahora,
        alGuardarAgenda: () => avisosUi++,
        alError: (m, e) => errores.add('$m: $e'),
      );

  test('tick_descargaCada60Min', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    final t = tick();
    ahora = ahora.add(const Duration(minutes: 59));
    await t.alTick();
    verifyNever(() => provider.descargar());
    ahora = ahora.add(const Duration(minutes: 1));
    await t.alTick();
    verify(() => provider.descargar()).called(1);
    expect(almacen.descargadaEn, ahora);
    expect(avisosUi, 1);
  });

  test('tick_sinAgenda_descargaYNoRepiteEnCadaTick', () async {
    final t = tick();
    await t.alTick();
    expect(almacen.agenda, isNotNull);
    await t.alTick();
    verify(() => provider.descargar()).called(1);
  });

  test('tick_404_borraAgendaYAvisa', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora.subtract(const Duration(minutes: 90));
    when(() => provider.descargar()).thenAnswer((_) async => null);
    final t = tick();
    expect(await t.alTick(), isTrue);
    expect(almacen.agenda, isNull);
    expect(avisosUi, 1);
    await t.alTick();
    verify(() => provider.descargar()).called(1);
  });

  test('tick_sinSesion_noDescarga', () async {
    final t = tick(sesion: false);
    expect(await t.alTick(), isTrue);
    verifyNever(() => provider.descargar());
    // La cola espera a que haya sesión (R6).
    verifyNever(() => cola.enviarPendientes());
  });

  test('tick_errorDescarga_conservaAgenda', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora.subtract(const Duration(minutes: 90));
    when(() => provider.descargar()).thenThrow(Exception('sin red'));
    final t = tick();
    expect(await t.alTick(), isTrue);
    expect(almacen.agenda, isNotNull);
    expect(avisosUi, 0);
  });

  test('tick_errorDescarga_reintentaCada5Min', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora.subtract(const Duration(minutes: 90));
    when(() => provider.descargar()).thenThrow(Exception('sin red'));
    final t = tick();
    await t.alTick();
    ahora = ahora.add(const Duration(seconds: 30));
    await t.alTick();
    ahora = ahora.add(const Duration(minutes: 4));
    await t.alTick();
    verify(() => provider.descargar()).called(1);
    ahora = ahora.add(const Duration(minutes: 1));
    await t.alTick();
    verify(() => provider.descargar()).called(1);
  });

  test('termino_aLaSalida_encolaUnaVez', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    almacen.marcas['2026-12-04|INICIO'] = null;
    final t = tick();
    ahora = DateTime(2026, 12, 4, 18, 23);
    await t.alTick();
    expect(encolados, isEmpty);
    ahora = DateTime(2026, 12, 4, 18, 24, 10);
    await t.alTick();
    await t.alTick();
    expect(encolados, hasLength(1));
    expect(encolados.single.tipo, TipoEventoJornada.TERMINO);
    expect(encolados.single.fechaHora, DateTime(2026, 12, 4, 18, 24));
    expect(almacen.marcas.containsKey('2026-12-04|TERMINO'), isTrue);
  });

  test('termino_detectadoTarde_usaSalidaProgramadaUnaVez', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    almacen.marcas['2026-12-04|INICIO'] = null;
    ahora = DateTime(2026, 12, 4, 22, 0);
    final t = tick();
    await t.alTick();
    await t.alTick();
    expect(encolados, hasLength(1));
    expect(encolados.single.fechaHora, DateTime(2026, 12, 4, 18, 24));
  });

  test('termino_sinInicio_noEncola', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    ahora = DateTime(2026, 12, 4, 22, 0);
    await tick().alTick();
    expect(encolados, isEmpty);
  });

  test('termino_falloAlEncolar_igualEnviaPendientesYNoMarca', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    almacen.marcas['2026-12-04|INICIO'] = null;
    ahora = DateTime(2026, 12, 4, 22, 0);
    when(() => cola.encolar(any())).thenThrow(Exception('db'));
    final t = tick();
    expect(await t.alTick(), isFalse);
    verify(() => cola.enviarPendientes()).called(1);
    expect(almacen.marcas.containsKey('2026-12-04|TERMINO'), isFalse);
  });

  test('tick_fueraDeHorario_devuelveFalse', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    ahora = DateTime(2026, 12, 4, 8, 0);
    expect(await tick().alTick(), isFalse);
    ahora = DateTime(2026, 12, 4, 18, 24);
    expect(await tick().alTick(), isFalse);
  });

  test('tick_dentroDeHorario_devuelveTrue', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    expect(await tick().alTick(), isTrue);
  });

  test('tick_sinAgendaHoy_devuelveTrue', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    ahora = DateTime(2026, 12, 20, 22, 0);
    expect(await tick().alTick(), isTrue);
  });

  test('tick_siempreEnviaCola', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    final t = tick();
    await t.alTick();
    ahora = DateTime(2026, 12, 4, 22, 0);
    await t.alTick();
    ahora = DateTime(2026, 12, 20, 12, 0);
    await t.alTick();
    verify(() => cola.enviarPendientes()).called(3);
  });

  test('tick_sinSesion_noEnviaColaNiRegistraTermino', () async {
    almacen.agenda = _agenda();
    almacen.descargadaEn = ahora;
    almacen.marcas['2026-12-04|INICIO'] = null;
    ahora = DateTime(2026, 12, 4, 18, 30);
    await tick(sesion: false).alTick();
    verifyNever(() => cola.enviarPendientes());
    expect(encolados, isEmpty);
    expect(almacen.marcas.containsKey('2026-12-04|TERMINO'), isFalse);
  });

  test('tick_almacenFalla_invocaAlErrorYSigue', () async {
    final roto = _AlmacenRoto();
    final t = TickJornada(
      almacen: roto,
      provider: provider,
      cola: cola,
      haySesion: () => true,
      reloj: () => ahora,
      alError: (m, e) => errores.add('$m: $e'),
    );
    expect(await t.alTick(), isTrue);
    expect(errores, isNotEmpty);
    verify(() => cola.enviarPendientes()).called(1);
  });

  test('tick_falloAgendaDescargadaEn_igualRegistraTermino', () async {
    final a = _AlmacenFallaDescargadaEn()
      ..agenda = _agenda()
      ..marcas['2026-12-04|INICIO'] = null;
    ahora = DateTime(2026, 12, 4, 22, 0);
    final t = TickJornada(
      almacen: a,
      provider: provider,
      cola: cola,
      haySesion: () => true,
      reloj: () => ahora,
      alError: (m, e) => errores.add('$m: $e'),
    );
    expect(await t.alTick(), isFalse);
    expect(errores, isNotEmpty);
    expect(encolados, hasLength(1));
  });

  test('tick_descargaSolapada_noDescargaDosVeces', () async {
    final c = Completer<AgendaJornada?>();
    when(() => provider.descargar()).thenAnswer((_) => c.future);
    final t = tick();
    final p1 = t.alTick();
    await Future<void>.delayed(Duration.zero);
    final p2 = t.alTick();
    c.complete(_agenda());
    await Future.wait([p1, p2]);
    verify(() => provider.descargar()).called(1);
  });
}

class _AlmacenRoto extends _AlmacenMemoria {
  @override
  Future<AgendaJornada?> leerAgenda() async => throw Exception('db rota');
  @override
  Future<DateTime?> agendaDescargadaEn() async => throw Exception('db rota');
}

class _AlmacenFallaDescargadaEn extends _AlmacenMemoria {
  @override
  Future<DateTime?> agendaDescargadaEn() async => throw Exception('db rota');
}
