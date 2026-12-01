import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_app/models/note.dart';
import 'package:notiz_app/services/sync_service.dart';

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
}
