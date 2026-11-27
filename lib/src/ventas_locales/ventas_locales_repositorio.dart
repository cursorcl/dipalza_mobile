import 'dart:async';
import 'dart:math';

import 'package:dipalza_movil/src/model/venta_detalle_model.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/services/posicion_actual_service.dart';

import 'almacen_ventas_locales.dart';
import 'totales_venta.dart';
import 'venta_local.dart';

/// Operaciones sobre las ventas nuevas que se arman en el teléfono (venta sin
/// señal). Todo se guarda al instante en el almacén local; nada va al server
/// hasta que el sincronizador envía una venta PENDIENTE.
class VentasLocalesRepositorio {
  static final VentasLocalesRepositorio instancia = VentasLocalesRepositorio();

  final AlmacenVentasLocales _almacen;
  final Future<PosicionVenta?> Function() _posicion;
  final int Function() _ahoraEpochMs;
  final String Function() _nuevoUuid;
  final bool Function(String uuid) _estaEnviando;
  final _cambios = StreamController<void>.broadcast();

  VentasLocalesRepositorio({
    AlmacenVentasLocales? almacen,
    Future<PosicionVenta?> Function()? posicion,
    int Function()? ahoraEpochMs,
    String Function()? nuevoUuid,
    bool Function(String uuid)? estaEnviando,
  })  : _almacen = almacen ?? AlmacenVentasLocalesSqlite(),
        _posicion = posicion ?? PosicionActualService().obtener,
        _ahoraEpochMs = ahoraEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _nuevoUuid = nuevoUuid ?? _uuidV4,
        _estaEnviando = estaEnviando ?? ((_) => false);

  /// Avisa cada vez que una venta local se crea, cambia o se elimina.
  Stream<void> get cambios => _cambios.stream;

  /// La función que dice si una venta se está enviando la fija el
  /// sincronizador (vive en otro archivo para no depender de él acá).
  bool Function(String uuid)? estaEnviandoExterno;

  Future<List<VentaLocal>> listar() async =>
      (await _almacen.listar()).map(_conMarcas).toList();

  Future<VentaLocal?> leer(String uuid) async {
    final v = await _almacen.leer(uuid);
    return v == null ? null : _conMarcas(v);
  }

  Future<VentaLocal> crearBorrador(VentaModel encabezado) async {
    final posicion = await _posicion();
    final venta = VentaLocal(
      uuid: _nuevoUuid(),
      estado: EstadoVentaLocal.borrador,
      venta: recalcularTotales(encabezado..id = -1),
      inicioEpochMs: _ahoraEpochMs(),
      inicioLat: posicion?.latitud,
      inicioLon: posicion?.longitud,
    );
    return _guardar(venta);
  }

  /// Cambia cliente/condición/ruta; conserva los productos y la fecha de facturación.
  Future<VentaLocal> actualizarEncabezado(String uuid, VentaModel encabezado) async {
    final actual = await _requerir(uuid);
    encabezado
      ..id = -1
      ..fecha = actual.venta.fecha
      ..detalles = actual.venta.detalles;
    return _guardar(actual.copyWith(venta: recalcularTotales(encabezado)));
  }

  /// Agrega (id ≤ 0) o reemplaza un producto. Devuelve la venta recalculada.
  Future<VentaModel> guardarDetalle(String uuid, VentaDetalleModel detalle) async {
    final actual = await _requerir(uuid);
    final detalles = List<VentaDetalleModel>.of(actual.venta.detalles);
    if (detalle.id <= 0) {
      detalle.id = detalles.fold<int>(0, (m, d) => max(m, d.id)) + 1;
      detalles.add(detalle);
    } else {
      final i = detalles.indexWhere((d) => d.id == detalle.id);
      if (i < 0) throw StateError('El producto ${detalle.id} no está en la venta');
      detalles[i] = detalle;
    }
    detalle.ventaId = -1;
    final guardada = await _guardar(actual.copyWith(venta: recalcularTotales(actual.venta..detalles = detalles)));
    return guardada.venta;
  }

  Future<VentaModel> eliminarDetalle(String uuid, int idDetalle) async {
    final actual = await _requerir(uuid);
    final detalles = actual.venta.detalles.where((d) => d.id != idDetalle).toList();
    final guardada = await _guardar(actual.copyWith(venta: recalcularTotales(actual.venta..detalles = detalles)));
    return guardada.venta;
  }

  /// La venta queda lista para enviarse, con la hora y la posición del fin.
  Future<VentaLocal> finalizar(String uuid) async {
    final actual = await _requerir(uuid);
    final posicion = await _posicion();
    return _guardar(actual.copyWith(
      estado: EstadoVentaLocal.pendiente,
      finEpochMs: _ahoraEpochMs(),
      finLat: posicion?.latitud,
      finLon: posicion?.longitud,
    ));
  }

  /// Vuelve a dejar editable una venta pendiente que todavía no se envió.
  Future<VentaLocal> volverABorrador(String uuid) async {
    _verificarQueNoSeEsteEnviando(uuid);
    final actual = await _requerir(uuid);
    return _guardar(actual.copyWith(estado: EstadoVentaLocal.borrador));
  }

  Future<void> eliminar(String uuid) async {
    _verificarQueNoSeEsteEnviando(uuid);
    await _almacen.eliminar(uuid);
    _cambios.add(null);
  }

  /// Usado por el sincronizador: la venta ya está en el server.
  Future<void> confirmarEnvio(String uuid) async {
    await _almacen.eliminar(uuid);
    _cambios.add(null);
  }

  /// Usado por el sincronizador: el server respondió con error. El próximo
  /// intento espera 1, 2, 4… minutos (tope 60) para no insistir cada 2 minutos
  /// ni llenar Crashlytics con el mismo error.
  Future<void> registrarFalla(String uuid, String error) async {
    final actual = await _almacen.leer(uuid);
    if (actual == null) return;
    final intentos = actual.intentos + 1;
    final minutos = min(60, 1 << min(intentos - 1, 6));
    await _guardar(actual.copyWith(
      intentos: intentos,
      ultimoError: error,
      proximoIntentoEpochMs: _ahoraEpochMs() + minutos * 60 * 1000,
    ));
  }

  void _verificarQueNoSeEsteEnviando(String uuid) {
    final enviando = estaEnviandoExterno ?? _estaEnviando;
    if (enviando(uuid)) throw StateError('La venta se está enviando');
  }

  Future<VentaLocal> _requerir(String uuid) async {
    final v = await _almacen.leer(uuid);
    if (v == null) throw StateError('La venta $uuid ya no está en el teléfono');
    return v;
  }

  Future<VentaLocal> _guardar(VentaLocal venta) async {
    await _almacen.guardar(venta);
    _cambios.add(null);
    return _conMarcas(venta);
  }

  /// La venta lleva su uuid y estado local para que las pantallas sepan que
  /// no es del server.
  static VentaLocal _conMarcas(VentaLocal v) {
    v.venta
      ..uuidLocal = v.uuid
      ..estadoLocal = v.estado;
    return v;
  }

  static String _uuidV4() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int i, int j) => b.sublist(i, j).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }
}
