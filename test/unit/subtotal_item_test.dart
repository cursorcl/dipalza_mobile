import 'package:dipalza_movil/src/share/subtotal_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('un producto normal cobra cantidad por precio', () {
    expect(subtotalItem(cantidad: 3, precioUnitario: 1000, esNumerado: false, pesoPromedio: 2.5), 3000);
  });

  test('un numerado cobra los kilos (piezas por peso promedio) por precio', () {
    expect(subtotalItem(cantidad: 2, precioUnitario: 1000, esNumerado: true, pesoPromedio: 2.5), 5000);
  });
}
