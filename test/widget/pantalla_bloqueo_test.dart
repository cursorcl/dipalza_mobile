import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/agenda_provider.dart';
import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:dipalza_movil/src/jornada/cola_eventos_jornada.dart';
import 'package:dipalza_movil/src/jornada/control_jornada.dart';
import 'package:dipalza_movil/src/jornada/pantalla_bloqueo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProvider extends Mock implements AgendaProvider {}

class _MockCola extends Mock implements ColaEventosJornada {}

class _Almacen implements AlmacenJornada {
  AgendaJornada? agenda;
  int interacciones = 0;

  @override
  Future<AgendaJornada?> leerAgenda() async => agenda;
  @override
  Future<void> guardarAgenda(AgendaJornada a, DateTime d) async => agenda = a;
  @override
  Future<DateTime?> agendaDescargadaEn() async => null;
  @override
  Future<bool> tieneMarca(String f, String t) async => false;
  @override
  Future<void> marcar(String f, String t, {String? valor}) async =>
      interacciones++;
  @override
  Future<String?> valorMarca(String f, String t) async => null;
  @override
  Future<void> borrarAgendaYMarcas() async => agenda = null;
}

DiaAgenda _dia(int d, {bool trabaja = true}) => DiaAgenda(
    fecha: DateTime(2026, 12, d),
    trabaja: trabaja,
    entrada: trabaja ? '09:00' : null,
    salida: trabaja ? '18:24' : null,
    origen: 'BASE');

Widget _app(Widget pantalla) => MaterialApp(home: Scaffold(body: pantalla));

