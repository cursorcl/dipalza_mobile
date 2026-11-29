import 'dart:convert';

/// Stock de un producto, tal como lo entrega `GET /api/productos/stock`.
/// Va separado del catálogo porque cambia con cada venta.
class ProductoStockModel {
  final String articulo;
  final double stock;
  final double pieces;
  final double stockVentas;
  final double piezasVentas;

  /// Peso promedio de las piezas que quedan (numerados); `null` si el server
  /// no lo manda.
  final double? pesoPromedio;

  ProductoStockModel({
    required this.articulo,
    required this.stock,
    required this.pieces,
    required this.stockVentas,
    required this.piezasVentas,
    this.pesoPromedio,
  });

  static double _num(Object? v) => v == null ? 0 : (v as num).toDouble();

  factory ProductoStockModel.fromJson(Map<String, dynamic> json) => ProductoStockModel(
        articulo: json['articulo'] as String,
        stock: _num(json['stock']),
        pieces: _num(json['pieces']),
        stockVentas: _num(json['stockVentas']),
        piezasVentas: _num(json['piezasVentas']),
        pesoPromedio: (json['pesoPromedio'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'articulo': articulo,
        'stock': stock,
        'pieces': pieces,
        'stockVentas': stockVentas,
        'piezasVentas': piezasVentas,
        'pesoPromedio': pesoPromedio,
      };
}

String productosStockToJson(List<ProductoStockModel> l) => json.encode(l.map((s) => s.toJson()).toList());

List<ProductoStockModel> productosStockFromJson(String s) =>
    (json.decode(s) as List).map((e) => ProductoStockModel.fromJson(e as Map<String, dynamic>)).toList();
