import 'dart:async';

import 'package:dipalza_movil/src/bloc/clientes_bloc.dart';
import 'package:dipalza_movil/src/bloc/condicion_venta_bloc.dart';
import 'package:dipalza_movil/src/bloc/productos_bloc.dart';
import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/services/locator.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';

/// Deja en el teléfono clientes, productos y condiciones de venta apenas hay
/// sesión y señal, para que el vendedor pueda armar una venta sin señal
/// aunque nunca haya abierto esas pantallas antes de perder la cobertura.
/// Se dispara al entrar a la app (Home), cada vez que vuelve la señal y cada
/// [intervalo] mientras hay señal. Cada descarga va con ETag: si nada cambió
/// el server responde 304 y casi no se gastan datos.
class PrecargaDatosVenta {
  static final PrecargaDatosVenta instancia = PrecargaDatosVenta();

  static const intervaloPorDefecto = Duration(minutes: 5);

  final List<Future<void> Function()> _cargas;
  final bool Function() _haySesion;
  final Duration _intervalo;
  ServerStatus? _estadoConexion;
  Timer? _timer;

  PrecargaDatosVenta({List<Future<void> Function()>? cargas, bool Function()? haySesion, Duration? intervalo})
      : _intervalo = intervalo ?? intervaloPorDefecto,
        _cargas = cargas ??
            [
              () => ClientesBloc().ensureFresh(),
              () => ProductsBloc().ensureFresh(),
              () => locator<CondicionVentaBloc>().refrescar(),
            ],
        _haySesion = haySesion ?? (() => PreferenciasUsuario().refreshToken.isNotEmpty);

  /// Descarga todo en paralelo; una descarga que falla no corta las demás.
  Future<void> precargar() async {
    if (!_haySesion()) return;
    await Future.wait(_cargas.map((carga) => carga().catchError((_) {})));
  }

  void iniciar(ConnectivityService conexion) {
    _timer?.cancel();
    _timer = Timer.periodic(_intervalo, (_) {
      if (conexion.status == ServerStatus.online) unawaited(precargar());
    });
    _estadoConexion = conexion.status;
    conexion.addListener(() {
      final anterior = _estadoConexion;
      _estadoConexion = conexion.status;
      if (conexion.status == ServerStatus.online && anterior != ServerStatus.online) {
        unawaited(precargar());
      }
    });
  }

  void detener() {
    _timer?.cancel();
    _timer = null;
  }
}
