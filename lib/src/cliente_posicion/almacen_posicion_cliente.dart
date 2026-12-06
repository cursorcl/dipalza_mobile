import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Clave de un cliente: el código puede venir en blanco.
String clienteKey(String rut, String codigo) => '${rut.trim()}|${codigo.trim()}';

/// Posición tomada en el teléfono que aún no confirma el server.
class PendientePosicionCliente {
  int? id;
  String rut;
  String codigo;
  double latitud;
  double longitud;
  double? precisionM;
  DateTime registradaEn;

  PendientePosicionCliente({
    this.id,
    required this.rut,
    required this.codigo,
    required this.latitud,
    required this.longitud,
    this.precisionM,
    required this.registradaEn,
  });
}

/// Dónde viven las ubicaciones registradas y la cola de envíos pendientes.
abstract class AlmacenPosicionCliente {
  /// clave del cliente -> cuándo se registró su ubicación.
  Future<Map<String, DateTime>> registradas();
  Future<void> marcarRegistrada(String rut, String codigo, DateTime en);

  /// Reemplaza las registradas con lo que informa el server, conservando las
  /// claves que tienen un pendiente en la cola.
  Future<void> reemplazarRegistradas(Map<String, DateTime> delServer);

  /// Deja solo el último pendiente por cliente; tope de 200 filas.
  Future<void> encolar(PendientePosicionCliente p);

  /// Marca la ubicación como registrada y la encola en una sola transacción:
  /// ninguna recarga del server puede verlas a medias.
  Future<void> registrarUbicacion(PendientePosicionCliente p);
  Future<List<PendientePosicionCliente>> pendientes();
  Future<void> borrarPendiente(int id);

  /// Borra un pendiente rechazado por el server y su marca local, salvo que
  /// el cliente ya tenga otro pendiente más nuevo (se registró de nuevo).
  Future<void> descartarPendiente(PendientePosicionCliente p);
}

class AlmacenPosicionClienteSqlite implements AlmacenPosicionCliente {
  static const _registradas = 'registrada';
  static const _pendientes = 'pendiente';
  static const topePendientes = 200;

  static final AlmacenPosicionClienteSqlite instancia = AlmacenPosicionClienteSqlite();

  final String? _rutaArchivo;
  final DatabaseFactory? _fabrica;
  Future<Database>? _db;

  AlmacenPosicionClienteSqlite({String? rutaArchivo, DatabaseFactory? fabrica})
      : _rutaArchivo = rutaArchivo,
        _fabrica = fabrica;

  /// Si la apertura falla se descarta el intento, para que el próximo acceso reintente.
  Future<Database> get _base {
    final actual = _db;
    if (actual != null) return actual;
    final abierta = _abrir();
    _db = abierta;
    abierta.then<void>((_) {}, onError: (Object _) {
      if (identical(_db, abierta)) _db = null;
    });
    return abierta;
  }

  Future<Database> _abrir() async {
    final ruta = _rutaArchivo ??
        join((await getApplicationDocumentsDirectory()).path, 'cliente_posicion.db');
    final fabrica = _fabrica ?? databaseFactory;
    return fabrica.openDatabase(
      ruta,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE $_registradas (
              clave TEXT PRIMARY KEY,
              en INTEGER NOT NULL
            )''');
          await db.execute('''
            CREATE TABLE $_pendientes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              clave TEXT NOT NULL UNIQUE,
              rut TEXT NOT NULL,
              codigo TEXT NOT NULL,
              latitud REAL NOT NULL,
              longitud REAL NOT NULL,
              precision_m REAL,
              registrada_en INTEGER NOT NULL
            )''');
        },
      ),
    );
  }

  @override
  Future<Map<String, DateTime>> registradas() async {
    final filas = await (await _base).query(_registradas);
    return {
      for (final f in filas)
        f['clave'] as String: DateTime.fromMillisecondsSinceEpoch(f['en'] as int),
    };
  }

  @override
  Future<void> marcarRegistrada(String rut, String codigo, DateTime en) async {
    final db = await _base;
    await db.insert(
      _registradas,
      {'clave': clienteKey(rut, codigo), 'en': en.millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> reemplazarRegistradas(Map<String, DateTime> delServer) async {
    final db = await _base;
    await db.transaction((tx) async {
      await tx.delete(_registradas,
          where: 'clave NOT IN (SELECT clave FROM $_pendientes)');
      final conPendiente = (await tx.query(_pendientes, columns: ['clave']))
          .map((f) => f['clave'] as String)
          .toSet();
      final batch = tx.batch();
      delServer.forEach((clave, en) {
        if (conPendiente.contains(clave)) return;
        batch.insert(_registradas, {'clave': clave, 'en': en.millisecondsSinceEpoch},
            conflictAlgorithm: ConflictAlgorithm.replace);
      });
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> encolar(PendientePosicionCliente p) async {
    final db = await _base;
    await db.transaction((tx) => _encolarEn(tx, p));
  }

  @override
  Future<void> registrarUbicacion(PendientePosicionCliente p) async {
    final db = await _base;
    await db.transaction((tx) async {
      await tx.insert(
        _registradas,
        {'clave': clienteKey(p.rut, p.codigo), 'en': p.registradaEn.millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _encolarEn(tx, p);
    });
  }

  Future<void> _encolarEn(Transaction tx, PendientePosicionCliente p) async {
    final clave = clienteKey(p.rut, p.codigo);
    await tx.delete(_pendientes, where: 'clave = ?', whereArgs: [clave]);
    await tx.insert(_pendientes, {
      'clave': clave,
      // Tal cual: el server busca al cliente con el valor exacto. Solo la
      // clave local va recortada.
      'rut': p.rut,
      'codigo': p.codigo,
      'latitud': p.latitud,
      'longitud': p.longitud,
      'precision_m': p.precisionM,
      'registrada_en': p.registradaEn.millisecondsSinceEpoch,
    });
    await tx.delete(_pendientes, where: '''id NOT IN (
        SELECT id FROM $_pendientes ORDER BY id DESC LIMIT $topePendientes)''');
  }

  @override
  Future<List<PendientePosicionCliente>> pendientes() async {
    final filas = await (await _base).query(_pendientes, orderBy: 'id ASC');
    return filas
        .map((f) => PendientePosicionCliente(
              id: f['id'] as int,
              rut: f['rut'] as String,
              codigo: f['codigo'] as String,
              latitud: (f['latitud'] as num).toDouble(),
              longitud: (f['longitud'] as num).toDouble(),
              precisionM: (f['precision_m'] as num?)?.toDouble(),
              registradaEn: DateTime.fromMillisecondsSinceEpoch(f['registrada_en'] as int),
            ))
        .toList();
  }

  @override
  Future<void> borrarPendiente(int id) async {
    await (await _base).delete(_pendientes, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> descartarPendiente(PendientePosicionCliente p) async {
    final db = await _base;
    await db.transaction((tx) async {
      await tx.delete(_pendientes, where: 'id = ?', whereArgs: [p.id]);
      final clave = clienteKey(p.rut, p.codigo);
      await tx.delete(_registradas,
          where: 'clave = ? AND clave NOT IN (SELECT clave FROM $_pendientes)',
          whereArgs: [clave]);
    });
  }

  /// Solo para tests: libera el archivo.
  Future<void> cerrar() async {
    final db = _db;
    _db = null;
    if (db != null) {
      try {
        await (await db).close();
      } catch (_) {}
    }
  }
}
