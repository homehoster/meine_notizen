import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../Modelle/note.dart';
import '../Modelle/space.dart';
import '../../API/api.dart';
import '../../core/locales.dart';
import '../../core/log.dart';
import '../AppDB/store.dart';

/// Was der [SyncService] vom Anwendungszustand braucht.
///
/// `AppState` implementiert diese Schnittstelle. So muss der Service weder
/// `AppState` noch Flutter kennen und lässt sich in Tests mit einem
/// einfachen Fake betreiben.
abstract interface class SyncHost {
  bool get configured;
  String get baseUrl;

  /// Neuer API-Client mit den aktuellen Zugangsdaten.
  MemosApiContract get api;

  /// Alle lokalen Notizen. Der Setter ersetzt die Liste nach einem Sync.
  List<Note> get notes;
  set notes(List<Note> value);

  Set<String> get widgetIds;

  set spaces(List<MemoSpace> value);
  set spacesSupported(bool? value);
  set serverVersion(String value);

  bool get syncing;
  set syncing(bool value);

  String? get error;
  set error(String? value);

  /// Speichert den Zustand lokal (SQLite, ggf. automatisches Backup).
  Future<void> persistState();

  /// Benachrichtigt die Oberfläche (entspricht `notifyListeners`).
  void notifyChanged();
}

/// Überträgt lokale Änderungen zum Memos-Server und gleicht den Bestand ab.
///
/// Zwei Wege:
///  - **Einzelne Notiz senden** ([schedulePush], [pushNow], [push]): nach
///    4 s Ruhe, beim Verlassen der Notiz und beim Wechsel in den Hintergrund.
///  - **Vollständiger Abgleich** ([sync]): erst alles Ungesendete senden,
///    dann die Serverliste laden und mit dem lokalen Bestand zusammenführen
///    ([mergeNotes]).
class SyncService {
  SyncService(this._host, this._store);

  /// Zentrale Freigabe für neue Medien-Uploads an den Server.
  /// false = Uploads deaktiviert, true = Uploads aktiviert (Server muss es unterstützen).
  static const bool mediaUploadsEnabled = true;

  final SyncHost _host;
  final LocalStore _store;

  /// Wartezeit nach der letzten Änderung, bevor gesendet wird.
  static const pushDelay = Duration(seconds: 4);

  /// Je Notiz ein Timer; eine neue Änderung setzt ihn zurück.
  final Map<Note, Timer> _pushTimers = {};

  // ---------------------------------------------------------------------------
  // Zeitgesteuertes Senden
  // ---------------------------------------------------------------------------

  /// Plant das Senden [pushDelay] nach der letzten Änderung ein.
  void schedulePush(Note note) {
    if (!_host.configured) return;
    _pushTimers[note]?.cancel();
    _pushTimers[note] = Timer(pushDelay, () {
      _pushTimers.remove(note);
      unawaited(push(note));
    });
  }

  /// Sendet sofort (z. B. beim Verlassen der Notiz), falls etwas offen ist.
  Future<void> pushNow(Note note) async {
    _pushTimers.remove(note)?.cancel();
    if (note.dirty || note.deleted) await push(note);
  }

  /// Sendet alle offenen Notizen sofort (App geht in den Hintergrund).
  Future<void> flushPushes() async {
    cancelAllPushes();
    for (final note in List.of(_host.notes)) {
      if (note.dirty || note.deleted) await push(note);
    }
  }

  /// Verwirft den geplanten Sendevorgang einer Notiz.
  void cancelPush(Note note) => _pushTimers.remove(note)?.cancel();

  /// Verwirft alle geplanten Sendevorgänge (z. B. vor einem Backup-Import).
  void cancelAllPushes() {
    for (final timer in _pushTimers.values) {
      timer.cancel();
    }
    _pushTimers.clear();
  }

  // ---------------------------------------------------------------------------
  // Eine Notiz senden
  // ---------------------------------------------------------------------------

  /// Aktueller Wert eines Feldes – dient dem Vergleich "wurde die Notiz
  /// während des Sendens erneut geändert?".
  dynamic _fieldValue(Note note, String field) => switch (field) {
    'content' => note.content,
    'pinned' => note.pinned,
    'state' => note.state == NoteState.archived ? 'ARCHIVED' : 'NORMAL',
    'visibility' => note.visibility,
    'space' => note.space ?? '',
    'location' => note.location?.toJson(),
    _ => null,
  };

