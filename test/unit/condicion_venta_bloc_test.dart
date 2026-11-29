import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dipalza_movil/src/bloc/condicion_venta_bloc.dart';
import 'package:dipalza_movil/src/model/condicion_venta_model.dart';
import 'package:dipalza_movil/src/share/descarga_condicional.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Adaptador implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) responder;
  _Adaptador(this.responder);
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) => responder(o);
  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final contado = CondicionVentaModel(codigo: '01', descripcion: 'CONTADO', dias: 0);
  final credito = CondicionVentaModel(codigo: '02', descripcion: 'CREDITO 30', dias: 30);

  ResponseBody lista(List<CondicionVentaModel> l) => ResponseBody.fromString(
      jsonEncode(l.map((c) => c.toJson()).toList()), 200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});

  ResponseBody sinRed(RequestOptions o) => throw DioException(requestOptions: o, type: DioExceptionType.connectionError);

  CondicionVentaBloc bloc(Future<ResponseBody> Function(RequestOptions) responder) => CondicionVentaBloc(
      descarga: DescargaCondicional(
          dio: Dio(BaseOptions(baseUrl: 'http://servidor'))..httpClientAdapter = _Adaptador(responder)));

  test('con señal guarda las condiciones y sin señal usa las guardadas', () async {
    expect((await bloc((_) async => lista([contado])).ensureFresh()).map((c) => c.codigo), ['01']);

    final condiciones = await bloc((o) async => sinRed(o)).ensureFresh();

    expect(condiciones.map((c) => c.descripcion), ['CONTADO']);
  });

  test('sin señal y sin nada guardado devuelve vacío', () async {
    expect(await bloc((o) async => sinRed(o)).ensureFresh(), isEmpty);
  });

  test('una lista vacía no queda pegada: al volver la señal se pide de nuevo', () async {
    var conSenal = false;
    final b = bloc((o) async => conSenal ? lista([contado]) : sinRed(o));
    expect(await b.ensureFresh(), isEmpty);

    conSenal = true;

    expect((await b.ensureFresh()).map((c) => c.codigo), ['01']);
  });

  test('refrescar trae los cambios aunque haya condiciones en memoria', () async {
    var respuesta = [contado];
    final b = bloc((_) async => lista(respuesta));
    await b.ensureFresh();

    respuesta = [contado, credito];

    expect((await b.refrescar()).map((c) => c.codigo), ['01', '02']);
  });
}
