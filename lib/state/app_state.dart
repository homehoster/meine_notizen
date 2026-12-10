import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/note.dart';
import '../models/saved_view.dart';
import '../models/space.dart';
import '../services/api.dart';
import '../services/attachment_service.dart';
import '../services/backup_service.dart';
import '../services/locales.dart';
import '../services/log.dart';
import '../services/store.dart';
import '../services/sync_service.dart';
import '../services/widget_service.dart';

/// Hauptansicht der Startseite (Seitenmenü-Auswahl).
enum NavigationKind { all, archive, space, view, tag }

/// Auswählbare Darstellungen.
enum AppTheme { system, light, dark, paper }

/// Auswahl im Seitenmenü: Art plus optional ID (Bereich, Ansicht oder Tag).
class NavigationTarget {
  final NavigationKind kind;
  final String? id;

  const NavigationTarget(this.kind, [this.id]);
}

/// Zentraler Anwendungszustand (über `provider` bereitgestellt).
///
/// `AppState` hält die Daten, die die Oberfläche anzeigt, und koordiniert die
/// Arbeit. Die eigentliche Arbeit liegt in eigenen Services:
///
///  - [SyncService]       – Senden und Abgleichen mit dem Memos-Server
///  - [BackupService]     – Backup-Ordner, Schreiben und Rotation
///  - [BackupArchive]     – ZIP-Format des Backups
///  - [AttachmentService] – Anhang-Dateien lokal speichern/laden
///  - [WidgetService]     – Homescreen-Widget aktualisieren
///  - [LocalStore]        – SQLite
///
/// Die öffentliche Schnittstelle von `AppState` blieb beim Aufteilen
/// unverändert; die Screens müssen daher nichts über die Services wissen.
/// Die [SyncHost]-Schnittstelle erlaubt dem [SyncService], Zustand zu lesen
/// und zu ändern.
class AppState extends ChangeNotifier implements SyncHost {
  final _store = LocalStore();
  final _secure = const FlutterSecureStorage();

  late final SyncService _sync = SyncService(this, _store);
  late final BackupArchive _archive = BackupArchive(_store);
  late final BackupService _backups = BackupService(_archive);
  late final AttachmentService _attachments = AttachmentService(_store);
  late final WidgetService _widgets = WidgetService(fetchAttachment);

  // --- Zugangsdaten und Einstellungen ---------------------------------------
  @override
  String baseUrl = '';
  String token = '';
  @override
  String serverVersion = '';
  AppTheme themeSelection = AppTheme.system;
  bool blockMarkdownImages = true;
  bool assistedEditingEnabled = true;
  String language = 'system';
  bool logEnabled = false;
  bool allowHttpEnabled = false;
  bool allowBadCertificates = false;

  // --- Daten -----------------------------------------------------------------
  @override
  List<Note> notes = [];
  @override
  List<MemoSpace> spaces = [];
  List<SavedView> savedViews = [];
  @override
  Set<String> widgetIds = {};
  @override
  bool? spacesSupported;

  // --- Sync-Zustand ----------------------------------------------------------
  @override
  bool syncing = false;
  @override
  String? error;
  String? notice;

  // --- Backup-Zustand --------------------------------------------------------
  bool automaticBackupsEnabled = false;
  int backupRetentionCount = 5;
  String? backupFolderUri;
  String? backupFolderError;
  String? backupError;
  Future<void> _backupQueue = Future<void>.value();

  NavigationTarget navigation = const NavigationTarget(NavigationKind.all);

  /// Der Editor registriert hier, wie er seinen Text vor dem Wechsel in den
  /// Hintergrund sichert.
  Future<void> Function()? onBeforeBackground;

  // ---------------------------------------------------------------------------
  // SyncHost
  // ---------------------------------------------------------------------------

  @override
  bool get configured => baseUrl.isNotEmpty && token.isNotEmpty;

