import 'dart:math';

/// uuid v4 aleatorio (Random.secure). Lo usan la venta armada en el teléfono y
/// cada producto que se agrega a una venta: el server lo usa para reconocer un
/// reenvío y no grabarlo dos veces.
String nuevoUuidV4() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int i, int j) => b.sublist(i, j).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
