import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../log/db_log_provider.dart';
import '../log/log_util.dart';
import 'agenda_jornada.dart';

/// Id del canal Android de los avisos de jornada.
const String kCanalJornadaId = 'dipalza_jornada_channel';
const String kCanalJornadaNombre = 'Jornada laboral';

const AndroidNotificationChannel kCanalJornada = AndroidNotificationChannel(
  kCanalJornadaId,
  kCanalJornadaNombre,
  description: 'Avisos de fin de jornada laboral',
  importance: Importance.high,
);

/// Costura sobre el plugin de notificaciones, para poder probar sin él.
abstract class ProgramadorNotificaciones {
  Future<void> cancelar(int id);
  Future<void> programar(
      int id, String titulo, String cuerpo, DateTime cuandoLocal);
}

class ProgramadorFlnp implements ProgramadorNotificaciones {
  final FlutterLocalNotificationsPlugin _plugin;

  ProgramadorFlnp([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  @override
  Future<void> cancelar(int id) => _plugin.cancel(id);

  @override
  Future<void> programar(
      int id, String titulo, String cuerpo, DateTime cuandoLocal) {
    return _plugin.zonedSchedule(
      id,
      titulo,
      cuerpo,
      tz.TZDateTime.from(cuandoLocal, tz.getLocation('America/Santiago')),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          kCanalJornadaId,
          kCanalJornadaNombre,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      // El bloqueo no depende de la notificación: no se exige alarma exacta.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }
}

/// Programa los avisos "termina en 1 hora" y "terminó" de cada día de la
/// agenda. Ningún método lanza: un fallo del plugin solo se registra.
class AvisosJornada {
  static final AvisosJornada instancia = AvisosJornada(ProgramadorFlnp());

  static const int _idBase = 7000;
  static const int _cantidadIds = 16; // 8 días x 2 avisos

  final ProgramadorNotificaciones _programador;
  final DateTime Function() _reloj;
  final void Function(String metodo, Object error) _registrarError;

  AvisosJornada(
    this._programador, {
    DateTime Function()? reloj,
    void Function(String metodo, Object error)? registrarError,
  })  : _reloj = reloj ?? DateTime.now,
        _registrarError = registrarError ?? _registrarEnLog;

  static void _registrarEnLog(String metodo, Object error) {
    DBLogProvider.db
        .nuevoLog(creaLogError('AvisosJornada', metodo, error.toString()));
  }

  Future<void> reprogramar(AgendaJornada agenda) async {
    try {
      await _cancelarRango();
      final ahora = _reloj();
      for (var i = 0; i < agenda.dias.length; i++) {
        final fin = agenda.dias[i].fin();
        if (fin == null || !fin.isAfter(ahora)) continue;
        final unaHoraAntes = fin.subtract(const Duration(hours: 1));
        if (unaHoraAntes.isAfter(ahora)) {
          await _programador.programar(
            _idBase + i * 2,
            'Tu jornada termina en 1 hora',
            'Tu horario de hoy termina a las ${formatearHoraAgenda(fin)}.',
            unaHoraAntes,
          );
        }
        await _programador.programar(
          _idBase + 1 + i * 2,
          'Tu jornada terminó',
          'La app se bloqueó hasta tu próxima entrada.',
          fin,
        );
      }
    } catch (e) {
      _registrarError('reprogramar', e);
    }
  }

  Future<void> cancelarTodos() async {
    try {
      await _cancelarRango();
    } catch (e) {
      _registrarError('cancelarTodos', e);
    }
  }

  Future<void> _cancelarRango() async {
    for (var id = _idBase; id < _idBase + _cantidadIds; id++) {
      await _programador.cancelar(id);
    }
  }
}
