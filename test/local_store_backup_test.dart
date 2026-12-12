import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_app/Daten/Modelle/note.dart';
import 'package:notiz_app/Daten/Modelle/saved_view.dart';
import 'package:notiz_app/Daten/Modelle/space.dart';
import 'package:notiz_app/Daten/AppDB/store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late Directory documents;
  late Directory temporary;
  late LocalStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('notiz_app_test_');
    documents = await Directory(p.join(root.path, 'documents')).create();
    temporary = await Directory(p.join(root.path, 'temporary')).create();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return documents.path;
          }
          if (call.method == 'getTemporaryDirectory') {
            return temporary.path;
          }
          throw MissingPluginException('Unexpected method: ${call.method}');
        });
    store = LocalStore();
  });

  tearDown(() async {
    await store.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    await root.delete(recursive: true);
  });

  test('persists notes, widget ids, views, and spaces in SQLite', () async {
    final note = Note(
      id: 'memos/1',
      content: '# Stored #work',
      updated: DateTime.utc(2026, 1, 2),
      dirty: true,
      dirtyFields: {'content'},
      location: const NoteLocation(latitude: 48.1, longitude: 11.5),
    );
    await store.save(
      [note],
      {'memos/1'},
      [const SavedView(id: 'work', name: 'Work', tag: 'work')],
      [const MemoSpace(name: 'spaces/team', title: 'Team')],
      true,
    );

    final loaded = await store.load();

    expect(loaded.notes.single.content, '# Stored #work');
    expect(loaded.notes.single.dirty, isTrue);
    expect(loaded.notes.single.dirtyFields, {'content'});
    expect(loaded.notes.single.location?.latitude, 48.1);
    expect(loaded.widgetIds, {'memos/1'});
    expect(loaded.savedViews.single.name, 'Work');
    expect(loaded.spaces.single.id, 'team');
    expect(loaded.spacesSupported, isTrue);
  });

  test('persists only one copy of each memo relation', () async {
    final duplicate = const MemoRelation(
      memoId: 'memos/1',
      relatedMemoId: 'memos/2',
    );
    final note = Note(
      id: 'memos/1',
      content: 'With relation',
      updated: DateTime.utc(2026, 1, 2),
      relations: [duplicate, duplicate],
    );

    await store.save([note], const {}, const [], const [], null);

    final loaded = await store.load();
    expect(loaded.notes.single.relations, hasLength(1));
  });

  test(
    'backup restores the previous SQLite state and verifies its checksum',
    () async {
      final archive = BackupArchive(store);
      await store.save(
        [
          Note(
            id: 'memos/original',
            content: 'Original',
            updated: DateTime.utc(2026, 1, 2),
          ),
        ],
        {'memos/original'},
        const [],
        const [],
        null,
      );
      final backup = await archive.create();
      addTearDown(() async {
        if (await backup.exists()) await backup.delete();
      });

      await store.save(
        [
          Note(
            id: 'memos/replacement',
            content: 'Replacement',
            updated: DateTime.utc(2026, 1, 3),
          ),
        ],
        {'memos/replacement'},
        const [],
        const [],
        null,
      );
      await archive.import(backup);

      final restored = await store.load();
      expect(restored.notes.map((note) => note.id), ['memos/original']);
      expect(restored.notes.single.content, 'Original');
      expect(restored.widgetIds, {'memos/original'});

      final db = await store.database();
      expect(await db.query('notes'), hasLength(1));
    },
  );

  test(
    'backup import rejects changed data before changing stored data',
    () async {
      final archive = BackupArchive(store);
      await store.save(
        [
          Note(
            id: 'memos/safe',
            content: 'Keep me',
            updated: DateTime.utc(2026, 1, 2),
          ),
        ],
        const {},
        const [],
        const [],
        null,
      );
      final backup = await archive.create();
      addTearDown(() async {
        if (await backup.exists()) await backup.delete();
      });

      final archiveBytes = await backup.readAsBytes();
      final zip = ZipDecoder().decodeBytes(archiveBytes);
      final data = zip.files.singleWhere((file) => file.name == 'data.json');
      final dataJson =
          jsonDecode(utf8.decode(data.content)) as Map<String, dynamic>;
      dataJson['notes'] = [];
      final changedArchive = File(p.join(temporary.path, 'changed.zip'));
      final encoder = ZipEncoder();
      final changedZip = Archive()
        ..addFile(
          ArchiveFile.string(
            'manifest.json',
            utf8.decode(
              zip.files
                  .singleWhere((file) => file.name == 'manifest.json')
                  .content,
            ),
          ),
        )
        ..addFile(ArchiveFile.string('data.json', jsonEncode(dataJson)));
      await changedArchive.writeAsBytes(encoder.encode(changedZip));
      addTearDown(() async {
        if (await changedArchive.exists()) await changedArchive.delete();
      });

      await expectLater(archive.import(changedArchive), throwsFormatException);
      expect((await store.load()).notes.single.content, 'Keep me');
    },
  );
}
