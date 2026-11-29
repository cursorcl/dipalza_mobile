import 'dart:developer';

import 'package:dipalza_movil/src/model/producto_model.dart';
import 'package:dipalza_movil/src/share/peso_promedio_guardado.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';

class ProductosProvider {
  static final ProductosProvider productosProvider = ProductosProvider._();
  final _dio = ApiClient().dio;

  ProductosProvider._() {
    //
  }

  Future<List<ProductosModel>> obtenerListaProductos() async {
    try {
      final response = await _dio.get('/api/productos');
      final List<dynamic> data = response.data;
      return data.map((json) => ProductosModel.fromJson(json)).toList();
    } catch (error) {
      log('Error al ejecutar obtenerListaProductos',
          name: 'ProductosProvider', error: error);
      rethrow;
    }
  }

  // Método que obtiene un producto con sus atributos.
  // code corresponde al código del producto buscado.

  Future<ProductosModel?> obtenerProducto(String code) async {
    try {
      final response = await _dio.get('/api/productos/' + code);
      log('Response data: ${response.data}', name: 'ProductosProvider');
      final Map<String, dynamic> data = response.data;
      return ProductosModel.fromJson(data);
    } catch (error) {
      log('Error al ejecutar obtenerProducto',
          name: 'ProductosProvider', error: error);
      return null;
    }
  }

  /// Peso promedio de un producto numerado. Con señal se consulta al server y
  /// se guarda en el teléfono; sin señal se usa el último guardado, que
  /// también llega con cada descarga del stock (venta sin señal), o 0 si no
  /// hay ninguno.
  Future<double> obtenerPesoPromedioProducto(String code) async {
    final clave = clavePesoPromedio(code);
    try {
      final response = await _dio.get('/api/numerados/pesopromedio/$code');
      log('Response data: ${response.data}', name: 'ProductosProvider');
      final peso = response.data is num ? (response.data as num).toDouble() : 0.0;
      await (await SharedPreferences.getInstance()).setDouble(clave, peso);
      return peso;
    } catch (error) {
      log('Error al ejecutar obtenerPesoPromedioProducto',
          name: 'ProductosProvider', error: error);
      return (await SharedPreferences.getInstance()).getDouble(clave) ?? 0;
    }
  }
}
