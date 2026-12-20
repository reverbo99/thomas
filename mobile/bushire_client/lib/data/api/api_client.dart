import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../core/config/api_config.dart';
import '../../core/network/trusted_roots.dart';
import '../../core/strings.dart';
import 'api_exception.dart';

typedef TokenReader = Future<String?> Function();
typedef UnauthorizedHandler = FutureOr<void> Function();

/// HTTP client for the HISGC JSON APIs.
///
/// - `baseUrl` is the API origin (e.g. `https://ticket.hisgc.net`); paths are
///   passed with their full path (`/api/client/...`,
///   `/api/special-hire/customer/...`).
/// - Attaches `Authorization: Bearer` only when a token exists.
/// - Attaches `X-Guest-Token` / `X-Guest-Lookup` when present.
/// - Unwraps the Laravel `{success, data}` envelope and maps failures to
///   [ApiException].
class ApiClient {
  ApiClient({
    http.Client? httpClient,
    String? baseUrl,
    TokenReader? tokenReader,
    TokenReader? guestTokenReader,
    TokenReader? lookupTokenReader,
    this.onUnauthorized,
    this.timeout = const Duration(seconds: 20),
  })  : _http = httpClient ?? _createDefaultClient(),
        baseUrl = baseUrl ?? ApiConfig.root,
        _tokenReader = tokenReader,
        _guestTokenReader = guestTokenReader,
        _lookupTokenReader = lookupTokenReader;

  /// Builds the production HTTP client with system roots plus the public
  /// SSL.com root used by `ticket.hisgc.net`, so devices with older trust
  /// stores can complete the TLS handshake.
  static http.Client _createDefaultClient() {
    final context = SecurityContext(withTrustedRoots: true);
    try {
      context.setTrustedCertificatesBytes(
        utf8.encode(sslComTlsRsaRootCa2022Pem),
      );
    } catch (e) {
      // If the root is already present (or cannot be parsed), fall back to the
      // system trust store only.
      developer.log('Could not add extra root certificate: $e', name: 'ApiClient');
    }
    return IOClient(HttpClient(context: context));
  }

  final http.Client _http;
  final String baseUrl;
  final TokenReader? _tokenReader;
  final TokenReader? _guestTokenReader;
  final TokenReader? _lookupTokenReader;
  final Duration timeout;

  /// Invoked on HTTP 401 only when a Bearer token was sent.
  UnauthorizedHandler? onUnauthorized;

