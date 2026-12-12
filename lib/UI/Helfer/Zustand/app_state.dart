/// Hält den gemeinsam genutzten Zustand der Benutzeroberfläche.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../Daten/Modelle/note.dart';
import '../../../Daten/Modelle/saved_view.dart';
import '../../../Daten/Modelle/space.dart';
import '../../../API/api.dart';
import '../../../Daten/Medien/attachment_service.dart';
import '../../../Daten/Backup/backup_service.dart';
import '../../../Daten/language/locales.dart';
import '../../../Daten/Protokoll/log.dart';
import '../../../Daten/AppDB/store.dart';
import '../../../Daten/Sync/sync_service.dart';
import '../../../Daten/Widget/widget_service.dart';

part 'app_state_settings.dart';
part 'app_state_notes.dart';
part 'app_state_workspace.dart';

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
  Future<void> persistState() => this._persist();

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
    await this._refreshBackupFolderStatus();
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

  void select(NavigationTarget target) {
    navigation = target;
    notifyListeners();
  }

  /// Legt eine lokale Notiz an (`local-…`), die erst beim ersten Senden eine
  /// Server-ID bekommt.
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
    await this._refreshBackupFolderStatus();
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
/// Entspricht der privaten Funktion in `Daten/Modelle/note.dart`.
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
