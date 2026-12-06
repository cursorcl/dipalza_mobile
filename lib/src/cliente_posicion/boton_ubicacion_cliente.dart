import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../log/db_log_provider.dart';
import '../log/log_util.dart';
import 'registro_posicion_cliente.dart';

/// Botón de la tarjeta del cliente para registrar su ubicación con el GPS del
/// teléfono. Pinta el ícono según [registradaEn] y avisa con [alRegistrar]
/// cuando la marca local cambió, para que la pantalla la vuelva a leer.
class BotonUbicacionCliente extends StatefulWidget {
  final String rut;
  final String codigo;
  final DateTime? registradaEn;
  final RegistroPosicionCliente registro;
  final VoidCallback alRegistrar;

  const BotonUbicacionCliente({
    Key? key,
    required this.rut,
    required this.codigo,
    required this.registradaEn,
    required this.registro,
    required this.alRegistrar,
  }) : super(key: key);

  @override
  State<BotonUbicacionCliente> createState() => _BotonUbicacionClienteState();
}

class _BotonUbicacionClienteState extends State<BotonUbicacionCliente> {
  // Evita que dos toques seguidos lancen dos lecturas de GPS en paralelo.
  bool _ocupado = false;

  @override
  Widget build(BuildContext context) {
    final tiene = widget.registradaEn != null;
    return IconButton(
      icon: Icon(
        tiene ? Icons.location_on : Icons.add_location_alt_outlined,
        color: tiene ? Theme.of(context).colorScheme.primary : Colors.grey.shade700,
      ),
      tooltip: 'Registrar ubicación',
      onPressed: _ocupado ? null : () => _alTocar(context),
    );
  }

  Future<void> _alTocar(BuildContext context) async {
    if (_ocupado) return;
    _fijarOcupado(true);
    try {
      final anterior = widget.registradaEn;
      if (anterior != null && !await _confirmaReemplazo(context, anterior)) return;
      if (!context.mounted) return;
      await _registrar(ScaffoldMessenger.of(context));
    } finally {
      _fijarOcupado(false);
    }
  }

  /// "Reintentar" del snackbar pasa por el mismo candado que el ícono.
  Future<void> _reintentar(ScaffoldMessengerState mensajes) async {
    if (_ocupado) return;
    _fijarOcupado(true);
    try {
      await _registrar(mensajes);
    } finally {
      _fijarOcupado(false);
    }
  }

  void _fijarOcupado(bool valor) {
    if (!mounted) return;
    setState(() => _ocupado = valor);
  }

  Future<bool> _confirmaReemplazo(BuildContext context, DateTime anterior) async {
    final fecha = DateFormat('dd-MM-yyyy HH:mm').format(anterior);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubicación del cliente'),
        content: Text('Este cliente ya tiene ubicación registrada el $fecha. ¿Reemplazarla?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reemplazar')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _registrar(ScaffoldMessengerState mensajes) async {
    mensajes
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Obteniendo ubicación…'),
        // Más que el peor caso (20 s de GPS + PUT + refresh); se oculta
        // explícitamente al terminar.
        duration: Duration(minutes: 2),
      ));
    final IntentoRegistro intento;
    try {
      intento = await widget.registro.registrar(widget.rut, widget.codigo);
    } catch (e) {
      mensajes.hideCurrentSnackBar();
      _registrarError(e);
      mensajes.showSnackBar(
          SnackBar(content: Text(_mensaje(ResultadoRegistro.sinRespuestaGps, null))));
      return;
    }
    mensajes.hideCurrentSnackBar();
    final r = intento.resultado;
    // Rechazado también: la marca local se quitó y la pantalla debe releerla.
    if (r == ResultadoRegistro.enviado ||
        r == ResultadoRegistro.encolado ||
        r == ResultadoRegistro.rechazado) {
      widget.alRegistrar();
    }
    final precision = intento.precision;
    final reintentar = r == ResultadoRegistro.precisionInsuficiente;
    mensajes.showSnackBar(SnackBar(
      content: Text(_mensaje(r, precision)),
      action: reintentar
          ? SnackBarAction(label: 'Reintentar', onPressed: () => _reintentar(mensajes))
          : null,
    ));
  }

  /// El log local nunca debe romper el flujo: si falla, se ignora.
  void _registrarError(Object error) {
    try {
      DBLogProvider.db
          .nuevoLog(creaLogError('BotonUbicacionCliente', '_registrar', error.toString()))
          .catchError((_) => 0);
    } catch (_) {}
  }

  static String _mensaje(ResultadoRegistro r, double? precision) {
    switch (r) {
      case ResultadoRegistro.enviado:
        return 'Ubicación registrada';
      case ResultadoRegistro.encolado:
        return 'Ubicación guardada; se enviará cuando haya conexión';
      case ResultadoRegistro.precisionInsuficiente:
        return 'La ubicación no es precisa (±${precision?.round() ?? '?'} m). '
            'Acércate a un lugar abierto e inténtalo de nuevo.';
      case ResultadoRegistro.sinGps:
        return 'Activa la ubicación del teléfono para registrar al cliente.';
      case ResultadoRegistro.sinRespuestaGps:
        return 'No se pudo obtener la ubicación. Inténtalo de nuevo.';
      case ResultadoRegistro.rechazado:
        return 'El servidor no aceptó la ubicación de este cliente.';
    }
  }
}
