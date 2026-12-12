/// Verwaltet lokale und serverseitige Notiz-Anhänge.

import 'dart:io';

import 'package:path/path.dart' as p;

import '../Modelle/note.dart';
import '../../API/api.dart';
import '../language/locales.dart';
import '../Protokoll/log.dart';
import '../AppDB/store.dart';

/// Dateiarbeit rund um Anhänge.
///
/// - Neue Dateien in den app-privaten Ordner `pending_attachments/` kopieren
///   (aus Pfad, Bytes oder Stream) und als [PendingAttachment] zurückgeben.
/// - Lokale Dateien wieder entfernen.
/// - Anhänge vom Server laden und lokal zwischenspeichern.
///
/// Die Notiz selbst (Liste der Anhänge, `dirty`-Markierung, Speichern, Senden)
/// ändert weiterhin `AppState`; dieser Service kennt nur Dateien.
class AttachmentService {
  AttachmentService(this._store);

  final LocalStore _store;

  /// Größtes erlaubtes Einzelobjekt (100 MB).
  static const maxBytes = 100 * 1024 * 1024;

  /// Zieldatei im Pending-Ordner. Der Dateiname wird bereinigt und enthält
  /// Notiz-ID und Zeitstempel, damit er eindeutig bleibt.
  Future<File> _destination(String noteId, String filename) async {
    final directory = await _store.pendingDirectory();
    final safeName = p
        .basename(filename)
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File(
      p.join(
        directory.path,
        '$noteId-${DateTime.now().microsecondsSinceEpoch}-$safeName',
      ),
    );
  }

  /// Kopiert eine vorhandene Datei in den Pending-Ordner.
  Future<PendingAttachment> storeFile({
    required String noteId,
    required String sourcePath,
    required String filename,
    required String type,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException(tr('file_not_found'), sourcePath);
    }
    final size = await source.length();
    if (size > maxBytes) {
      throw FileSystemException(tr('file_too_large'));
    }
    final destination = await _destination(noteId, filename);
    await source.copy(destination.path);
    return PendingAttachment(
      path: destination.path,
      filename: p.basename(filename),
      type: type.isEmpty ? 'application/octet-stream' : type,
      size: size,
    );
  }

  /// Schreibt Bytes (z. B. eine Zeichnung) in den Pending-Ordner.
  Future<PendingAttachment> storeBytes({
    required String noteId,
    required List<int> bytes,
    required String filename,
    required String type,
  }) async {
    if (bytes.length > maxBytes) {
      throw FileSystemException(tr('file_too_large'));
    }
    final destination = await _destination(noteId, filename);
    await destination.writeAsBytes(bytes, flush: true);
    return PendingAttachment(
      path: destination.path,
      filename: p.basename(filename),
      type: type,
      size: bytes.length,
    );
  }

  /// Schreibt einen Byte-Stream in den Pending-Ordner. Bei Fehler oder zu
  /// großer Datei wird die angefangene Datei wieder gelöscht.
  Future<PendingAttachment> storeStream({
    required String noteId,
    required Stream<List<int>> stream,
    required String filename,
    required String type,
  }) async {
    final destination = await _destination(noteId, filename);
    final sink = destination.openWrite();
    var size = 0;
    try {
      await for (final chunk in stream) {
        size += chunk.length;
        if (size > maxBytes) {
          throw FileSystemException(tr('file_too_large'));
        }
        sink.add(chunk);
      }
      await sink.flush();
    } catch (_) {
      await sink.close();
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
    await sink.close();
    return PendingAttachment(
      path: destination.path,
      filename: p.basename(filename),
      type: type.isEmpty ? 'application/octet-stream' : type,
      size: size,
    );
  }

  /// Löscht die lokalen Dateien von noch nicht hochgeladenen Anhängen.
  Future<void> removeFiles(Iterable<PendingAttachment> attachments) async {
    for (final attachment in attachments) {
      final file = File(attachment.path);
      try {
        if (await file.exists()) await file.delete();
      } catch (e) {
        LogService.log('Lokaler Anhang konnte nicht entfernt werden: $e');
      }
    }
  }

  /// Liefert den Inhalt eines Server-Anhangs: erst aus dem lokalen Cache,
  /// sonst per Download (und danach zwischengespeichert).
  Future<List<int>> fetch(String name, MemosApiContract api) async {
    final uid = name.split('/').last;
    final cached = await _store.cachedAttachmentPath(uid);
    if (cached != null) return await File(cached).readAsBytes();
    final bytes = await api.downloadAttachment(uid);
    await _store.cacheDownloadedAttachment(uid, bytes);
    return bytes;
  }
}
