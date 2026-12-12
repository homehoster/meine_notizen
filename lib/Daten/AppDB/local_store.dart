import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../Modelle/note.dart';
import '../Modelle/saved_view.dart';
import '../Modelle/space.dart';
import '../language/locales.dart';
import './local_data.dart';
import './schema.dart';

/// Zugriff auf die lokale SQLite-Datenbank (`notiz_app.sqlite`).
///
/// Aufgaben:
///  - Notizen, Anhänge, Ansichten, Bereiche und Widget-Auswahl laden/speichern
///  - Sync-Metadaten pflegen (`markNoteSynced`, `markSyncError`, …)
///  - Heruntergeladene Anhänge als Dateien zwischenspeichern und aufräumen
///
/// Das Backup-Format (ZIP) liegt bewusst in `backup_archive.dart`. Dafür stellt
/// diese Klasse die benötigten Bausteine öffentlich bereit: [database],
/// [writeData], [waitForPendingWrites], [pendingDirectory],
/// [cleanupUnreferencedFiles] und [fileChecksum].
class LocalStore {
  /// Alle Schreibvorgänge laufen nacheinander durch diese Warteschlange,
  /// damit sich zwei `save()`-Aufrufe nie überholen.
  Future<void> _queue = Future<void>.value();
  Database? _database;

