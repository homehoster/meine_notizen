import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notiz_app/Daten/Modelle/note.dart';
import 'package:notiz_app/Daten/Modelle/space.dart';
import 'package:notiz_app/API/api.dart';
import 'package:notiz_app/Daten/AppDB/store.dart';
import 'package:notiz_app/Daten/Sync/sync_service.dart';

class _FakeLocalStore extends LocalStore {
  @override
  Future<void> setSyncState(String key, String value) async {}

  @override
  Future<void> markSyncAttempt(String id) async {}

  @override
  Future<void> markSyncError(String id, String error) async {}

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

  test('keeps new media local while media uploads are disabled', () async {
    final directory = await Directory.systemTemp.createTemp('notiz_upload_');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final file = File('${directory.path}\\photo.jpg');
    await file.writeAsBytes([1, 2, 3]);
    final requests = <http.Request>[];
    final api = MemosApi.withClient(
      'https://memos.example',
      'token',
      MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      }),
    );
    final local = note(id: '1', dirty: true)
      ..dirtyFields.addAll({'content', 'attachments'})
      ..pendingAttachments.add(
        PendingAttachment(
          path: file.path,
          filename: 'photo.jpg',
          type: 'image/jpeg',
          size: 3,
        ),
      );
    final host = _FakeSyncHost(api, [local]);
    final service = SyncService(host, _FakeLocalStore());

    await service.push(local);

    expect(
      requests.any(
        (request) => request.url.path.endsWith('attachments:upload'),
      ),
      isFalse,
    );
    expect(
      requests.any((request) => request.url.path.endsWith('/attachments')),
      isFalse,
    );
    expect(local.pendingAttachments, hasLength(1));
    expect(local.dirtyFields, contains('attachments'));
    expect(local.dirty, isTrue);
    expect(host.error, isNull);
  });

  test(
    'still syncs server attachment removals while media uploads are disabled',
    () async {
      final requests = <http.Request>[];
      final api = MemosApi.withClient(
        'https://memos.example',
        'token',
        MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 200);
        }),
      );
      final local = note(id: '1', dirty: true)
        ..attachments.add(
          const NoteAttachment(
            name: 'attachments/kept',
            filename: 'kept.jpg',
            type: 'image/jpeg',
          ),
        )
        ..pendingAttachments.add(
          PendingAttachment(
            path: 'local-photo.jpg',
            filename: 'new.jpg',
            type: 'image/jpeg',
            size: 3,
          ),
        )
        ..dirtyFields.addAll({'attachments', 'attachmentList'});
      final host = _FakeSyncHost(api, [local]);
      final service = SyncService(host, _FakeLocalStore());

      await service.push(local);

      final attachmentRequest = requests.singleWhere(
        (request) => request.url.path.endsWith('/attachments'),
      );
      final body = jsonDecode(attachmentRequest.body) as Map<String, dynamic>;
      expect(body['attachments'], [
        {
          'name': 'attachments/kept',
          'filename': 'kept.jpg',
          'type': 'image/jpeg',
          'size': 0,
        },
      ]);
      expect(
        requests.any(
          (request) => request.url.path.endsWith('attachments:upload'),
        ),
        isFalse,
      );
      expect(local.pendingAttachments, hasLength(1));
      expect(local.dirtyFields, contains('attachments'));
      expect(local.dirtyFields, isNot(contains('attachmentList')));
      expect(host.error, isNull);
    },
  );
}
