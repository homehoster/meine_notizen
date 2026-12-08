import '../../models/note.dart';
import '../../models/saved_view.dart';
import '../../models/space.dart';

/// Alles, was beim App-Start aus der lokalen SQLite-Datenbank geladen wird.
///
/// Ergebnis von `LocalStore.load()`. `AppState` übernimmt die Felder in den
/// eigenen Zustand.
class LocalData {
  final List<Note> notes;

  /// IDs der Notizen, die im Homescreen-Widget erscheinen sollen.
  final Set<String> widgetIds;

  /// Lokal gespeicherte Filteransichten (werden nicht mit Memos synchronisiert).
  final List<SavedView> savedViews;

  /// Zuletzt vom Server geladene Memos-Bereiche (Offline-Cache).
  final List<MemoSpace> spaces;

  /// `null` = noch unbekannt, `false` = Server kennt die Spaces-API nicht.
  final bool? spacesSupported;

  LocalData(
    this.notes,
    this.widgetIds,
    this.savedViews,
    this.spaces,
    this.spacesSupported,
  );
}
