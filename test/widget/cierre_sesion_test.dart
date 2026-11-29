import 'package:dipalza_movil/src/ventas_locales/cierre_sesion.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../unit/ventas_locales_repositorio_test.dart' show AlmacenEnMemoria, encabezado;

void main() {
  late VentasLocalesRepositorio repo;
  setUp(() => repo = VentasLocalesRepositorio(almacen: AlmacenEnMemoria(), posicion: () async => null));

  bool? resultado;

  Future<void> tocarSalir(WidgetTester tester) async {
    resultado = null;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => resultado = await puedeCerrarSesion(context, repositorio: repo),
          child: const Text('salir'),
        ),
      ),
    ));
    await tester.tap(find.text('salir'));
    await tester.pumpAndSettle();
  }

  testWidgets('sin ventas en el teléfono deja cerrar sesión', (tester) async {
    await tocarSalir(tester);

    expect(resultado, isTrue);
  });

  testWidgets('con ventas sin enviar avisa y no deja cerrar', (tester) async {
    await tester.runAsync(() => repo.crearBorrador(encabezado()));

    await tocarSalir(tester);

    expect(find.text(mensajeVentasSinEnviar(1)), findsOneWidget);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(resultado, isFalse);
  });
}
