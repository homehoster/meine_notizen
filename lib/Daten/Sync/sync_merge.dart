part of 'sync_service.dart';

/// Enthält die Regeln zum konfliktarmen Zusammenführen lokaler und entfernter Notizen.

/// Führt lokale und entfernte Notizen ohne Netzwerkzugriff zusammen.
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
List<Note> mergeSyncedNotes({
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
