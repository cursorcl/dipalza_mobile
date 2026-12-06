import 'package:dipalza_movil/src/bloc/cambiar_clave_bloc.dart';
import 'package:dipalza_movil/src/bloc/login_bloc.dart';
import 'package:dipalza_movil/src/jornada/agenda_jornada.dart';
import 'package:dipalza_movil/src/jornada/agenda_provider.dart';
import 'package:dipalza_movil/src/jornada/almacen_jornada.dart';
import 'package:dipalza_movil/src/jornada/cola_eventos_jornada.dart';
import 'package:dipalza_movil/src/jornada/control_jornada.dart';
import 'package:dipalza_movil/src/jornada/pantalla_bloqueo.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/share/app_router.dart';
import 'package:dipalza_movil/src/share/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

class _MockProvider extends Mock implements AgendaProvider {}

class _MockCola extends Mock implements ColaEventosJornada {}

class _MockConnectivity extends Mock implements ConnectivityService {}

class _Almacen implements AlmacenJornada {
  AgendaJornada? agenda;

  @override
  Future<AgendaJornada?> leerAgenda() async => agenda;
  @override
  Future<void> guardarAgenda(AgendaJornada a, DateTime d) async => agenda = a;
  @override
  Future<DateTime?> agendaDescargadaEn() async => null;
  @override
  Future<bool> tieneMarca(String f, String t) async => false;
  @override
  Future<void> marcar(String f, String t, {String? valor}) async {}
  @override
  Future<String?> valorMarca(String f, String t) async => null;
  @override
  Future<void> borrarAgendaYMarcas() async => agenda = null;
}

DiaAgenda _dia(int d) => DiaAgenda(
    fecha: DateTime(2026, 12, d),
    trabaja: true,
    entrada: '09:00',
    salida: '18:24',
    origen: 'BASE');

const _rutas = [
  AppRoutes.home,
  AppRoutes.login,
  AppRoutes.listadoVentas,
  AppRoutes.rutas,
  AppRoutes.productosSeleccion,
  AppRoutes.clientesSeleccion,
  AppRoutes.nuevaVenta,
  AppRoutes.modificarVenta,
  AppRoutes.ventaDetalle,
  AppRoutes.ventaItemEdicion,
  AppRoutes.listadoUltimaVenta,
  AppRoutes.config,
  AppRoutes.cambiarClave,
  AppRoutes.olvideClave,
  AppRoutes.cambiarClaveObligatorio,
  AppRoutes.consoleLog,
  'rutaInexistente',
];

void main() {
  group('AppRouter.generateRoute', () {
    test('todas_lasRutas_conservanSettings', () {
      for (final nombre in _rutas) {
        const args = <String, dynamic>{};
        final ruta = AppRouter.generateRoute(
            RouteSettings(name: nombre, arguments: args));
        expect(ruta.settings.name, nombre, reason: nombre);
        expect(ruta.settings.arguments, same(args), reason: nombre);
      }
    });

    test('rutaConArgumentos_conservaSettings', () {
      final ruta = AppRouter.generateRoute(const RouteSettings(
          name: AppRoutes.cambiarClaveObligatorio,
          arguments: {'claveActual': 'x'}));
      expect(ruta.settings.name, AppRoutes.cambiarClaveObligatorio);
    });
  });

  group('CapaJornada con el router real', () {
    late DateTime ahora;
    late ControlJornada control;
    late RutaActualObserver observer;
    late _MockConnectivity conectividad;

    setUp(() async {
      ahora = DateTime(2026, 12, 4, 18, 30); // fuera de horario
      final cola = _MockCola();
      when(() => cola.enviarPendientes()).thenAnswer((_) async => true);
      control = ControlJornada(
        almacen: _Almacen()..agenda = AgendaJornada([_dia(4), _dia(5)]),
        provider: _MockProvider(),
        cola: cola,
        haySesion: () => true,
        reloj: () => ahora,
      );
      await control.iniciar();
      observer = RutaActualObserver();

      conectividad = _MockConnectivity();
      when(() => conectividad.status).thenReturn(ServerStatus.online);
    });

    tearDown(() => control.dispose());

    Widget app(String rutaInicial, {Object? argumentos}) => MultiProvider(
          providers: [
            ChangeNotifierProvider<ConnectivityService>.value(
                value: conectividad),
            Provider<LoginBloc>(
              create: (_) => LoginBloc(),
              dispose: (_, b) => b.dispose(),
            ),
            Provider<CambiarClaveBloc>(
              create: (_) => CambiarClaveBloc(),
              dispose: (_, b) => b.dispose(),
            ),
          ],
          child: MaterialApp(
            navigatorObservers: [observer],
            onGenerateRoute: AppRouter.generateRoute,
            onGenerateInitialRoutes: (_) => [
              AppRouter.generateRoute(
                  RouteSettings(name: rutaInicial, arguments: argumentos)),
            ],
            initialRoute: rutaInicial,
            builder: (context, navegador) => CapaJornada(
              control: control,
              ruta: observer.ruta,
              child: navegador!,
            ),
          ),
        );

    testWidgets('bloqueada_noTapaLogin', (tester) async {
      await tester.pumpWidget(app(AppRoutes.login));
      await tester.pump();

      expect(control.bloqueado, isTrue);
      expect(observer.ruta.value, AppRoutes.login);
      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
    });

    testWidgets('bloqueada_noTapaCambioClaveObligatorio', (tester) async {
      await tester.pumpWidget(app(AppRoutes.cambiarClaveObligatorio,
          argumentos: {'claveActual': 'ClaveTemp123'}));
      await tester.pump();

      expect(control.bloqueado, isTrue);
      expect(observer.ruta.value, AppRoutes.cambiarClaveObligatorio);
      expect(find.text('Fuera de tu horario de trabajo'), findsNothing);
    });

    testWidgets('bloqueada_tapaOtraRuta', (tester) async {
      // Ruta de error del router real: liviana, sin dependencias.
      await tester.pumpWidget(app('rutaInexistente'));
      await tester.pump();

      expect(control.bloqueado, isTrue);
      expect(observer.ruta.value, 'rutaInexistente');
      expect(find.text('Fuera de tu horario de trabajo'), findsOneWidget);
    });
  });
}
