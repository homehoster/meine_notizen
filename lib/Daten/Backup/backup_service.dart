/// Steuert das Erstellen, Ablegen und Aufbewahren von Backups.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart' as p;
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';

import '../language/locales.dart';
import '../Protokoll/log.dart';
import '../AppDB/store.dart';

/// Schreibt Backups in den vom Nutzer gewählten Ordner.
///
/// Zuständig für alles rund um den *Zielort*:
///  - Ordner auswählen und Zugriffsrechte prüfen bzw. freigeben
///  - ZIP schreiben (Android: Storage Access Framework, sonst Dateisystem)
///  - Automatische Backups rotieren (`…_1.zip` = neuestes, `…_n.zip` = ältestes)
///
/// Das ZIP-Format selbst steckt in [BackupArchive]. Der Zustand (gewählter
/// Ordner, Fehlermeldungen, Schalter) bleibt in `AppState`, damit die
/// Oberfläche darauf reagieren kann.
class BackupService {
  BackupService(this._archive);

  final BackupArchive _archive;

  /// Öffnet die Ordnerauswahl. Gibt die URI zurück oder `null` bei Abbruch.
  Future<String?> pickFolder() async {
    if (Platform.isAndroid) {
      final selected = await SafUtil().pickDirectory(
        writePermission: true,
        persistablePermission: true,
      );
      return selected?.uri;
    }
    return (await FilePicker.pickDirectory(
      dialogTitle: tr('backup_pick_folder'),
    ))?.toString();
  }

  /// Prüft Erreichbarkeit und Berechtigung. `null` = alles in Ordnung,
  /// sonst eine anzeigbare Fehlermeldung.
  Future<String?> folderIssue(String uri) async {
    final parsedUri = Uri.tryParse(uri);
    if (parsedUri == null) {
      return tr('backup_folder_invalid');
    }

    if (Platform.isAndroid && parsedUri.scheme == 'content') {
      try {
        if (!await SafUtil().hasPersistedPermission(
          uri,
          checkRead: true,
          checkWrite: true,
        )) {
          return tr('backup_permission_missing');
        }
        await SafUtil().list(uri);
        return null;
      } on PlatformException catch (error) {
        await LogService.log('Backup-Ordner nicht verfügbar: $error');
        return tr('backup_no_access');
      }
    }

    if (parsedUri.scheme == 'file') {
      try {
        if (await Directory(parsedUri.toFilePath()).exists()) return null;
      } on FileSystemException catch (error) {
        await LogService.log('Backup-Ordner nicht verfügbar: $error');
      }
      return tr('backup_folder_gone');
    }

    return tr('backup_folder_unusable');
  }

  /// Gibt die dauerhafte Freigabe eines früheren SAF-Ordners wieder frei.
  Future<void> releasePermission(String oldUri) async {
    try {
      if (await SafUtil().hasPersistedPermission(
        oldUri,
        checkRead: true,
        checkWrite: true,
      )) {
        await SafUtil().releasePersistedPermission(
          oldUri,
          read: true,
          write: true,
        );
      }
    } on PlatformException catch (error) {
      await LogService.log(
        'Vorherige Backup-Ordnerberechtigung konnte nicht freigegeben werden: $error',
      );
    }
  }

  /// Erstellt ein Backup und legt es im Ordner [folderUri] ab.
  ///
  /// - `rotate: true` (automatische Backups): nummerierte Dateien
  ///   `<prefix>_1.zip … <prefix>_<retention>.zip`.
  /// - `rotate: false` (manueller Export): Dateiname mit Zeitstempel.
  Future<void> write({
    required String folderUri,
    required String prefix,
    required int retention,
    bool rotate = false,
  }) async {
    final archive = await _archive.create();
    final name =
        '${prefix}_${DateTime.now().toUtc().microsecondsSinceEpoch}.zip';
    try {
      final uri = Uri.parse(folderUri);
      if (uri.scheme == 'content') {
        if (rotate) {
          await _writeNumberedSafBackup(prefix, archive, folderUri, retention);
        } else {
          await SafStream().pasteLocalFile(
            archive.path,
            folderUri,
            name,
            'application/zip',
          );
        }
      } else if (uri.scheme == 'file') {
        final directory = Directory(uri.toFilePath());
        await directory.create(recursive: true);
        if (rotate) {
          await _writeNumberedLocalBackup(
            prefix,
            archive,
            directory,
            retention,
          );
        } else {
          await archive.copy(p.join(directory.path, name));
        }
      } else {
        throw FormatException(
          tr('backup_invalid_folder_uri', {'uri': folderUri}),
        );
      }
    } finally {
      if (await archive.exists()) await archive.delete();
    }
  }

