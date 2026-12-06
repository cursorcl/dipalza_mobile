import 'package:geolocator/geolocator.dart';

import 'almacen_posicion_cliente.dart';
import 'cola_posiciones_cliente.dart';

enum ResultadoRegistro { enviado, encolado, precisionInsuficiente, sinGps, sinRespuestaGps, rechazado }

/// Resultado de un intento de registro; [precision] es la que midió el GPS.
class IntentoRegistro {
  final ResultadoRegistro resultado;
  final double? precision;
  const IntentoRegistro(this.resultado, [this.precision]);
}

/// Toma la ubicación actual del teléfono y la registra para un cliente.
class RegistroPosicionCliente {
  static const precisionMaximaM = 50;

  final ColaPosicionesCliente _cola;
  final AlmacenPosicionCliente _almacen;
  final Future<Position> Function() _posicionActual;
  final Future<bool> Function() _gpsDisponible;
  final DateTime Function() _reloj;
  final Duration _tiempoEspera;

  RegistroPosicionCliente({
    required ColaPosicionesCliente cola,
    required AlmacenPosicionCliente almacen,
    Future<Position> Function()? posicionActual,
    Future<bool> Function()? gpsDisponible,
    DateTime Function()? reloj,
    Duration tiempoEspera = const Duration(seconds: 20),
  })  : _cola = cola,
        _almacen = almacen,
        _posicionActual = posicionActual ?? _posicionNueva,
        _gpsDisponible = gpsDisponible ?? _gpsActivoConPermiso,
        _reloj = reloj ?? DateTime.now,
        _tiempoEspera = tiempoEspera;

  /// Siempre una posición nueva, nunca la última conocida.
  static Future<Position> _posicionNueva() => Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );

  static Future<bool> _gpsActivoConPermiso() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    return permiso == LocationPermission.always || permiso == LocationPermission.whileInUse;
  }

  Future<IntentoRegistro> registrar(String rut, String codigo) async {
    if (!await _gpsDisponible()) {
      return const IntentoRegistro(ResultadoRegistro.sinGps);
    }
    final Position posicion;
    try {
      posicion = await _posicionActual().timeout(_tiempoEspera);
    } on LocationServiceDisabledException {
      return const IntentoRegistro(ResultadoRegistro.sinGps);
    } on PermissionDeniedException {
      return const IntentoRegistro(ResultadoRegistro.sinGps);
    } catch (_) {
      return const IntentoRegistro(ResultadoRegistro.sinRespuestaGps);
    }
    if (posicion.accuracy > precisionMaximaM) {
      return IntentoRegistro(ResultadoRegistro.precisionInsuficiente, posicion.accuracy);
    }
    final ahora = _reloj();
    // Primero la marca local: el ícono cambia al instante, haya o no señal.
    await _cola.registrarUbicacion(PendientePosicionCliente(
      rut: rut,
      codigo: codigo,
      latitud: posicion.latitude,
      longitud: posicion.longitude,
      precisionM: posicion.accuracy,
      registradaEn: ahora,
    ));
    await _cola.enviarPendientes();
    if (_cola.tomarRechazo(rut, codigo)) {
      return IntentoRegistro(ResultadoRegistro.rechazado, posicion.accuracy);
    }
    final clave = clienteKey(rut, codigo);
    final sigue = (await _almacen.pendientes()).any((p) => clienteKey(p.rut, p.codigo) == clave);
    return IntentoRegistro(
        sigue ? ResultadoRegistro.encolado : ResultadoRegistro.enviado, posicion.accuracy);
  }
}