  Uri _uri(String path, [Map<String, String>? query]) {
    final normalized = path.startsWith('/') ? path : '/$path';
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$base$normalized');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      ...query,
    });
  }

  Future<Map<String, String>> _headers({
    required bool auth,
    required bool bearer,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (auth && _tokenReader != null) {
      final token = await _tokenReader();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    if (_guestTokenReader != null) {
      final guest = await _guestTokenReader();
      if (guest != null && guest.isNotEmpty) {
        headers['X-Guest-Token'] = guest;
      }
    }
    if (_lookupTokenReader != null) {
      final lookup = await _lookupTokenReader();
      if (lookup != null && lookup.isNotEmpty) {
        headers['X-Guest-Lookup'] = lookup;
      }
    }
    return headers;
  }

  Future<http.Response> _withTimeout(Future<http.Response> future) {
    return future.timeout(timeout);
  }

  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool auth = true,
  }) async {
    var bearerSent = false;
    return _send(() async {
      final headers = await _headers(auth: auth, bearer: auth);
      bearerSent = headers.containsKey('Authorization');
      return _withTimeout(_http.get(_uri(path, query), headers: headers));
    }, bearerSent: () => bearerSent);
  }

  Future<dynamic> post(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool auth = true,
  }) async {
    var bearerSent = false;
    return _send(() async {
      final headers = await _headers(auth: auth, bearer: auth);
      bearerSent = headers.containsKey('Authorization');
      return _withTimeout(_http.post(
        _uri(path, query),
        headers: headers,
        body: body == null ? null : jsonEncode(body),
      ));
    }, bearerSent: () => bearerSent);
  }

  Future<dynamic> put(
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    var bearerSent = false;
    return _send(() async {
      final headers = await _headers(auth: auth, bearer: auth);
      bearerSent = headers.containsKey('Authorization');
      return _withTimeout(_http.put(
        _uri(path),
        headers: headers,
        body: body == null ? null : jsonEncode(body),
      ));
    }, bearerSent: () => bearerSent);
  }

  Future<dynamic> delete(
    String path, {
    bool auth = true,
  }) async {
    var bearerSent = false;
    return _send(() async {
      final headers = await _headers(auth: auth, bearer: auth);
      bearerSent = headers.containsKey('Authorization');
      return _withTimeout(_http.delete(_uri(path), headers: headers));
    }, bearerSent: () => bearerSent);
  }

  /// GET binary (e.g. PDF ticket/receipt). Does not [jsonDecode] successful
  /// non-JSON bodies; error envelopes are still parsed.
  Future<Uint8List> getBytes(
    String path, {
    Map<String, String>? query,
    bool auth = true,
  }) async {
    late http.Response response;
    var bearerSent = false;
    try {
      final headers = await _headers(auth: auth, bearer: auth);
      bearerSent = auth && (headers.containsKey('Authorization'));
      headers['Accept'] = 'application/pdf, application/octet-stream, */*';
      response = await _withTimeout(
        _http.get(_uri(path, query), headers: headers),
      );
    } on TimeoutException catch (e, st) {
      _log('API bytes request timed out: $e', e, st);
      throw ApiException(message: AppStrings.requestTimedOut);
    } on SocketException catch (e, st) {
      _log('API bytes socket failure: $e', e, st);
      throw ApiException(message: _networkFailureMessage(e));
    } on http.ClientException catch (e, st) {
      _log('API bytes client failure: $e', e, st);
      throw ApiException(message: _networkFailureMessage(e));
    } catch (e, st) {
      _log('API bytes network failure: $e', e, st);
      throw ApiException(message: _networkFailureMessage(e));
    }

    final status = response.statusCode;
    final contentType = response.headers['content-type'] ?? '';
    final looksJson = contentType.contains('application/json') ||
        (response.bodyBytes.isNotEmpty &&
            response.body.trimLeft().startsWith('{'));

    if (status == 401) {
      if (bearerSent) await onUnauthorized?.call();
      if (looksJson) {
        await _parseResponse(response, bearerSent: bearerSent);
      }
      throw ApiException(message: 'Unauthorized', statusCode: status);
    }

    final okHttp = status >= 200 && status < 300;
    if (!okHttp || looksJson) {
      await _parseResponse(response, bearerSent: bearerSent);
      throw ApiException(
        message: 'Request failed',
        statusCode: status,
      );
    }

    return response.bodyBytes;
  }

  Future<dynamic> _send(
    Future<http.Response> Function() request, {
    bool Function()? bearerSent,
  }) async {
    late http.Response response;
    try {
      response = await request();
    } on TimeoutException catch (e, st) {
      _log('API request timed out: $e', e, st);
      throw ApiException(message: AppStrings.requestTimedOut);
    } on SocketException catch (e, st) {
      _log('API socket failure: $e', e, st);
      throw ApiException(message: _networkFailureMessage(e));
    } on http.ClientException catch (e, st) {
      _log('API client failure: $e', e, st);
      throw ApiException(message: _networkFailureMessage(e));
    } catch (e, st) {
      _log('API network failure: $e', e, st);
      throw ApiException(message: _networkFailureMessage(e));
    }

    return _parseResponse(response, bearerSent: bearerSent?.call() ?? false);
  }

  static void _log(String message, Object error, StackTrace st) {
    developer.log(message, name: 'ApiClient', error: error, stackTrace: st);
  }

  static String _networkFailureMessage(Object error) {
    final text = error.toString().toLowerCase();
    final isDns = text.contains('failed host lookup') ||
        text.contains('no address associated with hostname') ||
        (error is SocketException && error.osError?.errorCode == 7);
    if (isDns) {
      return AppStrings.apiHostUnreachable(ApiConfig.root);
    }
    return AppStrings.networkUnavailable;
  }

  Future<dynamic> _parseResponse(
    http.Response response, {
    bool bearerSent = false,
  }) async {
    final status = response.statusCode;
    dynamic decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        throw ApiException(
          message: 'Invalid server response',
          statusCode: status,
        );
      }
    }

    final map = decoded is Map<String, dynamic> ? decoded : null;
    final success = map?['success'];
    final message = map?['message']?.toString();
    final errors = _parseErrors(map?['errors']);

    if (status == 401) {
      if (bearerSent) {
        await onUnauthorized?.call();
      }
      throw ApiException(
        message: message ?? 'Unauthorized',
        statusCode: status,
        errors: errors,
      );
    }

    if (status == 403) {
      throw ApiException(
        message: message ?? 'Forbidden',
        statusCode: status,
        errors: errors,
      );
    }

    if (status == 404) {
      throw ApiException(
        message: message ?? 'Not found',
        statusCode: status,
        errors: errors,
      );
    }

    if (status == 409) {
      throw ApiException(
        message: message ?? 'Request conflicts with current state',
        statusCode: status,
        errors: errors,
      );
    }

    if (status == 422) {
      throw ApiException(
        message: message ?? _firstError(errors) ?? 'Validation failed',
        statusCode: status,
        errors: errors,
      );
    }

    if (status == 429) {
      throw ApiException(
        message: message ?? 'Too many attempts. Please try again later.',
        statusCode: status,
        errors: errors,
      );
    }

    final okHttp = status >= 200 && status < 300;
    if (!okHttp || success == false) {
      throw ApiException(
        message: message ?? _firstError(errors) ?? 'Request failed',
        statusCode: status,
        errors: errors,
      );
    }

    // Prefer `data` when present; otherwise return full map / decoded body.
    if (map != null && map.containsKey('data')) {
      return map['data'];
    }
    return decoded;
  }

  static String? _firstError(Map<String, List<String>>? errors) {
    if (errors == null || errors.isEmpty) return null;
    for (final list in errors.values) {
      if (list.isNotEmpty) return list.first;
    }
    return null;
  }

  static Map<String, List<String>>? _parseErrors(dynamic raw) {
    if (raw is! Map) return null;
    final out = <String, List<String>>{};
    raw.forEach((key, value) {
      if (value is List) {
        out[key.toString()] =
            value.map((e) => e.toString()).toList(growable: false);
      } else if (value != null) {
        out[key.toString()] = [value.toString()];
      }
    });
    return out.isEmpty ? null : out;
  }

  void close() => _http.close();
}
