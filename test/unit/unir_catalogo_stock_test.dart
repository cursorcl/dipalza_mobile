import 'package:dipalza_movil/src/bloc/unir_catalogo_stock.dart';
import 'package:dipalza_movil/src/model/producto_model.dart';
import 'package:dipalza_movil/src/model/producto_stock_model.dart';
import 'package:flutter_test/flutter_test.dart';

ProductosModel producto(String articulo) =>
    ProductosModel.fromJson({'articulo': articulo, 'descripcion': 'PRODUCTO $articulo', 'unidad': 'KG'});

ProductoStockModel stock(String articulo, double cantidad) => ProductoStockModel.fromJson(
    {'articulo': articulo, 'stock': cantidad, 'pieces': 2, 'stockVentas': 1.5, 'piezasVentas': 1});

void main() {
  test('el stock se asigna por artículo', () {
    final unidos = unirCatalogoYStock([producto('A'), producto('B')], [stock('B', 7), stock('A', 5)]);

    expect(unidos.map((p) => p.articulo), ['A', 'B']);
    expect(unidos.map((p) => p.stock), [5, 7]);
    expect(unidos[0].pieces, 2);
    expect(unidos[0].stockVentas, 1.5);
    expect(unidos[0].piezasVentas, 1);
  });

  test('producto sin stock queda en cero', () {
    final unidos = unirCatalogoYStock([producto('A')], []);

    expect(unidos.single.stock, 0);
    expect(unidos.single.pieces, 0);
    expect(unidos.single.stockVentas, 0);
    expect(unidos.single.piezasVentas, 0);
  });

  test('stock de un producto que no está en el catálogo se ignora', () {
    final unidos = unirCatalogoYStock([producto('A')], [stock('A', 1), stock('Z', 9)]);

    expect(unidos.map((p) => p.articulo), ['A']);
  });
}
