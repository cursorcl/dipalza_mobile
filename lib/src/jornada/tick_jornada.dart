import 'agenda_jornada.dart';
import 'agenda_provider.dart';
import 'almacen_jornada.dart';
import 'cola_eventos_jornada.dart';

/// Mensaje del servicio en segundo plano a la UI: la agenda guardada cambió.
const String kMensajeAgendaJornadaActualizada = 'agendaJornadaActualizada';

/// Trabajo de jornada que corre dentro del tick de 30 s del servicio en
/// segundo plano (otro isolate): renueva la agenda, registra el TERMINO,
/// envía la cola de eventos y decide si corresponde pedir posición GPS.
///
/// Se crea una sola vez en `onStart` para conservar en memoria el momento del
/// último intento de descarga.
class TickJornada {
  static const _intervaloDescarga = Duration(minutes: 60);
  static const _reintentoTrasError = Duration(minutes: 5);

  final AlmacenJornada _almacen;
  final AgendaProvider _provider;
  final ColaEventosJornada _cola;
  final bool Function() _haySesion;
  final DateTime Function() _reloj;
  final void Function()? _alGuardarAgenda;

  /// Momento a partir del cual toca volver a descargar, según el último
  /// intento hecho por este isolate. Evita reintentar en cada tick si la
  /// descarga falla o si el usuario no tiene agenda (404).
  DateTime? _proximaDescarga;

  TickJornada({
    required AlmacenJornada almacen,
    required AgendaProvider provider,
    required ColaEventosJornada cola,
    required bool Function() haySesion,
    DateTime Function()? reloj,
    void Function()? alGuardarAgenda,
  })  : _almacen = almacen,
        _provider = provider,
        _cola = cola,
        _haySesion = haySesion,
        _reloj = reloj ?? DateTime.now,
        _alGuardarAgenda = alGuardarAgenda;

  /// Devuelve si se debe pedir posición GPS en este tick.
  Future<bool> alTick() async {
    AgendaJornada? agenda;
    try {
      await _renovarAgenda();
      agenda = await _almacen.leerAgenda();
      if (agenda != null) await _registrarTermino(agenda);
    } catch (_) {
      // Un fallo del almacén no debe impedir el envío ni el GPS.
    }
    await _cola.enviarPendientes();

    if (agenda == null || !_haySesion()) return true;
    final ahora = _reloj();
    return !(agenda.cubre(ahora) && !agenda.dentroDeHorario(ahora));
  }

  Future<void> _renovarAgenda() async {
    if (!_haySesion()) return;
    final ahora = _reloj();
    final proxima = _proximaDescarga;
    if (proxima != null) {
      if (ahora.isBefore(proxima)) return;
    } else {
      final descargadaEn = await _almacen.agendaDescargadaEn();
      final agendaVigente = descargadaEn != null &&
          ahora.difference(descargadaEn) < _intervaloDescarga &&
          await _almacen.leerAgenda() != null;
      if (agendaVigente) return;
    }

    try {
      final nueva = await _provider.descargar();
      _proximaDescarga = ahora.add(_intervaloDescarga);
      if (nueva == null) {
        await _almacen.borrarAgendaYMarcas();
      } else {
        await _almacen.guardarAgenda(nueva, ahora);
      }
      _alGuardarAgenda?.call();
    } catch (_) {
      // Se conserva la agenda anterior.
      _proximaDescarga = ahora.add(_reintentoTrasError);
    }
  }

  Future<void> _registrarTermino(AgendaJornada agenda) async {
    final ahora = _reloj();
    final salida = agenda.diaDe(ahora)?.fin();
    if (salida == null || ahora.isBefore(salida)) return;
    final fecha = claveFechaAgenda(ahora);
    if (!await _almacen.tieneMarca(fecha, 'INICIO') ||
        await _almacen.tieneMarca(fecha, 'TERMINO')) {
      return;
    }
    await _cola.encolar(
        EventoJornada(tipo: TipoEventoJornada.TERMINO, fechaHora: salida));
    await _almacen.marcar(fecha, 'TERMINO');
  }
}
