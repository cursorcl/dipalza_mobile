import 'dart:io';

import 'package:dipalza_movil/src/model/venta_detalle_model.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/ventas_locales/almacen_ventas_locales.dart';
import 'package:dipalza_movil/src/ventas_locales/venta_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

VentaLocal ventaLocal(String uuid, {int inicio = 1000, EstadoVentaLocal estado = EstadoVentaLocal.borrador}) {
  final venta = VentaModel(
    fecha: DateTime(2026, 11, 24),
    rutCliente: '77252432-3',
    codigoCliente: 'C1',
    nombreCliente: 'ACTIVIDADES DE RESTAURANTES EIRL',
    codigoVendedor: '010',
    tipoVendedor: '0',
    codigoRuta: 'R1',
    codigoCondicionVenta: '001',
    detalles: [
      VentaDetalleModel(
          id: 1, ventaId: -1, idProducto: 'P1', nombreProducto: 'Queso',
          cantidad: 2, precioUnitario: 1000, porcentajeDescuento: 0,
          porcentajeIva: 19, porcentajeIla: 0, totalLinea: 2000,
          totalDescuento: 0, totalIva: 380, totalIla: 0, piezas: 0, unidad: 'un'),
    ],
  );
  return VentaLocal(uuid: uuid, estado: estado, venta: venta, inicioEpochMs: inicio,
      inicioLat: -32.88, inicioLon: -71.25);
}

void main() {
  late Directory dir;
  late String ruta;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ventas_locales');
    ruta = '${dir.path}/VentasLocales.db';
  });

  tearDown(() async => dir.delete(recursive: true));

  AlmacenVentasLocalesSqlite almacen() =>
      AlmacenVentasLocalesSqlite(rutaArchivo: ruta, fabrica: databaseFactoryFfi);

  test('guarda y lee la misma venta, con sus productos', () async {
    final a = almacen();
    await a.guardar(ventaLocal('u1'));

    final leida = await a.leer('u1');

    expect(leida, isNotNull);
    expect(leida!.estado, EstadoVentaLocal.borrador);
    expect(leida.inicioLat, -32.88);
    expect(leida.venta.nombreCliente, 'ACTIVIDADES DE RESTAURANTES EIRL');
    expect(leida.venta.detalles.single.idProducto, 'P1');
    expect(leida.venta.detalles.single.cantidad, 2);
    await a.cerrar();
  });

  test('listar ordena por inicio', () async {
    final a = almacen();
    await a.guardar(ventaLocal('tarde', inicio: 3000));
    await a.guardar(ventaLocal('temprano', inicio: 1000));

    final uuids = (await a.listar()).map((v) => v.uuid).toList();

    expect(uuids, ['temprano', 'tarde']);
    await a.cerrar();
  });

  test('eliminar la quita', () async {
    final a = almacen();
    await a.guardar(ventaLocal('u1'));

    await a.eliminar('u1');

    expect(await a.leer('u1'), isNull);
    await a.cerrar();
  });

  test('guardar de nuevo la reemplaza', () async {
    final a = almacen();
    await a.guardar(ventaLocal('u1'));
    await a.guardar(ventaLocal('u1', estado: EstadoVentaLocal.pendiente));

    expect((await a.listar()).single.estado, EstadoVentaLocal.pendiente);
    await a.cerrar();
  });

  test('sobrevive a cerrar y reabrir la base (teléfono apagado)', () async {
    final a = almacen();
    await a.guardar(ventaLocal('u1', estado: EstadoVentaLocal.pendiente));
    await a.cerrar();

    final otra = almacen();
    final leida = await otra.leer('u1');

    expect(leida?.estado, EstadoVentaLocal.pendiente);
    await otra.cerrar();
  });
}
