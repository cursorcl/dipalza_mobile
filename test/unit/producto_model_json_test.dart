import 'package:dipalza_movil/src/model/producto_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la lista de productos guardada en el teléfono se puede volver a leer', () {
    // Como llega del server hoy: numerados siempre null.
    final p = ProductosModel.fromJson({'articulo': 'A', 'descripcion': 'QUESO', 'unidad': 'KG'});

    final leidos = productosModelFromJson(productosModelToJson([p]));

    expect(leidos.single.articulo, 'A');
  });

  test('los numerados también se guardan y se leen', () {
    final p = ProductosModel.fromJson({
      'articulo': 'A',
      'descripcion': 'QUESO',
      'unidad': 'KG',
      'numerados': [
        {
          'id': 1,
          'articulo': 'A',
          'numero': 10,
          'peso': 2.5,
          'estado': 'DISPONIBLE',
          'creadoEn': '2026-11-28T10:00:00',
          'actualizadoEn': '2026-11-28T10:00:00',
        }
      ],
    });

    final leidos = productosModelFromJson(productosModelToJson([p]));

    expect(leidos.single.numerados.single.numero, 10);
  });
}