  /// Ordner für vom Server geladene Anhänge (Cache).
  Future<Directory> attachmentsDirectory() async {
    final directory = Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'attachments'),
    );
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  /// Ordner für Dateien, die noch auf den Server hochgeladen werden müssen.
  Future<Directory> pendingDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(root.path, 'pending_attachments'));
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  /// Öffnet die Datenbank beim ersten Aufruf (WAL-Modus, Fremdschlüssel an).
  Future<Database> database() async {
    if (_database != null) return _database!;
    final directory = await getApplicationDocumentsDirectory();
    final database = await openDatabase(
      p.join(directory.path, 'notiz_app.sqlite'),
      version: localSchemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.execute('PRAGMA busy_timeout = 10000');
        await db.execute('PRAGMA journal_mode = WAL');
      },
      onCreate: createLocalSchema,
    );
    _database = database;
    return database;
  }

  /// Lädt den kompletten lokalen Bestand.
  ///
  /// Bekannte Schwäche: Für jede Notiz werden Anhänge, ausstehende Anhänge und
  /// Relationen einzeln abgefragt (N+1-Abfragen). Bei sehr vielen Notizen
  /// ließe sich das mit je einer gesammelten Abfrage beschleunigen.
  Future<LocalData> load() async {
    final db = await database();
    final notes = <Note>[];
    for (final row in await db.query('notes')) {
      final id = row['id'] as String;
      final attachments = await db.query(
        'attachments',
        where: 'note_id = ?',
        whereArgs: [id],
      );
      final pending = await db.query(
        'pending_attachments',
        where: 'note_id = ?',
        whereArgs: [id],
      );
      final relations = await db.query(
        'relations',
        where: 'memo_id = ?',
        whereArgs: [id],
      );
      final location = row['location_json'] as String?;
      notes.add(
        Note(
          id: id,
          content: row['content'] as String,
          updated: DateTime.parse(row['updated_at'] as String),
          pinned: row['pinned'] == 1,
          dirty: row['dirty'] == 1,
          deleted: row['deleted'] == 1,
          state: row['state'] == 'archived'
              ? NoteState.archived
              : NoteState.normal,
          visibility: row['visibility'] as String,
          visibilityBeforeSpace: row['visibility_before_space'] as String?,
          space: row['space'] as String?,
          tags: (jsonDecode(row['tags_json'] as String) as List)
              .whereType<String>()
              .toList(),
          attachments: attachments
              .map(
                (value) => NoteAttachment(
                  name: value['server_uid'] as String? ?? '',
                  filename: value['filename'] as String,
                  type: value['mime_type'] as String,
                  size: value['size'] as int,
                ),
              )
              .toList(),
          pendingAttachments: pending
              .map(
                (value) => PendingAttachment(
                  path: value['local_path'] as String,
                  filename: value['filename'] as String,
                  type: value['mime_type'] as String,
                  size: value['size'] as int,
                  uploadedName: value['uploaded_uid'] as String?,
                ),
              )
              .toList(),
          relations: relations
              .map(
                (value) => MemoRelation(
                  memoId: value['memo_id'] as String,
                  relatedMemoId: value['related_memo_id'] as String,
                  type: value['type'] as String,
                  memoSnippet: value['memo_snippet'] as String?,
                  relatedMemoSnippet: value['related_memo_snippet'] as String?,
                ),
              )
              .toList(),
          location: location == null
              ? null
              : NoteLocation.fromJson(
                  jsonDecode(location) as Map<String, dynamic>,
                ),
          dirtyFields: (jsonDecode(row['dirty_fields_json'] as String) as List)
              .whereType<String>()
              .toSet(),
        ),
      );
    }
    final widgetRows = await db.query('widget_ids');
    final viewRows = await db.query('saved_views');
    final spaceRows = await db.query('spaces');
    return LocalData(
      notes,
      {for (final row in widgetRows) row['note_id'] as String},
      [
        for (final row in viewRows)
          SavedView.fromJson(
            jsonDecode(row['data_json'] as String) as Map<String, dynamic>,
          ),
      ],
      [
        for (final row in spaceRows)
          MemoSpace.fromJson(
            jsonDecode(row['data_json'] as String) as Map<String, dynamic>,
          ),
      ],
      await _getBoolSyncState(db, 'spacesSupported'),
    );
  }

  Future<bool?> _getBoolSyncState(Database db, String key) async {
    final rows = await db.query(
      'sync_state',
      where: 'key = ?',
      whereArgs: [key],
    );
    if (rows.isEmpty || rows.first['value'] == null) return null;
    return rows.first['value'] == 'true';
  }

  /// Speichert den gesamten Bestand.
  ///
  /// Es wird sofort ein JSON-Snapshot erzeugt (spätere Änderungen an den
  /// Objekten beeinflussen den laufenden Schreibvorgang nicht) und dann über
  /// die Warteschlange in einer Transaktion geschrieben.
  Future<void> save(
    List<Note> notes,
    Set<String> widgetIds,
    List<SavedView> savedViews,
    List<MemoSpace> spaces,
    bool? spacesSupported,
  ) {
    final snapshot = <String, dynamic>{
      'notes': notes.map((note) => note.toJson()).toList(),
      'widgetIds': widgetIds.toList(),
      'savedViews': savedViews.map((view) => view.toJson()).toList(),
      'spaces': spaces.map((space) => space.toJson()).toList(),
      'spacesSupported': spacesSupported,
    };
    final result = _queue.then((_) async => writeData(await database(), snapshot));
    _queue = result.catchError((Object _) {});
    return result;
  }

  /// Wartet, bis alle bereits angestoßenen Schreibvorgänge abgeschlossen sind.
  Future<void> waitForPendingWrites() => _queue;

  /// SHA-256-Prüfsumme einer Datei als Hex-Text.
  static Future<String> fileChecksum(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  /// Ersetzt den kompletten Datenbestand in **einer** Transaktion.
  ///
  /// Wird vom normalen Speichern ([save]) und vom Backup-Import verwendet.
  ///  - Ohne `noteRecords` etc. werden Zeilen aus den JSON-Notizen erzeugt
  ///    (Normalfall) und Metadaten aus dem bisherigen Bestand übernommen.
  ///  - Mit `noteRecords`, `attachmentRecords`, `pendingRecords` und
  ///    `syncState` werden die Datenbankzeilen 1:1 aus einem Backup
  ///    wiederhergestellt.
  ///
  /// Bekannte Schwäche: Es werden immer alle Tabellen gelöscht und neu
  /// geschrieben. Gezielte Updates geänderter Notizen wären effizienter.
  Future<void> writeData(Database db, Map<String, dynamic> data) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final noteRecords = data['noteRecords'] as List?;
    final attachmentRecords = data['attachmentRecords'] as List?;
    final pendingRecords = data['pendingRecords'] as List?;
    final cachedNotes = <String, Map<String, Object?>>{};
    for (final row in await db.query('notes')) {
      cachedNotes[row['id'] as String] = row;
    }
    final cachedAttachments = <String, Map<String, Object?>>{};
    for (final row in await db.query('attachments')) {
      final uid = row['server_uid'] as String?;
      if (uid != null) cachedAttachments[uid] = row;
    }
    final cachedPending = <String, Map<String, Object?>>{};
    for (final row in await db.query('pending_attachments')) {
      cachedPending[row['local_path'] as String] = row;
    }

    await db.transaction((tx) async {
      await tx.delete('widget_ids');
      await tx.delete('saved_views');
      await tx.delete('spaces');
      await tx.delete('relations');
      await tx.delete('pending_attachments');
      await tx.delete('attachments');
      await tx.delete('notes');
      if (data.containsKey('syncState')) await tx.delete('sync_state');

      for (final view in data['savedViews'] as List? ?? const []) {
        final value = view as Map<String, dynamic>;
        await tx.insert('saved_views', {
          'id': value['id'],
          'data_json': jsonEncode(value),
          'updated_at': now,
        });
      }
      for (final space in data['spaces'] as List? ?? const []) {
        final value = space as Map<String, dynamic>;
        await tx.insert('spaces', {
          'name': value['name'],
          'data_json': jsonEncode(value),
          'updated_at': now,
        });
      }
      if (!data.containsKey('syncState')) {
        await tx.insert('sync_state', {
          'key': 'spacesSupported',
          'value': data['spacesSupported']?.toString(),
          'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }

      final validNoteIds = <String>{};
      for (final value in data['notes'] as List? ?? const []) {
        final note = value as Map<String, dynamic>;
        final id = note['id'] as String;
        validNoteIds.add(id);
        if (noteRecords == null) {
          final cached = cachedNotes[id];
          await tx.insert('notes', {
            'id': id,
            'content': note['content'] as String? ?? '',
            'created_at': cached?['created_at'] ?? now,
            'updated_at': note['updated'] as String? ?? now,
            'server_updated_at': cached?['server_updated_at'],
            'pinned': note['pinned'] == true ? 1 : 0,
            'dirty': note['dirty'] == true ? 1 : 0,
            'deleted': note['deleted'] == true ? 1 : 0,
            'state': note['state'] as String? ?? 'normal',
            'visibility': note['visibility'] as String? ?? 'PRIVATE',
            'visibility_before_space': note['visibilityBeforeSpace'],
            'space': note['space'],
            'tags_json': jsonEncode(note['tags'] ?? const []),
            'location_json': note['location'] == null
                ? null
                : jsonEncode(note['location']),
            'dirty_fields_json': jsonEncode(note['dirtyFields'] ?? const []),
            'local_revision': (cached?['local_revision'] as int? ?? 0) + 1,
            'server_revision': cached?['server_revision'],
            'sync_status': note['dirty'] == true
                ? 'pending'
                : (cached?['sync_status'] ?? 'synced'),
            'last_sync_attempt_at': cached?['last_sync_attempt_at'],
            'last_sync_error': cached?['last_sync_error'],
          });
        }

        if (attachmentRecords == null) {
          for (final attachment in note['attachments'] as List? ?? const []) {
            final value = attachment as Map<String, dynamic>;
            final uid = value['name'] as String? ?? '';
            final cached = uid.isEmpty ? null : cachedAttachments[uid];
            await tx.insert('attachments', {
              'server_uid': uid.isEmpty ? null : uid,
              'note_id': id,
              'filename': value['filename'] as String? ?? 'Anhang',
              'mime_type':
                  value['type'] as String? ?? 'application/octet-stream',
              'size': value['size'] as int? ?? 0,
              'local_path': cached?['local_path'],
              'sha256': cached?['sha256'],
              'transfer_status': uid.isEmpty
                  ? 'missing'
                  : (cached?['transfer_status'] ?? 'remote'),
              'last_used_at': cached?['last_used_at'],
              'storage_type': 'LOCAL',
              'created_at': now,
              'updated_at': now,
            });
          }
        }
        if (pendingRecords == null) {
          for (final pending
              in note['pendingAttachments'] as List? ?? const []) {
            final value = pending as Map<String, dynamic>;
            final localPath = value['path'] as String;
            final cached = cachedPending[localPath];
            final file = File(localPath);
            final checksum = await file.exists()
                ? await fileChecksum(file)
                : cached?['sha256'];
            await tx.insert('pending_attachments', {
              'note_id': id,
              'local_path': localPath,
              'filename': value['filename'] as String? ?? 'Anhang',
              'mime_type':
                  value['type'] as String? ?? 'application/octet-stream',
              'size': value['size'] as int? ?? 0,
              'sha256': checksum,
              'upload_status': cached?['upload_status'] ?? 'pending',
              'uploaded_uid': value['uploadedName'],
              'upload_attempt_count': cached?['upload_attempt_count'] ?? 0,
              'last_attempt_at': cached?['last_attempt_at'],
              'last_error': cached?['last_error'],
              'created_at': now,
              'updated_at': now,
            });
          }
        }
        for (final relation in note['relations'] as List? ?? const []) {
          final value = relation as Map<String, dynamic>;
          await tx.insert('relations', {
            'memo_id': value['memoId'],
            'related_memo_id': value['relatedMemoId'],
            'type': value['type'] as String? ?? 'REFERENCE',
            'memo_snippet': value['memoSnippet'],
            'related_memo_snippet': value['relatedMemoSnippet'],
          });
        }
      }

      if (noteRecords != null) {
        for (final row in noteRecords) {
          await tx.insert('notes', Map<String, Object?>.from(row as Map));
        }
      }
      if (attachmentRecords != null) {
        for (final row in attachmentRecords) {
          final value = Map<String, Object?>.from(row as Map);
          if (!validNoteIds.contains(value['note_id'])) {
            throw FormatException(tr('backup_attachment_orphan'));
          }
          await tx.insert('attachments', value);
        }
      }
      if (pendingRecords != null) {
        for (final row in pendingRecords) {
          final value = Map<String, Object?>.from(row as Map);
          if (!validNoteIds.contains(value['note_id'])) {
            throw FormatException(tr('backup_upload_orphan'));
          }
          await tx.insert('pending_attachments', value);
        }
      }
      for (final id in data['widgetIds'] as List? ?? const []) {
        if (validNoteIds.contains(id)) {
          await tx.insert('widget_ids', {'note_id': id});
        }
      }
      if (data.containsKey('syncState')) {
        for (final row in data['syncState'] as List? ?? const []) {
          await tx.insert(
            'sync_state',
            Map<String, Object?>.from(row as Map),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }

  /// Löscht Dateien in `attachments/` und `pending_attachments/`, auf die
  /// keine Datenbankzeile mehr verweist (z. B. nach einem Backup-Import).
  Future<void> cleanupUnreferencedFiles() async {
    final db = await database();
    final attachmentPaths = {
      for (final row in await db.query(
        'attachments',
        columns: ['local_path'],
        where: 'local_path IS NOT NULL',
      ))
        row['local_path'] as String,
    };
    final pendingPaths = {
      for (final row in await db.query(
        'pending_attachments',
        columns: ['local_path'],
      ))
        row['local_path'] as String,
    };
    for (final directoryAndPaths in [
      (await attachmentsDirectory(), attachmentPaths),
      (await pendingDirectory(), pendingPaths),
    ]) {
      await for (final entity in directoryAndPaths.$1.list()) {
        if (entity is File && !directoryAndPaths.$2.contains(entity.path)) {
          await entity.delete();
        }
      }
    }
  }

  /// Schreibt einen einzelnen Wert in `sync_state` (z. B. Serverversion).
  Future<void> setSyncState(String key, String value) async {
    final db = await database();
    await db.insert('sync_state', {
      'key': key,
      'value': value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Markiert eine Notiz nach erfolgreichem Senden als synchronisiert.
  Future<void> markNoteSynced(String id, {String? serverUpdatedAt}) async {
    final db = await database();
    await db.update(
      'notes',
      {
        'dirty': 0,
        'sync_status': 'synced',
        'server_updated_at': serverUpdatedAt,
        'last_sync_attempt_at': DateTime.now().toUtc().toIso8601String(),
        'last_sync_error': null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Vermerkt den Beginn eines Sendeversuchs.
  Future<void> markSyncAttempt(String id) async {
    final db = await database();
    await db.update(
      'notes',
      {
        'sync_status': 'syncing',
        'last_sync_attempt_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Vermerkt einen fehlgeschlagenen Sendeversuch samt Fehlertext.
  Future<void> markSyncError(String id, String error) async {
    final db = await database();
    await db.update(
      'notes',
      {
        'sync_status': 'error',
        'last_sync_attempt_at': DateTime.now().toUtc().toIso8601String(),
        'last_sync_error': error,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Legt einen heruntergeladenen Anhang als Datei ab und merkt sich Pfad,
  /// Größe und Prüfsumme in der Tabelle `attachments`.
  Future<void> cacheDownloadedAttachment(
    String serverUid,
    List<int> bytes,
  ) async {
    final safeUid = serverUid
        .split('/')
        .last
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = File(
      p.join((await attachmentsDirectory()).path, '$safeUid.bin'),
    );
    await file.writeAsBytes(bytes, flush: true);
    final now = DateTime.now().toUtc().toIso8601String();
    await (await database()).update(
      'attachments',
      {
        'local_path': file.path,
        'size': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
        'transfer_status': 'downloaded',
        'last_used_at': now,
        'updated_at': now,
      },
      where: 'server_uid = ? OR server_uid LIKE ?',
      whereArgs: [serverUid, '%/${serverUid.split('/').last}'],
    );
  }

  /// Liefert den Pfad eines bereits heruntergeladenen Anhangs (oder `null`).
  Future<String?> cachedAttachmentPath(String serverUid) async {
    final uid = serverUid.split('/').last;
    final db = await database();
    final rows = await db.query(
      'attachments',
      columns: ['server_uid', 'local_path'],
      where: 'server_uid = ? OR server_uid LIKE ?',
      whereArgs: [serverUid, '%/$uid'],
    );
    if (rows.isEmpty) return null;
    final path = rows.first['local_path'] as String?;
    if (path == null || !await File(path).exists()) return null;
    await db.update(
      'attachments',
      {'last_used_at': DateTime.now().toUtc().toIso8601String()},
      where: 'server_uid = ?',
      whereArgs: [rows.first['server_uid']],
    );
    return path;
  }

  /// Entfernt heruntergeladene Anhänge, die länger als [staleAfter] nicht
  /// verwendet wurden. Der Server behält sie; sie werden bei Bedarf neu geladen.
  Future<void> pruneAttachments({
    Duration staleAfter = const Duration(days: 30),
  }) async {
    final db = await database();
    final cutoff = DateTime.now()
        .toUtc()
        .subtract(staleAfter)
        .toIso8601String();
    final rows = await db.query(
      'attachments',
      where:
          'transfer_status = ? AND (last_used_at IS NULL OR last_used_at < ?)',
      whereArgs: ['downloaded', cutoff],
    );
    await db.transaction((tx) async {
      for (final row in rows) {
        final path = row['local_path'] as String?;
        if (path != null) {
          final file = File(path);
          if (await file.exists()) await file.delete();
        }
        await tx.update(
          'attachments',
          {
            'local_path': null,
            'sha256': null,
            'transfer_status': 'remote',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });
    await cleanupUnreferencedFiles();
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