  /// Überträgt eine Notiz zum Server (anlegen, ändern oder löschen).
  ///
  /// Nur Felder aus `note.dirtyFields` werden gesendet. Ändert der Nutzer
  /// währenddessen weiter, bleiben diese Felder markiert und der neuere Stand
  /// wird nach der Ruhezeit erneut gesendet. Bei einem Fehler bleibt die
  /// Notiz `dirty` und wird beim nächsten Sync erneut versucht.
  Future<void> push(Note note) async {
    if (!_host.configured || note.busy) return;
    // Leere, nie gesendete Notizen werden nicht angelegt.
    if (note.isLocal &&
        !note.deleted &&
        note.content.trim().isEmpty &&
        note.pendingAttachments.isEmpty &&
        note.location == null) {
      return;
    }
    final api = _host.api;
    note.busy = true;
    unawaited(_store.markSyncAttempt(note.id));
    var changedMeanwhile = false;
    final dirtyFieldsAtStart = Set<String>.of(note.dirtyFields);
    try {
      if (note.deleted) {
        if (!note.isLocal) await api.delete(note.id);
        _host.notes.remove(note);
      } else {
        // 1. Neue Notiz: erst anlegen, dann die Server-ID übernehmen.
        if (note.isLocal) {
          final sent = note.content;
          final oldId = note.id;
          note.id = await api.create(sent);
          if (_host.widgetIds.remove(oldId)) _host.widgetIds.add(note.id);
          if (note.content == sent) {
            note.dirtyFields.remove('content');
          } else {
            changedMeanwhile = true;
          }
        }

        // 2. Geänderte Felder gesammelt per PATCH senden.
        final fields = <String, dynamic>{};
        for (final field in note.dirtyFields.toList()) {
          switch (field) {
            case 'content':
              fields['content'] = note.content;
            case 'pinned':
              fields['pinned'] = note.pinned;
            case 'state':
              fields['state'] = note.state == NoteState.archived
                  ? 'ARCHIVED'
                  : 'NORMAL';
            case 'visibility':
              fields['visibility'] = note.visibility;
            case 'space':
              fields['space'] = note.space ?? '';
            case 'location':
              fields['location'] = note.location?.toJson();
          }
        }
        if (fields.isNotEmpty) {
          await api.updateMemo(note.id, fields);
          for (final entry in fields.entries) {
            final currentValue = _fieldValue(note, entry.key);
            final sameValue = entry.key == 'location'
                ? jsonEncode(currentValue) == jsonEncode(entry.value)
                : currentValue == entry.value;
            if (sameValue) {
              note.dirtyFields.remove(entry.key);
            } else {
              changedMeanwhile = true;
            }
          }
        }

        // 3. Verknüpfungen zu anderen Notizen.
        if (note.dirtyFields.contains('relations')) {
          final references = note.relations
              .where(
                (relation) =>
                    relation.memoId == note.id && relation.type == 'REFERENCE',
              )
              .toList();
          final sentRelations = jsonEncode(
            references.map((relation) => relation.toServerJson()).toList(),
          );
          await api.setMemoRelations(note.id, references);
          final currentRelations = note.relations
              .where(
                (relation) =>
                    relation.memoId == note.id && relation.type == 'REFERENCE',
              )
              .toList();
          if (jsonEncode(
                currentRelations
                    .map((relation) => relation.toServerJson())
                    .toList(),
              ) ==
              sentRelations) {
            note.dirtyFields.remove('relations');
          } else {
            changedMeanwhile = true;
          }
        }

        // 4. Anhänge: ausstehende Dateien hochladen, dann die komplette
        //    Anhangliste der Notiz setzen.
        if (note.pendingAttachments.isNotEmpty ||
            note.dirtyFields.contains('attachments')) {
          final uploading = List<PendingAttachment>.of(note.pendingAttachments);
          if (mediaUploadsEnabled) {
            for (final pending in uploading) {
              if (pending.uploadedName == null) {
                final uploaded = await api.uploadAttachment(pending);
                pending.uploadedName = uploaded.name;
                note.attachments.add(uploaded);
                await _host.persistState();
              }
            }
          }
          final shouldSaveAttachmentList =
              note.dirtyFields.contains('attachmentList') ||
              (note.dirtyFields.contains('attachments') &&
                  (mediaUploadsEnabled || note.pendingAttachments.isEmpty));
          if (shouldSaveAttachmentList) {
            final attachmentsToSave = List<NoteAttachment>.of(note.attachments);
            await api.setMemoAttachments(note.id, attachmentsToSave);
            if (mediaUploadsEnabled) {
              for (final pending in uploading) {
                if (pending.uploadedName == null) continue;
                final file = File(pending.path);
                if (await file.exists()) await file.delete();
                note.pendingAttachments.remove(pending);
              }
            }
            final attachmentsUnchanged =
                note.attachments.length == attachmentsToSave.length &&
                List.generate(
                  attachmentsToSave.length,
                  (index) =>
                      note.attachments[index].name ==
                      attachmentsToSave[index].name,
                ).every((same) => same);
            if (attachmentsUnchanged) {
              note.dirtyFields.remove('attachmentList');
              if (note.pendingAttachments.isEmpty) {
                note.dirtyFields.remove('attachments');
              }
            } else {
              changedMeanwhile = true;
            }
          }
        }

        // Neue Änderungen, die erst während des Sendens dazukamen?
        if (note.dirtyFields.any(
          (field) => !dirtyFieldsAtStart.contains(field),
        )) {
          changedMeanwhile = true;
        }
        note.dirty =
            note.dirtyFields.isNotEmpty || note.pendingAttachments.isNotEmpty;
      }
      await _store.markNoteSynced(
        note.id,
        serverUpdatedAt: note.updated.toUtc().toIso8601String(),
      );
      _host.error = null;
      await _host.persistState();
    } catch (e) {
      _host.error = '$e';
      unawaited(_store.markSyncError(note.id, '$e'));
      LogService.log('Push fehlgeschlagen (${note.id}): $e');
    } finally {
      note.busy = false;
      _host.notifyChanged();
    }
    if (changedMeanwhile && _host.notes.contains(note)) schedulePush(note);
  }

