import 'dart:convert';

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'venta_local.dart';

/// Dónde viven las ventas nuevas del teléfono hasta que el server las confirma.
abstract class AlmacenVentasLocales {
  Future<void> guardar(VentaLocal venta);
  Future<VentaLocal?> leer(String uuid);

  /// Todas, en el orden en que se empezaron.
  Future<List<VentaLocal>> listar();
  Future<void> eliminar(String uuid);
}

/// SQLite en el almacenamiento interno: sobrevive a que el teléfono se apague
/// o se reinicie. Cada escritura es una transacción (queda completa o no queda).
class AlmacenVentasLocalesSqlite implements AlmacenVentasLocales {
  static const _tabla = 'venta_local';

  final String? _rutaArchivo;
  final DatabaseFactory? _fabrica;
  Future<Database>? _db;

  AlmacenVentasLocalesSqlite({String? rutaArchivo, DatabaseFactory? fabrica})
      : _rutaArchivo = rutaArchivo,
        _fabrica = fabrica;

  Future<Database> get _base => _db ??= _abrir();

  Future<Database> _abrir() async {
    final ruta = _rutaArchivo ??
        join((await getApplicationDocumentsDirectory()).path, 'VentasLocales.db');
    final fabrica = _fabrica ?? databaseFactory;
    return fabrica.openDatabase(
      ruta,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE $_tabla (
            uuid TEXT PRIMARY KEY,
            estado TEXT NOT NULL,
            inicio INTEGER NOT NULL,
            datos TEXT NOT NULL,
            actualizado INTEGER NOT NULL
          )'''),
      ),
    );
  }

  @override
  Future<void> guardar(VentaLocal venta) async {
    final db = await _base;
    await db.transaction((tx) => tx.insert(
          _tabla,
          {
            'uuid': venta.uuid,
            'estado': venta.estado.name,
            'inicio': venta.inicioEpochMs,
            'datos': jsonEncode(venta.toJson()),
            'actualizado': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        ));
  }

  @override
  Future<VentaLocal?> leer(String uuid) async {
    final filas = await (await _base).query(_tabla, where: 'uuid = ?', whereArgs: [uuid]);
    return filas.isEmpty ? null : _desde(filas.first);
  }

  @override
  Future<List<VentaLocal>> listar() async {
    final filas = await (await _base).query(_tabla, orderBy: 'inicio ASC');
    return filas.map(_desde).toList();
  }

  @override
  Future<void> eliminar(String uuid) async {
    final db = await _base;
    await db.transaction((tx) => tx.delete(_tabla, where: 'uuid = ?', whereArgs: [uuid]));
  }

  /// Solo para tests: libera el archivo.
  Future<void> cerrar() async {
    final db = _db;
    _db = null;
    if (db != null) await (await db).close();
  }

  static VentaLocal _desde(Map<String, Object?> fila) =>
      VentaLocal.fromJson(jsonDecode(fila['datos'] as String) as Map<String, dynamic>);
}
