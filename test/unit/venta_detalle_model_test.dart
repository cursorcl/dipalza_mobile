import 'package:dipalza_movil/src/model/venta_detalle_model.dart';
import 'package:dipalza_movil/src/utils/uuid_v4.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> jsonDetalle({String? uuidMovil}) => {
      'id': 7,
      'ventaId': 3,
      'idProducto': 'P1',
      'nombreProducto': 'Producto',
      'cantidad': 1.0,
      'precioUnitario': 1000.0,
      'porcentajeDescuento': 0.0,
      'porcentajeIva': 19.0,
      'porcentajeIla': 0.0,
      'totalLinea': 1000.0,
      'totalIla': 0.0,
      'totalIva': 190.0,
      'totalDescuento': 0.0,
      'piezas': 0,
      'unidad': 'un',
      if (uuidMovil != null) 'uuidMovil': uuidMovil,
    };

void main() {
  test('envía el uuidMovil al server para que no duplique la línea', () {
    final detalle = VentaDetalleModel.fromJson(jsonDetalle(uuidMovil: 'u-1'));

    expect(detalle.uuidMovil, 'u-1');
    expect(detalle.toJson()['uuidMovil'], 'u-1');
  });

  test('una línea sin uuid (server antiguo o creada en la web) se lee igual', () {
    final detalle = VentaDetalleModel.fromJson(jsonDetalle());

    expect(detalle.uuidMovil, isNull);
  });

  test('nuevoUuidV4 genera uuid v4 distintos', () {
    final a = nuevoUuidV4();
    expect(a, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(nuevoUuidV4(), isNot(a));
  });
}
