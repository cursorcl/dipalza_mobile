import 'package:dio/dio.dart';

import '../services/api_client.dart';
import 'agenda_jornada.dart';

class AgendaProvider {
  final Dio _dio;

  AgendaProvider({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  /// Descarga la agenda de los próximos 8 días. Devuelve null si el usuario no
  /// tiene vendedor (404: no se bloquea). Cualquier otro fallo (red, 5xx,
  /// JSON inválido) se lanza, para que quien llama conserve la agenda anterior.
  Future<AgendaJornada?> descargar() async {
    final Response resp;
    try {
      resp = await _dio.get('/api/jornada/agenda');
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
    return AgendaJornada.fromJsonList(resp.data as List<dynamic>);
  }
}
