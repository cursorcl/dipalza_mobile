import 'package:dipalza_movil/src/model/producto_stock_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clave donde queda el último peso promedio conocido de un producto
/// numerado, para calcular los kilos de una venta sin señal.
String clavePesoPromedio(String articulo) => 'peso_promedio_$articulo';

/// Guarda el peso promedio que trae el stock (`GET /api/productos/stock`).
/// Un server anterior no lo manda (`null`) y ahí se deja lo que había.
Future<void> guardarPesosPromedio(List<ProductoStockModel> stock) async {
  final prefs = await SharedPreferences.getInstance();
  for (final s in stock) {
    final peso = s.pesoPromedio;
    if (peso != null) await prefs.setDouble(clavePesoPromedio(s.articulo), peso);
  }
}
