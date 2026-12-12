/// Koordiniert das Übertragen und Zusammenführen von Notizen.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../Modelle/note.dart';
import '../Modelle/space.dart';
import '../../API/api.dart';
import '../language/locales.dart';
import '../Protokoll/log.dart';
import '../AppDB/store.dart';

part 'sync_push.dart';
part 'sync_pull.dart';
part 'sync_merge.dart';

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

}

