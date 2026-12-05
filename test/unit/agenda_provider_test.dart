import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/jornada/agenda_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockDio extends Mock implements Dio {}

final _ruta = RequestOptions(path: '/api/jornada/agenda');

void main() {
  late _MockDio dio;
  late AgendaProvider provider;

  setUp(() {
    dio = _MockDio();
    provider = AgendaProvider(dio: dio);
  });

  test('descargar_ok_parsea8Dias', () async {
    final datos = List.generate(
        8,
        (i) => {
              'fecha': '2026-12-${(4 + i).toString().padLeft(2, '0')}',
              'trabaja': i % 7 != 1,
              'entrada': i % 7 != 1 ? '09:00' : null,
              'salida': i % 7 != 1 ? '18:24' : null,
              'origen': 'BASE',
            });
    when(() => dio.get('/api/jornada/agenda')).thenAnswer(
        (_) async => Response(requestOptions: _ruta, statusCode: 200, data: datos));
    final agenda = (await provider.descargar())!;
    expect(agenda.dias.length, 8);
    expect(agenda.dias.first.fecha, DateTime(2026, 12, 4));
    expect(agenda.dias[1].trabaja, isFalse);
  });

  test('descargar_404_null', () async {
    when(() => dio.get('/api/jornada/agenda')).thenThrow(DioException(
        requestOptions: _ruta,
        response: Response(requestOptions: _ruta, statusCode: 404)));
    expect(await provider.descargar(), isNull);
  });

  test('descargar_500_lanza', () async {
    when(() => dio.get('/api/jornada/agenda')).thenThrow(DioException(
        requestOptions: _ruta,
        response: Response(requestOptions: _ruta, statusCode: 500)));
    expect(provider.descargar(), throwsA(isA<DioException>()));
  });

  test('descargar_jsonNoParseable_lanza', () async {
    when(() => dio.get('/api/jornada/agenda')).thenAnswer((_) async =>
        Response(requestOptions: _ruta, statusCode: 200, data: 'basura'));
    expect(provider.descargar(), throwsA(isA<TypeError>()));
  });
}
