part of 'app_state.dart';

/// Zustandsoperationen rund um Notizen, Bearbeitung und Notizlisten.

/// Erstellen, Bearbeiten, Löschen und Anhänge von Notizen.
extension AppStateNotes on AppState {
  Future<Note> create() async {
    final note = Note(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      content: '',
      updated: DateTime.now(),
      dirty: true,
    );
    notes.add(note);
    await this._persist();
    notifyListeners();
    return note;
  }

  /// Verwirft eine neue Notiz ohne Inhalt.
  Future<void> discardIfEmpty(Note note) async {
    if (note.isLocal &&
        note.content.trim().isEmpty &&
        note.pendingAttachments.isEmpty &&
        note.location == null) {
      _sync.cancelPush(note);
      notes.remove(note);
      await this._persist();
      notifyListeners();
    }
  }

  /// Speichert geänderten Text lokal und plant das Senden ein.
  Future<void> saveContent(Note note, String content) async {
    if (note.deleted || note.content == content) return;
    note.content = content;
    note.tags = _extractTags(content);
    note.updated = DateTime.now();
    note.dirty = true;
    note.dirtyFields.add('content');
    await this._persist();
    if (!notes.contains(note)) return;
    notifyListeners();
    _schedulePush(note);
  }

  /// Beim Verlassen einer Notiz: lokal sichern, leere neue Notiz verwerfen,
  /// sonst sofort senden.
  Future<void> finishEditing(Note note, String content) async {
    await saveContent(note, content);
    await discardIfEmpty(note);
    if (notes.contains(note)) await pushNow(note);
  }

  Future<void> deleteNote(Note note) async {
    _sync.cancelPush(note);
    note.deleted = true;
    note.dirty = true;
    widgetIds.remove(note.id);
    if (note.isLocal) notes.remove(note);
    await this._persist();
    notifyListeners();
    await _attachments.removeFiles(note.pendingAttachments);
    if (!note.isLocal) unawaited(_sync.push(note));
  }

  Future<void> setPinned(Note note, bool value) =>
      this._updateNoteField(note, 'pinned', () => note.pinned = value);

  Future<void> archive(Note note) =>
      this._updateNoteField(note, 'state', () => note.state = NoteState.archived);

  Future<void> restore(Note note) =>
      this._updateNoteField(note, 'state', () => note.state = NoteState.normal);

