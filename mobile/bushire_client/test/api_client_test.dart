import 'dart:convert';
import 'dart:typed_data';

import 'package:bushire_client/data/api/api_client.dart';
import 'package:bushire_client/data/api/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  group('ApiClient', () {
    test('unwraps {success, data} envelope and sends guest/lookup headers',
        () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient((request) async {
          captured = request;
          return _json({
            'success': true,
            'data': {'currency': 'TZS', 'ok': 1},
          });
        }),
        guestTokenReader: () async => 'guest-uuid',
        lookupTokenReader: () async => 'lookup-token',
      );

      final data = await client.get('/api/client/settings');

      expect(data, {'currency': 'TZS', 'ok': 1});
      expect(captured.url.toString(), 'https://test.local/api/client/settings');
      expect(captured.headers['X-Guest-Token'], 'guest-uuid');
      expect(captured.headers['X-Guest-Lookup'], 'lookup-token');
      expect(captured.headers.containsKey('Authorization'), isFalse);
    });

    test('attaches Bearer only when token exists and auth is enabled',
        () async {
      final headersSeen = <Map<String, String>>[];
      final client = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient((request) async {
          headersSeen.add(request.headers);
          return _json({
            'success': true,
            'data': {'id': 1},
          });
        }),
        tokenReader: () async => 'secret-token',
      );

      await client.get('/api/client/profile');
      await client.post('/api/client/guest/session', auth: false);

      expect(headersSeen[0]['Authorization'], 'Bearer secret-token');
      expect(headersSeen[1].containsKey('Authorization'), isFalse);
    });

    test('throws ApiException with message and field errors on 422', () async {
      final client = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient((_) async => _json({
              'success': false,
              'message': 'The given data was invalid.',
              'errors': {
                'email': ['The email field is required.'],
                'phone': ['Invalid phone number.'],
              },
            }, status: 422)),
      );

      try {
        await client.post('/api/client/login', body: {'email': ''});
        fail('Expected ApiException');
      } on ApiException catch (e) {
        expect(e.statusCode, 422);
        expect(e.isValidation, isTrue);
        expect(e.message, 'The given data was invalid.');
        expect(e.fieldError('email'), 'The email field is required.');
        expect(e.fieldError('phone'), 'Invalid phone number.');
      }
    });

    test('calls onUnauthorized on 401 only when Bearer was sent', () async {
      var calls = 0;
      Future<http.Response> unauthorized(http.Request _) async => _json(
            {'success': false, 'message': 'Unauthenticated.'},
            status: 401,
          );

      final withToken = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient(unauthorized),
        tokenReader: () async => 'expired-token',
        onUnauthorized: () => calls++,
      );
      await expectLater(
        withToken.get('/api/client/profile'),
        throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)),
      );
      expect(calls, 1);

      final withoutToken = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient(unauthorized),
        onUnauthorized: () => calls++,
      );
      await expectLater(
        withoutToken.get('/api/client/profile', auth: false),
        throwsA(isA<ApiException>()),
      );
      expect(calls, 1, reason: '401 without Bearer must not log the user out');
    });

    test('throws when success is false even with HTTP 200', () async {
      final client = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient((_) async => _json({
              'success': false,
              'message': 'no bookings found',
            })),
      );
      await expectLater(
        client.post('/api/client/guest/lookup/request', body: {'data': 'x'}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', 'no bookings found'),
        ),
      );
    });

    test('getBytes returns raw PDF bytes', () async {
      final bytes = Uint8List.fromList([37, 80, 68, 70, 45, 49]);
      final client = ApiClient(
        baseUrl: 'https://test.local',
        httpClient: MockClient((_) async => http.Response.bytes(
              bytes,
              200,
              headers: {'content-type': 'application/pdf'},
            )),
      );
      final result = await client.getBytes('/api/client/bookings/5/ticket.pdf');
      expect(result, bytes);
    });
  });
}
