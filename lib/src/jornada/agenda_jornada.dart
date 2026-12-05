/// Modelo puro (sin I/O) de la agenda de jornada laboral y sus reglas.
/// Todas las fechas y horas son locales del teléfono.

String _dos(int n) => n.toString().padLeft(2, '0');

/// `HH:mm`
String formatearHoraAgenda(DateTime fecha) =>
    '${_dos(fecha.hour)}:${_dos(fecha.minute)}';

/// `dd-MM-yyyy`
String formatearFechaAgenda(DateTime fecha) =>
    '${_dos(fecha.day)}-${_dos(fecha.month)}-${fecha.year.toString().padLeft(4, '0')}';

/// `yyyy-MM-dd` (fecha local), clave de las marcas diarias.
String claveFechaAgenda(DateTime fecha) =>
    '${fecha.year.toString().padLeft(4, '0')}-${_dos(fecha.month)}-${_dos(fecha.day)}';

class DiaAgenda {
  /// Solo la fecha local (hora 00:00).
  final DateTime fecha;
  final bool trabaja;
  final String? entrada;
  final String? salida;
  final String origen;

  const DiaAgenda({
    required this.fecha,
    required this.trabaja,
    this.entrada,
    this.salida,
    required this.origen,
  });

  factory DiaAgenda.fromJson(Map<String, dynamic> json) {
    final partes = (json['fecha'] as String).split('-');
    return DiaAgenda(
      fecha: DateTime(
          int.parse(partes[0]), int.parse(partes[1]), int.parse(partes[2])),
      trabaja: json['trabaja'] as bool,
      entrada: json['entrada'] as String?,
      salida: json['salida'] as String?,
      origen: json['origen'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'fecha': claveFechaAgenda(fecha),
        'trabaja': trabaja,
        'entrada': entrada,
        'salida': salida,
        'origen': origen,
      };

  DateTime? _combinar(String? hhmm) {
    if (hhmm == null) return null;
    final partes = hhmm.split(':');
    return DateTime(fecha.year, fecha.month, fecha.day, int.parse(partes[0]),
        int.parse(partes[1]));
  }

  DateTime? inicio() => trabaja ? _combinar(entrada) : null;

  DateTime? fin() => trabaja ? _combinar(salida) : null;

  bool get tieneTramo => inicio() != null && fin() != null;
}

class AgendaJornada {
  final List<DiaAgenda> dias;

  AgendaJornada(this.dias);

  factory AgendaJornada.fromJsonList(List<dynamic> lista) => AgendaJornada(
        lista
            .map((e) => DiaAgenda.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  List<Map<String, dynamic>> toJsonList() =>
      dias.map((d) => d.toJson()).toList();

  DiaAgenda? diaDe(DateTime fecha) {
    for (final d in dias) {
      if (d.fecha.year == fecha.year &&
          d.fecha.month == fecha.month &&
          d.fecha.day == fecha.day) {
        return d;
      }
    }
    return null;
  }

  bool cubre(DateTime fecha) => diaDe(fecha) != null;

  /// `entrada <= ahora < salida` en el día de [ahora].
  bool dentroDeHorario(DateTime ahora) {
    final dia = diaDe(ahora);
    if (dia == null || !dia.tieneTramo) return false;
    return !ahora.isBefore(dia.inicio()!) && ahora.isBefore(dia.fin()!);
  }

  /// Primer inicio de jornada posterior a [ahora], o null si no hay.
  DateTime? proximaEntrada(DateTime ahora) {
    for (final d in dias) {
      final inicio = d.inicio();
      if (inicio != null && inicio.isAfter(ahora)) return inicio;
    }
    return null;
  }
}
