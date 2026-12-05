import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/log/db_log_provider.dart';
import 'package:dipalza_movil/src/log/log_model.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';

import 'almacen_posicion_cliente.dart';
import 'posicion_cliente_provider.dart';

/// Envía al server, una por una, las ubicaciones de clientes tomadas en el
/// teléfono. Se dispara al registrar, al volver la señal, al abrir la app y
/// cada 2 minutos. Solo 400 y 404 se descartan (el server no las aceptará
/// nunca); cualquier otro error deja el pendiente para reintentar.
class ColaPosicionesCliente {
  static final ColaPosicionesCliente instancia = ColaPosicionesCliente(
    almacen: AlmacenPosicionClienteSqlite.instancia,
    provider: PosicionClienteProvider(),
  );

  static const intervalo = Duration(minutes: 2);

  final AlmacenPosicionCliente _almacen;
  final PosicionClienteProvider _provider;
  final int Function() _ahoraEpochMs;
  final Future<void> Function(LogModel) _registrarLog;
  final String Function() _vendedor;

  Future<void>? _enCurso;
  bool _otraVuelta = false;
  Timer? _timer;
  ServerStatus? _estadoConexion;
  ConnectivityService? _conexion;
  void Function()? _oyente;

  /// Sube con cada registro y cada envío exitoso: una recarga del server que
  /// empezó antes de ese cambio trae datos viejos y se descarta.
  int _generacion = 0;

  ColaPosicionesCliente({
    required AlmacenPosicionCliente almacen,
    required PosicionClienteProvider provider,
    int Function()? ahoraEpochMs,
    Future<void> Function(LogModel)? registrarLog,
    String Function()? vendedor,
  })  : _almacen = almacen,
        _provider = provider,
        _ahoraEpochMs = ahoraEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _registrarLog = registrarLog ?? _registrarEnBase,
        _vendedor = vendedor ?? (() => PreferenciasUsuario().vendedor);

  static Future<void> _registrarEnBase(LogModel log) async {
    await DBLogProvider.db.nuevoLog(log);
  }

  /// Envía todos los pendientes. Si ya hay un envío en curso devuelve ese mismo
  /// Future y pide una vuelta más al terminar. Nunca lanza.
  Future<void> enviarPendientes() {
    final enCurso = _enCurso;
    if (enCurso != null) {
      _otraVuelta = true;
      return enCurso;
    }
    return _enCurso = _ciclo().whenComplete(() => _enCurso = null);
  }

  /// Disparadores: al iniciar, cada [intervalo] y al volver la señal.
  void iniciar(ConnectivityService conexion) {
    detener();
    _timer = Timer.periodic(intervalo, (_) => enviarPendientes());
    _estadoConexion = conexion.status;
    _conexion = conexion;
    void oyente() {
      final anterior = _estadoConexion;
      _estadoConexion = conexion.status;
      if (conexion.status == ServerStatus.online && anterior != ServerStatus.online) {
        enviarPendientes();
        refrescarRegistradas();
      }
    }

    _oyente = oyente;
    conexion.addListener(oyente);
    enviarPendientes();
    refrescarRegistradas();
  }

  void detener() {
    _timer?.cancel();
    _timer = null;
    final oyente = _oyente;
    if (oyente != null) _conexion?.removeListener(oyente);
    _oyente = null;
    _conexion = null;
  }

  /// Trae del server las ubicaciones del vendedor. Nunca lanza ni borra lo
  /// local si la respuesta falla o viene con un formato inesperado.
  Future<void> refrescarRegistradas() async {
    try {
      final vendedor = _vendedor();
      if (vendedor.isEmpty) return;
      final generacion = _generacion;
      final delServer = await _provider.registradasDelVendedor(vendedor);
      if (generacion != _generacion) return; // hubo un registro o envío en el intertanto
      await _almacen.reemplazarRegistradas(delServer);
    } catch (_) {
      // Sin señal o respuesta rara: se conserva lo que ya hay.
    }
  }

  /// Marca y encola la ubicación de un cliente en una sola transacción.
  Future<void> registrarUbicacion(PendientePosicionCliente p) async {
    _generacion++;
    try {
      await _almacen.registrarUbicacion(p);
    } finally {
      _generacion++;
    }
  }

  Future<void> _ciclo() async {
    do {
      _otraVuelta = false;
      try {
        await _unaVuelta();
      } catch (_) {
        // Un fallo local no debe romper a quien dispara el envío.
      }
    } while (_otraVuelta);
  }

  Future<void> _unaVuelta() async {
    final pendientes = await _almacen.pendientes();
    for (final p in pendientes) {
      try {
        await _provider.enviar(p, envioEpochMs: _ahoraEpochMs());
        await _almacen.borrarPendiente(p.id!);
        _generacion++;
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == 400 || status == 404) {
          await _descartar(p, status!);
        } else if (status == null) {
          return; // Sin señal: los demás tampoco saldrán; se reintenta más tarde.
        }
      }
    }
  }

  Future<void> _descartar(PendientePosicionCliente p, int status) async {
    await _almacen.borrarPendiente(p.id!);
    _generacion++;
    try {
      await _registrarLog(creaLogError('ColaPosicionesCliente', 'enviarPendientes',
          'El server rechazó (HTTP $status) la ubicación de ${clienteKey(p.rut, p.codigo)}; se descarta'));
    } catch (_) {}
  }
}
