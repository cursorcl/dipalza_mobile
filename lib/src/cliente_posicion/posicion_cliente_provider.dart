import 'package:dio/dio.dart';

import '../services/api_client.dart';
import 'almacen_posicion_cliente.dart';

/// Registro y lectura de la ubicación de los clientes en el server.
/// Los errores se propagan como `DioException`: quien llama decide si el
/// pendiente se descarta (400/404) o se reintenta. Un 403 no es descartable.
class PosicionClienteProvider {
  final Dio _dio;

  PosicionClienteProvider({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  /// rut y código van tal cual, como en el resto de la app: el server busca
  /// al cliente con el valor exacto. Un código en blanco va vacío.
  Future<void> enviar(PendientePosicionCliente p, {required int envioEpochMs}) async {
    await _dio.put<dynamic>(
      '/api/clientes/${Uri.encodeComponent(p.rut)}/posicion',
      queryParameters: {'codigo': p.codigo.trim().isEmpty ? '' : p.codigo},
      data: {
        'latitud': p.latitud,
        'longitud': p.longitud,
        'precisionM': p.precisionM,
        'registradaEpochMs': p.registradaEn.millisecondsSinceEpoch,
        'envioEpochMs': envioEpochMs,
      },
    );
  }

  /// clave del cliente -> cuándo se registró su ubicación (hora Chile sin zona).
  Future<Map<String, DateTime>> registradasDelVendedor(String codigoVendedor) async {
    final response = await _dio.get<dynamic>(
      '/api/clientes/posiciones',
      queryParameters: {'codigoVendedor': codigoVendedor},
    );
    final posiciones = (response.data as Map)['posiciones'] as List? ?? const [];
    final resultado = <String, DateTime>{};
    for (final item in posiciones) {
      final m = item as Map;
      final en = DateTime.tryParse('${m['registradaEn'] ?? ''}');
      if (en == null) continue;
      resultado[clienteKey('${m['rut'] ?? ''}', '${m['codigo'] ?? ''}')] = en;
    }
    return resultado;
  }
}
