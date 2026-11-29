import 'package:dipalza_movil/src/bloc/condicion_venta_bloc.dart';
import 'package:dipalza_movil/src/model/condicion_venta_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final contado = CondicionVentaModel(codigo: '01', descripcion: 'CONTADO', dias: 0);

  test('con señal guarda las condiciones y sin señal usa las guardadas', () async {
    final conSenal = CondicionVentaBloc(obtener: () async => [contado]);
    expect((await conSenal.ensureFresh()).map((c) => c.codigo), ['01']);

    // App recién abierta, sin señal: el provider devuelve [] al fallar.
    final sinSenal = CondicionVentaBloc(obtener: () async => []);

    final condiciones = await sinSenal.ensureFresh();

    expect(condiciones.map((c) => c.descripcion), ['CONTADO']);
  });

  test('sin señal y sin nada guardado devuelve vacío', () async {
    final bloc = CondicionVentaBloc(obtener: () async => throw Exception('sin red'));

    expect(await bloc.ensureFresh(), isEmpty);
  });

  test('una lista vacía no queda pegada: al volver la señal se pide de nuevo', () async {
    var respuesta = <CondicionVentaModel>[];
    final bloc = CondicionVentaBloc(obtener: () async => respuesta);
    expect(await bloc.ensureFresh(), isEmpty);

    respuesta = [contado];

    expect((await bloc.ensureFresh()).map((c) => c.codigo), ['01']);
  });
}
