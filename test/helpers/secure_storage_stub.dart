import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simula en memoria el canal de `flutter_secure_storage`, que no tiene
/// implementación bajo `flutter test`. Permite usar el singleton real
/// `PreferenciasUsuario` (tokens, `borrarCredenciales()`) en las pruebas.
class SecureStorageStub {
  static const _channel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final Map<String, String> _values = {};

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, _handle);
  }

  /// Escribe directo en el almacenamiento, como lo haría la otra hebra
  /// (pantalla o servicio GPS), sin pasar por la copia en memoria de
  /// `PreferenciasUsuario` de esta.
  void escribir(String key, String value) => _values[key] = value;

  /// Lo que quedó guardado en el almacenamiento para [key].
  String? leer(String key) => _values[key];

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  }

  Future<dynamic> _handle(MethodCall call) async {
    switch (call.method) {
      case 'read':
        return _values[call.arguments['key']];
      case 'write':
        _values[call.arguments['key']] = call.arguments['value'];
        return null;
      case 'readAll':
        return _values;
      case 'delete':
        _values.remove(call.arguments['key']);
        return null;
      case 'deleteAll':
        _values.clear();
        return null;
      default:
        return null;
    }
  }
}
