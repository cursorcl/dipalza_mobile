import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/agenda_provider.dart';
import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:dipalza_movil/src/jornada/cola_eventos_jornada.dart';
import 'package:dipalza_movil/src/jornada/control_jornada.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProvider extends Mock implements AgendaProvider {}

class _MockCola extends Mock implements ColaEventosJornada {}

class _AlmacenMemoria implements AlmacenJornada {
  AgendaJornada? agenda;
  final marcas = <String, String?>{};
  int escriturasMarcas = 0;

  @override
  Future<AgendaJornada?> leerAgenda() async => agenda;
  @override
  Future<void> guardarAgenda(AgendaJornada a, DateTime d) async => agenda = a;
  @override
  Future<DateTime?> agendaDescargadaEn() async => null;
  @override
  Future<bool> tieneMarca(String f, String t) async =>
      marcas.containsKey('$f|$t');
  @override
  Future<void> marcar(String f, String t, {String? valor}) async {
    escriturasMarcas++;
    marcas['$f|$t'] = valor;
  }

  @override
  Future<String?> valorMarca(String f, String t) async => marcas['$f|$t'];
  @override
  Future<void> borrarAgendaYMarcas() async {
    agenda = null;
    marcas.clear();
  }
}

AgendaJornada _agendaHoy({bool trabaja = true}) => AgendaJornada([
      DiaAgenda(
          fecha: DateTime(2026, 12, 4),
          trabaja: trabaja,
          entrada: trabaja ? '09:00' : null,
          salida: trabaja ? '18:24' : null,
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
  late bool sesion;
  late List<EventoJornada> encolados;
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
    sesion = true;
    encolados = [];
    errores = [];
    when(() => cola.encolar(any())).thenAnswer((i) async {
      encolados.add(i.positionalArguments.first as EventoJornada);
    });
    when(() => cola.enviarPendientes()).thenAnswer((_) async => true);
  });

  ControlJornada control({Future<void> Function(AgendaJornada)? avisos}) =>
      ControlJornada(
        almacen: almacen,
        provider: provider,
        cola: cola,
        haySesion: () => sesion,
        reloj: () => ahora,
        ultimaPosicion: null,
        reprogramarAvisos: avisos,
        registrarError: (m, e) => errores.add('$m: $e'),
      );

  test('control_sinSesion_noBloquea', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 4, 20, 0);
    sesion = false;
    final c = control();
    await c.iniciar();
    expect(c.bloqueado, isFalse);
    c.dispose();
  });

  test('control_agendaSinHoy_noBloquea', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 20, 20, 0);
    final c = control();
    await c.iniciar();
    expect(c.bloqueado, isFalse);
    c.dispose();
  });

  test('control_404_borraAgendaYNoBloquea', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 4, 20, 0);
    when(() => provider.descargar()).thenAnswer((_) async => null);
    final c = control();
    await c.iniciar();
    expect(c.bloqueado, isTrue);
    await c.renovarAgenda();
    expect(c.bloqueado, isFalse);
    expect(almacen.agenda, isNull);
    c.dispose();
  });

  test('control_renovarFalla_conservaAnterior', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 4, 20, 0);
    when(() => provider.descargar()).thenThrow(Exception('sin red'));
    final c = control();
    await c.iniciar();
    await c.renovarAgenda();
    expect(c.bloqueado, isTrue);
    expect(almacen.agenda, isNotNull);
    c.dispose();
  });

  test('control_pasaABloqueadoEnSalida', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 4, 18, 23, 30);
    final c = control();
    await c.iniciar();
    var notificaciones = 0;
    c.addListener(() => notificaciones++);
    expect(c.bloqueado, isFalse);
    ahora = DateTime(2026, 12, 4, 18, 24);
    c.evaluar();
    expect(c.bloqueado, isTrue);
    expect(notificaciones, 1);
    c.evaluar();
    expect(notificaciones, 1);
    c.dispose();
  });

  test('control_alBloquear_encolaUltimaActividad', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 4, 18, 23);
    final c = control();
    await c.iniciar();
    await c.alInteractuar();
    encolados.clear();
    ahora = DateTime(2026, 12, 4, 18, 24);
    c.evaluar();
    await pumpEventQueue();
    final ultimas = encolados
        .where((e) => e.tipo == TipoEventoJornada.ULTIMA_ACTIVIDAD)
        .toList();
    expect(ultimas, hasLength(1));
    expect(ultimas.first.fechaHora, DateTime(2026, 12, 4, 18, 23));
    verify(() => cola.enviarPendientes()).called(1);
    c.dispose();
  });

  test('interaccion_dentro_registraInicioUnaVez', () async {
    almacen.agenda = _agendaHoy();
    final c = control();
    await c.iniciar();
    await Future.wait(
        [c.alInteractuar(), c.alInteractuar(), c.alInteractuar()]);
    await c.alInteractuar();
    final inicios =
        encolados.where((e) => e.tipo == TipoEventoJornada.INICIO).toList();
    expect(inicios, hasLength(1));
    expect(inicios.first.fechaHora, ahora);
    expect(await almacen.tieneMarca('2026-12-04', 'INICIO'), isTrue);
    c.dispose();
  });

  test('interaccion_fuera_noRegistra', () async {
    almacen.agenda = _agendaHoy();
    ahora = DateTime(2026, 12, 4, 8, 0);
    final c = control();
    await c.iniciar();
    await c.alInteractuar();
    expect(encolados, isEmpty);
    expect(almacen.marcas, isEmpty);
    c.dispose();
  });

  test('ultimaActividad_limitadaAUnaPorMinuto', () async {
    almacen.agenda = _agendaHoy();
    final c = control();
    await c.iniciar();
    await c.alInteractuar();
    final base = almacen.escriturasMarcas; // INICIO + ULTIMA_ACTIVIDAD
    ahora = ahora.add(const Duration(seconds: 30));
    await c.alInteractuar();
    expect(almacen.escriturasMarcas, base);
    ahora = ahora.add(const Duration(seconds: 31));
    await c.alInteractuar();
    expect(almacen.escriturasMarcas, base + 1);
    expect(await almacen.valorMarca('2026-12-04', 'ULTIMA_ACTIVIDAD'),
        ahora.toIso8601String());
    c.dispose();
  });

  test('segundoPlano_encolaUltimaActividad', () async {
    almacen.agenda = _agendaHoy();
    final c = control();
    await c.iniciar();
    await c.alInteractuar();
    encolados.clear();
    await c.alPasarASegundoPlano();
    expect(encolados, hasLength(1));
    expect(encolados.first.tipo, TipoEventoJornada.ULTIMA_ACTIVIDAD);
    verify(() => cola.enviarPendientes()).called(1);
    c.dispose();
  });

  test('renovar_reprogramaAvisos', () async {
    final nueva = _agendaHoy();
    when(() => provider.descargar()).thenAnswer((_) async => nueva);
    final recibidas = <AgendaJornada>[];
    final c = control(avisos: (a) async => recibidas.add(a));
    await c.renovarAgenda();
    expect(recibidas, [nueva]);
    expect(almacen.agenda, nueva);
    c.dispose();
  });

  test('evaluar_datoCorrupto_noLanzaNiBloquea', () async {
    almacen.agenda = AgendaJornada([
      DiaAgenda(
          fecha: DateTime(2026, 12, 4),
          trabaja: true,
          entrada: 'xx',
          salida: '18:24',
          origen: 'BASE'),
    ]);
    final c = control();
    await c.iniciar();
    expect(c.bloqueado, isFalse);
    expect(errores, isNotEmpty);
    c.dispose();
  });
}
