import 'dart:async';

import 'package:dipalza_movil/src/model/venta_model.dart';
import 'package:dipalza_movil/src/provider/venta_provider.dart';
import 'package:dipalza_movil/src/share/app.navigator.dart';
import 'package:dipalza_movil/src/share/estado.venta.dart';
import 'package:dipalza_movil/src/utils/filtro_ventas.dart';
import 'package:dipalza_movil/src/utils/presentacion_venta.dart';
import 'package:dipalza_movil/src/utils/utils.dart';
import 'package:dipalza_movil/src/widget/error_carga.widget.dart';
import 'package:dipalza_movil/src/widget/recarga_al_volver_conexion.dart';
import 'package:dipalza_movil/src/ventas_locales/venta_local.dart';
import 'package:dipalza_movil/src/ventas_locales/ventas_locales_repositorio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../../share/app_routes.dart';
import '../../share/app_scaffold_key.dart';
import '../../widget/connectivity_banner.widget.dart';
import '../../widget/fondo.widget.dart';
import '../../widget/lista.widgets.dart';

class ListadeDeVentasPage extends StatefulWidget {
  /// Ventas armadas en el teléfono y ventas del server; por defecto, las de
  /// la app. Se inyectan en los tests.
  final VentasLocalesRepositorio? repositorioLocal;
  final Future<List<VentaModel>> Function()? obtenerVentas;

  const ListadeDeVentasPage({Key? key, this.repositorioLocal, this.obtenerVentas})
      : super(key: key);

  @override
  _ListadoDeVentasPageState createState() => _ListadoDeVentasPageState();
}

