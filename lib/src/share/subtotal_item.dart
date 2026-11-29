/// Subtotal de una línea de venta, antes de descuento. Un numerado se cobra
/// por kilos: piezas × peso promedio. Lo usan la pantalla de edición (lo que
/// se muestra) y el guardado (lo que queda en la venta), para que coincidan.
double subtotalItem({
  required double cantidad,
  required double precioUnitario,
  required bool esNumerado,
  required double pesoPromedio,
}) =>
    (esNumerado ? cantidad * pesoPromedio : cantidad) * precioUnitario;
