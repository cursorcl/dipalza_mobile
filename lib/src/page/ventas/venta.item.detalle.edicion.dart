import 'dart:developer' as developer;

import 'package:dipalza_movil/src/share/subtotal_item.dart';
import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/provider/venta_provider.dart';
import 'package:dipalza_movil/src/utils/mensaje_error.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:dipalza_movil/src/share/app_routes.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:dipalza_movil/src/utils/alert_util.dart';
import 'package:dipalza_movil/src/utils/envio_unico.dart';
import 'package:dipalza_movil/src/utils/utils.dart';
import 'package:dipalza_movil/src/utils/uuid_v4.dart';
import 'package:flutter/material.dart';

import '../../bloc/productos_bloc.dart';
import '../../model/producto_model.dart';
import '../../model/venta_detalle_model.dart';
import '../../provider/productos_provider.dart';
import '../../share/app.navigator.dart';
import '../../share/teclado.busqueda.producto.dart';

class VentaEdicionItemDetalle extends StatefulWidget {
  final VentaModel? actualVenta;
  final VentaDetalleModel? actualVentaDetalle; // si viene nulo, es nuevo

  const VentaEdicionItemDetalle(
      {Key? key, this.actualVenta, this.actualVentaDetalle})
      : super(key: key);

  @override
  _VentaEdicionItemDetalleState createState() =>
      _VentaEdicionItemDetalleState();
}

class _VentaEdicionItemDetalleState extends State<VentaEdicionItemDetalle> {
  final ProductosProvider _productosProvider =
      ProductosProvider.productosProvider;
  final ProductsBloc _productosBloc = ProductsBloc();

  late TextEditingController _productoController;
  // Se crean al construir el estado y no después de esperar al bloc: si el
  // vendedor sale antes de que cargue, dispose() los encontraba sin crear
  // (LateInitializationError).
  final TextEditingController _cantidadController = TextEditingController(text: '0');
  final TextEditingController _descuentoController = TextEditingController(text: '0');

  // El Autocomplete lo reemplaza por el suyo.
  FocusNode _productoFocusNode = FocusNode();
  final FocusNode _cantidadFocusNode = FocusNode();
  final FocusNode _descuentoFocusNode = FocusNode();
  final FocusNode _guardarFocusNode = FocusNode();

  ProductosModel? productoEnVenta = null;

  bool _isBlocReady = false;

  String? _productoId;
  double _precioUnitario = 0;
  double _valorFinal = 0;
  double _pesoTotal = 0;
  bool _esNumerado = false;
  double _stockDisponible = 0;
  double _pesoPromedio = 0;
  double _valorDescuento = 0;
  String _unidadProducto = 'un';
  double _porcentajeILA = 0;
  double _porcentajeIVA = 0;
  bool _estaCargandoStock = false;

  /// Sin señal se muestra el último stock conocido (el de la lista de
  /// productos guardada en el teléfono), marcado como tal.
  bool _stockSinConexion = false;
  int _listaPrecio = 1;
  double _precioLista1 = 0;
  double _precioLista2 = 0;

  // Se utiliza para colocar rojo el borde del campo cantidad si excede el stock
  bool _excedeStock = false;

  // Con señal intermitente el vendedor pulsaba Guardar varias veces y cada
  // toque grababa otra línea. Mientras se graba, los toques se ignoran y el
  // botón queda desactivado.
  late final EnvioUnico _grabacion = EnvioUnico(alCambiar: (_) {
    if (mounted) setState(() {});
  });

  // Uno por pantalla: si la respuesta se pierde y el vendedor vuelve a pulsar
  // Guardar, se reenvía el mismo uuid y el server no agrega otra línea.
  late final String _uuidMovil =
      widget.actualVentaDetalle?.uuidMovil ?? nuevoUuidV4();

  @override
  void initState() {
    super.initState();
    _setupPagina();
  }