class _ListadoDeVentasPageState extends State<ListadeDeVentasPage>
    with RecargaAlVolverConexion {
  /// Volvió la señal: recarga por si la lista quedó con el error de sin conexión.
  @override
  void alVolverConexion() => _cargarVentas();

  late Future<List<VentaModel>> _listaVentasFuture;

  /// Ventas nuevas que todavía están solo en el teléfono (en curso o
  /// pendientes de envío). Se muestran primero, haya o no señal.
  List<VentaLocal> _locales = [];
  StreamSubscription<void>? _subLocales;

  VentasLocalesRepositorio get _repoLocal =>
      widget.repositorioLocal ?? VentasLocalesRepositorio.instancia;

  Future<List<VentaModel>> _delServer() =>
      (widget.obtenerVentas ?? VentaProvider.ventaProvider.obtenerListaVentas)();

  Future<void> _cargarLocales() async {
    final locales = await _repoLocal.listar();
    if (!mounted) return;
    setState(() => _locales = locales);
  }
  int cantidadVentas = 0;
  final TextEditingController _buscarController = TextEditingController();
  bool _verBuscar = false;

  @override
  void initState() {
    super.initState();
    _cargarVentas();
    _cargarLocales();
    _subLocales = _repoLocal.cambios.listen((_) => _cargarLocales());
  }

  @override
  void dispose() {
    _subLocales?.cancel();
    _buscarController.dispose();
    super.dispose();
  }

  void _cerrarBuscador() {
    _buscarController.clear();
    setState(() => _verBuscar = false);
  }

  void _cargarVentas() {
    setState(() {
      _listaVentasFuture = _delServer();
    });
  }

  /// Deslizar hacia abajo: se espera la respuesta antes de reemplazar el
  /// future, así la lista actual sigue a la vista mientras gira el indicador
  /// (con _cargarVentas() el FutureBuilder la cambiaría por el spinner
  /// central y el RefreshIndicator desaparecería a mitad del gesto).
  Future<void> _refrescarVentas() async {
    Future<List<VentaModel>> resultado;
    try {
      resultado = Future.value(await _delServer());
    } catch (e) {
      // Sin señal: se muestra el error con "Reintentar" en vez de dejar
      // la excepción sin manejar.
      resultado = Future.error(e);
    }
    if (!mounted) return;
    setState(() {
      _listaVentasFuture = resultado;
    });
  }

  Future<void> _abrirNuevaVenta() async {
    await AppNavigator.pushNamed(AppRoutes.nuevaVenta);
    _cargarVentas();
  }

  void _verDetalle(VentaModel venta) {
    AppNavigator.pushNamed(AppRoutes.ventaDetalle,
        arguments: {'ventaModel': venta, 'esEdicion': false});
  }

  void _modificarVenta(VentaModel venta) {
    AppNavigator.pushNamed(
      AppRoutes.modificarVenta,
      arguments: {'ventaEnEdicion': venta},
    ).then((_) {
      if (!mounted) return;
      _cargarVentas();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.menu, color: Colors.white),
          onPressed: () {
            AppScaffoldKey.homeKey.currentState?.openDrawer();
          },
        ),
        centerTitle: true,
        backgroundColor: colorRojoBase(),
        title: const Text(
          'Ventas',
          style: TextStyle(color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search, color: Colors.white),
            tooltip: 'Buscar venta',
            onPressed: () => setState(() => _verBuscar = true),
          ),
          BotonBarra(
            icono: Icons.add,
            texto: 'Nueva Venta',
            onPressed: _abrirNuevaVenta,
          ),
        ],
      ),
      body: _creaListaVentas(context),
    );
  }

  Widget _creaListaVentas(BuildContext context) {
    return FutureBuilder(
      future: _listaVentasFuture,
      builder:
          (BuildContext context, AsyncSnapshot<List<VentaModel>> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        } else if (snapshot.hasError) {
          final error = ErrorCarga(
              error: snapshot.error!,
              accion: 'cargar las ventas',
              onReintentar: _cargarVentas);
          if (_locales.isEmpty) return error;
          // Sin señal se ven igual las ventas del teléfono, y debajo el aviso.
          return Column(children: [
            const ConnectivityBanner(),
            Expanded(
              child: ListView(children: [
                ..._locales.map((l) => _widgetItemOfVenta(l.venta)),
                error,
              ]),
            ),
          ]);
        } else if (snapshot.hasData) {
          final ventasCompletas = [..._locales.map((l) => l.venta), ...snapshot.data!];
          final nuevaCant = ventasCompletas.length;
          // Solo si cambió, actualiza el estado del padre post-frame
          if (nuevaCant != cantidadVentas) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() => cantidadVentas = nuevaCant);
            });
          }
          return Stack(children: <Widget>[
            const Positioned.fill(
              child: FondoWidget(),
            ),
            Positioned.fill(
                child: Column(
                  children: <Widget>[
                    const ConnectivityBanner(),
                    if (_verBuscar) _widgetInputBuscar(),
                    ..._widgetCuerpoLista(ventasCompletas),
                  ],
                ))
          ]);
        } else {
          return const Center(child: Text("Sin información disponible"));
        }
      },
    );
  }

  /// Resumen fijo + lista con deslizar para refrescar. Siempre scrollea
  /// (AlwaysScrollableScrollPhysics) para que el gesto funcione aunque haya
  /// pocas ventas o ninguna.
  List<Widget> _widgetCuerpoLista(List<VentaModel> ventas) {
    final filtradas = filtrarVentas(ventas, _buscarController.text);
    final Widget lista;
    if (ventas.isEmpty) {
      lista = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [_widgetSinVentas()],
      );
    } else if (filtradas.isEmpty) {
      lista = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [_widgetSinResultados()],
      );
    } else {
      lista = ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 16),
        itemCount: filtradas.length,
        itemBuilder: (context, i) => _widgetItemOfVenta(filtradas[i]),
      );
    }
    return [
      if (ventas.isNotEmpty) _widgetResumen(ventas.length, filtradas),
      Expanded(
        child: RefreshIndicator(onRefresh: _refrescarVentas, child: lista),
      ),
    ];
  }

  /// "20 ventas · Total $2.123.456"; con búsqueda activa, "3 de 20 ventas"
  /// y el total de las que se ven.
  Widget _widgetResumen(int cantidadTotal, List<VentaModel> filtradas) {
    final cantidad = filtradas.length == cantidadTotal
        ? '$cantidadTotal ${cantidadTotal == 1 ? 'venta' : 'ventas'}'
        : '${filtradas.length} de $cantidadTotal ventas';
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Text(cantidad,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Colors.grey.shade800)),
          const Spacer(),
          Text('Total ',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700)),
          Text(getValorModena(totalDeVentas(filtradas), 0),
              style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  Widget _widgetInputBuscar() {
    return Container(
      color: colorRojoBase(),
      padding: const EdgeInsets.all(8.0),
      child: Card(
        child: ListTile(
          leading: const Icon(Icons.search),
          title: TextField(
            controller: _buscarController,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
                hintText: 'Buscar por nombre o RUT',
                border: InputBorder.none),
            onChanged: (_) => setState(() {}),
          ),
          trailing: IconButton(
            icon: const Icon(Icons.cancel),
            tooltip: 'Cerrar búsqueda',
            onPressed: _cerrarBuscador,
          ),
        ),
      ),
    );
  }

  Widget _widgetSinResultados() {
    return EstadoVacioLista(
      icono: Icons.search_off,
      titulo: 'No hay ventas que coincidan con "${_buscarController.text.trim()}"',
      textoAccion: 'Limpiar búsqueda',
      accionPrincipal: false,
      onAccion: () => setState(() => _buscarController.clear()),
    );
  }

  Widget _widgetSinVentas() {
    return EstadoVacioLista(
      icono: Icons.receipt_long_outlined,
      titulo: 'Aún no hay ventas',
      mensaje: 'Las ventas que ingreses aparecerán aquí.',
      textoAccion: 'Nueva venta',
      onAccion: _abrirNuevaVenta,
    );
  }

  Widget _widgetItemOfVenta(VentaModel itemVenta) {
    // Facturada (CLOSED): el server la rechaza por estado (no se puede
    // modificar ni borrar), así que acá ni se ofrecen esas acciones --
    // antes se mostraban igual y el usuario recién se enteraba al chocar
    // con el error del server.
    final bool facturada = !itemVenta.esLocal && itemVenta.estadoVenta == EstadoVenta.CLOSED;

    return Slidable(
        key: ValueKey(itemVenta.uuidLocal ?? itemVenta.id),
        endActionPane: facturada
            ? null
            : ActionPane(
                motion: const StretchMotion(), // Animación
                children: [
                  SlidableAction(
                    onPressed: (context) {
                      itemVenta.esLocal
                          ? _eliminarLocal(context, itemVenta)
                          : _showDialogRemoveItemVenta(context, itemVenta);
                    },
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    icon: Icons.delete,
                    label: 'Eliminar',
                  ),
                  SlidableAction(
                    onPressed: (_) => itemVenta.esLocal
                        ? _modificarLocal(itemVenta)
                        : _modificarVenta(itemVenta),
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    icon: Icons.edit,
                    label: 'Modificar',
                  ),
                ],
              ),
        child: TarjetaLista(
          color: facturada ? Colors.green.shade50 : null,
          // Toda la tarjeta abre el detalle (antes solo la flecha).
          onTap: () => itemVenta.esLocal ? _abrirLocal(itemVenta) : _verDetalle(itemVenta),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AvatarIniciales(
                  iniciales: inicialesCliente(itemVenta.nombreCliente),
                  color: facturada ? Colors.green : Colors.red),
              const SizedBox(width: 12),
              Expanded(child: _widgetDatosVenta(itemVenta)),
              facturada
                  ? const SizedBox(width: anchoMenuAcciones)
                  : MenuAccionesLista(
                      tooltip: 'Acciones de la venta',
                      onModificar: () => itemVenta.esLocal
                          ? _modificarLocal(itemVenta)
                          : _modificarVenta(itemVenta),
                      onEliminar: () => itemVenta.esLocal
                          ? _eliminarLocal(context, itemVenta)
                          : _showDialogRemoveItemVenta(context, itemVenta),
                    ),
            ],
          ),
        ));
  }

  Widget _widgetDatosVenta(VentaModel venta) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(venta.nombreCliente,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Row(
          children: [
            Text(getFormatRut(venta.rutCliente),
                style: TextStyle(fontSize: 14, color: Colors.grey.shade700)),
            const Spacer(),
            // Alineada a la derecha, en la misma columna que el total.
            _widgetEstado(venta),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(venta.nombreCondicionVenta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: Colors.grey.shade700)),
            ),
            const SizedBox(width: 8),
            Text(getValorModena(venta.total, 0),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ],
        ),
      ],
    );
  }

  /// Cápsula de la venta con la hora en que quedó terminada: verde con
  /// candado si está facturada (el único estado que se marca), azul con
  /// reloj si no. Sin hora (venta nunca terminada) no se muestra nada.
  Widget _widgetEstado(VentaModel venta) {
    if (venta.esLocal) {
      final pendiente = venta.estadoLocal == EstadoVentaLocal.pendiente;
      return Capsula(
        texto: pendiente ? 'Pendiente de envío' : 'En curso',
        color: Colors.orange,
        icono: pendiente ? Icons.cloud_upload_outlined : Icons.edit_note,
      );
    }
    final texto = textoCapsulaVenta(venta);
    if (texto == null) return const SizedBox.shrink();
    final facturada = venta.estadoVenta == EstadoVenta.CLOSED;
    return Capsula(
      texto: texto,
      color: facturada ? Colors.green : Colors.blue,
      icono: facturada ? Icons.lock : Icons.schedule,
      semantica: !facturada
          ? 'Terminada a las $texto'
          : venta.fechaHoraLista == null
              ? 'Facturada'
              : 'Facturada, terminada a las $texto',
    );
  }

  /// Venta del teléfono: en curso se sigue editando; pendiente solo se mira
  /// (para cambiarla, "Modificar").
  void _abrirLocal(VentaModel venta) {
    AppNavigator.pushNamed(AppRoutes.ventaDetalle, arguments: {
      'ventaModel': venta,
      'esEdicion': venta.estadoLocal == EstadoVentaLocal.borrador,
    });
  }

  Future<void> _modificarLocal(VentaModel venta) async {
    try {
      final local = await _repoLocal.volverABorrador(venta.uuidLocal!);
      if (!mounted) return;
      AppNavigator.pushNamed(AppRoutes.ventaDetalle,
          arguments: {'ventaModel': local.venta, 'esEdicion': true});
    } on StateError {
      _avisarQueSeEstaEnviando();
    }
  }

  Future<void> _eliminarLocal(BuildContext context, VentaModel venta) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar Eliminación'),
        content: Text('¿Estás seguro de que deseas eliminar la venta de "${venta.nombreCliente}"? '
            'Todavía no se ha enviado; se borra del teléfono.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Eliminar', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await _repoLocal.eliminar(venta.uuidLocal!);
    } on StateError {
      _avisarQueSeEstaEnviando();
    }
  }

  void _avisarQueSeEstaEnviando() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('La venta se está enviando, intenta en un momento'),
    ));
  }

  Future<void> _showDialogRemoveItemVenta(BuildContext context, VentaModel venta) async {
    // Un segundo toque en "Eliminar" mientras se espera al server se ignora:
    // antes borraba dos veces y cerraba dos pantallas ("Bad state: No element").
    var eliminando = false;
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Confirmar Eliminación'),
          content: SingleChildScrollView(
            child: ListBody(
              children: <Widget>[
                Text(
                    '¿Estás seguro de que deseas eliminar la venta de "${venta.nombreCliente}"?'),
                const Text('Esta acción no se puede deshacer.'),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancelar'),
              onPressed: () {
                AppNavigator.pop();
              },
            ),
            TextButton(
              child:
              const Text('Eliminar', style: TextStyle(color: Colors.red)),
              onPressed: () async {
                if (eliminando) return;
                eliminando = true;
                // Se capturan antes del await: el context del diálogo puede
                // quedar desmontado mientras se espera la respuesta.
                final messenger = ScaffoldMessenger.of(context);
                final navigator = Navigator.of(context);
                final result =
                await VentaProvider.ventaProvider.removeVenta(venta.id);
                if (result == false) {
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        behavior: SnackBarBehavior.floating,
                        backgroundColor: Colors.red,
                        content: Row(
                          children: [
                            Icon(Icons.error, color: Colors.white),
                            SizedBox(width: 12),
                            Expanded(
                                child: Text(
                                    "No se ha podido eliminar la venta!!",
                                    style: TextStyle(color: Colors.white))),
                          ],
                        ),
                        duration: Duration(seconds: 2),
                      ),
                    );
                }

                // 2. Cierra el diálogo y refresca la lista
                if (navigator.canPop()) navigator.pop();
                if (!mounted) return;
                _cargarVentas();
              },
            ),
          ],
        );
      },
    );
  }
}
