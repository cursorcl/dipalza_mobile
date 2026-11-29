import 'package:dipalza_movil/src/model/producto_model.dart';
import 'package:dipalza_movil/src/model/producto_stock_model.dart';

/// Junta el catálogo con el stock por `articulo`, en el orden del catálogo.
/// Un producto sin fila de stock queda en cero; una fila de stock de un
/// producto que no está en el catálogo se ignora.
List<ProductosModel> unirCatalogoYStock(List<ProductosModel> catalogo, List<ProductoStockModel> stock) {
  final porArticulo = {for (final s in stock) s.articulo: s};
  return catalogo.map((p) {
    final s = porArticulo[p.articulo];
    return p.clone()
      ..stock = s?.stock ?? 0
      ..pieces = s?.pieces ?? 0
      ..stockVentas = s?.stockVentas ?? 0
      ..piezasVentas = s?.piezasVentas ?? 0;
  }).toList();
}
