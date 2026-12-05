import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'registro_posicion_cliente.dart';

/// Botón de la tarjeta del cliente para registrar su ubicación con el GPS del
/// teléfono. Pinta el ícono según [registradaEn] y avisa con [alRegistrar]
/// cuando la marca local cambió, para que la pantalla la vuelva a leer.
class BotonUbicacionCliente extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final tiene = registradaEn != null;
    return IconButton(
      icon: Icon(
        tiene ? Icons.location_on : Icons.add_location_alt_outlined,
        color: tiene ? Theme.of(context).colorScheme.primary : Colors.grey.shade700,
      ),
      tooltip: 'Registrar ubicación',
      onPressed: () => _alTocar(context),
    );
  }

  Future<void> _alTocar(BuildContext context) async {
    final anterior = registradaEn;
    if (anterior != null && !await _confirmaReemplazo(context, anterior)) return;
    if (!context.mounted) return;
    await _registrar(ScaffoldMessenger.of(context));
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
        duration: Duration(seconds: 30),
      ));
    final intento = await registro.registrar(rut, codigo);
    mensajes.hideCurrentSnackBar();
    final r = intento.resultado;
    if (r == ResultadoRegistro.enviado || r == ResultadoRegistro.encolado) alRegistrar();
    final precision = intento.precision;
    final reintentar = r == ResultadoRegistro.precisionInsuficiente;
    mensajes.showSnackBar(SnackBar(
      content: Text(_mensaje(r, precision)),
      action: reintentar
          ? SnackBarAction(label: 'Reintentar', onPressed: () => _registrar(mensajes))
          : null,
    ));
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
    }
  }
}
