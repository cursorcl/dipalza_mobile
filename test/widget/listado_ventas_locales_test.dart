import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/page/ventas/listado.de.ventas.page.dart';
import 'package:dipalza_movil/src/provider/sin_conexion_exception.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/share/app.navigator.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../unit/ventas_locales_repositorio_test.dart' show AlmacenEnMemoria, encabezado, linea;

VentaModel conCliente(String nombre, {int id = -1}) => encabezado()
  ..id = id
  ..nombreCliente = nombre;

void main() {
  late VentasLocalesRepositorio repo;

  setUp(() {
    repo = VentasLocalesRepositorio(almacen: AlmacenEnMemoria(), posicion: () async => null);
  });

  Future<void> montar(WidgetTester tester, Future<List<VentaModel>> Function() delServer) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ConnectivityService(),
      child: MaterialApp(
        navigatorKey: AppNavigator.navigatorKey,
        home: ListadeDeVentasPage(repositorioLocal: repo, obtenerVentas: delServer),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('muestra primero las ventas del teléfono, con su estado', (tester) async {
    await tester.runAsync(() async {
      await repo.crearBorrador(conCliente('CLIENTE EN CURSO'));
      final p = await repo.crearBorrador(conCliente('CLIENTE PENDIENTE'));
      await repo.guardarDetalle(p.uuid, linea());
      await repo.finalizar(p.uuid);
    });

    await montar(tester, () async => [conCliente('CLIENTE DEL SERVER', id: 50)]);

    expect(find.text('En curso'), findsOneWidget);
    expect(find.text('Pendiente de envío'), findsOneWidget);
    final yLocal = tester.getTopLeft(find.text('CLIENTE PENDIENTE')).dy;
    final yServer = tester.getTopLeft(find.text('CLIENTE DEL SERVER')).dy;
    expect(yLocal, lessThan(yServer));
  });

  testWidgets('sin conexión muestra las del teléfono y el aviso de las del server', (tester) async {
    await tester.runAsync(() => repo.crearBorrador(conCliente('CLIENTE EN CURSO')));

    await montar(tester, () async => throw const SinConexionException());

    expect(find.text('CLIENTE EN CURSO'), findsOneWidget);
    expect(find.textContaining('Sin conexión: no se pudo cargar las ventas'), findsOneWidget);
  });

  testWidgets('se actualiza cuando cambia una venta del teléfono', (tester) async {
    await montar(tester, () async => []);

    await tester.runAsync(() => repo.crearBorrador(conCliente('CLIENTE NUEVO')));
    await tester.pumpAndSettle();

    expect(find.text('CLIENTE NUEVO'), findsOneWidget);
  });
}