  /// Rotation im SAF-Ordner: neues Backup zuerst als `.tmp` ablegen, alte
  /// Backups um eine Stelle verschieben, erst dann das neue als `_1.zip`
  /// umbenennen. So bleibt bei einem Abbruch immer ein vollständiges Backup.
  Future<void> _writeNumberedSafBackup(
    String prefix,
    File archive,
    String folderUri,
    int retention,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final pendingName = '${prefix}_pending_$stamp.tmp';
    await SafStream().pasteLocalFile(
      archive.path,
      folderUri,
      pendingName,
      'application/zip',
    );

    final files =
        (await SafUtil().list(folderUri))
            .where(
              (file) =>
                  !file.isDir &&
                  file.name.startsWith('${prefix}_') &&
                  file.name.endsWith('.zip'),
            )
            .toList()
          ..sort((a, b) => _compareBackupNames(a.name, b.name, prefix));
    final retained = files.take(retention - 1).toList();
    for (final old in files.skip(retained.length)) {
      await SafUtil().delete(old.uri, false);
    }

    final staged = <String>[];
    for (var index = 0; index < retained.length; index++) {
      final moved = await SafUtil().rename(
        retained[index].uri,
        false,
        '${prefix}_rotating_${stamp}_$index.tmp',
      );
      staged.add(moved.uri);
    }
    for (var index = 0; index < staged.length; index++) {
      await SafUtil().rename(
        staged[index],
        false,
        '${prefix}_${index + 2}.zip',
      );
    }

    final pending = (await SafUtil().list(
      folderUri,
    )).firstWhere((file) => !file.isDir && file.name == pendingName);
    await SafUtil().rename(pending.uri, false, '${prefix}_1.zip');
  }

  /// Gleiche Rotation wie oben, aber für normale Dateisystem-Ordner.
  Future<void> _writeNumberedLocalBackup(
    String prefix,
    File archive,
    Directory directory,
    int retention,
  ) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final pending = await archive.copy(
      p.join(directory.path, '${prefix}_pending_$stamp.tmp'),
    );
    final files = await directory
        .list()
        .where((entity) {
          return entity is File &&
              p.basename(entity.path).startsWith('${prefix}_') &&
              entity.path.endsWith('.zip');
        })
        .cast<File>()
        .toList();
    files.sort(
      (a, b) =>
          _compareBackupNames(p.basename(a.path), p.basename(b.path), prefix),
    );
    final retained = files.take(retention - 1).toList();
    for (final old in files.skip(retained.length)) {
      await old.delete();
    }

    final staged = <File>[];
    for (var index = 0; index < retained.length; index++) {
      staged.add(
        await retained[index].rename(
          p.join(directory.path, '${prefix}_rotating_${stamp}_$index.tmp'),
        ),
      );
    }
    for (var index = 0; index < staged.length; index++) {
      await staged[index].rename(
        p.join(directory.path, '${prefix}_${index + 2}.zip'),
      );
    }
    await pending.rename(p.join(directory.path, '${prefix}_1.zip'));
  }

  /// Sortiert Backup-Dateinamen: `_1` vor `_2` …, danach alles Übrige
  /// (z. B. alte Zeitstempel-Namen) absteigend.
  int _compareBackupNames(String first, String second, String prefix) {
    final pattern = RegExp('^${RegExp.escape(prefix)}_(\\d+)\\.zip\$');
    final firstNumber = int.tryParse(pattern.firstMatch(first)?.group(1) ?? '');
    final secondNumber = int.tryParse(
      pattern.firstMatch(second)?.group(1) ?? '',
    );
    if (firstNumber != null && secondNumber != null) {
      return firstNumber.compareTo(secondNumber);
    }
    if (firstNumber != null) return -1;
    if (secondNumber != null) return 1;
    return second.compareTo(first);
  }
}
