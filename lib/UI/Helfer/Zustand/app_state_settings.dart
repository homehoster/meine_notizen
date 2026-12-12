part of 'app_state.dart';

/// Zustandsoperationen für Serververbindung und App-Einstellungen.

/// Einstellungen, Serverzugang und Backup-Verwaltung.
extension AppStateSettings on AppState {
  Future<void> testConnection(
    String url,
    String tok, {
    bool allowHttp = false,
    bool allowBadCertificates = false,
  }) => MemosApi(
    url,
    tok,
    allowHttp: allowHttp,
    allowBadCertificates: allowBadCertificates,
  ).ping();

  Future<void> saveSettings(
    String url,
    String tok, {
    bool allowHttp = false,
    bool allowBadCertificates = false,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    baseUrl = url.trim();
    token = tok.trim();
    allowHttpEnabled = allowHttp;
    this.allowBadCertificates = allowBadCertificates;
    spacesSupported = null;
    spaces = [];
    await preferences.setString('url', baseUrl);
    await preferences.setBool('allowHttpEnabled', allowHttpEnabled);
    await preferences.setBool(
      'allowBadCertificates',
      this.allowBadCertificates,
    );
    await _secure.write(key: 'token', value: token);
    await this._persist();
    notifyListeners();
  }

  Future<void> clearServerSettings() async {
    final preferences = await SharedPreferences.getInstance();
    baseUrl = '';
    token = '';
    allowHttpEnabled = false;
    allowBadCertificates = false;
    error = null;
    spacesSupported = null;
    spaces = [];
    await preferences.remove('url');
    await preferences.remove('allowHttpEnabled');
    await preferences.remove('allowBadCertificates');
    await _secure.delete(key: 'token');
    await this._persist();
    notifyListeners();
  }

  Future<void> setTheme(AppTheme mode) async {
    themeSelection = mode;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt('theme', mode.index);
    notifyListeners();
  }

  Future<void> setBlockMarkdownImages(bool value) async {
    blockMarkdownImages = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('blockMarkdownImages', value);
    notifyListeners();
  }

  Future<void> setAssistedEditingEnabled(bool value) async {
    assistedEditingEnabled = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('assistedEditingEnabled', value);
    notifyListeners();
  }

  Future<void> setLanguage(String value) async {
    language = value;
    await Locales.load(value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('language', value);
    notifyListeners();
  }

  Future<void> setLogEnabled(bool value) async {
    logEnabled = value;
    LogService.setEnabled(value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('log', value);
    LogService.log('Logging ${value ? 'aktiviert' : 'deaktiviert'}');
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Backup (Zustand und Einstellungen; die Arbeit macht der BackupService)
  // ---------------------------------------------------------------------------

  /// Lässt den Nutzer einen Backup-Ordner wählen und prüft ihn.
  Future<void> chooseBackupFolder() async {
    final oldUri = backupFolderUri;
    final selectedUri = await _backups.pickFolder();
    if (selectedUri == null) return;
    final issue = await _backups.folderIssue(selectedUri);
    if (issue != null) {
      backupFolderError = issue;
      notifyListeners();
      throw StateError(issue);
    }
    if (oldUri != null &&
        oldUri.startsWith('content:') &&
        oldUri != selectedUri) {
      await _backups.releasePermission(oldUri);
    }
    backupFolderUri = selectedUri;
    backupFolderError = null;
    if (notice == backupError) notice = null;
    backupError = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('backupFolderUri', selectedUri);
    notifyListeners();
  }

  /// Aktualisiert [backupFolderError] (beim Start und beim Zurückkehren in
  /// die App).
  Future<void> _refreshBackupFolderStatus() async {
    final uri = backupFolderUri;
    if (uri == null) {
      if (automaticBackupsEnabled) {
        backupFolderError = tr('backup_no_folder_select');
      } else {
        backupFolderError = null;
      }
      return;
    }

    backupFolderError = await _backups.folderIssue(uri);
  }

  /// Stellt vor jedem Schreiben sicher, dass der Ordner nutzbar ist.
  Future<void> _requireBackupFolder() async {
    final uri = backupFolderUri;
    if (uri == null) {
      backupFolderError = tr('backup_set_folder_first');
      notifyListeners();
      throw StateError(backupFolderError!);
    }
    backupFolderError = await _backups.folderIssue(uri);
    if (backupFolderError != null) {
      notifyListeners();
      throw StateError(backupFolderError!);
    }
    backupFolderError = null;
  }

  Future<void> setAutomaticBackupsEnabled(bool value) async {
    if (value && (backupFolderUri == null || backupFolderUri!.isEmpty)) {
      throw StateError(tr('backup_set_folder_first'));
    }
    if (value) await this._requireBackupFolder();
    automaticBackupsEnabled = value;
    if (notice == backupError) notice = null;
    backupError = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('automaticBackupsEnabled', value);
    notifyListeners();
  }

  Future<void> setBackupRetentionCount(int value) async {
    if (value < 2 || value > 10) {
      throw RangeError.range(value, 2, 10, 'value');
    }
    backupRetentionCount = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt('backupRetentionCount', value);
    notifyListeners();
  }

  /// Speichert den Bestand in SQLite und erstellt – falls aktiviert – ein
  /// automatisches Backup.
  ///
  /// Bekannte Schwäche: Das Backup hängt direkt am Speichern, kann also nach
  /// jeder Änderung ausgelöst werden. Eine zeitliche Entkopplung (z. B. nur
  /// alle paar Minuten) wäre effizienter.
  Future<void> _persist() async {
    await _store.save(notes, widgetIds, savedViews, spaces, spacesSupported);
    if (!automaticBackupsEnabled) return;
    if (backupFolderUri == null) {
      backupError = tr('backup_auto_no_target');
      notice = backupError;
      notifyListeners();
      return;
    }
    // Backups laufen nacheinander (Warteschlange), nie parallel.
    final result = _backupQueue.then(
      (_) => this._writeBackup('notiz_app_backup', rotate: true),
    );
    _backupQueue = result.catchError((Object _) {});
    try {
      await result;
      if (notice == backupError) notice = null;
      backupError = null;
    } catch (e) {
      backupError = tr('backup_auto_failed', {'e': '$e'});
      await this._refreshBackupFolderStatus();
      backupFolderError ??= tr('backup_write_failed');
      notice = backupError;
      LogService.log(backupError!);
    }
    notifyListeners();
  }

  /// Manueller Export in den gewählten Ordner (Dateiname mit Zeitstempel).
  Future<void> exportBackupNow() async {
    if (backupFolderUri == null) {
      throw StateError(tr('export_set_folder'));
    }
    await this._writeBackup('notiz_app_export');
    if (notice == backupError) notice = null;
    backupError = null;
    notifyListeners();
  }

  Future<void> _writeBackup(String prefix, {bool rotate = false}) async {
    await this._requireBackupFolder();
    await _backups.write(
      folderUri: backupFolderUri!,
      prefix: prefix,
      retention: backupRetentionCount,
      rotate: rotate,
    );
  }

  /// Ersetzt den lokalen Bestand durch ein Backup. Der Server bleibt
  /// unberührt. Nicht möglich, solange gerade synchronisiert wird.
  Future<void> importBackup(File archive) async {
    if (syncing || notes.any((note) => note.busy)) {
      throw StateError(tr('import_busy'));
    }
    _sync.cancelAllPushes();
    await _archive.import(archive);
    final data = await _store.load();
    notes = data.notes;
    widgetIds = data.widgetIds;
    savedViews = data.savedViews;
    spaces = data.spaces;
    spacesSupported = data.spacesSupported;
    backupError = null;
    notifyListeners();
    await _updateWidget();
  }

  // ---------------------------------------------------------------------------
  // Navigation und Notizen
  // ---------------------------------------------------------------------------


}
