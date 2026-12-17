import 'package:dipalza_movil/src/model/venta_detalle_model.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/services/posicion_actual_service.dart';
import 'package:dipalza_movil/src/ventas_locales/almacen_ventas_locales.dart';
import 'package:dipalza_movil/src/ventas_locales/venta_local.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:flutter_test/flutter_test.dart';

class AlmacenEnMemoria implements AlmacenVentasLocales {
  final Map<String, VentaLocal> datos = {};
  @override
  Future<void> guardar(VentaLocal v) async => datos[v.uuid] = v;
  @override
  Future<VentaLocal?> leer(String uuid) async => datos[uuid];
  @override
  Future<List<VentaLocal>> listar() async =>
      datos.values.toList()..sort((a, b) => a.inicioEpochMs.compareTo(b.inicioEpochMs));
  @override
  Future<void> eliminar(String uuid) async => datos.remove(uuid);
}

VentaDetalleModel linea({int id = -1, String producto = 'P1', double cantidad = 1, String? uuidMovil}) =>
    VentaDetalleModel(
    id: id, ventaId: -1, idProducto: producto, nombreProducto: producto, cantidad: cantidad,
    precioUnitario: 1000, porcentajeDescuento: 0, porcentajeIva: 19, porcentajeIla: 0,
    totalLinea: 0, totalDescuento: 0, totalIva: 0, totalIla: 0, piezas: 0, unidad: 'un',
    uuidMovil: uuidMovil);

VentaModel encabezado({DateTime? fecha}) => VentaModel(
    fecha: fecha ?? DateTime(2026, 11, 23), rutCliente: '77252432-3', codigoCliente: 'C1',
    codigoVendedor: '010', tipoVendedor: '0', codigoRuta: 'R1', codigoCondicionVenta: '001');

void main() {
  late AlmacenEnMemoria almacen;
  late int ahora;
  late PosicionVenta? posicion;
  late bool enviando;
  late VentasLocalesRepositorio repo;

  setUp(() {
    almacen = AlmacenEnMemoria();
    ahora = 1000;
    posicion = const PosicionVenta(latitud: -32.88, longitud: -71.25);
    enviando = false;
    repo = VentasLocalesRepositorio(
      almacen: almacen,
      posicion: () async => posicion,
      ahoraEpochMs: () => ahora,
      estaEnviando: (_) => enviando,
    );
  });

  test('crearBorrador guarda la hora y la posición de inicio', () async {
    final v = await repo.crearBorrador(encabezado());

    expect(v.estado, EstadoVentaLocal.borrador);
    expect(v.inicioEpochMs, 1000);
    expect(v.inicioLat, -32.88);
    expect(v.venta.uuidLocal, v.uuid);
    expect(v.venta.estadoLocal, EstadoVentaLocal.borrador);
    expect(await almacen.leer(v.uuid), isNotNull);
  });

  test('crearBorrador conserva la fecha de facturación con que se creó', () async {
    ahora = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;

    final v = await repo.crearBorrador(encabezado(fecha: DateTime(2026, 11, 23)));
    await repo.guardarDetalle(v.uuid, linea());

    expect((await almacen.leer(v.uuid))!.venta.fecha, DateTime(2026, 11, 23));
  });

  test('crearBorrador sin GPS guarda la venta sin posición', () async {
    posicion = null;

    final v = await repo.crearBorrador(encabezado());

    expect(v.inicioLat, isNull);
  });

  test('un producto nuevo recibe id local correlativo y se recalculan los totales', () async {
    final v = await repo.crearBorrador(encabezado());

    await repo.guardarDetalle(v.uuid, linea(producto: 'P1'));
    final venta = await repo.guardarDetalle(v.uuid, linea(producto: 'P2'));

    expect(venta.detalles.map((d) => d.id), [1, 2]);
    expect(venta.total, 2380);
    expect(venta.uuidLocal, v.uuid);
  });

  test('el mismo producto guardado dos veces (mismo uuid) queda una sola vez', () async {
    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea(uuidMovil: 'u-1'));
    final venta = await repo.guardarDetalle(v.uuid, linea(uuidMovil: 'u-1'));

    expect(venta.detalles, hasLength(1));
    expect(venta.detalles.single.uuidMovil, 'u-1');
  });

  test('productos distintos (uuid distinto) se agregan los dos', () async {
    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea(uuidMovil: 'u-1'));
    final venta = await repo.guardarDetalle(v.uuid, linea(uuidMovil: 'u-2'));

    expect(venta.detalles, hasLength(2));
  });

  test('guardar un producto existente lo reemplaza', () async {
    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea(producto: 'P1'));

    final venta = await repo.guardarDetalle(v.uuid, linea(id: 1, producto: 'P1', cantidad: 3));

    expect(venta.detalles.single.cantidad, 3);
    expect(venta.totalNeto, 3000);
  });

  test('eliminar un producto recalcula', () async {
    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea(producto: 'P1'));
    await repo.guardarDetalle(v.uuid, linea(producto: 'P2'));

    final venta = await repo.eliminarDetalle(v.uuid, 1);

    expect(venta.detalles.single.idProducto, 'P2');
    expect(venta.totalNeto, 1000);
  });

  test('finalizar la pasa a pendiente con hora y posición de fin', () async {
    final v = await repo.crearBorrador(encabezado());
    ahora = 5000;
    posicion = const PosicionVenta(latitud: -32.9, longitud: -71.3);

    final f = await repo.finalizar(v.uuid);

    expect(f.estado, EstadoVentaLocal.pendiente);
    expect(f.finEpochMs, 5000);
    expect(f.finLat, -32.9);
    expect(f.inicioEpochMs, 1000);
  });

  test('volver a borrador desde pendiente', () async {
    final v = await repo.crearBorrador(encabezado());
    await repo.finalizar(v.uuid);

    final b = await repo.volverABorrador(v.uuid);

    expect(b.estado, EstadoVentaLocal.borrador);
  });

  test('cada cambio avisa por cambios', () async {
    var avisos = 0;
    final sub = repo.cambios.listen((_) => avisos++);

    final v = await repo.crearBorrador(encabezado());
    await repo.guardarDetalle(v.uuid, linea());
    await repo.finalizar(v.uuid);
    await repo.eliminar(v.uuid);
    await Future<void>.delayed(Duration.zero);

    expect(avisos, 4);
    await sub.cancel();
  });

  test('el uuid generado es v4', () async {
    final real = VentasLocalesRepositorio(almacen: almacen, posicion: () async => null);

    final v = await real.crearBorrador(encabezado());

    expect(v.uuid, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });
}
