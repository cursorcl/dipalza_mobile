import 'package:flutter/material.dart';

import 'ventas_locales_repositorio.dart';

/// Antes de cerrar sesión: si hay ventas armadas en el teléfono que no se han
/// enviado, avisa y no deja cerrar (sin sesión no se pueden enviar).
/// Devuelve true si se puede cerrar sesión.
Future<bool> puedeCerrarSesion(BuildContext context, {VentasLocalesRepositorio? repositorio}) async {
  final locales = await (repositorio ?? VentasLocalesRepositorio.instancia).listar();
  if (locales.isEmpty) return true;
  if (!context.mounted) return false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Ventas sin enviar'),
      content: Text(mensajeVentasSinEnviar(locales.length)),
      actions: [
        FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Entendido')),
      ],
    ),
  );
  return false;
}

String mensajeVentasSinEnviar(int cantidad) => cantidad == 1
    ? 'Tienes 1 venta sin enviar. Termínala y conéctate para enviarla antes de cerrar sesión.'
    : 'Tienes $cantidad ventas sin enviar. Termínalas y conéctate para enviarlas antes de cerrar sesión.';
