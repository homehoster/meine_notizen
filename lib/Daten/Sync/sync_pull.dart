part of 'sync_service.dart';

/// Lädt Serverdaten und aktualisiert den lokalen Bestand.

/// Vollständigen Abgleich mit dem Server ausführen.
extension SyncPullOperations on SyncService {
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
      _host.notes = mergeSyncedNotes(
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


}
