import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _canal = MethodChannel('cl.eosorio.dipalza.movil/estado_proceso');

/// Estado del proceso según Android, para el diagnóstico del GPS:
/// - `importancia_proceso`: 100 pantalla, 125 servicio en primer plano,
///   300 servicio común, 400 en caché.
/// - `servicio_primer_plano`: si el servicio GPS está en primer plano.
///
/// Fuera de Android, o si falla la lectura, devuelve un mapa vacío.
Future<Map<String, Object>> leerEstadoProceso() async {
  if (defaultTargetPlatform != TargetPlatform.android) return const {};
  try {
    final datos = await _canal.invokeMapMethod<String, Object?>('leer') ?? const {};
    return {
      for (final e in datos.entries)
        if (e.value != null) e.key: e.value!,
    };
  } catch (_) {
    return const {};
  }
}
