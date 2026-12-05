import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../log/db_log_provider.dart';
import '../share/prefs_usuario.dart';
import 'agenda_jornada.dart';
import 'agenda_provider.dart';
import 'almacen_jornada.dart';
import 'cola_eventos_jornada.dart';

/// Hay sesión para la jornada. El cierre de sesión de Configuración solo
/// vacía el access_token (y eso persiste); la sesión expirada borra todas las
/// credenciales. El servicio en segundo plano lo evalúa tras releer las
/// preferencias en cada tick.
bool haySesionJornada(PreferenciasUsuario prefs) =>
    prefs.access_token.isNotEmpty &&
    prefs.refreshToken.isNotEmpty &&
    prefs.vendedor.isNotEmpty;

/// Decide si la app está habilitada o bloqueada según la agenda de jornada y
/// registra INICIO / ULTIMA_ACTIVIDAD. Ninguno de sus métodos públicos lanza:
/// los llama un timer o la UI y un fallo de BD o de datos no debe tumbarlos.
class ControlJornada extends ChangeNotifier {
  static final ControlJornada instancia = ControlJornada(
    almacen: AlmacenJornadaSqlite.instancia,
    provider: AgendaProvider(),
    cola: ColaEventosJornada.instancia,
    haySesion: () => haySesionJornada(PreferenciasUsuario()),
    ultimaPosicion: () => Geolocator.getLastKnownPosition(),
  );

  static const _intervaloEvaluacion = Duration(seconds: 30);
  static const _tipoUltimaActividad = 'ULTIMA_ACTIVIDAD';
  static const _tipoInicio = 'INICIO';

  final AlmacenJornada _almacen;
  final AgendaProvider _provider;
  final ColaEventosJornada _cola;
  final bool Function() _haySesion;
  final DateTime Function() _reloj;
  final Future<Position?> Function()? _ultimaPosicion;
  final void Function(String metodo, Object error)? _registrarError;

  /// La Task 6 conecta aquí los avisos; se llama al guardar una agenda nueva.
  Future<void> Function(AgendaJornada agenda)? reprogramarAvisos;

  /// Se llama cuando el usuario se queda sin agenda (404): los avisos ya
  /// programados no deben dispararse.
  Future<void> Function()? cancelarAvisos;

  AgendaJornada? _agenda;
  bool _bloqueado = false;
  Timer? _timer;
  bool _eliminado = false;
  int _generacion = 0;

  String? _fechaInicioRegistrado;
  Future<void>? _inicioEnCurso;
  DateTime? _ultimaEscritura;

  ControlJornada({
    required AlmacenJornada almacen,
    required AgendaProvider provider,
    required ColaEventosJornada cola,
    required bool Function() haySesion,
    DateTime Function()? reloj,
    Future<Position?> Function()? ultimaPosicion,
    this.reprogramarAvisos,
    this.cancelarAvisos,
    void Function(String metodo, Object error)? registrarError,
  })  : _almacen = almacen,
        _provider = provider,
        _cola = cola,
        _haySesion = haySesion,
        _reloj = reloj ?? DateTime.now,
        _ultimaPosicion = ultimaPosicion,
        _registrarError = registrarError;

  bool get bloqueado => _bloqueado;

  DiaAgenda? get hoy {
    try {
      return _agenda?.diaDe(_reloj());
    } catch (_) {
      return null;
    }
  }

  DateTime? get proximaEntrada {
    try {
      return _agenda?.proximaEntrada(_reloj());
    } catch (_) {
      return null;
    }
  }

  static String _clave(DateTime f) => claveFechaAgenda(f);

  void _error(String metodo, Object e) {
    try {
      final registrar = _registrarError;
      if (registrar != null) {
        registrar(metodo, e);
      } else {
        DBLogProvider.db
            .nuevoLog(creaLogError('ControlJornada', metodo, e.toString()))
            .catchError((Object _) => 0);
      }
    } catch (_) {}
  }

  Future<void> iniciar() async {
    final generacion = _generacion;
    try {
      _agenda = await _almacen.leerAgenda();
    } catch (e) {
      _error('iniciar', e);
    }
    // Si se detuvo o eliminó mientras se leía la agenda, no se arranca nada.
    if (_eliminado || generacion != _generacion) return;
    evaluar();
    _timer?.cancel();
    _timer = Timer.periodic(_intervaloEvaluacion, (_) => evaluar());
  }

  void detener() {
    _generacion++;
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _eliminado = true;
    detener();
    super.dispose();
  }

