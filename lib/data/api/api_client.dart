import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/api_config.dart';
import 'secure_store.dart';

/// Error del backend (`application/problem+json`) o de la red, con un texto listo
/// para mostrar. [code] es el `codigo` estable del backend (p. ej. `CREDENCIALES_INVALIDAS`).
class ApiException implements Exception {
  const ApiException(this.status, this.title, this.detail, {this.code});

  /// 0 = sin conexión o tiempo agotado.
  final int status;
  final String title;
  final String detail;
  final String? code;

  bool get isNetwork => status == 0;

  /// La ruta existe en el contrato del backend pero todavía no está programada (501).
  bool get isNotImplemented => status == 501;

  @override
  String toString() => 'ApiException($status, $code)';
}

/// Resultado de una consulta condicional (`If-None-Match`).
class RespuestaCondicional {
  const RespuestaCondicional(
      {required this.modificado, this.cuerpo, this.etag});

  /// false = 304: el dispositivo ya tiene la versión vigente y no llega cuerpo.
  final bool modificado;
  final Map<String, dynamic>? cuerpo;

  /// Valor del header `ETag` (con comillas), para la próxima consulta.
  final String? etag;
}

/// Respuesta interna: estado, cuerpo decodificado y ETag.
class _Respuesta {
  const _Respuesta(this.status, this.datos, this.etag);
  final int status;
  final Object? datos;
  final String? etag;
}

/// Cliente HTTP único para `sigat-durazno-api`.
///
/// * Agrega `Authorization: Bearer <token>` y `X-App-Version`.
/// * Ante un 401 renueva UNA vez el token con `POST /auth/refresco` y repite la petición.
/// * Convierte los errores en [ApiException] (nunca deja pasar un error de red crudo).
class ApiClient {
  ApiClient({http.Client? client, SecureStore? store, String? baseUrl})
      : _http = client ?? http.Client(),
        store = store ?? SecureStore(),
        _base = baseUrl ?? ApiConfig.baseUrl;

  final http.Client _http;
  final SecureStore store;
  final String _base;
  Future<bool>? _renovando;

