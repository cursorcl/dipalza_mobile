import 'package:sqflite/sqflite.dart';

import '../log/db_log_provider.dart';
import '../services/api_client.dart';
import 'almacen_jornada.dart';

// ignore_for_file: constant_identifier_names
enum TipoEventoJornada { INICIO, TERMINO, ULTIMA_ACTIVIDAD }

/// `yyyy-MM-ddTHH:mm:ss±HH:MM` con la zona horaria del teléfono.
String fechaHoraConOffset(DateTime local) {
  String dos(int n) => n.toString().padLeft(2, '0');
  final off = local.timeZoneOffset;
  final a = off.abs();
  final signo = off.isNegative ? '-' : '+';
  return '${local.year.toString().padLeft(4, '0')}-${dos(local.month)}-${dos(local.day)}'
      'T${dos(local.hour)}:${dos(local.minute)}:${dos(local.second)}'
      '$signo${dos(a.inHours)}:${dos(a.inMinutes % 60)}';
}

class EventoJornada {
  int? id;
  final TipoEventoJornada tipo;
  final DateTime fechaHora;
  final double? latitud;
  final double? longitud;
  final int intentos;

  EventoJornada({
    this.id,
    required this.tipo,
    required this.fechaHora,
    this.latitud,
    this.longitud,
    this.intentos = 0,
  });

  Map<String, dynamic> toApi() => {
        'tipo': tipo.name,
        'fechaHora': fechaHoraConOffset(fechaHora),
        'latitud': latitud,
        'longitud': longitud,
        'sinSenal': intentos > 0,
      };
}

/// Cola persistente (tabla `eventos` de jornada.db) de eventos pendientes de
/// enviar al server. Un 2xx elimina el lote; cualquier otro resultado
/// incrementa `intentos` y corta el ciclo. Una fila corrupta (tipo o fecha
/// ilegibles) se borra y se registra, sin frenar a las demás.
class ColaEventosJornada {
  static const int tamanoLote = 50;
  static const int tope = 1000;

  /// Cola del proceso actual, enviando con el cliente HTTP de la app.
  static final ColaEventosJornada instancia = ColaEventosJornada(
    abrir: () => AlmacenJornadaSqlite.instancia.database,
    enviarLote: (lote) async {
      await ApiClient().dio.post('/api/jornada/eventos', data: lote);
    },
    registrarError: (metodo, error) {
      DBLogProvider.db
          .nuevoLog(
              creaLogError('ColaEventosJornada', metodo, error.toString()))
          .catchError((Object _) => 0);
    },
  );

  final Future<Database> Function() _abrir;
  final Future<void> Function(List<Map<String, dynamic>>) _enviarLote;
  final void Function(String metodo, Object error)? _registrarError;
  Future<bool>? _enCurso;

  ColaEventosJornada({
    required Future<Database> Function() abrir,
    required Future<void> Function(List<Map<String, dynamic>>) enviarLote,
    void Function(String metodo, Object error)? registrarError,
  })  : _abrir = abrir,
        _enviarLote = enviarLote,
        _registrarError = registrarError;

  Future<void> encolar(EventoJornada e) async {
    final db = await _abrir();
    await db.insert('eventos', {
      'tipo': e.tipo.name,
      'fecha_hora': e.fechaHora.toIso8601String(),
      'latitud': e.latitud,
      'longitud': e.longitud,
      'intentos': 0,
    });
    await db.rawDelete('DELETE FROM eventos WHERE id NOT IN '
        '(SELECT id FROM eventos ORDER BY id DESC LIMIT $tope)');
  }

  Future<int> pendientes() async {
    final db = await _abrir();
    return Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM eventos')) ??
        0;
  }

  /// `true` si la cola quedó vacía. Nunca lanza: un fallo devuelve `false`.
  /// Si ya hay un envío en curso, comparte su resultado.
  Future<bool> enviarPendientes() {
    return _enCurso ??= _enviar().whenComplete(() => _enCurso = null);
  }

  Future<bool> _enviar() async {
    try {
      final db = await _abrir();
      while (true) {
        final filas =
            await db.query('eventos', orderBy: 'id ASC', limit: tamanoLote);
        if (filas.isEmpty) return true;
        final ids = <int>[];
        final corruptas = <int>[];
        final lote = <Map<String, dynamic>>[];
        for (final f in filas) {
          final id = f['id']! as int;
          try {
            lote.add(_desdeFila(f).toApi());
            ids.add(id);
          } catch (e) {
            corruptas.add(id);
            _reportar('enviarPendientes', 'fila $id descartada: $e');
          }
        }
        if (corruptas.isNotEmpty) {
          await db.rawDelete(
              'DELETE FROM eventos WHERE id IN (${corruptas.join(',')})');
        }
        if (lote.isEmpty) continue;
        try {
          await _enviarLote(lote);
        } catch (_) {
          await db.rawUpdate('UPDATE eventos SET intentos = intentos + 1 '
              'WHERE id IN (${ids.join(',')})');
          return false;
        }
        await db
            .rawDelete('DELETE FROM eventos WHERE id IN (${ids.join(',')})');
      }
    } catch (_) {
      return false;
    }
  }

  static EventoJornada _desdeFila(Map<String, Object?> f) => EventoJornada(
        id: f['id']! as int,
        tipo: TipoEventoJornada.values.byName(f['tipo']! as String),
        fechaHora: DateTime.parse(f['fecha_hora']! as String),
        latitud: (f['latitud'] as num?)?.toDouble(),
        longitud: (f['longitud'] as num?)?.toDouble(),
        intentos: f['intentos']! as int,
      );

  void _reportar(String metodo, Object error) {
    try {
      _registrarError?.call(metodo, error);
    } catch (_) {}
  }
}