  @override
  MemosApi get api => MemosApi(
    baseUrl,
    token,
    allowHttp: allowHttpEnabled,
    allowBadCertificates: allowBadCertificates,
  );

  @override
  Future<void> persistState() => _persist();

  @override
  void notifyChanged() => notifyListeners();

  // ---------------------------------------------------------------------------
  // Abgeleitete Listen
  // ---------------------------------------------------------------------------

  /// Alle normalen Notizen: angeheftete zuerst, dann zuletzt geändert.
  List<Note> get visible => _sorted(
    notes.where((note) => !note.deleted && note.state == NoteState.normal),
  );

  /// Notizen der aktuellen Auswahl im Seitenmenü.
  List<Note> get selectedNotes {
    final target = navigation;
    return _sorted(
      notes.where((note) {
        if (note.deleted) return false;
        switch (target.kind) {
          case NavigationKind.all:
            return note.state == NoteState.normal;
          case NavigationKind.archive:
            return note.state == NoteState.archived;
          case NavigationKind.space:
            return note.state == NoteState.normal &&
                note.space == 'spaces/${target.id}';
          case NavigationKind.view:
            final view = savedViewById(target.id);
            return note.state == NoteState.normal &&
                (view == null || view.matches(note));
          case NavigationKind.tag:
            return note.state == NoteState.normal &&
                note.tags.contains(target.id);
        }
      }),
    );
  }

  /// Titel der Startseite passend zur Auswahl.
  String get screenTitle {
    switch (navigation.kind) {
      case NavigationKind.all:
        return tr('all_notes');
      case NavigationKind.archive:
        return tr('archive');
      case NavigationKind.space:
        for (final space in spaces) {
          if (space.id == navigation.id) return space.title;
        }
        return tr('space');
      case NavigationKind.view:
        return savedViewById(navigation.id)?.name ?? tr('view');
      case NavigationKind.tag:
        return '#${navigation.id ?? ''}';
    }
  }

  /// Alle Tags normaler Notizen, alphabetisch.
  List<String> get tags {
    final result = <String>{};
    for (final note in notes) {
      if (!note.deleted && note.state == NoteState.normal) {
        result.addAll(note.tags);
      }
    }
    return result.toList()..sort();
  }

