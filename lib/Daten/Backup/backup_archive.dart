import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/locales.dart';
import '../AppDB/local_store.dart';

/// Backup-Format: erzeugt und liest die versionierte ZIP-Datei.
///
/// Aufbau des Archivs:
/// ```text
/// manifest.json                 – Format, Version, Prüfsummen, Dateiliste
/// data.json                     – Notizen, Ansichten, Bereiche, DB-Zeilen
/// files/attachment-<id>.bin     – heruntergeladene Anhänge
/// files/pending-<id>.bin        – noch hochzuladende Dateien
/// ```
/// Wohin die ZIP-Datei geschrieben wird (SAF-Ordner, Rotation, …), regelt
/// `BackupService`. Diese Klasse kennt nur das Archiv selbst.
class BackupArchive {
  BackupArchive(this.store);

  final LocalStore store;

  /// Erstellt ein Backup als temporäre ZIP-Datei und gibt sie zurück.
  /// Der Aufrufer muss die Datei nach dem Kopieren löschen.
  Future<File> create() async {
    await store.waitForPendingWrites();
    final db = await store.database();
    final local = await store.load();
    final attachmentRows = await db.query('attachments');
    final pendingRows = await db.query('pending_attachments');
    final pendingIdByPath = {
      for (final row in pendingRows)
        row['local_path'] as String: row['id'] as int,
    };
    final backupFiles = <Map<String, dynamic>>[];
    // Absolute Pfade des Geräts gehören nicht ins Backup: Sie werden durch
    // Platzhalter (`pending:<id>`, `bundle:<entry>`) ersetzt und beim Import
    // wieder aufgelöst.
    final dataNotes = local.notes.map((note) {
      final value = note.toJson();
      for (final raw in value['pendingAttachments'] as List) {
        final item = raw as Map<String, dynamic>;
        final id = pendingIdByPath[item['path']];
        if (id == null) {
          throw StateError(tr('backup_pending_unregistered'));
        }
        item['path'] = 'pending:$id';
      }
      return value;
    }).toList();

    final safeAttachmentRows = <Map<String, dynamic>>[];
    for (final row in attachmentRows) {
      final value = Map<String, dynamic>.from(row);
      final path = value['local_path'] as String?;
      if (path != null && await File(path).exists()) {
        final file = File(path);
        final size = await file.length();
        if (size > 100 * 1024 * 1024) {
          throw FileSystemException(tr('backup_local_attachment_large'), path);
        }
        final entry = 'files/attachment-${value['id']}.bin';
        final checksum = await LocalStore.fileChecksum(file);
        value['local_path'] = 'bundle:$entry';
        value['sha256'] = checksum;
        backupFiles.add({
          'table': 'attachments',
          'id': value['id'],
          'entry': entry,
          'sha256': checksum,
          'size': size,
        });
      } else {
        // Nicht lokal vorhanden: Als Serverreferenz sichern.
        value['local_path'] = null;
        if (value['transfer_status'] == 'downloaded') {
          value['transfer_status'] = 'remote';
        }
      }
      safeAttachmentRows.add(value);
    }
    final safePendingRows = <Map<String, dynamic>>[];
    for (final row in pendingRows) {
      final value = Map<String, dynamic>.from(row);
      final path = value['local_path'] as String;
      final file = File(path);
      if (!await file.exists()) {
        throw FileSystemException(tr('backup_pending_missing'), path);
      }
      final id = value['id'] as int;
      final entry = 'files/pending-$id.bin';
      final checksum = await LocalStore.fileChecksum(file);
      final size = await file.length();
      if (size > 100 * 1024 * 1024) {
        throw FileSystemException(tr('backup_pending_attachment_large'), path);
      }
      value['local_path'] = 'pending:$id';
      value['sha256'] = checksum;
      backupFiles.add({
        'table': 'pending_attachments',
        'id': id,
        'entry': entry,
        'sha256': checksum,
        'size': size,
      });
      safePendingRows.add(value);
    }

    final data = <String, dynamic>{
      'formatVersion': 1,
      'notes': dataNotes,
      'noteRecords': await db.query('notes'),
      'widgetIds': local.widgetIds.toList(),
      'savedViews': local.savedViews.map((view) => view.toJson()).toList(),
      'spaces': local.spaces.map((space) => space.toJson()).toList(),
      'spacesSupported': local.spacesSupported,
      'attachmentRecords': safeAttachmentRows,
      'pendingRecords': safePendingRows,
      'syncState': await db.query('sync_state'),
    };
    final dataBytes = utf8.encode(jsonEncode(data));
    final totalBytes = backupFiles.fold<int>(
      dataBytes.length,
      (total, file) => total + (file['size'] as int),
    );
    if (totalBytes > 2 * 1024 * 1024 * 1024) {
      throw FormatException(tr('backup_too_large_future'));
    }
    final manifest = <String, dynamic>{
      'format': 'notiz_app_backup',
      'formatVersion': 1,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'dataSha256': sha256.convert(dataBytes).toString(),
      'files': backupFiles,
    };
    final temp = await getTemporaryDirectory();
    final output = File(
      p.join(
        temp.path,
        'notiz_app_backup_${DateTime.now().microsecondsSinceEpoch}.zip',
      ),
    );
    final encoder = ZipFileEncoder();
    encoder.create(output.path);
    try {
      encoder.addArchiveFile(
        ArchiveFile.string('manifest.json', jsonEncode(manifest)),
      );
      encoder.addArchiveFile(
        ArchiveFile('data.json', dataBytes.length, dataBytes),
      );
      for (final item in backupFiles) {
        final table = item['table'] as String;
        final id = item['id'] as int;
        final rows = table == 'attachments' ? attachmentRows : pendingRows;
        final row = rows.firstWhere((candidate) => candidate['id'] == id);
        await encoder.addFile(
          File(row['local_path'] as String),
          item['entry'] as String,
          ZipFileEncoder.store,
        );
      }
      await encoder.close();
      return output;
    } catch (_) {
      await output.delete().catchError((Object _) => output);
      rethrow;
    }
  }

