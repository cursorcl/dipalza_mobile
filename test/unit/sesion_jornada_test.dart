import 'package:dipalza_movil/src/jornada/control_jornada.dart';
import 'package:dipalza_movil/src/share/prefs_usuario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/secure_storage_stub.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final secureStorage = SecureStorageStub();
  late PreferenciasUsuario prefs;

  setUp(() async {
    secureStorage.install();
    SharedPreferences.setMockInitialValues({'vendedor': '012'});
    prefs = PreferenciasUsuario();
    await prefs.initPrefs();
    prefs.access_token = 'access';
    prefs.refreshToken = 'refresh';
  });

  tearDown(() async {
    await prefs.borrarCredenciales();
    secureStorage.uninstall();
  });

  test('conTokensYVendedor_haySesion', () {
    expect(haySesionJornada(prefs), isTrue);
  });

  test('cierreDeSesionDeConfiguracion_vaciaAccessToken_sinSesion', () async {
    prefs.access_token = '';
    expect(haySesionJornada(prefs), isFalse);
    // Otro isolate que relee las credenciales tampoco ve sesión.
    await prefs.initPrefs();
    expect(haySesionJornada(prefs), isFalse);
  });

  test('sinRefreshToken_sinSesion', () {
    prefs.refreshToken = '';
    expect(haySesionJornada(prefs), isFalse);
  });

  test('sinVendedor_sinSesion', () {
    prefs.vendedor = '';
    expect(haySesionJornada(prefs), isFalse);
  });
}
