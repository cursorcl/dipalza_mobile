import 'dart:async';

import 'package:dipalza_movil/src/model/producto_model.dart';
import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/bloc/unir_catalogo_stock.dart';
import 'package:dipalza_movil/src/model/producto_stock_model.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:flutter/foundation.dart';
import 'package:dipalza_movil/src/share/cached_list_store.dart';
import 'package:dipalza_movil/src/share/peso_promedio_guardado.dart';
import 'package:rxdart/rxdart.dart';

class ProductsBloc {
  static final ProductsBloc _singleton = new ProductsBloc._internal();
  final _productsController = BehaviorSubject<List<ProductosModel>>();

  /// Lista completa (`GET /api/productos`): solo se usa si el server todavía
  /// no tiene las consultas de catálogo y stock por separado.
  final _store = CachedListStore<ProductosModel>(
    key: 'cache_productos_list',
    toJsonString: productosModelToJson,
    fromJsonString: productosModelFromJson,
  );

  final _storeCatalogo = CachedListStore<ProductosModel>(
    key: 'cache_productos_catalogo',
    toJsonString: productosModelToJson,
    fromJsonString: productosModelFromJson,
  );

  final _storeStock = CachedListStore<ProductoStockModel>(
    key: 'cache_productos_stock',
    toJsonString: productosStockToJson,
    fromJsonString: productosStockFromJson,
  );

  DescargaCondicional _descarga = DescargaCondicional();

  @visibleForTesting
  set descarga(DescargaCondicional d) => _descarga = d;

  // --- 1. AÑADIMOS UN FUTURE PARA CONTROLAR LA CARGA INICIAL ---
  late Future<void> _initialLoad;

  // --- 3. LO EXPONEMOS PARA QUE OTROS LO PUEDAN 'AWAIT' ---
  Future<void> get initialLoadDone => _initialLoad;

  factory ProductsBloc() {
    return _singleton;
  }

  ProductsBloc._internal() {
    _initialLoad = ensureFresh();
  }

  // Acá deben conectarse los interesados en escuchar los productos
  Stream<List<ProductosModel>> get productsStream => _productsController.stream;

  // Obtiene el valor que recuerda _productosController.
  List<ProductosModel> get productList => _productsController.value;

  /// Emite lo guardado en el teléfono y siempre pregunta al server con el
  /// ETag guardado (catálogo y stock por separado): lo que no cambió
  /// responde 304 y no se baja.
  Future<void> ensureFresh() async {
    if (!_productsController.hasValue) await _emitirLoGuardado();
    await _refrescarDesdeRed();
  }

  Future<void> _emitirLoGuardado() async {
    final catalogo = await _storeCatalogo.read();
    if (catalogo != null) {
      final stock = await _storeStock.read();
      _productsController.sink.add(unirCatalogoYStock(catalogo.items, stock?.items ?? []));
    } else {
      final completa = await _store.read();
      if (completa != null) _productsController.sink.add(completa.items);
    }
  }

  /// Usado por pull-to-refresh. Con ETag cuesta lo mismo que [ensureFresh].
  Future<void> forceRefresh() => _refrescarDesdeRed();

  Future<void> _refrescarDesdeRed() async {
    try {
      final lista = await _descargarCatalogoYStock();
      if (lista != null) _productsController.sink.add(lista);
    } catch (e) {
      if (_productsController.valueOrNull == null) {
        _productsController.addError(e);
      }
    }
  }

  /// Devuelve la lista unida, o `null` si ni el catálogo ni el stock
  /// cambiaron y ya hay una lista en memoria.
  Future<List<ProductosModel>?> _descargarCatalogoYStock() async {
    final List<ProductosModel>? catalogo;
    try {
      catalogo = await _descarga.listaSiCambio<ProductosModel>(
          ruta: '/api/productos/catalogo', store: _storeCatalogo, desdeJson: ProductosModel.fromJson);
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      // Server anterior a las consultas separadas: lista completa como antes.
      final completa = await _descarga.listaSiCambio<ProductosModel>(
          ruta: '/api/productos', store: _store, desdeJson: ProductosModel.fromJson);
      if (completa != null || _productsController.hasValue) return completa;
      return (await _store.read())?.items;
    }
    final stock = await _descarga.listaSiCambio<ProductoStockModel>(
        ruta: '/api/productos/stock', store: _storeStock, desdeJson: ProductoStockModel.fromJson);
    if (stock != null) await guardarPesosPromedio(stock);
    if (catalogo == null && stock == null && _productsController.hasValue) return null;
    return unirCatalogoYStock(
      catalogo ?? (await _storeCatalogo.read())?.items ?? [],
      stock ?? (await _storeStock.read())?.items ?? [],
    );
  }

  /// Busca y devuelve una LISTA de productos que coincidan con el término.
  List<ProductosModel> searchProducts(String termino) {
    if (termino.isEmpty) return [];

    final listaCompleta = _productsController.valueOrNull;
    if (listaCompleta == null || listaCompleta.isEmpty) return [];

    final terminoUpper = termino.toUpperCase();

    // Lógica de filtro (similar a la de productos.page.dart)
    return listaCompleta.where((producto) {
      final descMatch =
          producto.descripcion.toUpperCase().contains(terminoUpper);
      final codeMatch = producto.articulo.toUpperCase().contains(terminoUpper);
      return descMatch || codeMatch;
    }).toList();
  }

  /// Busca un producto por término (código o nombre) en la lista cacheadA.
  /// Es síncrono, por lo que es muy rápido.
  ProductosModel? searchProduct(String termino) {
    if (termino.isEmpty) return null;

    // 1. Obtiene la lista actual que tiene el BLoC
    final listaCompleta = _productsController.valueOrNull;
    if (listaCompleta == null || listaCompleta.isEmpty) return null;

    final terminoUpper = termino.toUpperCase();
    ProductosModel? productoEncontrado;

    // 2. Intenta buscar por CÓDIGO/ARTÍCULO exacto primero (es lo más probable)
    //    Esta lógica es la misma de tu ProductosPage
    try {
      productoEncontrado = listaCompleta
          .firstWhere((p) => p.articulo.toUpperCase() == terminoUpper);
      return productoEncontrado;
    } catch (e) {
      // No se encontró por código, buscar por nombre...
    }

    // 3. Si no, busca por DESCRIPCIÓN (primera coincidencia)
    try {
      productoEncontrado = listaCompleta.firstWhere(
          (p) => p.descripcion.toUpperCase().contains(terminoUpper));
      return productoEncontrado;
    } catch (e) {
      // No se encontró tampoco
      return null;
    }
  }

  /// Actualiza un producto específico dentro de la lista cacheada del BLoC.
  void updatePorduct(ProductosModel productoActualizado) {
    // 1. Obtiene la lista actual que tiene el BLoC
    final actualList = _productsController.valueOrNull;

    if (actualList == null || actualList.isEmpty) return null;
    // 2. Busca el índice del producto que queremos actualizar
    //    (Asegúrate de que tu ProductosModel tenga un 'id' o 'articulo' único)
    final index = actualList
        .indexWhere((p) => p.articulo == productoActualizado.articulo);

    // 3. Si lo encuentra, lo reemplaza
    if (index != -1) {
      actualList[index] = productoActualizado;

      // 4. Mete la lista (ya modificada) de nuevo en el stream
      //    El StreamBuilder en ProductosPage se actualizará automáticamente.
      _productsController.sink.add(actualList);
    }
  }

  dispose() {
    _productsController.close();
  }
}
