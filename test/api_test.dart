import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_app/services/api.dart';

void main() {
  group('MemosApi', () {
    test('lists memos across pages and sends authorization headers', () async {
      final requests = <http.Request>[];
      final api = MemosApi.withClient(
        'https://memos.example/',
        'secret-token',
        MockClient((request) async {
          requests.add(request);
          final pageToken = request.url.queryParameters['pageToken'];
          return http.Response(
            jsonEncode(
              pageToken == null
                  ? {
                      'memos': [
                        {
                          'name': 'memos/one',
                          'content': 'First',
                          'updateTime': '2026-01-02T03:04:00Z',
                        },
                      ],
                      'nextPageToken': 'next page',
                    }
                  : {
                      'memos': [
                        {
                          'name': 'memos/two',
                          'content': 'Second',
                          'updateTime': '2026-01-03T03:04:00Z',
                        },
                      ],
                    },
            ),
            200,
          );
        }),
      );

      final notes = await api.list();

      expect(notes.map((note) => note.id), ['one', 'two']);
      expect(requests, hasLength(2));
      expect(requests.first.url.path, '/api/memos');
      expect(requests.first.url.queryParameters['pageSize'], '200');
      expect(requests.first.url.queryParameters['state'], 'NORMAL');
      expect(requests.last.url.queryParameters['pageToken'], 'next page');
      expect(requests.first.headers['Authorization'], 'Bearer secret-token');
    });

    test('converts an unsuccessful response to MemosApiException', () async {
      final api = MemosApi.withClient(
        'https://memos.example',
        '',
        MockClient((_) async => http.Response('not found', 404)),
      );

      await expectLater(
        api.listSpaces(),
        throwsA(
          isA<MemosApiException>()
              .having((error) => error.statusCode, 'statusCode', 404)
              .having((error) => error.message, 'message', 'not found'),
        ),
      );
    });

    test('normalizes base URLs and rejects insecure HTTP by default', () {
      expect(
        MemosApi.normalizeBaseUrl(' memos.example/// '),
        'https://memos.example',
      );
      expect(
        () => MemosApi.normalizeBaseUrl('http://memos.example'),
        throwsFormatException,
      );
      expect(
        MemosApi.normalizeBaseUrl('http://localhost:5230', allowHttp: true),
        'http://localhost:5230',
      );
    });
  });
}