  /// Ersetzt den lokalen Bestand durch den Inhalt der ZIP-Datei.
  ///
  /// Ablauf: Archiv prüfen (Pfade, Größen, Duplikate, Prüfsummen) →
  /// Dateien in einen Staging-Ordner entpacken → an den Zielort kopieren →
  /// Datenbank in einer Transaktion ersetzen → nicht mehr referenzierte
  /// Dateien löschen. Schlägt etwas fehl, werden bereits kopierte Dateien
  /// wieder entfernt. Daten auf dem Memos-Server bleiben unberührt.
  Future<void> import(File archiveFile) async {
    await store.waitForPendingWrites();
    if (await archiveFile.length() > 2 * 1024 * 1024 * 1024) {
      throw FormatException(tr('backup_too_large'));
    }
    final input = InputFileStream(archiveFile.path);
    try {
      final archive = ZipDecoder().decodeStream(input, verify: true);
      final entries = <String, ArchiveFile>{};
      var uncompressedSize = 0;
      for (final entry in archive.files) {
        if (!entry.isFile ||
            entry.name.startsWith('/') ||
            entry.name.contains(r'\') ||
            entry.name.split('/').contains('..')) {
          throw FormatException(tr('backup_bad_paths'));
        }
        uncompressedSize += entry.size;
        if (uncompressedSize > 2 * 1024 * 1024 * 1024) {
          throw FormatException(tr('backup_unpacked_too_large'));
        }
        if (entries.containsKey(entry.name)) {
          throw FormatException(tr('backup_duplicates'));
        }
        entries[entry.name] = entry;
      }
      final manifestFile = entries['manifest.json'];
      final dataFile = entries['data.json'];
      if (manifestFile == null ||
          dataFile == null ||
          manifestFile.size > 1024 * 1024 ||
          dataFile.size > 100 * 1024 * 1024) {
        throw FormatException(tr('backup_incomplete'));
      }
      final manifest =
          jsonDecode(utf8.decode(manifestFile.content)) as Map<String, dynamic>;
      if (manifest['format'] != 'notiz_app_backup' ||
          manifest['formatVersion'] != 1) {
        throw FormatException(tr('backup_format_unsupported'));
      }
      final dataBytes = dataFile.content;
      if (sha256.convert(dataBytes).toString() != manifest['dataSha256']) {
        throw FormatException(tr('backup_data_checksum'));
      }
      final data = jsonDecode(utf8.decode(dataBytes)) as Map<String, dynamic>;
      if (data['formatVersion'] != 1 ||
          data['notes'] is! List ||
          data['widgetIds'] is! List ||
          data['savedViews'] is! List ||
          data['spaces'] is! List ||
          data['attachmentRecords'] is! List ||
          data['pendingRecords'] is! List) {
        throw FormatException(tr('backup_data_invalid'));
      }

      final temp = await getTemporaryDirectory();
      final staging = await Directory(
        p.join(
          temp.path,
          'notiz_import_${DateTime.now().microsecondsSinceEpoch}',
        ),
      ).create();
      final extracted = <String, File>{};
      final createdFiles = <File>[];
      var committed = false;
      try {
        final listedEntries = <String>{'manifest.json', 'data.json'};
        for (final raw in manifest['files'] as List? ?? const []) {
          final item = raw as Map<String, dynamic>;
          final table = item['table'];
          final id = item['id'];
          final expectedName = table == 'attachments'
              ? 'files/attachment-$id.bin'
              : 'files/pending-$id.bin';
          final entryName = item['entry'];
          if ((table != 'attachments' && table != 'pending_attachments') ||
              id is! int ||
              entryName != expectedName ||
              !listedEntries.add(entryName as String)) {
            throw FormatException(tr('backup_ref_invalid'));
          }
          final entry = entries[entryName];
          if (entry == null ||
              entry.size > 100 * 1024 * 1024 ||
              entry.size != item['size']) {
            throw FormatException(tr('backup_attachment_missing'));
          }
          final file = File(p.join(staging.path, '${table}_$id.bin'));
          await file.writeAsBytes(entry.content, flush: true);
          if (await LocalStore.fileChecksum(file) != item['sha256']) {
            throw FormatException(tr('backup_attachment_checksum'));
          }
          extracted[entryName] = file;
        }
        if (entries.keys.any((name) => !listedEntries.contains(name))) {
          throw FormatException(tr('backup_undeclared'));
        }

        final attachmentDirectory = await store.attachmentsDirectory();
        final pendingDirectory = await store.pendingDirectory();
        final attachmentRecords = <Map<String, dynamic>>[];
        for (final raw in data['attachmentRecords'] as List) {
          final row = Map<String, dynamic>.from(raw as Map);
          final bundlePath = row['local_path'] as String?;
          if (bundlePath != null) {
            if (!bundlePath.startsWith('bundle:')) {
              throw FormatException(tr('backup_attachment_path_invalid'));
            }
            final stagedFile =
                extracted[bundlePath.substring('bundle:'.length)];
            if (stagedFile == null) {
              throw FormatException(tr('backup_local_file_missing'));
            }
            final destination = File(
              p.join(
                attachmentDirectory.path,
                'restored-${row['id']}-${DateTime.now().microsecondsSinceEpoch}.bin',
              ),
            );
            await stagedFile.copy(destination.path);
            createdFiles.add(destination);
            row['local_path'] = destination.path;
          }
          attachmentRecords.add(row);
        }

        final pendingRecords = <Map<String, dynamic>>[];
        final pendingPathById = <int, String>{};
        for (final raw in data['pendingRecords'] as List) {
          final row = Map<String, dynamic>.from(raw as Map);
          final id = row['id'] as int;
          if (row['local_path'] != 'pending:$id') {
            throw FormatException(tr('backup_upload_path_invalid'));
          }
          final stagedFile = extracted['files/pending-$id.bin'];
          if (stagedFile == null) {
            throw FormatException(tr('backup_pending_file_missing'));
          }
          final filename = p.basename(row['filename'] as String);
          final destination = File(
            p.join(
              pendingDirectory.path,
              'restored-$id-${DateTime.now().microsecondsSinceEpoch}-$filename',
            ),
          );
          await stagedFile.copy(destination.path);
          createdFiles.add(destination);
          row['local_path'] = destination.path;
          pendingPathById[id] = destination.path;
          pendingRecords.add(row);
        }

        final notes = <Map<String, dynamic>>[];
        for (final raw in data['notes'] as List) {
          final note = Map<String, dynamic>.from(raw as Map);
          for (final rawPending
              in note['pendingAttachments'] as List? ?? const []) {
            final pending = rawPending as Map<String, dynamic>;
            final token = pending['path'] as String;
            if (!token.startsWith('pending:')) {
              throw FormatException(tr('backup_upload_path_invalid'));
            }
            final id = int.tryParse(token.substring('pending:'.length));
            final path = id == null ? null : pendingPathById[id];
            if (path == null) {
              throw FormatException(tr('backup_upload_unassigned'));
            }
            pending['path'] = path;
          }
          notes.add(note);
        }

        await store.writeData(await store.database(), {
          ...data,
          'notes': notes,
          'noteRecords': data['noteRecords'] as List? ?? const [],
          'attachmentRecords': attachmentRecords,
          'pendingRecords': pendingRecords,
        });
        committed = true;
        await store.cleanupUnreferencedFiles();
      } catch (_) {
        if (!committed) {
          for (final file in createdFiles) {
            if (await file.exists()) await file.delete();
          }
        }
        rethrow;
      } finally {
        await staging.delete(recursive: true);
      }
    } finally {
      input.closeSync();
    }
  }
}
