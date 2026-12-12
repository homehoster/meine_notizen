import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_app/Daten/Modelle/note.dart';
import 'package:notiz_app/Daten/Modelle/saved_view.dart';
import 'package:notiz_app/Daten/Modelle/space.dart';

void main() {
  group('Note', () {
    test('serializes and restores pending media and dirty fields', () {
      final note = Note(
        id: 'memos/42',
        content: '# Test',
        updated: DateTime.utc(2026, 1, 2, 3, 4),
        pinned: true,
        dirty: true,
        location: const NoteLocation(
          latitude: 48.1,
          longitude: 11.5,
          placeholder: 'Munich',
        ),
        pendingAttachments: [
          PendingAttachment(
            path: '/tmp/photo.jpg',
            filename: 'photo.jpg',
            type: 'image/jpeg',
            size: 123,
          ),
        ],
        dirtyFields: {'content', 'location'},
      );

      final restored = Note.fromJson(note.toJson());

      expect(restored.id, 'memos/42');
      expect(restored.pinned, isTrue);
      expect(restored.dirtyFields, {'content', 'location'});
      expect(restored.location?.placeholder, 'Munich');
      expect(restored.pendingAttachments.single.filename, 'photo.jpg');
    });

    test('relation helpers return the other memo', () {
      const relation = MemoRelation(
        memoId: '1',
        relatedMemoId: '2',
        memoSnippet: 'first',
        relatedMemoSnippet: 'second',
      );

      expect(relation.otherMemoId('1'), '2');
      expect(relation.otherMemoSnippet('1'), 'second');
      expect(relation.toServerJson()['relatedMemo'], {'name': 'memos/2'});
    });

    test('removes matching attachment image reference', () {
      const content =
          'Before\n![Photo](memos/1/file/attachments/image.png)\nAfter';

      expect(
        removeAttachmentImageReferences(
          content,
          'memos/1/file/attachments/image.png',
        ),
        'Before\n\nAfter',
      );
    });
  });

  group('SavedView', () {
    test('matches all configured filters', () {
      final note = Note(
        id: 'memos/1',
        content: 'Important Work',
        updated: DateTime.utc(2026),
        pinned: true,
        tags: ['work'],
        attachments: const [
          NoteAttachment(
            name: 'memos/1/file/attachments/a',
            filename: 'a.txt',
            type: 'text/plain',
          ),
        ],
        location: const NoteLocation(latitude: 1, longitude: 2),
      );
      const view = SavedView(
        id: 'v1',
        name: 'Work',
        textContains: 'important',
        tag: 'work',
        pinned: true,
        hasAttachments: true,
        hasLocation: true,
      );

      expect(view.matches(note), isTrue);
      expect(
        const SavedView(
          id: 'v2',
          name: 'Text',
          textContains: 'missing',
        ).matches(note),
        isFalse,
      );
    });
  });

  test('MemoSpace exposes server resource id', () {
    const space = MemoSpace(name: 'spaces/alpha', title: 'Alpha');
    expect(space.id, 'alpha');
  });
}
