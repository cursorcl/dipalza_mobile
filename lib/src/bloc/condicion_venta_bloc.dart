// src/bloc/condicion_venta_bloc.dart

import 'dart:async';
import 'dart:convert';

import 'package:dipalza_movil/src/model/condicion_venta_model.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:dipalza_movil/src/share/cached_list_store.dart';
import 'package:rxdart/rxdart.dart';

/// Condiciones de venta (formas de pago). Vive toda la sesión (singleton en
/// locator.dart). Se guardan en el teléfono para poder armar una venta sin
/// señal (ver docs/superpowers/specs/2026-11-24-venta-sin-senal-design.md).
class CondicionVentaBloc {
  final _condicionVentaController = BehaviorSubject<List<CondicionVentaModel>>();
  final DescargaCondicional _descarga;
  final CachedListStore<CondicionVentaModel> _store;

  CondicionVentaBloc({
    DescargaCondicional? descarga,
    CachedListStore<CondicionVentaModel>? store,
  })  : _descarga = descarga ?? DescargaCondicional(),
        _store = store ??
            CachedListStore<CondicionVentaModel>(
              key: 'cache_condiciones_venta',
              toJsonString: (l) => json.encode(l.map((c) => c.toJson()).toList()),
              fromJsonString: condicionVentasModelFromJson,
            );

  Stream<List<CondicionVentaModel>> get condicionVentaStream => _condicionVentaController.stream;

  /// Devuelve las condiciones ya obtenidas en esta sesión, sin ir a red. Si
  /// no hay, las pide al server ([refrescar]).
  Future<List<CondicionVentaModel>> ensureFresh() async {
    final enMemoria = _condicionVentaController.valueOrNull;
    if (enMemoria != null && enMemoria.isNotEmpty) return enMemoria;
    return refrescar();
  }

  /// Pregunta siempre al server con el ETag guardado (304 si no cambió).
  /// Si el server no responde, usa las guardadas en el teléfono.
  Future<List<CondicionVentaModel>> refrescar() async {
    List<CondicionVentaModel> lista;
    try {
      final nueva = await _descarga.listaSiCambio<CondicionVentaModel>(
        ruta: '/api/condicionventa',
        store: _store,
        desdeJson: CondicionVentaModel.fromJson,
      );
      final enMemoria = _condicionVentaController.valueOrNull;
      if (nueva == null && enMemoria != null && enMemoria.isNotEmpty) return enMemoria; // sin cambios
      lista = nueva ?? (await _store.read())?.items ?? [];
    } catch (_) {
      lista = (await _store.read())?.items ?? [];
    }
    if (!_condicionVentaController.isClosed) _condicionVentaController.add(lista);
    return lista;
  }

  void dispose() {
    _condicionVentaController.close();
  }
}
