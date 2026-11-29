import 'package:dipalza_movil/src/model/venta_model.dart';

import 'estado_venta_local.dart';

export 'estado_venta_local.dart';

/// Venta nueva armada en el teléfono (venta sin señal). Se envía completa al
/// Finalizar; mientras tanto vive en SQLite y sobrevive a que el teléfono se
/// apague o Android cierre la app. Las horas son del reloj del teléfono (epoch
/// ms); el server las corrige al recibirlas.
class VentaLocal {
  final String uuid;
  final EstadoVentaLocal estado;
  final VentaModel venta;
  final int inicioEpochMs;
  final double? inicioLat;
  final double? inicioLon;
  final int? finEpochMs;
  final double? finLat;
  final double? finLon;

  /// Envíos fallidos por error del server (no cuenta la falta de señal).
  final int intentos;
  final String? ultimoError;

  /// Tras un error del server no se reintenta antes de esta hora (espera creciente).
  final int? proximoIntentoEpochMs;

  const VentaLocal({
    required this.uuid,
    required this.estado,
    required this.venta,
    required this.inicioEpochMs,
    this.inicioLat,
    this.inicioLon,
    this.finEpochMs,
    this.finLat,
    this.finLon,
    this.intentos = 0,
    this.ultimoError,
    this.proximoIntentoEpochMs,
  });

  VentaLocal copyWith({
    EstadoVentaLocal? estado,
    VentaModel? venta,
    int? finEpochMs,
    double? finLat,
    double? finLon,
    int? intentos,
    String? ultimoError,
    int? proximoIntentoEpochMs,
  }) =>
      VentaLocal(
        uuid: uuid,
        estado: estado ?? this.estado,
        venta: venta ?? this.venta,
        inicioEpochMs: inicioEpochMs,
        inicioLat: inicioLat,
        inicioLon: inicioLon,
        finEpochMs: finEpochMs ?? this.finEpochMs,
        finLat: finLat ?? this.finLat,
        finLon: finLon ?? this.finLon,
        intentos: intentos ?? this.intentos,
        ultimoError: ultimoError ?? this.ultimoError,
        proximoIntentoEpochMs: proximoIntentoEpochMs ?? this.proximoIntentoEpochMs,
      );

  Map<String, dynamic> toJson() => {
        'uuid': uuid,
        'estado': estado.name,
        'venta': venta.toMap(),
        'inicioEpochMs': inicioEpochMs,
        'inicioLat': inicioLat,
        'inicioLon': inicioLon,
        'finEpochMs': finEpochMs,
        'finLat': finLat,
        'finLon': finLon,
        'intentos': intentos,
        'ultimoError': ultimoError,
        'proximoIntentoEpochMs': proximoIntentoEpochMs,
      };

  factory VentaLocal.fromJson(Map<String, dynamic> json) => VentaLocal(
        uuid: json['uuid'],
        estado: EstadoVentaLocal.values.byName(json['estado']),
        venta: VentaModel.fromMap(json['venta']),
        inicioEpochMs: json['inicioEpochMs'],
        inicioLat: (json['inicioLat'] as num?)?.toDouble(),
        inicioLon: (json['inicioLon'] as num?)?.toDouble(),
        finEpochMs: json['finEpochMs'],
        finLat: (json['finLat'] as num?)?.toDouble(),
        finLon: (json['finLon'] as num?)?.toDouble(),
        intentos: json['intentos'] ?? 0,
        ultimoError: json['ultimoError'],
        proximoIntentoEpochMs: json['proximoIntentoEpochMs'],
      );
}
