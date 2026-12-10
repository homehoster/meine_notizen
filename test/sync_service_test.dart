import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_app/models/note.dart';
import 'package:notiz_app/models/space.dart';
import 'package:notiz_app/services/api.dart';
import 'package:notiz_app/services/store.dart';
import 'package:notiz_app/services/sync_service.dart';

class _FakeLocalStore extends LocalStore {
  @override
  Future<void> setSyncState(String key, String value) async {}

  @override
  Future<void> markSyncAttempt(String id) async {}

  @override
  Future<void> markNoteSynced(String id, {String? serverUpdatedAt}) async {}

  @override
  Future<void> pruneAttachments({
    Duration staleAfter = const Duration(days: 30),
  }) async {}
}

class _FakeSyncHost implements SyncHost {
  _FakeSyncHost(this.api, this.notes);

  @override
  final MemosApi api;

  @override
  final String baseUrl = 'https://memos.example';

  @override
  final bool configured = true;

  @override
  List<Note> notes;

  @override
  final Set<String> widgetIds = {};

  @override
  List<MemoSpace> spaces = [];

  @override
  bool? spacesSupported;

  @override
  String serverVersion = '';

  @override
  bool syncing = false;

  @override
  String? error;

  int persistCount = 0;
  int notifyCount = 0;

  @override
  Future<void> persistState() async {
    persistCount++;
  }

  @override
  void notifyChanged() {
    notifyCount++;
  }
}

void main() {
  Note note({
    required String id,
    String content = 'Text',
    bool dirty = false,
    bool deleted = false,
  }) => Note(
    id: id,
    content: content,
    updated: DateTime.utc(2026),
    dirty: dirty,
    deleted: deleted,
  );

  test('mergeNotes adds server-only notes', () {
    final remote = note(id: 'memos/remote');

    final merged = SyncService.mergeNotes(local: [], remote: [remote]);

    expect(merged, [remote]);
  });

  test(
    'mergeNotes keeps reference and applies server state when unchanged',
    () {
      final local = note(id: 'memos/1', content: 'Old');
      final remote = note(id: 'memos/1', content: 'Server')..pinned = true;

      final merged = SyncService.mergeNotes(local: [local], remote: [remote]);

      expect(identical(merged.single, local), isTrue);
      expect(local.content, 'Server');
      expect(local.pinned, isTrue);
    },
  );

  test('mergeNotes keeps dirty local content', () {
    final local = note(id: 'memos/1', content: 'Local', dirty: true);
    final remote = note(id: 'memos/1', content: 'Server');

    final merged = SyncService.mergeNotes(local: [local], remote: [remote]);

    expect(merged.single.content, 'Local');
  });

  test('mergeNotes keeps locally changed note deleted on server', () {
    final local = note(id: 'memos/1', content: 'Unsaved', dirty: true);

    final merged = SyncService.mergeNotes(local: [local], remote: []);

    expect(merged, [local]);
  });

  test('mergeNotes drops unchanged note deleted on server', () {
    final local = note(id: 'memos/1');

    final merged = SyncService.mergeNotes(local: [local], remote: []);

    expect(merged, isEmpty);
  });

  test('mergeNotes keeps never-sent local note', () {
    final local = note(id: 'local-123');

    final merged = SyncService.mergeNotes(local: [local], remote: []);

    expect(merged, [local]);
  });

  test(
    'sync pushes local changes, fetches both states, and persists result',
    () async {
      final requests = <http.Request>[];
      final api = MemosApi.withClient(
        'https://memos.example',
        'token',
        MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/instance/profile') {
            return http.Response(jsonEncode({'version': '1.2.3'}), 200);
          }
          if (request.url.path == '/api/spaces') {
            return http.Response(jsonEncode({'spaces': []}), 200);
          }
          if (request.method == 'PATCH') {
            return http.Response('{}', 200);
          }
          if (request.url.path == '/api/memos') {
            final state = request.url.queryParameters['state'];
            return http.Response(
              jsonEncode({
                'memos': state == 'NORMAL'
                    ? [
                        {
                          'name': 'memos/1',
                          'content': 'Updated locally',
                          'updateTime': '2026-01-02T03:04:00Z',
                        },
                      ]
                    : [],
              }),
              200,
            );
          }
          return http.Response('Unexpected request', 500);
        }),
      );
      final local = note(id: '1', content: 'Updated locally', dirty: true)
        ..dirtyFields.add('content');
      final host = _FakeSyncHost(api, [local]);
      final service = SyncService(host, _FakeLocalStore());

      await service.sync();

      expect(
        requests.any(
          (request) =>
              request.method == 'PATCH' &&
              request.url.queryParameters['updateMask'] == 'content' &&
              (jsonDecode(request.body) as Map<String, dynamic>)['content'] ==
                  'Updated locally',
        ),
        isTrue,
      );
      expect(
        requests
            .where(
              (request) =>
                  request.method == 'GET' && request.url.path == '/api/memos',
            )
            .map((request) => request.url.queryParameters['state']),
        containsAll(['NORMAL', 'ARCHIVED']),
      );
      expect(host.serverVersion, '1.2.3');
      expect(host.spacesSupported, isTrue);
      expect(host.notes, [local]);
      expect(local.dirty, isFalse);
      expect(host.error, isNull);
      expect(host.syncing, isFalse);
      expect(host.persistCount, greaterThanOrEqualTo(2));
      expect(host.notifyCount, 3);
    },
  );
}
