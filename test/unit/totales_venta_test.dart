import 'package:dipalza_movil/src/model/venta_detalle_model.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/ventas_locales/totales_venta.dart';
import 'package:flutter_test/flutter_test.dart';

VentaDetalleModel linea({double cantidad = 1, double precio = 1000, double desc = 0, double iva = 19, double ila = 0}) =>
    VentaDetalleModel(
        ventaId: -1, idProducto: 'P', nombreProducto: 'P', cantidad: cantidad,
        precioUnitario: precio, porcentajeDescuento: desc, porcentajeIva: iva,
        porcentajeIla: ila, totalLinea: 0, totalDescuento: 0, totalIva: 0,
        totalIla: 0, piezas: 0, unidad: 'un');

VentaModel venta(List<VentaDetalleModel> detalles) => VentaModel(
    fecha: DateTime(2026, 11, 24), rutCliente: 'R', codigoVendedor: '010',
    codigoRuta: 'R1', codigoCondicionVenta: '001', detalles: detalles);

void main() {
  test('dos líneas 1 × 1.000 al 19 %: neto 2.000, IVA 380, total 2.380', () {
    final v = recalcularTotales(venta([linea(), linea()]));

    expect(v.totalNeto, 2000);
    expect(v.totalIva, 380);
    expect(v.total, 2380);
    expect(v.detalles.first.totalLinea, 1000);
    expect(v.detalles.first.totalIva, 190);
  });

  test('con 10 % de descuento el neto de cada línea es 900', () {
    final v = recalcularTotales(venta([linea(desc: 10), linea(desc: 10)]));

    expect(v.detalles.first.totalLinea, 900);
    expect(v.detalles.first.totalDescuento, 100);
    expect(v.totalDescuento, 200);
    expect(v.totalNeto, 1800);
    expect(v.total, 2142);
  });

  test('el ILA se calcula sobre el neto y suma al total', () {
    final v = recalcularTotales(venta([linea(ila: 10)]));

    expect(v.totalIla, 100);
    expect(v.total, 1290);
  });

  test('redondea a 2 decimales', () {
    final v = recalcularTotales(venta([linea(cantidad: 1.333, precio: 1000)]));

    expect(v.totalNeto, 1333);
    expect(v.totalIva, 253.27);
  });
}