  List<Note> _sorted(Iterable<Note> values) {
    final result = values.toList();
    result.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updated.compareTo(a.updated);
    });
    return result;
  }

  SavedView? savedViewById(String? id) {
    for (final view in savedViews) {
      if (view.id == id) return view;
    }
    return null;
  }

  Note? byId(String id) {
    for (final note in notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Start und Einstellungen
  // ---------------------------------------------------------------------------

  /// Lädt Einstellungen, Token und lokale Daten; startet bei vorhandener
  /// Konfiguration die Synchronisation.
  Future<void> init() async {
    final preferences = await SharedPreferences.getInstance();
    baseUrl = preferences.getString('url') ?? '';
    final themeIndex = preferences.getInt('theme') ?? 0;
    themeSelection = themeIndex >= 0 && themeIndex < AppTheme.values.length
        ? AppTheme.values[themeIndex]
        : AppTheme.system;
    blockMarkdownImages = preferences.getBool('blockMarkdownImages') ?? true;
    assistedEditingEnabled =
        preferences.getBool('assistedEditingEnabled') ?? true;
    language = preferences.getString('language') ?? 'system';
    await Locales.load(language);
    logEnabled = preferences.getBool('log') ?? false;
    allowHttpEnabled = preferences.getBool('allowHttpEnabled') ?? false;
    allowBadCertificates = preferences.getBool('allowBadCertificates') ?? false;
    automaticBackupsEnabled =
        preferences.getBool('automaticBackupsEnabled') ?? false;
    backupRetentionCount = preferences.getInt('backupRetentionCount') ?? 5;
    backupFolderUri = preferences.getString('backupFolderUri');
    await _refreshBackupFolderStatus();
    LogService.setEnabled(logEnabled);
    token = await _secure.read(key: 'token') ?? '';
    final data = await _store.load();
    notes = data.notes;
    widgetIds = data.widgetIds;
    savedViews = data.savedViews;
    spaces = data.spaces;
    spacesSupported = data.spacesSupported;
    unawaited(_store.pruneAttachments());
    notifyListeners();
    unawaited(_updateWidget());
    if (configured) unawaited(sync());
  }

  void dismissNotice() {
    notice = null;
    notifyListeners();
  }

  void dismissError() {
    error = null;
    notifyListeners();
  }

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
    await _persist();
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
    await _persist();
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
    if (value) await _requireBackupFolder();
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
      (_) => _writeBackup('notiz_app_backup', rotate: true),
    );
    _backupQueue = result.catchError((Object _) {});
    try {
      await result;
      if (notice == backupError) notice = null;
      backupError = null;
    } catch (e) {
      backupError = tr('backup_auto_failed', {'e': '$e'});
      await _refreshBackupFolderStatus();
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
    await _writeBackup('notiz_app_export');
    if (notice == backupError) notice = null;
    backupError = null;
    notifyListeners();
  }

  Future<void> _writeBackup(String prefix, {bool rotate = false}) async {
    await _requireBackupFolder();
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

  void select(NavigationTarget target) {
    navigation = target;
    notifyListeners();
  }

  /// Legt eine lokale Notiz an (`local-…`), die erst beim ersten Senden eine
  /// Server-ID bekommt.
  Future<Note> create() async {
    final note = Note(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      content: '',
      updated: DateTime.now(),
      dirty: true,
    );
    notes.add(note);
    await _persist();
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
      await _persist();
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
    await _persist();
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
    await _persist();
    notifyListeners();
    await _attachments.removeFiles(note.pendingAttachments);
    if (!note.isLocal) unawaited(_sync.push(note));
  }

  Future<void> setPinned(Note note, bool value) =>
      _updateNoteField(note, 'pinned', () => note.pinned = value);

  Future<void> archive(Note note) =>
      _updateNoteField(note, 'state', () => note.state = NoteState.archived);

  Future<void> restore(Note note) =>
      _updateNoteField(note, 'state', () => note.state = NoteState.normal);

  Future<void> setVisibility(Note note, String visibility) async {
    if (note.visibility == visibility) return;
    if (visibility == 'SPACE' && note.space == null) {
      throw ArgumentError(tr('visibility_needs_space'));
    }
    note.visibilityBeforeSpace = visibility == 'SPACE' ? note.visibility : null;
    note.visibility = visibility;
    note.dirty = true;
    note.dirtyFields.add('visibility');
    await _persist();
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
    await _persist();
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
    await _saveMemoRelations(note);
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
    await _saveMemoRelations(note);
  }

  Future<void> _saveMemoRelations(Note note) async {
    note.dirty = true;
    note.dirtyFields.add('relations');
    await _persist();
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
    await _persist();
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
    await _addPending(note, pending);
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
    await _addPending(note, pending);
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
    await _addPending(note, pending);
  }

  Future<void> _addPending(Note note, PendingAttachment pending) async {
    note.pendingAttachments.add(pending);
    note.dirty = true;
    note.dirtyFields.add('attachments');
    await _persist();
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
    await _persist();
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
    await _persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> setLocation(Note note, NoteLocation location) async {
    note.location = location;
    note.dirty = true;
    note.dirtyFields.add('location');
    await _persist();
    notifyListeners();
    _schedulePush(note);
  }

  Future<void> removeLocation(Note note) async {
    if (note.location == null) return;
    await _updateNoteField(note, 'location', () => note.location = null);
  }

  /// Inhalt eines Server-Anhangs (aus dem lokalen Cache oder per Download).
  Future<List<int>> fetchAttachment(String name) =>
      _attachments.fetch(name, api);

  // ---------------------------------------------------------------------------
  // Widget, Ansichten und Bereiche
  // ---------------------------------------------------------------------------

  Future<void> toggleWidget(Note note) async {
    if (!widgetIds.remove(note.id)) widgetIds.add(note.id);
    await _persist();
    notifyListeners();
  }

  Future<void> saveView(SavedView view) async {
    final index = savedViews.indexWhere((candidate) => candidate.id == view.id);
    if (index < 0) {
      savedViews.add(view);
    } else {
      savedViews[index] = view;
    }
    await _persist();
    notifyListeners();
  }

  Future<void> deleteView(String id) async {
    savedViews.removeWhere((view) => view.id == id);
    if (navigation.kind == NavigationKind.view && navigation.id == id) {
      navigation = const NavigationTarget(NavigationKind.all);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> saveSpace(MemoSpace space) async {
    final saved = space.name.isEmpty
        ? await api.createSpace(space)
        : await api.updateSpace(space);
    spaces.removeWhere((current) => current.name == saved.name);
    spaces.add(saved);
    spaces.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    spacesSupported = true;
    await _persist();
    notifyListeners();
  }

  /// Löscht einen Bereich. Memos löscht dabei serverseitig auch alle Notizen
  /// des Bereichs; sie werden hier ebenfalls lokal entfernt.
  Future<void> deleteSpace(MemoSpace space) async {
    await api.deleteSpace(space);
    spaces.removeWhere((current) => current.name == space.name);
    final removed = notes.where((note) => note.space == space.name).toList();
    for (final note in removed) {
      _sync.cancelPush(note);
    }
    notes.removeWhere((note) => note.space == space.name);
    if (navigation.kind == NavigationKind.space && navigation.id == space.id) {
      navigation = const NavigationTarget(NavigationKind.all);
    }
    widgetIds.removeWhere((id) => !notes.any((note) => note.id == id));
    await _persist();
    notifyListeners();
    for (final note in removed) {
      await _attachments.removeFiles(note.pendingAttachments);
    }
  }

  Future<void> _updateWidget() =>
      _widgets.update(visible: visible, widgetIds: widgetIds);

  // ---------------------------------------------------------------------------
  // Senden und Synchronisation (delegiert an den SyncService)
  // ---------------------------------------------------------------------------

  void _schedulePush(Note note) => _sync.schedulePush(note);

  Future<void> pushNow(Note note) => _sync.pushNow(note);

  /// Vollständiger Abgleich mit dem Server.
  Future<void> sync() => _sync.sync();

  // ---------------------------------------------------------------------------
  // App-Lebenszyklus
  // ---------------------------------------------------------------------------

  Future<void> onForeground() async {
    await _refreshBackupFolderStatus();
    notifyListeners();
    await _updateWidget();
  }

  /// Sichert den Editor, aktualisiert das Widget und sendet alles Offene.
  Future<void> onBackground() async {
    try {
      await onBeforeBackground?.call();
    } catch (e) {
      LogService.log('Editor sichern fehlgeschlagen: $e');
    }
    await _updateWidget();
    final hadLocal = notes.any((note) => note.isLocal);
    await _sync.flushPushes();
    // Neue Notizen haben jetzt Server-IDs: Widget-Auswahl erneut abgleichen.
    if (hadLocal) await _updateWidget();
    await LogService.flush();
  }
}

/// Liest `#tags` aus dem Text (nicht innerhalb von Wörtern oder Pfaden).
/// Entspricht der privaten Funktion in `models/note.dart`.
List<String> _extractTags(String content) {
  final tags = <String>{};
  for (final match in RegExp(
    r'(?<![\w/])#([A-Za-z0-9_-]+)',
  ).allMatches(content)) {
    final tag = match.group(1);
    if (tag != null) tags.add(tag);
  }
  return tags.toList()..sort();
}
