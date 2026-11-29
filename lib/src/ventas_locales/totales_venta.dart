import 'package:dipalza_movil/src/model/venta_model.dart';

/// Recalcula los totales de cada línea y de la venta con la misma fórmula que
/// el server (VentaService.recalcularTotalesVenta), para que una venta armada
/// en el teléfono muestre lo mismo que quedará grabado:
/// bruto = PU × cantidad; descuento = bruto × desc%; neto = bruto − descuento;
/// IVA e ILA sobre el neto; total = neto + IVA + ILA. Redondeo a 2 decimales.
VentaModel recalcularTotales(VentaModel venta) {
  double descuento = 0, iva = 0, ila = 0, neto = 0;
  for (final d in venta.detalles) {
    final bruto = d.precioUnitario * d.cantidad;
    final desc = bruto * d.porcentajeDescuento / 100;
    final lineaNeto = bruto - desc;
    d.totalDescuento = _redondear(desc);
    d.totalLinea = _redondear(lineaNeto);
    d.totalIva = _redondear(lineaNeto * d.porcentajeIva / 100);
    d.totalIla = _redondear(lineaNeto * d.porcentajeIla / 100);
    descuento += d.totalDescuento;
    neto += d.totalLinea;
    iva += d.totalIva;
    ila += d.totalIla;
  }
  venta.totalDescuento = _redondear(descuento);
  venta.totalNeto = _redondear(neto);
  venta.totalIva = _redondear(iva);
  venta.totalIla = _redondear(ila);
  venta.total = _redondear(neto + iva + ila);
  return venta;
}

double _redondear(double v) => (v * 100).roundToDouble() / 100;
