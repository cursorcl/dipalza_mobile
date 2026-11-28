import 'package:dipalza_movil/src/services/connectivity_service.dart';
import 'package:dipalza_movil/src/ventas_locales/precarga_datos_venta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> cargados;
  late bool haySesion;

  PrecargaDatosVenta crear({bool fallaClientes = false, Duration? intervalo}) => PrecargaDatosVenta(
        haySesion: () => haySesion,
        intervalo: intervalo,
        cargas: [
          () async {
            if (fallaClientes) throw Exception('sin red');
            cargados.add('clientes');
          },
          () async => cargados.add('productos'),
          () async => cargados.add('condiciones'),
        ],
      );

  setUp(() {
    cargados = [];
    haySesion = true;
  });

  test('con sesión descarga clientes, productos y condiciones', () async {
    await crear().precargar();

    expect(cargados, unorderedEquals(['clientes', 'productos', 'condiciones']));
  });

  test('sin sesión no descarga nada', () async {
    haySesion = false;

    await crear().precargar();

    expect(cargados, isEmpty);
  });

  test('si una descarga falla, las demás se hacen igual', () async {
    await crear(fallaClientes: true).precargar();

    expect(cargados, unorderedEquals(['productos', 'condiciones']));
  });

  test('al volver la señal descarga de nuevo', () async {
    final conexion = ConnectivityService()..fijarEstado(ServerStatus.offline);
    crear().iniciar(conexion);
    expect(cargados, isEmpty);

    conexion.fijarEstado(ServerStatus.online);
    await Future<void>.delayed(Duration.zero);

    expect(cargados, unorderedEquals(['clientes', 'productos', 'condiciones']));
  });

  test('cada intervalo con señal vuelve a descargar', () async {
    final conexion = ConnectivityService()..fijarEstado(ServerStatus.online);
    final precarga = crear(intervalo: const Duration(milliseconds: 30))..iniciar(conexion);

    await Future<void>.delayed(const Duration(milliseconds: 75));
    precarga.detener();

    expect(cargados.where((c) => c == 'clientes').length, 2);
  });

  test('sin señal el timer no descarga', () async {
    final conexion = ConnectivityService()..fijarEstado(ServerStatus.offline);
    final precarga = crear(intervalo: const Duration(milliseconds: 30))..iniciar(conexion);

    await Future<void>.delayed(const Duration(milliseconds: 45));
    precarga.detener();

    expect(cargados, isEmpty);
  });
}
