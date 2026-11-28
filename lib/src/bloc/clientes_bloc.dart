import 'dart:async';

import 'package:dipalza_movil/src/model/clientes_model.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:flutter/foundation.dart';
import 'package:dipalza_movil/src/share/cached_list_store.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:rxdart/rxdart.dart';
import 'package:dipalza_movil/src/utils/filtro_clientes.dart';

class ClientesBloc {
  static final ClientesBloc _singleton = ClientesBloc._internal();

  factory ClientesBloc() => _singleton;

  ClientesBloc._internal();

  DescargaCondicional _descarga = DescargaCondicional();

  @visibleForTesting
  set descarga(DescargaCondicional d) => _descarga = d;

  final _clientesController = BehaviorSubject<List<ClientesModel>>();

  Stream<List<ClientesModel>> get clientesStream => _clientesController.stream;

  List<ClientesModel> get clientesList => _clientesController.valueOrNull ?? [];

  CachedListStore<ClientesModel> get _store => CachedListStore<ClientesModel>(
        key: 'cache_clientes_${PreferenciasUsuario().vendedor}',
        toJsonString: clientesModelToJson,
        fromJsonString: clientesModelFromJson,
      );

  /// Emite lo guardado en el teléfono y siempre pregunta al server con el
  /// ETag guardado: si no hubo cambios responde 304 y no se baja nada.
  Future<void> ensureFresh() async {
    final cached = await _store.read();
    if (cached != null) _clientesController.sink.add(cached.items);
    await _refrescarDesdeRed();
  }

  Future<void> forceRefresh() => _refrescarDesdeRed();

  /// Busca y devuelve una LISTA de clientes que coincidan con el término,
  /// por razón social o código. Búsqueda local sobre la lista ya cacheada
  /// (ver [ensureFresh]), sin ir a red.
  List<ClientesModel> searchClientes(String termino) {
    if (termino.isEmpty) return [];

    final listaCompleta = _clientesController.valueOrNull;
    if (listaCompleta == null || listaCompleta.isEmpty) return [];

    return listaCompleta
        .where((cliente) => coincideCliente(cliente, termino))
        .toList();
  }

  Future<void> _refrescarDesdeRed() async {
    final prefs = PreferenciasUsuario();
    try {
      final lista = await _descarga.lista<ClientesModel>(
        ruta: '/api/clientes/vendedor',
        query: {'codigoVendedor': prefs.vendedor},
        store: _store,
        desdeJson: ClientesModel.fromJson,
      );
      _clientesController.sink.add(lista);
    } catch (error) {
      if (_clientesController.valueOrNull == null) {
        _clientesController.addError(error);
      }
    }
  }
}
