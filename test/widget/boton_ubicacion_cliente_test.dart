import 'dart:async';

import 'package:dipalza_movil/src/cliente_posicion/boton_ubicacion_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/registro_posicion_cliente.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _RegistroMock extends Mock implements RegistroPosicionCliente {}

void main() {
  late _RegistroMock registro;
  late int avisos;
  late int toquesTarjeta;

  setUp(() {
    registro = _RegistroMock();
    avisos = 0;
    toquesTarjeta = 0;
  });

  Future<void> montar(WidgetTester t, {DateTime? registradaEn}) {
    return t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: InkWell(
          onTap: () => toquesTarjeta++,
          child: Row(children: [
            const Text('tarjeta'),
            BotonUbicacionCliente(
              rut: '11111111-1',
              codigo: '001',
              registradaEn: registradaEn,
              registro: registro,
              alRegistrar: () => avisos++,
            ),
          ]),
        ),
      ),
    ));
  }

  void devuelve(ResultadoRegistro r, [double? precision]) {
    when(() => registro.registrar(any(), any()))
        .thenAnswer((_) async => IntentoRegistro(r, precision));
  }

  testWidgets('boton_sinUbicacion_iconoVacío', (t) async {
    await montar(t);
    expect(find.byIcon(Icons.add_location_alt_outlined), findsOneWidget);
    expect(find.byIcon(Icons.location_on), findsNothing);
  });

  testWidgets('boton_conUbicacion_iconoLleno', (t) async {
    await montar(t, registradaEn: DateTime(2026, 12, 5, 9, 7));
    expect(find.byIcon(Icons.location_on), findsOneWidget);
    expect(find.byIcon(Icons.add_location_alt_outlined), findsNothing);
  });

  testWidgets('boton_cancelaReemplazo_noHaceNada', (t) async {
    await montar(t, registradaEn: DateTime(2026, 12, 5, 9, 7));
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(find.text('Ubicación del cliente'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    verifyNever(() => registro.registrar(any(), any()));
    expect(avisos, 0);
    expect(toquesTarjeta, 0);
  });

  testWidgets('boton_reemplaza_registra', (t) async {
    devuelve(ResultadoRegistro.enviado, 10);
    await montar(t, registradaEn: DateTime(2026, 12, 5, 9, 7));
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reemplazar'));
    await t.pumpAndSettle();
    verify(() => registro.registrar('11111111-1', '001')).called(1);
    expect(avisos, 1);
    expect(find.text('Ubicación registrada'), findsOneWidget);
    expect(toquesTarjeta, 0);
  });

  testWidgets('boton_precisión_muestraMensajeYReintentar', (t) async {
    devuelve(ResultadoRegistro.precisionInsuficiente, 80.4);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(
        find.text('La ubicación no es precisa (±80 m). Acércate a un lugar abierto e inténtalo de nuevo.'),
        findsOneWidget);
    expect(avisos, 0);
    devuelve(ResultadoRegistro.enviado, 10);
    await t.tap(find.text('Reintentar'));
    await t.pumpAndSettle();
    verify(() => registro.registrar('11111111-1', '001')).called(2);
    expect(avisos, 1);
  });

  testWidgets('boton_encolado_muestraMensaje', (t) async {
    devuelve(ResultadoRegistro.encolado, 10);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(find.text('Ubicación guardada; se enviará cuando haya conexión'), findsOneWidget);
    expect(avisos, 1);
  });

  testWidgets('boton_textosExactos', (t) async {
    final c = Completer<IntentoRegistro>();
    when(() => registro.registrar(any(), any())).thenAnswer((_) => c.future);
    await montar(t, registradaEn: DateTime(2026, 12, 5, 9, 7));
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(find.text('Este cliente ya tiene ubicación registrada el 05-12-2026 09:07. ¿Reemplazarla?'),
        findsOneWidget);
    await t.tap(find.text('Reemplazar'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Obteniendo ubicación…'), findsOneWidget);
    c.complete(const IntentoRegistro(ResultadoRegistro.sinGps));
    await t.pumpAndSettle();
    expect(find.text('Activa la ubicación del teléfono para registrar al cliente.'), findsOneWidget);
    expect(avisos, 0);
  });

  testWidgets('boton_textosExactos_sinRespuestaGps', (t) async {
    devuelve(ResultadoRegistro.sinRespuestaGps);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(find.text('No se pudo obtener la ubicación. Inténtalo de nuevo.'), findsOneWidget);
  });

  testWidgets('boton_dobleToque_registraUnaVez', (t) async {
    final c = Completer<IntentoRegistro>();
    when(() => registro.registrar(any(), any())).thenAnswer((_) => c.future);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pump();
    await t.tap(find.byTooltip('Registrar ubicación'), warnIfMissed: false);
    await t.pump();
    verify(() => registro.registrar('11111111-1', '001')).called(1);
    c.complete(const IntentoRegistro(ResultadoRegistro.enviado));
    await t.pumpAndSettle();
    expect(avisos, 1);
    // Liberado el candado, un nuevo toque vuelve a registrar.
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    verify(() => registro.registrar('11111111-1', '001')).called(1);
  });

  testWidgets('boton_registrarLanza_ocultaObteniendoYMuestraError', (t) async {
    var llamadas = 0;
    when(() => registro.registrar(any(), any())).thenAnswer((_) async {
      if (llamadas++ == 0) throw Exception('sqlite');
      return const IntentoRegistro(ResultadoRegistro.enviado, 10);
    });
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(find.text('Obteniendo ubicación…'), findsNothing);
    expect(find.text('No se pudo obtener la ubicación. Inténtalo de nuevo.'), findsOneWidget);
    expect(avisos, 0);
    // El candado se libera tras el fallo.
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    verify(() => registro.registrar('11111111-1', '001')).called(2);
    expect(avisos, 1);
  });

  testWidgets('boton_rechazado_muestraMensajeYRecargaMarca', (t) async {
    devuelve(ResultadoRegistro.rechazado, 10);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    expect(find.text('El servidor no aceptó la ubicación de este cliente.'), findsOneWidget);
    expect(find.text('Ubicación registrada'), findsNothing);
    expect(avisos, 1); // la pantalla relee la marca, que se quitó
  });

  testWidgets('boton_reintentarMientrasRegistra_noDuplica', (t) async {
    devuelve(ResultadoRegistro.precisionInsuficiente, 80);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pumpAndSettle();
    final c = Completer<IntentoRegistro>();
    when(() => registro.registrar(any(), any())).thenAnswer((_) => c.future);
    await t.tap(find.text('Reintentar'));
    await t.pump();
    // Mientras el reintento sigue en curso, el ícono no lanza otro registro.
    await t.tap(find.byTooltip('Registrar ubicación'), warnIfMissed: false);
    await t.pump();
    verify(() => registro.registrar('11111111-1', '001')).called(2);
    c.complete(const IntentoRegistro(ResultadoRegistro.enviado, 10));
    await t.pumpAndSettle();
    expect(avisos, 1);
  });

  testWidgets('boton_obteniendo_duraMásQueElPeorCaso', (t) async {
    final c = Completer<IntentoRegistro>();
    when(() => registro.registrar(any(), any())).thenAnswer((_) => c.future);
    await montar(t);
    await t.tap(find.byTooltip('Registrar ubicación'));
    await t.pump();
    await t.pump(const Duration(seconds: 1)); // termina la animación de entrada
    await t.pump(const Duration(seconds: 45)); // 20 s de GPS + PUT + refresh
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Obteniendo ubicación…'), findsOneWidget);
    c.complete(const IntentoRegistro(ResultadoRegistro.enviado, 10));
    await t.pumpAndSettle();
    expect(find.text('Obteniendo ubicación…'), findsNothing);
  });
}
