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
  /// Vendedor (clave de la caché) de la lista que está en memoria.
  String? _claveEnMemoria;

  /// Lo guardado se emite solo si en memoria no hay nada o hay la lista de
  /// otro vendedor; después, solo se emite cuando el server trae cambios.
  Future<void> ensureFresh() async {
    final store = _store;
    if (!_clientesController.hasValue) {
      // Primera carga: si no hay nada guardado, la pantalla sigue esperando la red.
      final cached = await store.read();
      if (cached != null) _emitir(store.key, cached.items);
    } else if (_claveEnMemoria != store.key) {
      // Cambió el vendedor: nunca mostrar los clientes del anterior.
      final cached = await store.read();
      _emitir(store.key, cached?.items ?? []);
    }
    await _refrescarDesdeRed();
  }

  void _emitir(String clave, List<ClientesModel> lista) {
    _claveEnMemoria = clave;
    _clientesController.sink.add(lista);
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
    final store = _store;
    try {
      final lista = await _descarga.listaSiCambio<ClientesModel>(
        ruta: '/api/clientes/vendedor',
        query: {'codigoVendedor': prefs.vendedor},
        store: store,
        desdeJson: ClientesModel.fromJson,
      );
      if (lista != null) _emitir(store.key, lista);
    } catch (error) {
      if (_clientesController.valueOrNull == null) {
        _clientesController.addError(error);
      }
    }
  }
}
