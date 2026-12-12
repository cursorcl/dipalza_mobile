import 'package:dipalza_movil/src/services/diagnostico_gps.dart';
import 'package:dipalza_movil/src/services/motivo_cierre.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ReporteFalso implements ReporteDiagnostico {
  final motivos = <String>[];
  final claves = <Map<String, Object>>[];
  String? usuario;
  bool falla = false;

  @override
  void miga(String mensaje) {}

  @override
  Future<void> identificar(String usuario) async => this.usuario = usuario;

  @override
  Future<void> reportar(String motivo, Map<String, Object> claves) async {
    if (falla) throw Exception('sin Crashlytics');
    motivos.add(motivo);
    this.claves.add(claves);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final base = DateTime(2026, 12, 11, 10);
  late _ReporteFalso reporte;
  late List<CierreApp> cierres;
  DateTime? ultimoInformado;

  CierreApp cierre(int minuto, {String motivo = 'LOW_MEMORY', String descripcion = ''}) => CierreApp(
      momento: base.add(Duration(minutes: minuto)),
      motivo: motivo,
      descripcion: descripcion,
      importancia: 125,
      estado: 9,
      memoriaMb: 310);

  InformeCierres crear({Future<List<CierreApp>> Function()? leer}) => InformeCierres(
        reporte: reporte,
        leerCierres: leer ?? () async => cierres,
        estadoTelefono: () async => {'bateria_sin_restriccion': false},
        ultimoInformado: () => ultimoInformado,
        guardarUltimoInformado: (d) => ultimoInformado = d,
      );

  setUp(() {
    reporte = _ReporteFalso();
    cierres = [];
    ultimoInformado = null;
  });

  test('informa el motivo del cierre con su detalle, el usuario y el estado del teléfono', () async {
    cierres = [cierre(0, motivo: 'USER_REQUESTED', descripcion: 'remove task')];

    await crear().informar(usuario: 'ana (vendedor 014)', ultimoCicloGps: base.subtract(const Duration(seconds: 20)));

    expect(reporte.motivos.single,
        'App cerrada: USER_REQUESTED (importancia 125, estado 9, 310 MB) remove task');
    expect(reporte.usuario, 'ana (vendedor 014)');
    expect(reporte.claves.single, {
      'bateria_sin_restriccion': false,
      'cierre_motivo': 'USER_REQUESTED',
      'cierre_descripcion': 'remove task',
      'cierre_importancia': 125,
      'cierre_estado': 9,
      'cierre_memoria_mb': 310,
      'cierre_hora': '2026-12-11T10:00:00.000',
      'cierre_segundos_desde_ciclo_gps': 20,
    });
  });

  test('informa solo los cierres nuevos y recuerda el último', () async {
    ultimoInformado = base.add(const Duration(minutes: 5));
    cierres = [cierre(9, motivo: 'ANR'), cierre(5), cierre(1)];

    await crear().informar(usuario: 'u');
    await crear().informar(usuario: 'u');

    expect(reporte.motivos, hasLength(1));
    expect(reporte.motivos.single, contains('ANR'));
    expect(ultimoInformado, base.add(const Duration(minutes: 9)));
  });

  test('con muchos cierres informa los 5 más recientes, del más antiguo al más nuevo', () async {
    cierres = [for (var i = 8; i >= 1; i--) cierre(i, motivo: 'M$i')];

    await crear().informar(usuario: 'u');

    expect(reporte.claves.map((c) => c['cierre_motivo']), ['M4', 'M5', 'M6', 'M7', 'M8']);
  });

  test('los segundos desde el último ciclo GPS van solo en el cierre más reciente', () async {
    cierres = [cierre(9), cierre(1)];

    await crear().informar(usuario: 'u', ultimoCicloGps: base.add(const Duration(minutes: 8)));

    expect(reporte.claves.first.containsKey('cierre_segundos_desde_ciclo_gps'), isFalse);
    expect(reporte.claves.last['cierre_segundos_desde_ciclo_gps'], 60);
  });

  test('si no se pudo informar, no lanza y lo reintenta la próxima vez', () async {
    cierres = [cierre(1)];
    reporte.falla = true;
    await crear().informar(usuario: 'u');
    expect(ultimoInformado, isNull);

    reporte.falla = false;
    await crear().informar(usuario: 'u');
    expect(reporte.motivos, hasLength(1));
  });

  test('si la lectura falla, no lanza ni informa', () async {
    await crear(leer: () async => throw PlatformException(code: 'x')).informar(usuario: 'u');

    expect(reporte.motivos, isEmpty);
  });

  test('leerCierresAndroid convierte lo que entrega el canal nativo', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(canalCierres, (call) async {
      expect(call.method, 'ultimosCierres');
      return [
        {
          'momento': base.millisecondsSinceEpoch,
          'motivo': 'LOW_MEMORY',
          'descripcion': null,
          'importancia': 125,
          'estado': 9,
          'memoriaKb': 317440,
        }
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(canalCierres, null));

    final c = (await leerCierresAndroid()).single;

    expect(c.momento, base);
    expect(c.motivo, 'LOW_MEMORY');
    expect(c.descripcion, '');
    expect(c.memoriaMb, 310);
  });
}
