import 'package:dipalza_movil/src/page/ventas/listado.detalle.de.una.venta.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/share/app.navigator.dart';
import 'package:dipalza_movil/src/ventas_locales/venta_local.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../unit/ventas_locales_repositorio_test.dart' show AlmacenEnMemoria, encabezado, linea;

void main() {
  late AlmacenEnMemoria almacen;
  late VentasLocalesRepositorio repo;
  late int envios;

  setUp(() {
    almacen = AlmacenEnMemoria();
    repo = VentasLocalesRepositorio(almacen: almacen, posicion: () async => null);
    envios = 0;
  });

  Future<VentaLocal> ventaConDosProductos() async {
    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea(producto: 'QUESO'));
    await repo.guardarDetalle(v.uuid, linea(producto: 'MANJAR'));
    return (await repo.leer(v.uuid))!;
  }

  Future<void> montar(WidgetTester tester, VentaLocal v) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ConnectivityService(),
      child: MaterialApp(
        navigatorKey: AppNavigator.navigatorKey,
        home: ListadoDetalleDeUnaVentaPage(
          ventaModel: v.venta,
          esEdicion: true,
          repositorioLocal: repo,
          enviarPendientes: () async => envios++,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('una venta local muestra los productos guardados en el teléfono', (tester) async {
    final v = await tester.runAsync(ventaConDosProductos);

    await montar(tester, v!);

    expect(find.text('QUESO'), findsOneWidget);
    expect(find.text('MANJAR'), findsOneWidget);
  });

  testWidgets('Finalizar una venta local la deja pendiente y dispara el envío', (tester) async {
    final v = await tester.runAsync(ventaConDosProductos);
    await montar(tester, v!);

    await tester.tap(find.text('Finalizar'));
    // Queda "Finalizando..." con un indicador animado (en la app se vuelve al
    // inicio; acá es la primera pantalla): se avanza el tiempo sin esperar a que se quede quieta.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect((await tester.runAsync(() => repo.leer(v.uuid)))!.estado, EstadoVentaLocal.pendiente);
    expect(envios, 1);
  });

  testWidgets('eliminar un producto de una venta local lo quita del teléfono', (tester) async {
    final v = await tester.runAsync(ventaConDosProductos);
    await montar(tester, v!);

    await tester.drag(find.text('QUESO'), const Offset(-400, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();

    final detalles = (await tester.runAsync(() => repo.leer(v.uuid)))!.venta.detalles;
    expect(detalles.map((d) => d.idProducto), ['MANJAR']);
  });
}
