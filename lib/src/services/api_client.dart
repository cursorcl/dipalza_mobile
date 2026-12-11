import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../share/prefs_usuario.dart';

/// Resultado de [ApiClient.renovarToken]. Además de si la renovación fue
/// exitosa, expone `mustChangePassword` (tal como lo hace `LoginResponseModel`
/// para la respuesta de `/auth/login`) para que quien orquesta el arranque de
/// la app (`AuthGate`) pueda decidir si una sesión renovada silenciosamente
/// sigue requiriendo el cambio de clave obligatorio.
class RenovarTokenResultado {
  final bool exitoso;
  final bool mustChangePassword;

  /// La renovación no llegó a una respuesta del server (sin señal, tiempo
  /// agotado). No dice nada sobre la sesión: no hay que cerrarla.
  final bool sinConexion;

  const RenovarTokenResultado({
    required this.exitoso,
    this.mustChangePassword = false,
    this.sinConexion = false,
  });
}

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  late Dio dio;
  late Dio dioRefresh;
  final pref = PreferenciasUsuario();

  bool _isRefreshing = false;
  bool _sessionNotified = false;
  final List<Completer<RenovarTokenResultado>> _refreshQueue = [];

  final _sessionExpiredController = StreamController<void>.broadcast();
  Stream<void> get onSessionExpired => _sessionExpiredController.stream;

  // Singleton
  factory ApiClient() => _instance;

  ApiClient._internal() {
    // Dio exige una URL válida al construir BaseOptions, incluso si el
    // servidor todavía no se ha configurado (primera vez que corre la
    // app: ver ServerSetupPage). Se usa un placeholder válido y, una vez
    // que el usuario guarda la URL real, ServerSetupPage actualiza
    // `dio.options.baseUrl` sobre esta misma instancia.
    final urlBase = pref.urlBase;
    dio = Dio(BaseOptions(
      baseUrl: urlBase.isEmpty ? 'http://localhost' : urlBase,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ));

    dioRefresh = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ));

    dio.interceptors.add(QueuedInterceptorsWrapper(
      onRequest: (options, handler) async {
        // dio.options.baseUrl solo se fija al construir esta instancia (línea
        // ~46) y ServerSetupPage lo actualiza únicamente sobre el ApiClient
        // del isolate principal. El isolate del servicio en segundo plano
        // tiene su propia instancia, y si se construyó antes de que
        // pref.urlBase estuviera disponible, queda con el placeholder
        // 'http://localhost' para siempre. Refrescarlo en cada request evita
        // que quede obsoleto sin importar el orden de inicialización.
        final urlBase = pref.urlBase;
        if (urlBase.isNotEmpty) {
          dio.options.baseUrl = urlBase;
        }
        await _prepararSesion();
        options.headers['Authorization'] = 'Bearer ${pref.access_token}';
        return handler.next(options);
      },
      onError: (DioException e, handler) async {
        if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
          try {
            final renovacion = await _refreshTokenIfNeeded();
            if (renovacion.exitoso) {
              final options = e.requestOptions;
              options.headers['Authorization'] = 'Bearer ${pref.access_token}';
              // El reintento va por fuera de los interceptores: `dio` usa
              // QueuedInterceptorsWrapper, y si el reintento vuelve a fallar
              // su onError queda en la cola detrás de este mismo onError, que
              // lo está esperando -> la request (y toda request que falle
              // después) queda colgada para siempre.
              try {
                final response = await _dioReintento().fetch(options);
                return handler.resolve(response);
              } on DioException catch (errorReintento) {
                return handler.next(errorReintento);
              }
            } else if (renovacion.sinConexion) {
              // Sin señal no se pudo renovar: la request falla, pero la
              // sesión sigue; se renovará cuando vuelva la conexión.
            } else if (!_sessionNotified) {
              _sessionNotified = true;
              _sessionExpiredController.add(null);
            }
          } catch (err) {
            debugPrint("Error durante refresh token: $err");
            if (!_sessionNotified) {
              _sessionNotified = true;
              _sessionExpiredController.add(null);
            }
          }
        }
        return handler.next(e);
      },
    ));
  }

  /// Antes de cada solicitud: toma la sesión guardada (puede haberla renovado
  /// la otra hebra, pantalla o servicio GPS) y, si está por vencer, la renueva
  /// antes de enviar. Así la solicitud no sale con un token vencido para
  /// volver con 403. Si la renovación falla, la solicitud sale igual y el
  /// manejo del 401/403 en onError decide (sin señal o sesión expirada).
  Future<void> _prepararSesion() async {
    try {
      await pref.releerSesion();
      if (pref.access_token.isEmpty || pref.refreshToken.isEmpty) return;
      if (pref.sesionPorVencer()) {
        await _refreshTokenIfNeeded();
      }
    } catch (e) {
      debugPrint("Error preparando la sesión antes de enviar: $e");
    }
  }

  /// Dio sin interceptores, con la misma configuración y conexión que [dio],
  /// para reintentar una request después de renovar la sesión.
  Dio _dioReintento() => Dio(dio.options)..httpClientAdapter = dio.httpClientAdapter;

  Future<RenovarTokenResultado> _refreshTokenIfNeeded() async {
    if (_isRefreshing) {
      final completer = Completer<RenovarTokenResultado>();
      _refreshQueue.add(completer);
      return completer.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          _refreshQueue.remove(completer);
          // La renovación en curso no terminó a tiempo: es la red, no la sesión.
          return const RenovarTokenResultado(exitoso: false, sinConexion: true);
        },
      );
    }

    _isRefreshing = true;
    try {
      final resultado = await renovarToken();
      if (resultado.exitoso) {
        _sessionNotified = false;
      }
      for (final completer in _refreshQueue) {
        if (!completer.isCompleted) {
          completer.complete(resultado);
        }
      }
      _refreshQueue.clear();
      return resultado;
    } catch (e) {
      for (final completer in _refreshQueue) {
        if (!completer.isCompleted) {
          completer.complete(const RenovarTokenResultado(exitoso: false));
        }
      }
      _refreshQueue.clear();
      rethrow;
    } finally {
      _isRefreshing = false;
    }
  }

  Future<RenovarTokenResultado> renovarToken() async {
    try {
      final refreshTokenAlEntrar = pref.refreshToken;

      // El refresh token es de un solo uso: el server lo revoca apenas se
      // usa una vez. La UI y el servicio de ubicación viven en isolates
      // separados, cada uno con su propia copia en memoria -- si ambos
      // necesitan renovar casi al mismo tiempo, el segundo en llegar al
      // server se encuentra el token ya revocado por el primero y recibe
      // 401, aunque la sesión siga siendo válida. Por eso se relee desde el
      // almacenamiento persistente (compartido entre isolates) justo antes
      // de llamar al server: si otro isolate ya renovó en el ínterin, acá
      // ya se ve el token nuevo, y no hace falta ni llamar al server.
      await pref.initPrefs();
      final refreshToken = pref.refreshToken;

      if (refreshToken.isEmpty) {
        return const RenovarTokenResultado(exitoso: false);
      }

      // Solo si lo que dejó la otra hebra sigue vigente: si ya venció (p. ej.
      // el GPS renovó y después se detuvo), usarlo devuelve 403 otra vez.
      if (refreshToken != refreshTokenAlEntrar && pref.access_token.isNotEmpty && !pref.sesionPorVencer()) {
        return const RenovarTokenResultado(exitoso: true);
      }

      final resp = await dioRefresh
          .post(
            '${pref.urlBase}/auth/refresh',
            data: {'refreshToken': refreshToken},
            options: Options(contentType: Headers.jsonContentType),
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode == 200) {
        final nuevoAccessToken = resp.data['accessToken'];
        final nuevoRefreshToken = resp.data['refreshToken'];
        final mustChangePassword = resp.data['mustChangePassword'] ?? false;

        // Con await: la otra hebra debe ver la sesión nueva apenas relea.
        await pref.guardarSesion(accessToken: nuevoAccessToken, refreshToken: nuevoRefreshToken);

        return RenovarTokenResultado(
          exitoso: true,
          mustChangePassword: mustChangePassword,
        );
      }
      return const RenovarTokenResultado(exitoso: false);
    } catch (e) {
      debugPrint("Error en renovación automática: $e");
      return RenovarTokenResultado(exitoso: false, sinConexion: _esFallaDeRed(e));
    }
  }

  /// Sin respuesta del server (sin señal, server inalcanzable, tiempo
  /// agotado) o con una falla del propio server (5xx): no se sabe si la
  /// sesión es válida, así que no hay que cerrarla. Solo un rechazo del
  /// server (401, 403...) cierra la sesión.
  static bool _esFallaDeRed(Object e) =>
      e is TimeoutException ||
      (e is DioException && (e.response == null || (e.response!.statusCode ?? 0) >= 500));

  Future<void> logout() async {
    pref.borrarCredenciales();
    _sessionExpiredController.add(null);
  }

  /// Limpia el estado de refresco acumulado (flags + cola de espera) sin
  /// tocar las credenciales. Se usa cuando este ApiClient vive en un isolate
  /// que no se reinicia entre sesiones (el del servicio de ubicación en
  /// segundo plano): tras un login nuevo, cualquier `_sessionNotified` o
  /// completers colgados de la sesión anterior deben descartarse para que
  /// no arrastren un estado "sesión expirada" que ya no corresponde.
  void resetEstadoRefresh() {
    for (final completer in _refreshQueue) {
      if (!completer.isCompleted) {
        completer.complete(const RenovarTokenResultado(exitoso: false));
      }
    }
    _refreshQueue.clear();
    _isRefreshing = false;
    _sessionNotified = false;
  }

  void dispose() {
    _sessionExpiredController.close();
  }
}
