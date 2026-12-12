import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'diagnostico_gps.dart';

/// Canal hacia MainActivity.kt, que lee los cierres guardados por Android.
@visibleForTesting
const canalCierres = MethodChannel('cl.eosorio.dipalza.movil/cierres');

/// Un cierre del proceso de la app, según Android (ApplicationExitInfo).
class CierreApp {
  final DateTime momento;

  /// Nombre de la constante REASON_* de Android, sin el prefijo.
  final String motivo;
  final String descripcion;

  /// Importancia del proceso al cerrarse: 100 = pantalla visible, 125 =
  /// servicio en primer plano, 300 = servicio común, 400 = en caché. Si el GPS
  /// estaba corriendo y no es 125 o menos, había perdido el primer plano.
  final int importancia;

  /// Código de salida o señal con que terminó el proceso.
  final int estado;
  final int memoriaMb;

  const CierreApp({
    required this.momento,
    required this.motivo,
    required this.descripcion,
    required this.importancia,
    required this.estado,
    required this.memoriaMb,
  });
}

/// Últimos cierres guardados por Android, vacío antes de Android 11.
Future<List<CierreApp>> leerCierresAndroid() async {
  final datos = await canalCierres.invokeListMethod<Map<Object?, Object?>>('ultimosCierres') ?? const [];
  return [
    for (final d in datos)
      CierreApp(
        momento: DateTime.fromMillisecondsSinceEpoch(d['momento'] as int),
        motivo: d['motivo'] as String,
        descripcion: d['descripcion'] as String? ?? '',
        importancia: d['importancia'] as int,
        estado: d['estado'] as int,
        memoriaMb: (d['memoriaKb'] as int) ~/ 1024,
      ),
  ];
}

/// Al abrir la app, informa a Crashlytics por qué se cerró las veces
/// anteriores. Cuando Android mata el proceso también se detiene el GPS y la
/// app no alcanza a registrar nada: el motivo solo lo conoce el sistema.
///
/// Nunca lanza excepción: el diagnóstico no debe afectar el arranque.
class InformeCierres {
  /// Crashlytics conserva pocos reportes no fatales por sesión (8) y el
  /// diagnóstico del GPS también los usa.
  static const _maximoPorArranque = 5;

  final ReporteDiagnostico reporte;
  final Future<List<CierreApp>> Function() leerCierres;
  final Future<Map<String, Object>> Function() estadoTelefono;
  final DateTime? Function() ultimoInformado;
  final void Function(DateTime) guardarUltimoInformado;

  InformeCierres({
    required this.reporte,
    required this.leerCierres,
    required this.estadoTelefono,
    required this.ultimoInformado,
    required this.guardarUltimoInformado,
  });

  Future<void> informar({required String usuario, DateTime? ultimoCicloGps}) async {
    try {
      final desde = ultimoInformado();
      final nuevos = (await leerCierres()).where((c) => desde == null || c.momento.isAfter(desde)).toList()
        ..sort((a, b) => a.momento.compareTo(b.momento));
      if (nuevos.isEmpty) return;

      await reporte.identificar(usuario);
      final estado = await estadoTelefono();
      final omitidos = nuevos.length > _maximoPorArranque ? nuevos.length - _maximoPorArranque : 0;
      for (final c in nuevos.skip(omitidos)) {
        // El detalle va también en el texto: las claves de Crashlytics son de
        // toda la sesión y el servicio GPS puede cambiarlas a la vez.
        await reporte.reportar(
          'App cerrada: ${c.motivo} (importancia ${c.importancia}, estado ${c.estado}, '
                  '${c.memoriaMb} MB) ${c.descripcion}'
              .trim(),
          {
            ...estado,
            'cierre_motivo': c.motivo,
            'cierre_descripcion': c.descripcion,
            'cierre_importancia': c.importancia,
            'cierre_estado': c.estado,
            'cierre_memoria_mb': c.memoriaMb,
            'cierre_hora': c.momento.toIso8601String(),
            // Solo el último cierre corresponde al último ciclo guardado.
            if (ultimoCicloGps != null && identical(c, nuevos.last))
              'cierre_segundos_desde_ciclo_gps': c.momento.difference(ultimoCicloGps).inSeconds,
          },
        );
        guardarUltimoInformado(c.momento);
      }
    } catch (e) {
      debugPrint('No se pudo informar el motivo de cierre: $e');
    }
  }
}