void main() {
  setUpAll(() {
    registerFallbackValue(EventoJornada(
        tipo: TipoEventoJornada.INICIO, fechaHora: DateTime(2026)));
  });

  group('PantallaBloqueo', () {
    testWidgets('pantalla_textosHoyYProxima', (tester) async {
      await tester.pumpWidget(_app(PantallaBloqueo(
        hoy: _dia(4),
        proximaEntrada: DateTime(2026, 12, 5, 9, 0),
        nombreVendedor: 'Juan Pérez',
      )));
      expect(find.text('Fuera de tu horario de trabajo'), findsOneWidget);
      expect(find.text('Hoy: 09:00 a 18:24'), findsOneWidget);
      expect(find.text('Tu próxima jornada: 05-12-2026 a las 09:00'),
          findsOneWidget);
      expect(find.text('Juan Pérez'), findsOneWidget);
      expect(find.byIcon(Icons.lock_clock), findsOneWidget);
    });

    testWidgets('pantalla_sinJornadaHoy_texto', (tester) async {
      await tester.pumpWidget(_app(PantallaBloqueo(
        hoy: _dia(4, trabaja: false),
        proximaEntrada: DateTime(2026, 12, 5, 9, 0),
      )));
      expect(find.text('Hoy no tienes jornada'), findsOneWidget);
    });

    testWidgets('pantalla_sinProxima_texto', (tester) async {
      await tester.pumpWidget(_app(const PantallaBloqueo()));
      expect(find.text('Hoy no tienes jornada'), findsOneWidget);
      expect(find.text('Sin jornada en los próximos 7 días'), findsOneWidget);
    });
  });

  group('CapaJornada', () {
    late _Almacen almacen;
    late DateTime ahora;
    late ControlJornada control;
    late RutaActualObserver observer;
    late BloqueoBotonAtras atras;

    setUp(() async {
      almacen = _Almacen()
        ..agenda = AgendaJornada([_dia(4), _dia(5), _dia(6)]);
      ahora = DateTime(2026, 12, 4, 10, 0);
      final cola = _MockCola();
      when(() => cola.encolar(any())).thenAnswer((_) async {});
      when(() => cola.enviarPendientes()).thenAnswer((_) async => true);
      control = ControlJornada(
        almacen: almacen,
        provider: _MockProvider(),
        cola: cola,
        haySesion: () => true,
        reloj: () => ahora,
      );
      await control.iniciar();
      observer = RutaActualObserver();
      atras = BloqueoBotonAtras(control: control, ruta: observer.ruta);
      WidgetsBinding.instance.addObserver(atras);
    });

    tearDown(() {
      WidgetsBinding.instance.removeObserver(atras);
      control.dispose();
    });

    Widget app({String? Function()? nombre}) => MaterialApp(
          navigatorObservers: [observer],
          initialRoute: '/',
          onGenerateRoute: (s) => MaterialPageRoute(
            settings: s,
            builder: (_) => Scaffold(
              body: Center(
                child: s.name == '/venta'
                    ? const TextField(key: Key('venta'))
                    : const Text('inicio', key: Key('inicio')),
              ),
            ),
          ),
          builder: (context, navegador) => CapaJornada(
            control: control,
            ruta: observer.ruta,
            nombreVendedor: nombre,
            child: navegador!,
          ),
        );

    testWidgets('overlay_seSuperponeSinPerderRuta', (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushNamed('/venta');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('venta')), 'venta a medias');

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();

      expect(control.bloqueado, isTrue);
      expect(find.text('Fuera de tu horario de trabajo'), findsOneWidget);
      // El Navigator sigue montado debajo, con su texto.
      expect(find.byKey(const Key('venta'), skipOffstage: false),
          findsOneWidget);
      expect(find.text('venta a medias', skipOffstage: false), findsOneWidget);

      ahora = DateTime(2026, 12, 5, 9, 30);
      control.evaluar();
      await tester.pump();

      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
      expect(find.text('venta a medias'), findsOneWidget);
    });

    testWidgets('overlay_absorbeToques', (tester) async {
      var toques = 0;
      await tester.pumpWidget(MaterialApp(
        home: const SizedBox(),
        builder: (context, _) => CapaJornada(
          control: control,
          child: Center(
            child: ElevatedButton(
                onPressed: () => toques++, child: const Text('Botón')),
          ),
        ),
      ));
      await tester.tap(find.text('Botón'));
      expect(toques, 1);

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();
      await tester.tapAt(tester.getCenter(find.text('Botón', skipOffstage: false)));
      expect(toques, 1);
    });

    testWidgets('overlay_noBloqueaCambioClaveObligatorio', (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushNamed('cambiarClaveObligatorio');
      await tester.pumpAndSettle();

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();

      expect(control.bloqueado, isTrue);
      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
    });

    testWidgets('overlay_noBloqueaCambioClaveConReplacement', (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushReplacementNamed('cambiarClaveObligatorio');
      await tester.pumpAndSettle();

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();

      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
    });

    testWidgets('overlay_unDialogoNoCambiaLaRutaExenta', (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushReplacementNamed('cambiarClaveObligatorio');
      await tester.pumpAndSettle();
      showDialog(
          context: tester.element(find.byKey(const Key('inicio'))),
          builder: (_) => const AlertDialog(content: Text('aviso')));
      await tester.pumpAndSettle();

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();

      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
    });

    testWidgets('overlay_botonAtrasNoActuaBajoElBloqueo', (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushNamed('/venta');
      await tester.pumpAndSettle();

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('venta'), skipOffstage: false),
          findsOneWidget);
      expect(nav.canPop(), isTrue);

      ahora = DateTime(2026, 12, 5, 9, 30);
      control.evaluar();
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('venta')), findsNothing);
    });

    testWidgets('overlay_quitaElFocoDelCampo', (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushNamed('/venta');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('venta')));
      await tester.pump();
      final editable = tester.state<EditableTextState>(find.byType(EditableText));
      expect(editable.widget.focusNode.hasFocus, isTrue);

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();

      expect(editable.widget.focusNode.hasFocus, isFalse);
    });

    testWidgets('overlay_noCubreElLoginTrasPushNamedAndRemoveUntil',
        (tester) async {
      await tester.pumpWidget(app());
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pushNamed('home');
      await tester.pumpAndSettle();
      nav.pushNamed('/venta');
      await tester.pumpAndSettle();

      ahora = DateTime(2026, 12, 4, 18, 30);
      control.evaluar();
      await tester.pump();
      expect(find.text('Fuera de tu horario de trabajo'), findsOneWidget);

      nav.pushNamedAndRemoveUntil('login', (_) => false);
      await tester.pumpAndSettle();

      expect(control.bloqueado, isTrue);
      expect(observer.ruta.value, 'login');
      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
    });

    testWidgets('overlay_toqueReportaInteraccion', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.byKey(const Key('inicio')));
      await tester.pump();
      expect(almacen.interacciones, greaterThan(0));
    });
  });
}
