import 'package:dipalza_movil/src/model/rutas_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fromJson con codigoConduccion null no falla', () {
    final ruta = RutasModel.fromJson({
      'codigo': 'R12',
      'descripcion': 'NUEVA',
      'codigoConduccion': null,
      'nombreConduccion': null,
      'valorConduccion': null,
    });

    expect(ruta.codigo, 'R12');
    expect(ruta.codigoConduccion, isNull);
    expect(ruta.nombreConduccion, isNull);
  });

  test('toJson conserva la conducción en ida y vuelta', () {
    final json = {
      'codigo': 'R01',
      'descripcion': 'CENTRO',
      'codigoConduccion': 'C1',
      'nombreConduccion': 'FLETE NORMAL',
    };

    expect(RutasModel.fromJson(json).toJson(), json);
  });
}
