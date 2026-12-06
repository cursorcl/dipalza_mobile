import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'agenda_jornada.dart';

/// Agenda de jornada y marcas del día, compartidas entre la app y el servicio
/// en segundo plano (otro isolate): por eso viven en sqlite y no en
/// SharedPreferences, que cachea por isolate.
abstract class AlmacenJornada {
  Future<AgendaJornada?> leerAgenda();
  Future<void> guardarAgenda(AgendaJornada a, DateTime descargadaEn);
  Future<DateTime?> agendaDescargadaEn();
  Future<bool> tieneMarca(String fecha, String tipo);
  Future<void> marcar(String fecha, String tipo, {String? valor});
  Future<String?> valorMarca(String fecha, String tipo);

  /// Cierre de sesión: no toca la cola de eventos.
  Future<void> borrarAgendaYMarcas();
}

class AlmacenJornadaSqlite implements AlmacenJornada {
  /// Conexión compartida del proceso (la app y cada isolate tienen la suya).
  static final AlmacenJornadaSqlite instancia = AlmacenJornadaSqlite();

  final String? _rutaArchivo;
  final DatabaseFactory? _fabrica;
  Future<Database>? _db;

  AlmacenJornadaSqlite({String? rutaArchivo, DatabaseFactory? fabrica})
      : _rutaArchivo = rutaArchivo,
        _fabrica = fabrica;

  /// La misma conexión la usa la cola de eventos.
  /// Si la apertura falla no se cachea el error: el siguiente acceso reintenta.
  Future<Database> get database => _db ??= _abrir().catchError((Object e) {
        _db = null;
        throw e;
      });

  Future<Database> _abrir() async {
    final fabrica = _fabrica ?? databaseFactory;
    final ruta =
        _rutaArchivo ?? join(await fabrica.getDatabasesPath(), 'jornada.db');
    return fabrica.openDatabase(
      ruta,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE agenda (
              id INTEGER PRIMARY KEY CHECK(id = 1),
              json TEXT,
              descargada_en TEXT
            )''');
          await db.execute('''
            CREATE TABLE marcas (
              fecha TEXT NOT NULL,
              tipo TEXT NOT NULL,
              valor TEXT,
              PRIMARY KEY(fecha, tipo)
            )''');
          await db.execute('''
            CREATE TABLE eventos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              tipo TEXT NOT NULL,
              fecha_hora TEXT NOT NULL,
              latitud REAL,
              longitud REAL,
              intentos INTEGER NOT NULL DEFAULT 0
            )''');
        },
      ),
    );
  }

  @override
  Future<AgendaJornada?> leerAgenda() async {
    final filas = await (await database).query('agenda', where: 'id = 1');
    if (filas.isEmpty) return null;
    final json = filas.first['json'] as String?;
    if (json == null) return null;
    return AgendaJornada.fromJsonList(jsonDecode(json) as List<dynamic>);
  }

  @override
  Future<void> guardarAgenda(AgendaJornada a, DateTime descargadaEn) async {
    await (await database).insert(
      'agenda',
      {
        'id': 1,
        'json': jsonEncode(a.toJsonList()),
        'descargada_en': descargadaEn.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<DateTime?> agendaDescargadaEn() async {
    final filas = await (await database).query('agenda', where: 'id = 1');
    if (filas.isEmpty) return null;
    final texto = filas.first['descargada_en'] as String?;
    return texto == null ? null : DateTime.parse(texto);
  }

  @override
  Future<bool> tieneMarca(String fecha, String tipo) async {
    final filas = await (await database).query('marcas',
        columns: ['tipo'],
        where: 'fecha = ? AND tipo = ?',
        whereArgs: [fecha, tipo]);
    return filas.isNotEmpty;
  }

  @override
  Future<void> marcar(String fecha, String tipo, {String? valor}) async {
    await (await database).insert(
      'marcas',
      {'fecha': fecha, 'tipo': tipo, 'valor': valor},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<String?> valorMarca(String fecha, String tipo) async {
    final filas = await (await database).query('marcas',
        columns: ['valor'],
        where: 'fecha = ? AND tipo = ?',
        whereArgs: [fecha, tipo]);
    return filas.isEmpty ? null : filas.first['valor'] as String?;
  }

  @override
  Future<void> borrarAgendaYMarcas() async {
    final db = await database;
    await db.transaction((tx) async {
      await tx.delete('agenda');
      await tx.delete('marcas');
    });
  }

  /// Solo para tests: libera el archivo.
  @visibleForTesting
  Future<void> cerrar() async {
    final db = _db;
    _db = null;
    if (db != null) await (await db).close();
  }
}