  // ---------------------------------------------------------------------------
  // Vollständiger Abgleich
  // ---------------------------------------------------------------------------

  /// Liest Serverversion und prüft, ob die Spaces-API existiert.
  ///
  /// Nur HTTP 404/501 bedeuten "nicht unterstützt"; alle anderen Fehler werden
  /// weitergereicht und erscheinen als Sync-Fehler.
  Future<void> _refreshSpacesAndVersion(MemosApiContract api) async {
    try {
      final profile = await api.getInstanceProfile();
      final version = profile['version'] as String? ?? '';
      _host.serverVersion = version;
      await _store.setSyncState('serverVersion', version);
      await _store.setSyncState('serverProfile', jsonEncode(profile));
    } catch (e) {
      LogService.log('Instanzprofil konnte nicht gelesen werden: $e');
      await _store.setSyncState('profileStatus', 'unavailable');
    }
    try {
      final spaces = await api.listSpaces();
      spaces.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
      _host.spaces = spaces;
      _host.spacesSupported = true;
    } on MemosApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 501) {
        _host.spacesSupported = false;
        _host.spaces = [];
      } else {
        rethrow;
      }
    }
  }

  /// Vollständiger Abgleich mit dem Server.
  Future<void> sync() async {
    if (!_host.configured || _host.syncing) return;
    _host.syncing = true;
    _host.error = null;
    _host.notifyChanged();
    LogService.log('Sync gestartet (${_host.baseUrl})');
    try {
      final api = _host.api;
      await _refreshSpacesAndVersion(api);
      // 1. Zuerst alles senden, was lokal noch offen ist.
      for (final note in List.of(_host.notes)) {
        if (note.dirty || note.deleted) await push(note);
      }
      // 2. Normale und archivierte Notizen vom Server holen.
      final normal = await api.list();
      final archived = await api.list(state: 'ARCHIVED');
      final remoteById = <String, Note>{
        for (final note in normal) note.id: note,
        for (final note in archived) note.id: note,
      };
      // 3. Mit dem lokalen Bestand zusammenführen.
      _host.notes = mergeNotes(
        local: _host.notes,
        remote: remoteById.values.toList(),
      );
      await _host.persistState();
      await _store.pruneAttachments();
      LogService.log('Sync fertig: ${_host.notes.length} Notizen');
    } on MemosApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 501) {
        _host.error = tr('sync_blocked');
      } else {
        _host.error = '$e';
      }
      LogService.log('Sync nicht kompatibel: $e');
    } catch (e) {
      _host.error = '$e';
      LogService.log('Sync fehlgeschlagen: $e');
    } finally {
      _host.syncing = false;
      _host.notifyChanged();
    }
  }

  /// Führt Server- und lokalen Bestand zusammen (reine Funktion, ohne I/O).
  ///
  /// Regeln:
  ///  - Nur auf dem Server vorhanden → übernehmen.
  ///  - Auf beiden Seiten, lokal **unverändert** → Serverstand in das vorhandene
  ///    Objekt kopieren (ein geöffneter Editor behält so seine Referenz).
  ///  - Auf beiden Seiten, lokal **geändert/gelöscht** → lokaler Stand bleibt.
  ///  - Lokale, nie gesendete Notiz (`local-…`) → bleibt erhalten.
  ///  - Lokal vorhanden, auf dem Server nicht mehr → entfällt nur, wenn lokal
  ///    unverändert ist; lokal geänderte oder gelöschte Notizen werden für
  ///    einen erneuten Sync erhalten.
  static List<Note> mergeNotes({
    required List<Note> local,
    required List<Note> remote,
  }) {
    final localById = {for (final note in local) note.id: note};
    final merged = <Note>[];
    final remoteIds = <String>{};
    for (final serverNote in remote) {
      remoteIds.add(serverNote.id);
      final current = localById[serverNote.id];
      if (current == null) {
        merged.add(serverNote);
        continue;
      }
      if (!current.dirty && !current.deleted) {
        current.content = serverNote.content;
        current.updated = serverNote.updated;
        current.pinned = serverNote.pinned;
        current.state = serverNote.state;
        current.visibility = serverNote.visibility;
        current.space = serverNote.space;
        current.tags = serverNote.tags;
        current.attachments = serverNote.attachments;
        current.relations = serverNote.relations;
        current.location = serverNote.location;
        current.dirtyFields.clear();
      }
      merged.add(current);
    }
    merged.addAll(
      local.where(
        (note) =>
            note.isLocal ||
            (!remoteIds.contains(note.id) &&
                (note.dirty || note.deleted || note.dirtyFields.isNotEmpty)),
      ),
    );
    return merged;
  }
}
