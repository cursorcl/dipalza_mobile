import 'package:dipalza_movil/src/bloc/condicion_venta_bloc.dart';
import 'package:dipalza_movil/src/cliente_posicion/almacen_posicion_cliente.dart';
import 'package:dipalza_movil/src/cliente_posicion/registro_posicion_cliente.dart';
import 'package:dipalza_movil/src/model/clientes_model.dart';
import 'package:dipalza_movil/src/model/condicion_venta_model.dart';
import 'package:dipalza_movil/src/page/ventas/venta.encabezado.edicion.page.dart';
import 'package:dipalza_movil/src/services/locator.dart';
import 'package:dipalza_movil/src/share/app.navigator.dart';
import 'package:dipalza_movil/src/share/app_routes.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

class _AlmacenMock extends Mock implements AlmacenPosicionCliente {}

class _RegistroMock extends Mock implements RegistroPosicionCliente {}

class _CondicionesFalso extends CondicionVentaBloc {
  @override
  Future<List<CondicionVentaModel>> ensureFresh() async => [];
}

final _cliente = ClientesModel(
    rut: '11111111-1',
    codigo: '001',
    razon: 'CLIENTE DE PRUEBA',
    direccion: '',
    telefono: '',
    ciudad: '',
    giro: '',
    ruta: '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('es_ES'));
  late _AlmacenMock almacen;

  setUpAll(() async {
    SecureStorageStub().install();
    SharedPreferences.setMockInitialValues({});
    await PreferenciasUsuario().initPrefs();
    if (locator.isRegistered<CondicionVentaBloc>()) {
      await locator.unregister<CondicionVentaBloc>();
    }
    locator.registerSingleton<CondicionVentaBloc>(_CondicionesFalso());
  });

  setUp(() {
    almacen = _AlmacenMock();
    when(() => almacen.registradas()).thenAnswer(
        (_) async => {clienteKey('11111111-1', '001'): DateTime(2026, 12, 5, 9, 7)});
  });

  Future<void> montar(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
      navigatorKey: AppNavigator.navigatorKey,
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.clientesSeleccion) {
          return MaterialPageRoute(
              builder: (ctx) => Scaffold(
                    body: TextButton(
                        onPressed: () => Navigator.pop(ctx, _cliente),
                        child: const Text('elegir')),
                  ));
        }
        return MaterialPageRoute(
            builder: (_) => VentaEncabezadoEdicionPage(
                  almacenPosicion: almacen,
                  registroPosicion: _RegistroMock(),
                ));
      },
    ));
    await t.pumpAndSettle();
  }

  testWidgets('encabezado_sinCliente_noMuestraBoton', (t) async {
    await montar(t);
    expect(find.byTooltip('Registrar ubicación'), findsNothing);
  });

  testWidgets('encabezado_conCliente_muestraBotonUbicacion', (t) async {
    await montar(t);
    await t.tap(find.byTooltip('Ver lista completa de clientes'));
    await t.pumpAndSettle();
    await t.tap(find.text('elegir'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Registrar ubicación'), findsOneWidget);
    // La marca se lee del almacén: el cliente ya tiene ubicación.
    expect(find.byIcon(Icons.location_on), findsOneWidget);
  });
}