  Future<void> _setupPagina() async {
    await _productosBloc.initialLoadDone;
    if (!mounted) return;

    final pref = PreferenciasUsuario();
    final d = widget.actualVentaDetalle;

    _cantidadController.text = d?.cantidad.toString() ?? '0';
    _descuentoController.text = d?.porcentajeDescuento.toString() ?? '0'; // '0' por defecto

    if (d != null) {
      final String claveBusqueda = d.idProducto;
      productoEnVenta = _productosBloc.searchProduct(claveBusqueda);
      if (productoEnVenta != null) {
        _productoId = productoEnVenta!.articulo;
        _productoController =
            TextEditingController(text: productoEnVenta!.descripcion);
        _precioLista1 = productoEnVenta!.ventaneto;
        _precioLista2 = productoEnVenta!.precioLista2;
        if (_precioLista2 > 0) {
          final diffL1 = (d.precioUnitario - _precioLista1).abs();
          final diffL2 = (d.precioUnitario - _precioLista2).abs();
          _listaPrecio = diffL2 < diffL1 ? 2 : 1;
        }
        _precioUnitario = _listaPrecio == 1 ? _precioLista1 : _precioLista2;
        _esNumerado = productoEnVenta!.numbered;
        _unidadProducto = productoEnVenta!.unidad;
        _porcentajeILA = productoEnVenta!.porcila;
        if (_esNumerado) {
          _cantidadController.text = d.piezas.toString();
        }
        _cargarStockProducto(productoEnVenta!.articulo);
      } else {
        _productoController = TextEditingController(text: d.nombreProducto);
        _precioUnitario = d.precioUnitario;
        _esNumerado = d.piezas > 0;
      }
      _porcentajeIVA = d.porcentajeIva;
    } else {
      productoEnVenta = null;
      _productoController = TextEditingController(text: '');
      _porcentajeIVA = pref.iva;
    }
    _addSelectAllListener(_productoFocusNode, _productoController);
    _addSelectAllListener(_cantidadFocusNode, _cantidadController);
    _addSelectAllListener(_descuentoFocusNode, _descuentoController);

    _recalcularTotal();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.actualVentaDetalle == null)
        FocusScope.of(context).requestFocus(_productoFocusNode);
      else
        FocusScope.of(context).requestFocus(_cantidadFocusNode);
    });
    setState(() {
      _isBlocReady = true;
    });
  }

  void _addSelectAllListener(FocusNode node, TextEditingController controller) {
    node.addListener(() {
      if (node.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: controller.text.length,
          );
        });
      }
    });
  }

  @override
  void dispose() {
    _cantidadController.dispose();
    _descuentoController.dispose();
    _cantidadFocusNode.dispose();
    _descuentoFocusNode.dispose();
    _guardarFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isBlocReady) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.actualVentaDetalle == null ? 'Agregar producto' : 'Editar detalle'),
          backgroundColor: colorRojoBase(),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final bool enabled = _productoController.text.trim().isNotEmpty;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(widget.actualVentaDetalle == null ? 'Agregar producto' : 'Editar detalle'),
        backgroundColor: colorRojoBase(),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
            child: TextButton.icon(
              focusNode: _guardarFocusNode,
              onPressed: enabled && !_grabacion.enCurso
                  ? () => _grabacion.ejecutar(_guardar)
                  : null,
              icon: _grabacion.enCurso
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_circle_outline, size: 20),
              label: Text(_grabacion.enCurso ? 'Guardando...' : 'Guardar'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                // Mientras graba el botón queda desactivado; el texto se
                // mantiene legible sobre el rojo.
                disabledForegroundColor: Colors.white70,
                // Borde blanco en vez de fondo semitransparente: mismo estilo
                // que BotonBarra y texto blanco directo sobre el rojo (5:1).
                side: const BorderSide(color: Colors.white, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
            ),
          ),
        ],
      ),

      // ✅ ListView evita RenderFlex overflow con teclado abierto
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.opaque,
        child: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 7),
          children: [
            // =========================
            // PRODUCTO (Autocomplete ORIGINAL)
            // =========================
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: (widget.actualVentaDetalle == null)
                  ? Autocomplete<ProductosModel>(
                initialValue: TextEditingValue(text: _productoController.text),
                optionsBuilder: (TextEditingValue textEditingValue) {
                  if (textEditingValue.text.isEmpty) {
                    return const Iterable<ProductosModel>.empty();
                  }
                  return _productosBloc.searchProducts(textEditingValue.text);
                },
                displayStringForOption: (ProductosModel option) => option.descripcion,
                onSelected: (ProductosModel seleccion) {
                  _actualizarProductoSeleccionado(seleccion);
                  _cargarStockProducto(seleccion.articulo);
                },
                fieldViewBuilder: (
                    BuildContext context,
                    TextEditingController fieldTextEditingController,
                    FocusNode fieldFocusNode,
                    VoidCallback onFieldSubmitted,
                    ) {
                  // Mantener sincronizado con tus campos
                  _productoController = fieldTextEditingController;
                  _productoFocusNode = fieldFocusNode;
                  _addSelectAllListener(_productoFocusNode, _productoController);

                  return TextField(
                    controller: _productoController,
                    focusNode: _productoFocusNode,
                    keyboardType: tecladoBusquedaProducto,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      hintText: 'Buscar por Código o Nombre',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.manage_search),
                        tooltip: 'Buscar en lista completa',
                        onPressed: _buscarProducto,
                      ),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (term) => _buscarProductoPorTermino(term),
                  );
                },
                optionsViewBuilder: (
                    BuildContext context,
                    AutocompleteOnSelected<ProductosModel> onSelected,
                    Iterable<ProductosModel> options,
                    ) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 4.0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        // Corta las notificaciones de scroll: si suben hasta el
                        // ListView del formulario (keyboardDismissBehavior.onDrag)
                        // éste quita el foco al arrastrar y la lista se cierra.
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (_) => true,
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            itemCount: options.length,
                            itemBuilder: (BuildContext context, int index) {
                              final ProductosModel option = options.elementAt(index);
                              return InkWell(
                                onTap: () => onSelected(option),
                                child: ListTile(
                                  dense: true,
                                  title: Text(option.descripcion),
                                  subtitle: Text('Código: ${option.articulo}'),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
              )
                  : TextField(
                controller: _productoController,
                enabled: false,
                decoration: const InputDecoration(
                  labelText: 'Producto',
                  isDense: true,
                ),
              ),
            ),

            // =========================
            // SELECTOR LISTA DE PRECIO (AÑADIDO)
            // =========================
            _buildSelectorPrecio(),

            // =========================
            // CANTIDAD (sin +/-)
            // =========================
            TextField(
              controller: _cantidadController,
              focusNode: _cantidadFocusNode,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: _excedeStock ? Colors.red : Colors.black,
              ),
              decoration: InputDecoration(
                labelText: 'Cantidad',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: _excedeStock ? Colors.red : Colors.black12),
                  borderRadius: BorderRadius.circular(10),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: _excedeStock ? Colors.red : Colors.redAccent),
                  borderRadius: BorderRadius.circular(10),
                ),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: 'Siguiente',
                  onPressed: () =>
                      FocusScope.of(context).requestFocus(_descuentoFocusNode),
                ),
              ),
              onChanged: (_) {
                // Mantener tu lógica existente
                final cantidad = double.tryParse(_cantidadController.text.replaceAll(',', '.')) ?? 0;
                setState(() =>
                _excedeStock = cantidad > _stockDisponible);
                _recalcularTotal();
              },
              onSubmitted: (_) =>
                  FocusScope.of(context).requestFocus(_descuentoFocusNode),
            ),

            if (_esNumerado) ...[
              const SizedBox(height: 6),
              Text(
                'Peso total: ${_pesoTotal.toStringAsFixed(2)} kg',
                style: TextStyle(color: Colors.grey[700]),
                textAlign: TextAlign.center,
              ),
            ],

            const SizedBox(height: 14),

            // =========================
            // DESCUENTO (sin +/-)
            // =========================
            TextField(
              controller: _descuentoController,
              focusNode: _descuentoFocusNode,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: 'Descuento (%)',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.black12),
                  borderRadius: BorderRadius.circular(10),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.redAccent),
                  borderRadius: BorderRadius.circular(10),
                ),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.check_circle_outline),
                  tooltip: 'Siguiente',
                  onPressed: () =>
                      FocusScope.of(context).requestFocus(_guardarFocusNode),
                ),
              ),
              onChanged: (_) => _recalcularTotal(),
              onSubmitted: (_) =>
                  FocusScope.of(context).requestFocus(_guardarFocusNode),
            ),

            const SizedBox(height: 14),

            // =========================
            // RESUMEN
            // =========================
            _buildResumenInferior(),
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildResumenInferior() {
    String formatCurrency(double value) => '\$${value.toStringAsFixed(0)}';
    String formatNumber(double value) => value.toStringAsFixed(2);

    return Card(
      elevation: 2.0,
      margin: const EdgeInsets.all(0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            _buildResumenRow(
              'Stock:',
              _estaCargandoStock
                  ? 'Cargando...'
                  // Para numerados, _stockDisponible es un conteo de piezas (producto.pieces),
                  // no un peso -- mostrar la unidad del producto (p.ej. "KIL") sería engañoso.
                  : '${formatNumber(_stockDisponible)} (${_esNumerado ? 'pz' : _unidadProducto})'
                      '${_stockSinConexion ? ' · sin conexión' : ''}',
              valueColor: _stockDisponible > 0 ? Colors.blueAccent : Colors.red,
              fontSize: 13,
            ),
            _buildResumenRow(
              'Precio Unitario:',
              formatCurrency(_precioUnitario),
              fontSize: 13,
            ),
            _buildResumenRow(
              'Descuento:',
              formatCurrency(_valorDescuento),
              fontSize: 13,
              valueColor:
              _valorDescuento > 0 ? Colors.orange[700]! : Colors.grey[700]!,
            ),
            const Divider(height: 12, thickness: 0.8),
            _buildResumenRow(
              'Total Item:',
              formatCurrency(_valorFinal),
              valueColor: Colors.green[700]!,
              isBold: true,
              fontSize: 16,
            ),
            const Divider(height: 12, thickness: 0.8),
            _buildResumenRow(
              'ILA ${formatNumber(_porcentajeILA)}%:',
              formatCurrency(_valorFinal * _porcentajeILA / 100),
              fontSize: 13,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResumenRow(String label, String value,
      {Color valueColor = Colors.black,
        bool isBold = false,
        double fontSize = 16}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: fontSize, color: Colors.grey[700]),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: fontSize,
              color: valueColor,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

// AÑADIDO: Widget para seleccionar la lista de precios.
  Widget _buildSelectorPrecio() {
    // Solo muestra el selector si hay un producto cargado.
    if (productoEnVenta == null) {
      return const SizedBox.shrink(); // No muestra nada si no hay producto
    }

    // Función para formatear el precio y que se vea bien
    String formatPrice(double price) => '\$${price.toStringAsFixed(0)}';

    // Si _precioLista2 es nulo o negativo, lo tratamos como 0.
    final precio2 = _precioLista2 > 0 ? _precioLista2 : 0.0;
    final bool precio2Habilitado = precio2 > 0;

    // Sin lista Secundaria activa no hay nada entre qué elegir: se oculta el
    // selector completo y se deja solo el precio único (ya visible en el
    // resumen más abajo, formatCurrency(_precioUnitario)).
    if (!precio2Habilitado) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Escoja Precio',
            style: TextStyle(fontSize: 12, color: Colors.grey[700]),
          ),
          const SizedBox(height: 6),

          // MODIFICADO: control propio de dos segmentos para poder darle a
          // cada uno su propio color de fondo a todo lo ancho (SegmentedButton
          // solo permite un único color de "seleccionado" compartido).
          Container(
            height: 56,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.black26),
              borderRadius: BorderRadius.circular(10),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                Expanded(
                  child: _buildPrecioSegmento(
                    titulo: 'Precio 1',
                    precio: formatPrice(_precioLista1),
                    seleccionado: _listaPrecio == 1,
                    habilitado: true,
                    colorFondo: Colors.red[100]!,
                    colorTexto: Colors.red[900]!,
                    colorFondoSeleccionado: Colors.redAccent,
                    colorTextoSeleccionado: Colors.white,
                    onTap: () => _seleccionarListaPrecio(1),
                  ),
                ),
                Container(width: 1, color: Colors.black26),
                Expanded(
                  child: _buildPrecioSegmento(
                    titulo: 'Precio 2',
                    precio: formatPrice(precio2),
                    seleccionado: _listaPrecio == 2,
                    habilitado: precio2Habilitado,
                    colorFondo: Colors.green[200]!,
                    colorTexto: Colors.green[900]!,
                    colorFondoSeleccionado: Colors.green[500]!,
                    colorTextoSeleccionado: Colors.white,
                    onTap: precio2Habilitado
                        ? () => _seleccionarListaPrecio(2)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // AÑADIDO: segmento individual del selector de precio, con fondo a todo
  // lo ancho igual al del segmento "Precio 1" (antes solo un chip pequeño).
  Widget _buildPrecioSegmento({
    required String titulo,
    required String precio,
    required bool seleccionado,
    required bool habilitado,
    required Color colorFondo,
    required Color colorTexto,
    required Color colorFondoSeleccionado,
    required Color colorTextoSeleccionado,
    required VoidCallback? onTap,
  }) {
    final Color fondo = !habilitado
        ? Colors.grey.withValues(alpha: 0.1)
        : (seleccionado ? colorFondoSeleccionado : colorFondo);
    final Color texto = !habilitado
        ? Colors.grey
        : (seleccionado ? colorTextoSeleccionado : colorTexto);

    return InkWell(
      onTap: onTap,
      child: Container(
        color: fondo,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (seleccionado) ...[
                  Icon(Icons.check, size: 14, color: texto),
                  const SizedBox(width: 4),
                ],
                Text(
                  titulo,
                  style: TextStyle(color: texto, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            Text(
              precio,
              style: TextStyle(color: texto, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  void _seleccionarListaPrecio(int lista) {
    setState(() {
      _listaPrecio = lista;
      _precioUnitario = _listaPrecio == 1 ? _precioLista1 : _precioLista2;
    });
    _recalcularTotal();
  }
  void _buscarProducto() async {
    productoEnVenta = await AppNavigator.pushNamed<ProductosModel?>(
        AppRoutes.productosSeleccion);
    if (productoEnVenta != null && productoEnVenta is ProductosModel) {
      _actualizarProductoSeleccionado(productoEnVenta);
      _cargarStockProducto(productoEnVenta!.articulo);
    }
  }

  Future<void> _cargarStockProducto(String codigo) async {
    setState(() => _estaCargandoStock = true);
    try {
      final producto = await _productosProvider.obtenerProducto(codigo);
      if (!mounted) return;
      if (producto == null) {
        // Sin señal (u otro error): se conserva el producto elegido de la
        // lista guardada en el teléfono; antes quedaba en null y al grabar
        // decía "No se pudo validar el producto".
        _mostrarError('No se pudo consultar el stock. Revisa la señal.');
        final local = productoEnVenta;
        if (local != null) {
          final esNumerado = local.numbered;
          _pesoPromedio = esNumerado ? await _productosProvider.obtenerPesoPromedioProducto(codigo) : 0;
          if (!mounted) return;
          setState(() {
            _stockSinConexion = true;
            _stockDisponible = esNumerado
                ? (local.pieces - local.piezasVentas).toDouble()
                : local.stock - local.stockVentas;
          });
        }
        return;
      }
      _stockSinConexion = false;
      productoEnVenta = producto;

      {
        _productosBloc.updatePorduct(producto);
        _esNumerado = producto.numbered;
        _precioLista1 = producto.ventaneto;
        _precioLista2 = producto.precioLista2;
        _precioUnitario = _listaPrecio == 1 ? _precioLista1 : _precioLista2;
        if (_esNumerado) {
          _pesoPromedio = await _productosProvider.obtenerPesoPromedioProducto(codigo);
          if (!mounted) return;
        }
        setState(() {
          if (_esNumerado) {
            _stockDisponible = producto.pieces - producto.piezasVentas;
          } else {
            _stockDisponible = producto.stock - producto.stockVentas;
          }
          _unidadProducto = producto.unidad;
          _porcentajeILA = producto.porcila;
        });
      }
    } catch (e) {
      if (!mounted) return;
      _mostrarError(mensajeParaVendedor(e, accion: 'consultar el stock'));
      setState(() => _stockDisponible = 0);
    } finally {
      if (mounted) setState(() => _estaCargandoStock = false);
    }
  }

  void _buscarProductoPorTermino(String termino) async {
    if (termino.isEmpty) return;

    final productoEncontrado = _productosBloc.searchProduct(termino);

    if (productoEncontrado != null) {
      _actualizarProductoSeleccionado(productoEncontrado);
      _cargarStockProducto(productoEncontrado.articulo);
    } else {
      _mostrarError('Producto no encontrado: $termino');
    }
  }

  void _actualizarProductoSeleccionado(dynamic producto) {
    setState(() {
      // El producto de la lista guardada en el teléfono queda como base:
      // si la consulta de stock al server falla (sin señal), se puede grabar
      // igual con estos datos en vez de "No se pudo validar el producto".
      if (producto is ProductosModel) productoEnVenta = producto;
      _productoId = producto.articulo;
      _productoController.text = producto.descripcion;
      _precioLista1 = producto.ventaneto;
      _precioLista2 = producto.precioLista2;

      // MODIFICADO: Siempre reiniciamos a la Lista 1 por defecto.
      _listaPrecio = 1;
      // MODIFICADO: El precio unitario por defecto es el de la lista 1.
      _precioUnitario = _precioLista1;

      _esNumerado = producto.numbered;
      _pesoTotal = 0;

      _unidadProducto = producto.unidad;
      _porcentajeILA = producto.porcila;
      _stockDisponible = 0; // Se resetea
      _estaCargandoStock = true; // Se pone a cargar
      // al cambiar el código de producto se debe limpiar la lista de piezas asociadas que tiene el registro.
      _recalcularTotal();
      FocusScope.of(context).requestFocus(_cantidadFocusNode);
    });
  }

  /// Recalcula el valor del descuento y el total final
  void _recalcularTotal() {
    final cantidad = double.tryParse(_cantidadController.text) ?? 0;
    final porcentajeDescuento = double.tryParse(_descuentoController.text) ?? 0;
    final subtotal = subtotalItem(
        cantidad: cantidad, precioUnitario: _precioUnitario, esNumerado: _esNumerado, pesoPromedio: _pesoPromedio);
    final descuentoMonto = subtotal * (porcentajeDescuento / 100);
    final total = subtotal - descuentoMonto;

    setState(() {
      _pesoTotal = _pesoPromedio * cantidad;
      _valorFinal = total;
      _valorDescuento = descuentoMonto;
    });
  }

  Future<void> _guardar() async {
    var cantidad = double.tryParse(_cantidadController.text) ?? 0;
    final porcentajeDescuento = double.tryParse(_descuentoController.text) ?? 0;

    if (_productoId == null) {
      _mostrarError('Debes seleccionar un producto.');
      return;
    }
    if (cantidad <= 0) {
      _mostrarError('La cantidad debe ser mayor a cero.');
      return;
    }

    if (porcentajeDescuento < 0 || porcentajeDescuento > 50) { // MODIFICADO: El descuento máximo debe ser menor a 100
      _mostrarError('El descuento debe estar entre 0 y 50%.');
      return;
    }
    try {
      final codigoProducto = _productoId!;
      // Si _cargarStockProducto() ya terminó (caso normal: el usuario tardó
      // algo en completar cantidad/descuento), productoEnVenta ya tiene el
      // dato recién pedido a red -- volver a pedirlo es redundante, no se usa
      // para ningún chequeo de stock que bloquee el guardado (ver _guardar()
      // más abajo: stockReal se calcula igual con productoEnVenta). Solo si
      // sigue cargando (usuario guardó muy rápido) se espera el fetch en curso.
      final producto = _estaCargandoStock
          ? await _productosProvider.obtenerProducto(codigoProducto) ?? productoEnVenta
          : productoEnVenta;
      if (!mounted) return;
      if (producto == null) {
        _mostrarError('Error: No se pudo validar el producto.');
        return;
      }

      _porcentajeILA = producto.porcila;
      final unidad = producto.unidad;

      // MODIFICADO: Se usa el _precioUnitario del estado, que respeta la selección del usuario.
      // Se elimina el recálculo redundante.
      final subtotal = subtotalItem(
          cantidad: cantidad, precioUnitario: _precioUnitario, esNumerado: _esNumerado, pesoPromedio: _pesoPromedio);
      final totalDescuento = subtotal * (porcentajeDescuento / 100);
      final total = subtotal - totalDescuento;

      _productosBloc.updatePorduct(producto);

      var stockReal = producto.stock - producto.stockVentas;
      if (_esNumerado) {
        stockReal = producto.pieces - producto.piezasVentas;
      }
      setState(() => _stockDisponible = stockReal);
      final ventaId = widget.actualVenta == null ? -1 : widget.actualVenta!.id;

      final porcIva = _porcentajeIVA; // Usamos el IVA del estado
      final totalIva = total * porcIva / 100;
      final porcIla = producto.porcila;
      final totalIla = total * porcIla / 100;

      var piezas = 0;
      if (_esNumerado) {
        piezas = cantidad.toInt();
        cantidad = cantidad * _pesoPromedio;
      }

      final detalle = VentaDetalleModel(
          id: widget.actualVentaDetalle == null
              ? -1
              : widget.actualVentaDetalle!.id,
          ventaId: ventaId,
          idProducto: producto.articulo,
          nombreProducto: producto.descripcion,
          cantidad: cantidad,
          // MODIFICADO: Se guarda el precio que el usuario realmente seleccionó.
          precioUnitario: _precioUnitario,
          porcentajeDescuento: porcentajeDescuento,
          porcentajeIva: _porcentajeIVA,
          porcentajeIla: _porcentajeILA,
          totalDescuento: totalDescuento,
          totalIva: totalIva,
          totalIla: totalIla,
          totalLinea: total,
          unidad: unidad,
          piezas: piezas,
          piezasDetalle: [],
          uuidMovil: _uuidMovil);
      String json = ventaDetalleModelToJson(detalle);
      developer.log("Enviando a grabar detalle venta $json");
      final venta = widget.actualVenta;
      // Venta armada en el teléfono: el producto se guarda ahí, sin server.
      final VentaModel ventaModel = venta != null && venta.esLocal
          ? await VentasLocalesRepositorio.instancia.guardarDetalle(venta.uuidLocal!, detalle)
          : await VentaProvider.ventaProvider.saveItemVenta(detalle);
      if (!mounted) return;
      AppNavigator.pop(ventaModel);
    } catch (e, s) {
      developer.log('No se pudo grabar el producto', error: e, stackTrace: s);
      if (!mounted) return;
      // Antes, salvo un rechazo del server, mostraba el stack trace.
      showAlertDialog(context,
          mensajeParaVendedor(e, accion: 'grabar el producto'), Icons.error);
    }
  }

  void _mostrarError(String mensaje) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje), backgroundColor: Colors.red),
    );
  }
}