  Future<void> setVisibility(Note note, String visibility) async {
    if (note.visibility == visibility) return;
    if (visibility == 'SPACE' && note.space == null) {
      throw ArgumentError(tr('visibility_needs_space'));
    }
    note.visibilityBeforeSpace = visibility == 'SPACE' ? note.visibility : null;
    note.visibility = visibility;
    note.dirty = true;
    note.dirtyFields.add('visibility');
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  /// Ordnet eine Notiz einem Bereich zu (oder entfernt die Zuordnung).
  /// Sichtbarkeit wird mit umgestellt und beim Entfernen wiederhergestellt.
  Future<void> assignSpace(Note note, MemoSpace? space) async {
    if (note.space == space?.name) return;
    note.space = space?.name;
    if (space != null && note.visibility != 'SPACE') {
      note.visibilityBeforeSpace = note.visibility;
      note.visibility = 'SPACE';
    } else if (space == null && note.visibility == 'SPACE') {
      note.visibility = note.visibilityBeforeSpace ?? 'PRIVATE';
      note.visibilityBeforeSpace = null;
    }
    note.dirty = true;
    note.dirtyFields.add('space');
    note.dirtyFields.add('visibility');
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> addMemoReference(Note note, Note relatedNote) async {
    if (note.isLocal || relatedNote.isLocal) {
      throw StateError(tr('both_synced'));
    }
    if (note.id == relatedNote.id ||
        note.relatedMemoIds.contains(relatedNote.id)) {
      return;
    }
    note.relations.add(
      MemoRelation(
        memoId: note.id,
        relatedMemoId: relatedNote.id,
        relatedMemoSnippet: relatedNote.title,
      ),
    );
    await this._saveMemoRelations(note);
  }

  Future<void> removeMemoReference(MemoRelation relation) async {
    final note = byId(relation.memoId);
    if (note == null) {
      throw StateError(tr('linked_unavailable'));
    }
    final oldLength = note.relations.length;
    note.relations.removeWhere(
      (existing) =>
          existing.memoId == relation.memoId &&
          existing.relatedMemoId == relation.relatedMemoId &&
          existing.type == relation.type,
    );
    if (note.relations.length == oldLength) return;
    await this._saveMemoRelations(note);
  }

  Future<void> _saveMemoRelations(Note note) async {
    note.dirty = true;
    note.dirtyFields.add('relations');
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  /// Gemeinsamer Ablauf für einfache Feldänderungen (anheften, archivieren,
  /// Standort entfernen …): ändern, als offen markieren, speichern, senden.
  Future<void> _updateNoteField(
    Note note,
    String field,
    void Function() update,
  ) async {
    update();
    note.dirty = true;
    note.dirtyFields.add(field);
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  // ---------------------------------------------------------------------------
  // Anhänge und Standort
  // ---------------------------------------------------------------------------

  /// Hängt eine Datei vor: Sie wird lokal kopiert und beim nächsten Senden
  /// hochgeladen (funktioniert auch offline).
  Future<void> addPendingAttachment(
    Note note, {
    required String sourcePath,
    required String filename,
    required String type,
  }) async {
    final pending = await _attachments.storeFile(
      noteId: note.id,
      sourcePath: sourcePath,
      filename: filename,
      type: type,
    );
    await this._addPending(note, pending);
  }

  Future<void> addPendingBytes(
    Note note, {
    required List<int> bytes,
    required String filename,
    required String type,
  }) async {
    final pending = await _attachments.storeBytes(
      noteId: note.id,
      bytes: bytes,
      filename: filename,
      type: type,
    );
    await this._addPending(note, pending);
  }

  Future<void> addPendingStream(
    Note note, {
    required Stream<List<int>> stream,
    required String filename,
    required String type,
  }) async {
    final pending = await _attachments.storeStream(
      noteId: note.id,
      stream: stream,
      filename: filename,
      type: type,
    );
    await this._addPending(note, pending);
  }

  Future<void> _addPending(Note note, PendingAttachment pending) async {
    note.pendingAttachments.add(pending);
    note.dirty = true;
    note.dirtyFields.add('attachments');
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> removeAttachment(Note note, NoteAttachment attachment) async {
    if (!note.attachments.remove(attachment)) return;
    final content = removeAttachmentImageReferences(
      note.content,
      attachment.name,
    );
    if (content != note.content) {
      note.content = content;
      note.dirtyFields.add('content');
    }
    note.dirty = true;
    note.dirtyFields.add('attachments');
    note.dirtyFields.add('attachmentList');
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> removePendingAttachment(
    Note note,
    PendingAttachment attachment,
  ) async {
    if (!note.pendingAttachments.contains(attachment)) return;
    final file = File(attachment.path);
    if (await file.exists()) await file.delete();

    note.pendingAttachments.remove(attachment);
    if (attachment.uploadedName case final name?) {
      note.attachments.removeWhere((item) => item.name == name);
      note.dirtyFields.add('attachments');
      note.dirtyFields.add('attachmentList');
    } else if (note.pendingAttachments.isEmpty &&
        !note.dirtyFields.contains('attachmentList')) {
      note.dirtyFields.remove('attachments');
    }
    note.dirty =
        note.dirtyFields.isNotEmpty || note.pendingAttachments.isNotEmpty;
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> setLocation(Note note, NoteLocation location) async {
    note.location = location;
    note.dirty = true;
    note.dirtyFields.add('location');
    await this._persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> removeLocation(Note note) async {
    if (note.location == null) return;
    await this._updateNoteField(note, 'location', () => note.location = null);
  }

  /// Inhalt eines Server-Anhangs (aus dem lokalen Cache oder per Download).
  Future<List<int>> fetchAttachment(String name) =>
      _attachments.fetch(name, api);

  // ---------------------------------------------------------------------------
  // Widget, Ansichten und Bereiche
  // ---------------------------------------------------------------------------


}
