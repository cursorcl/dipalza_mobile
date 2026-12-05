import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../share/app_routes.dart';
import 'agenda_jornada.dart';
import 'control_jornada.dart';

/// Pantalla que cubre toda la navegación cuando la app está fuera del horario
/// de trabajo. No lleva `Scaffold` propio: va sobre el `Navigator` dentro del
/// `builder` del `MaterialApp`.
class PantallaBloqueo extends StatelessWidget {
  final DiaAgenda? hoy;
  final DateTime? proximaEntrada;
  final String? nombreVendedor;

  const PantallaBloqueo({
    super.key,
    this.hoy,
    this.proximaEntrada,
    this.nombreVendedor,
  });

  String get _textoHoy {
    final inicio = hoy?.inicio();
    final fin = hoy?.fin();
    if (inicio == null || fin == null) return 'Hoy no tienes jornada';
    return 'Hoy: ${formatearHoraAgenda(inicio)} a ${formatearHoraAgenda(fin)}';
  }

  String get _textoProxima {
    final proxima = proximaEntrada;
    if (proxima == null) return 'Sin jornada en los próximos 7 días';
    return 'Tu próxima jornada: ${formatearFechaAgenda(proxima)} '
        'a las ${formatearHoraAgenda(proxima)}';
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final nombre = nombreVendedor;
    return Material(
      color: tema.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_clock, size: 80, color: tema.colorScheme.primary),
                const SizedBox(height: 24),
                Text(
                  'Fuera de tu horario de trabajo',
                  textAlign: TextAlign.center,
                  style: tema.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                if (nombre != null && nombre.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(nombre,
                      textAlign: TextAlign.center,
                      style: tema.textTheme.titleMedium),
                ],
                const SizedBox(height: 24),
                Text(_textoHoy,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(_textoProxima,
                    textAlign: TextAlign.center,
                    style: tema.textTheme.bodyLarge),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recuerda el nombre de la ruta que está arriba del `Navigator`, para no
/// bloquear pantallas que deben seguir usables con sesión (cambio de clave
/// obligatorio).
class RutaActualObserver extends NavigatorObserver {
  final ValueNotifier<String?> ruta = ValueNotifier<String?>(null);

  // Los callbacks del observer pueden ocurrir durante un build: se difiere.
  void _fijar(Route<dynamic>? route) {
    final nombre = route?.settings.name;
    scheduleMicrotask(() => ruta.value = nombre);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _fijar(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _fijar(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _fijar(newRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _fijar(previousRoute);
}

/// Envuelve el `Navigator` del `MaterialApp`: reporta cada toque a
/// [ControlJornada] y, si está bloqueado, superpone [PantallaBloqueo] dejando
/// el `Navigator` montado debajo (una venta a medio hacer sigue ahí).
class CapaJornada extends StatelessWidget {
  final ControlJornada control;
  final Widget child;
  final ValueListenable<String?>? ruta;
  final String? Function()? nombreVendedor;

  const CapaJornada({
    super.key,
    required this.control,
    required this.child,
    this.ruta,
    this.nombreVendedor,
  });

  static const _rutasExentas = {AppRoutes.cambiarClaveObligatorio};

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => unawaited(control.alInteractuar()),
      child: AnimatedBuilder(
        animation: Listenable.merge([control, if (ruta != null) ruta!]),
        child: child,
        builder: (context, navegador) {
          final bloquear =
              control.bloqueado && !_rutasExentas.contains(ruta?.value);
          return Stack(
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  excluding: bloquear,
                  child: AbsorbPointer(absorbing: bloquear, child: navegador),
                ),
              ),
              if (bloquear) ...[
                const Positioned.fill(
                    child: ModalBarrier(dismissible: false)),
                Positioned.fill(
                  child: PantallaBloqueo(
                    hoy: control.hoy,
                    proximaEntrada: control.proximaEntrada,
                    nombreVendedor: nombreVendedor?.call(),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