  Uri uri(String path, [Map<String, Object?>? query]) {
    final u = Uri.parse('$_base$path');
    final q = <String, String>{
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value != null) e.key: e.value.toString(),
    };
    return q.isEmpty
        ? u
        : u.replace(queryParameters: {...u.queryParameters, ...q});
  }

  /// Respuesta que es un objeto JSON.
  Future<Map<String, dynamic>?> get(String path,
      {Map<String, Object?>? query}) async {
    final r = (await _send('GET', path, query: query)).datos;
    return r is Map<String, dynamic> ? r : null;
  }

  /// Respuesta que es una lista JSON (p. ej. `GET /yo/predios`).
  Future<List<Map<String, dynamic>>> getList(String path,
      {Map<String, Object?>? query}) async {
    final r = (await _send('GET', path, query: query)).datos;
    if (r is! List) return const [];
    return [
      for (final x in r)
        if (x is Map<String, dynamic>) x
    ];
  }

  /// GET condicional: con [etag] (la versión que ya tiene el dispositivo) el servidor responde
  /// 304 si no cambió, y eso NO es un error.
  Future<RespuestaCondicional> getCondicional(String path,
      {String? etag}) async {
    final r = await _send('GET', path, etag: etag, aceptarNoModificado: true);
    if (r.status == 304) {
      return RespuestaCondicional(modificado: false, etag: etag);
    }
    final datos = r.datos;
    return RespuestaCondicional(
      modificado: true,
      cuerpo: datos is Map<String, dynamic> ? datos : null,
      etag: r.etag,
    );
  }

  /// [auth] = false para las rutas públicas (login, recuperación).
  /// [requireSession] may abort an owner-scoped write after asynchronous token reads.
  Future<Map<String, dynamic>?> post(String path,
      {Object? body, bool auth = true, void Function()? requireSession}) async {
    final r = (await _send('POST', path,
            body: body, auth: auth, requireSession: requireSession))
        .datos;
    return r is Map<String, dynamic> ? r : null;
  }

  Future<Map<String, dynamic>?> put(String path, {Object? body}) async {
    final r = (await _send('PUT', path, body: body)).datos;
    return r is Map<String, dynamic> ? r : null;
  }

  Future<Map<String, dynamic>?> putBytes(String path, List<int> bytes,
      {String contentType = 'application/octet-stream'}) async {
    final r = (await _send('PUT', path, bytes: bytes, contentType: contentType))
        .datos;
    return r is Map<String, dynamic> ? r : null;
  }

  Future<Map<String, dynamic>?> delete(String path) async {
    final r = (await _send('DELETE', path)).datos;
    return r is Map<String, dynamic> ? r : null;
  }

  Future<Map<String, dynamic>?> patch(String path, {Object? body}) async {
    final r = (await _send('PATCH', path, body: body)).datos;
    return r is Map<String, dynamic> ? r : null;
  }

  /// Descarga un archivo binario. Si la API responde con una redirección corta a
  /// una URL firmada (p. ej. `/archivos/{id}/contenido`), la sigue SIN enviar el
  /// token Bearer al destino firmado.
  Future<List<int>> getBytes(String path,
          {bool auth = true, void Function()? requireSession}) =>
      _getBytes(path, auth: auth, requireSession: requireSession);

  Future<List<int>> _getBytes(String path,
      {bool auth = true,
      void Function()? requireSession,
      bool reintento = false}) async {
    final origen = uri(path);
    final token = auth ? await store.accessToken : null;
    requireSession?.call();
    final headers = <String, String>{
      'Accept': '*/*',
      'X-App-Version': ApiConfig.appVersion,
      if (token != null) 'Authorization': 'Bearer $token',
    };
    // Igual que en _send: nunca redirecciones automáticas con el token adjunto.
    final request = http.Request('GET', origen)
      ..followRedirects = false
      ..headers.addAll(headers);

    http.Response res;
    try {
      res = await http.Response.fromStream(
          await _http.send(request).timeout(ApiConfig.timeout));
    } on TimeoutException {
      throw const ApiException(0, 'Sin respuesta del servidor',
          'El servidor tardó demasiado en responder. Intente de nuevo.');
    } catch (_) {
      throw const ApiException(0, 'Sin conexión',
          'No hay conexión con el servidor. Revise su conexión e intente de nuevo.');
    }
    requireSession?.call();
    if (res.statusCode == 401 &&
        token != null &&
        !reintento &&
        await _renovar(requireSession)) {
      return _getBytes(path,
          auth: auth, requireSession: requireSession, reintento: true);
    }

    if (res.statusCode >= 300 && res.statusCode < 400) {
      final location = res.headers['location'];
      if (location == null || location.isEmpty) {
        throw const ApiException(502, 'No se pudo descargar el archivo',
            'El servidor no indicó dónde está el archivo.');
      }
      final destino = origen.resolve(location);
      final firmada = http.Request('GET', destino)..followRedirects = false;
      final http.Response resFirmada;
      try {
        resFirmada = await http.Response.fromStream(
            await _http.send(firmada).timeout(ApiConfig.timeout));
      } on TimeoutException {
        throw const ApiException(0, 'Sin respuesta del servidor',
            'El servidor tardó demasiado en responder. Intente de nuevo.');
      } catch (_) {
        throw const ApiException(0, 'Sin conexión',
            'No hay conexión con el servidor. Revise su conexión e intente de nuevo.');
      }
      if (resFirmada.statusCode >= 200 && resFirmada.statusCode < 300) {
        return resFirmada.bodyBytes;
      }
      throw ApiException(
        resFirmada.statusCode,
        'No se pudo descargar el archivo',
        _mensajePorEstado(resFirmada.statusCode),
      );
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      return res.bodyBytes;
    }
    final data = _decode(res);
    throw _error(res.statusCode, data is Map<String, dynamic> ? data : null);
  }

  Future<_Respuesta> _send(
    String method,
    String path, {
    Object? body,
    List<int>? bytes,
    String? contentType,
    Map<String, Object?>? query,
    bool auth = true,
    bool reintento = false,
    String? etag,
    bool aceptarNoModificado = false,
    void Function()? requireSession,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'X-App-Version': ApiConfig.appVersion,
      if (body != null) 'Content-Type': 'application/json',
      if (bytes != null)
        'Content-Type': contentType ?? 'application/octet-stream',
      if (etag != null) 'If-None-Match': etag,
    };
    final token = auth ? await store.accessToken : null;
    requireSession?.call();
    if (token != null) headers['Authorization'] = 'Bearer $token';

    // SEGURIDAD: sin redirecciones automáticas. Una redirección podría reenviar el token Bearer a
    // otro servidor; la API no redirige, así que un 3xx se trata como error.
    final request = http.Request(method, uri(path, query))
      ..followRedirects = false
      ..headers.addAll(headers);
    if (bytes != null) {
      request.bodyBytes = bytes;
    } else if (body != null) {
      request.body = jsonEncode(body);
    }

    final http.Response res;
    try {
      res = await http.Response.fromStream(
          await _http.send(request).timeout(ApiConfig.timeout));
    } on TimeoutException {
      throw const ApiException(
        0,
        'Sin respuesta del servidor',
        'El servidor tardó demasiado en responder. Intente de nuevo.',
      );
    } catch (_) {
      throw const ApiException(
        0,
        'Sin conexión',
        'No hay conexión con el servidor. Revise su conexión e intente de nuevo.',
      );
    }

    requireSession?.call();
    if (res.statusCode == 401 &&
        token != null &&
        !reintento &&
        await _renovar(requireSession)) {
      return _send(method, path,
          body: body,
          bytes: bytes,
          contentType: contentType,
          query: query,
          auth: auth,
          reintento: true,
          etag: etag,
          aceptarNoModificado: aceptarNoModificado,
          requireSession: requireSession);
    }
    if (aceptarNoModificado && res.statusCode == 304) {
      return _Respuesta(304, null, etag);
    }
    final data = _decode(res);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return _Respuesta(res.statusCode, data, _etag(res));
    }
    throw _error(res.statusCode, data is Map<String, dynamic> ? data : null);
  }

  static String? _etag(http.Response res) =>
      res.headers['etag'] ?? res.headers['ETag'];

  /// Una sola renovación a la vez aunque fallen varias peticiones juntas.
  Future<bool> _renovar(void Function()? requireSession) {
    final enCurso = _renovando;
    if (enCurso != null) return enCurso;
    final nueva = _renovarAhora(requireSession);
    _renovando = nueva;
    nueva.whenComplete(() => _renovando = null);
    return nueva;
  }

  Future<bool> _renovarAhora(void Function()? requireSession) async {
    try {
      final refresco = await store.refreshToken;
      requireSession?.call();
      if (refresco == null) return false;
      final peticion = http.Request('POST', uri('/auth/refresco'))
        ..followRedirects = false
        ..headers.addAll(
            {'Content-Type': 'application/json', 'Accept': 'application/json'})
        ..body = jsonEncode({'token_refresco': refresco});
      final res = await http.Response.fromStream(
          await _http.send(peticion).timeout(ApiConfig.timeout));
      requireSession?.call();
      final data = _json(res);
      if (res.statusCode != 200 || data == null || data['token'] is! String) {
        await store.clearTokens();
        return false;
      }
      await store.saveTokens(
          access: data['token'] as String,
          refresh: data['token_refresco'] as String?);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// El cuerpo se decodifica siempre como UTF-8 (tildes y eñes de los mensajes).
  static Object? _decode(http.Response res) {
    if (res.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _json(http.Response res) {
    final valor = _decode(res);
    return valor is Map<String, dynamic> ? valor : null;
  }

  static ApiException _error(int status, Map<String, dynamic>? d) {
    final detail = d?['detail'];
    final title = d?['title'];
    final code = d?['codigo'];
    return ApiException(
      status,
      title is String ? title : 'No se pudo completar la solicitud',
      detail is String ? detail : _mensajePorEstado(status),
      code: code is String ? code : null,
    );
  }

  static String _mensajePorEstado(int status) {
    if (status == 401) return 'Su sesión terminó. Inicie sesión de nuevo.';
    if (status == 403) return 'No tiene permiso para realizar esta acción.';
    if (status == 404) return 'No se encontró la información solicitada.';
    if (status == 429) {
      return 'Demasiados intentos. Espere unos minutos e intente de nuevo.';
    }
    if (status == 501) {
      return 'Esta función todavía no está disponible en el servidor.';
    }
    if (status >= 500) {
      return 'El servidor tuvo un problema. Intente de nuevo en unos minutos.';
    }
    return 'No se pudo completar la solicitud.';
  }
}