  /// Relee la agenda del almacén (otro isolate pudo guardar una nueva),
  /// reprograma los avisos y evalúa.
  Future<void> recargarAgenda() async {
    try {
      final agenda = await _almacen.leerAgenda();
      _agenda = agenda;
      if (agenda != null) {
        await _reprogramar(agenda);
      } else {
        // El servicio borró la agenda (404): las marcas también se borraron.
        _limpiarCaches();
        await _cancelarAvisos();
      }
    } catch (e) {
      _error('recargarAgenda', e);
    }
    evaluar();
  }

  Future<void> _reprogramar(AgendaJornada agenda) async {
    try {
      await reprogramarAvisos?.call(agenda);
    } catch (e) {
      _error('reprogramarAvisos', e);
    }
  }

  Future<void> _cancelarAvisos() async {
    try {
      await cancelarAvisos?.call();
    } catch (e) {
      _error('cancelarAvisos', e);
    }
  }

  Future<void> renovarAgenda() async {
    try {
      final nueva = await _provider.descargar();
      if (nueva != null) {
        await _almacen.guardarAgenda(nueva, _reloj());
        _agenda = nueva;
        await _reprogramar(nueva);
      } else {
        _limpiarCaches();
        // Antes de tocar la BD: un fallo al borrar no deja avisos vivos.
        await _cancelarAvisos();
        await _almacen.borrarAgendaYMarcas();
      }
    } catch (e) {
      _error('renovarAgenda', e);
    }
    evaluar();
  }

  void _limpiarCaches() {
    _agenda = null;
    _fechaInicioRegistrado = null;
    _ultimaEscritura = null;
  }

  /// Cierre de sesión: olvida la agenda y las cachés en memoria del usuario
  /// anterior (la BD la vacía quien cierra la sesión) y queda desbloqueado.
  Future<void> reiniciarSesion() async {
    _limpiarCaches();
    evaluar();
  }

  void evaluar() {
    if (_eliminado) return;
    var nuevo = false;
    try {
      final agenda = _agenda;
      final ahora = _reloj();
      nuevo = _haySesion() &&
          agenda != null &&
          agenda.cubre(ahora) &&
          !agenda.dentroDeHorario(ahora);
    } catch (e) {
      // Dato corrupto: ante la duda, no se bloquea.
      _error('evaluar', e);
      nuevo = false;
    }
    if (nuevo == _bloqueado) return;
    _bloqueado = nuevo;
    if (nuevo) unawaited(_encolarUltimaActividad());
    notifyListeners();
  }

  Future<void> _encolarUltimaActividad() async {
    try {
      final valor =
          await _almacen.valorMarca(_clave(_reloj()), _tipoUltimaActividad);
      if (valor == null) return;
      await _cola.encolar(EventoJornada(
        tipo: TipoEventoJornada.ULTIMA_ACTIVIDAD,
        fechaHora: DateTime.parse(valor),
      ));
      await _cola.enviarPendientes();
    } catch (e) {
      _error('encolarUltimaActividad', e);
    }
  }

  Future<void> alPasarASegundoPlano() async {
    if (!_haySesion()) return;
    await _encolarUltimaActividad();
  }

  Future<void> alInteractuar() async {
    try {
      if (!_haySesion()) return;
      final agenda = _agenda;
      final ahora = _reloj();
      if (agenda == null || !agenda.dentroDeHorario(ahora)) return;
      final fecha = _clave(ahora);
      if (_fechaInicioRegistrado != fecha) {
        await (_inicioEnCurso ??=
            _registrarInicio(fecha, ahora).whenComplete(() {
          _inicioEnCurso = null;
        }));
      }
      final ultima = _ultimaEscritura;
      if (ultima != null &&
          _clave(ultima) == fecha &&
          ahora.difference(ultima).inMinutes < 1 &&
          !ahora.isBefore(ultima)) {
        return;
      }
      _ultimaEscritura = ahora;
      await _almacen.marcar(fecha, _tipoUltimaActividad,
          valor: ahora.toIso8601String());
    } catch (e) {
      _error('alInteractuar', e);
    }
  }

  Future<void> _registrarInicio(String fecha, DateTime ahora) async {
    if (await _almacen.tieneMarca(fecha, _tipoInicio)) {
      _fechaInicioRegistrado = fecha;
      return;
    }
    Position? pos;
    try {
      pos = await _ultimaPosicion?.call().timeout(const Duration(seconds: 2));
    } catch (_) {
      pos = null;
    }
    await _cola.encolar(EventoJornada(
      tipo: TipoEventoJornada.INICIO,
      fechaHora: ahora,
      latitud: pos?.latitude,
      longitud: pos?.longitude,
    ));
    await _almacen.marcar(fecha, _tipoInicio);
    _fechaInicioRegistrado = fecha;
  }
}
