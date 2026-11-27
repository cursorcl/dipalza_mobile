import 'dart:async';

import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/provider/sin_conexion_exception.dart';
import 'package:dipalza_movil/src/provider/venta_provider.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';

import 'venta_local.dart';
import 'ventas_locales_repositorio.dart';

typedef EnviarVentaCompleta = Future<VentaModel> Function(VentaLocal venta, {required int envioEpochMs});

/// Envía al server las ventas PENDIENTE del teléfono, una por una, en el orden
/// en que se finalizaron. Se dispara al finalizar una venta, al volver la señal,
/// al abrir la app y cada 2 minutos mientras haya pendientes. El vendedor no
/// tiene que hacer nada.
class SincronizadorVentas {
  static final SincronizadorVentas instancia = SincronizadorVentas();

  static const intervalo = Duration(minutes: 2);

  final VentasLocalesRepositorio _repo;
  final EnviarVentaCompleta _enviar;
  final void Function(Object error, StackTrace stack, String uuid) _reportar;
  final bool Function() _haySesion;
  final int Function() _ahoraEpochMs;

  final Set<String> _enviando = {};
  Future<void>? _enCurso;
  bool _otraVuelta = false;
  Timer? _timer;
  ServerStatus? _estadoConexion;

  SincronizadorVentas({
    VentasLocalesRepositorio? repositorio,
    EnviarVentaCompleta? enviar,
    void Function(Object, StackTrace, String uuid)? reportar,
    bool Function()? haySesion,
    int Function()? ahoraEpochMs,
  })  : _repo = repositorio ?? VentasLocalesRepositorio.instancia,
        _enviar = enviar ?? VentaProvider.ventaProvider.enviarVentaCompleta,
        _reportar = reportar ?? _reportarACrashlytics,
        _haySesion = haySesion ?? (() => PreferenciasUsuario().refreshToken.isNotEmpty),
        _ahoraEpochMs = ahoraEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _repo.estaEnviandoExterno = estaEnviando;
  }

  bool estaEnviando(String uuid) => _enviando.contains(uuid);

  /// Envía todas las pendientes. Si ya hay un envío en curso, no inicia otro:
  /// pide una vuelta más al terminar (por si se finalizó una venta nueva).
  Future<void> enviarPendientes() {
    final enCurso = _enCurso;
    if (enCurso != null) {
      _otraVuelta = true;
      return enCurso;
    }
    return _enCurso = _ciclo().whenComplete(() => _enCurso = null);
  }

  /// Disparadores de la app: al iniciar, cada [intervalo] y al volver la señal.
  void iniciar(ConnectivityService conexion) {
    _timer?.cancel();
    _timer = Timer.periodic(intervalo, (_) => enviarPendientes());
    _estadoConexion = conexion.status;
    conexion.addListener(() {
      final anterior = _estadoConexion;
      _estadoConexion = conexion.status;
      if (conexion.status == ServerStatus.online && anterior != ServerStatus.online) {
        enviarPendientes();
      }
    });
    enviarPendientes();
  }

  Future<void> _ciclo() async {
    do {
      _otraVuelta = false;
      await _unaVuelta();
    } while (_otraVuelta);
  }

  Future<void> _unaVuelta() async {
    if (!_haySesion()) return;
    final ahora = _ahoraEpochMs();
    final pendientes = (await _repo.listar())
        .where((v) => v.estado == EstadoVentaLocal.pendiente)
        .where((v) => v.proximoIntentoEpochMs == null || ahora >= v.proximoIntentoEpochMs!)
        .toList()
      ..sort((a, b) => (a.finEpochMs ?? 0).compareTo(b.finEpochMs ?? 0));
    for (final venta in pendientes) {
      _enviando.add(venta.uuid);
      try {
        await _enviar(venta, envioEpochMs: _ahoraEpochMs());
        await _repo.confirmarEnvio(venta.uuid);
      } catch (e, st) {
        if (e is SinConexionException || SinConexionException.desde(e) != null) {
          return; // Sin señal: las demás tampoco van a salir; se reintenta más tarde.
        }
        await _repo.registrarFalla(venta.uuid, e.toString());
        _reportar(e, st, venta.uuid);
      } finally {
        _enviando.remove(venta.uuid);
      }
    }
  }

  static void _reportarACrashlytics(Object error, StackTrace stack, String uuid) {
    final crashlytics = FirebaseCrashlytics.instance;
    unawaited(crashlytics.setCustomKey('uuid_venta', uuid).catchError((_) {}));
    unawaited(crashlytics
        .recordError(error, stack, reason: 'No se pudo enviar la venta $uuid', fatal: false)
        .catchError((_) {}));
  }
}
