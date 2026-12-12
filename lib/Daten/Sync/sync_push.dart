part of 'sync_service.dart';

/// Überträgt lokale Notizänderungen an den Server und behandelt Rückmeldungen.

/// Einzelne Notizen zeitgesteuert oder sofort übertragen.
extension SyncPushOperations on SyncService {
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


}
