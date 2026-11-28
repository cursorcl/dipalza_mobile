import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/services/api_client.dart';

import 'cached_list_store.dart';

/// Pide una lista al server con el ETag de lo que el teléfono ya tiene
/// guardado. Si el server responde 304 (sin cambios) no se baja nada y se
/// usa lo guardado; si responde 200 se reemplaza lo guardado. Un error o
/// falta de señal se relanza sin tocar lo guardado.
class DescargaCondicional {
  final Dio? _dio;

  DescargaCondicional({Dio? dio}) : _dio = dio;

  Dio get _cliente => _dio ?? ApiClient().dio;

  /// Devuelve la lista vigente: la nueva si cambió, o la guardada si el
  /// server respondió 304.
  Future<List<M>> lista<M>({
    required String ruta,
    Map<String, dynamic>? query,
    required CachedListStore<M> store,
    required M Function(Map<String, dynamic>) desdeJson,
  }) async {
    final nueva = await listaSiCambio<M>(ruta: ruta, query: query, store: store, desdeJson: desdeJson);
    return nueva ?? (await store.read())!.items;
  }

  /// Como [lista], pero devuelve `null` si el server respondió 304 (no hubo
  /// cambios), para no volver a avisar a las pantallas lo mismo.
  Future<List<M>?> listaSiCambio<M>({
    required String ruta,
    Map<String, dynamic>? query,
    required CachedListStore<M> store,
    required M Function(Map<String, dynamic>) desdeJson,
  }) async {
    final guardado = await store.read();
    final etag = guardado?.etag;
    final respuesta = await _cliente.get<dynamic>(
      ruta,
      queryParameters: query,
      options: Options(
        headers: {if (etag != null) 'If-None-Match': etag},
        validateStatus: (s) => s != null && ((s >= 200 && s < 300) || s == 304),
      ),
    );
    if (respuesta.statusCode == 304 && guardado != null) {
      await store.marcarRevisado();
      return null;
    }
    final items = (respuesta.data as List).map((e) => desdeJson(e as Map<String, dynamic>)).toList();
    await store.write(items, etag: respuesta.headers.value('etag'));
    return items;
  }
}
