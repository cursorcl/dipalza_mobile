// src/bloc/condicion_venta_bloc.dart

import 'dart:async';
import 'dart:convert';

import 'package:dipalza_movil/src/model/condicion_venta_model.dart';
import 'package:dipalza_movil/src/provider/condicion_venta_provider.dart';
import 'package:dipalza_movil/src/share/cached_list_store.dart';
import 'package:rxdart/rxdart.dart';

/// Condiciones de venta (formas de pago). Vive toda la sesión (singleton en
/// locator.dart). Se guardan en el teléfono para poder armar una venta sin
/// señal (ver docs/superpowers/specs/2026-11-24-venta-sin-senal-design.md).
class CondicionVentaBloc {
  final _condicionVentaController = BehaviorSubject<List<CondicionVentaModel>>();
  final Future<List<CondicionVentaModel>> Function() _obtener;
  final CachedListStore<CondicionVentaModel> _store;

  CondicionVentaBloc({
    Future<List<CondicionVentaModel>> Function()? obtener,
    CachedListStore<CondicionVentaModel>? store,
  })  : _obtener = obtener ?? CondicionVentaProvider.condicionVentaProvider.obtenerListaCondicionVenta,
        _store = store ??
            CachedListStore<CondicionVentaModel>(
              key: 'cache_condiciones_venta',
              toJsonString: (l) => json.encode(l.map((c) => c.toJson()).toList()),
              fromJsonString: condicionVentasModelFromJson,
            );

  Stream<List<CondicionVentaModel>> get condicionVentaStream => _condicionVentaController.stream;

  /// Devuelve las condiciones ya obtenidas en esta sesión, sin ir a red. Si
  /// no hay (o la última respuesta vino vacía, que es lo que devuelve el
  /// provider cuando falla), las pide al server; si el server no responde,
  /// usa las guardadas en el teléfono.
  Future<List<CondicionVentaModel>> ensureFresh() async {
    final enMemoria = _condicionVentaController.valueOrNull;
    if (enMemoria != null && enMemoria.isNotEmpty) return enMemoria;

    List<CondicionVentaModel> lista;
    try {
      lista = await _obtener();
    } catch (_) {
      lista = [];
    }
    if (lista.isNotEmpty) {
      await _store.write(lista);
    } else {
      lista = (await _store.read())?.items ?? [];
    }
    if (!_condicionVentaController.isClosed) _condicionVentaController.add(lista);
    return lista;
  }

  void dispose() {
    _condicionVentaController.close();
  }
}
