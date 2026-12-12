import '../Daten/Modelle/note.dart';
import '../Daten/Modelle/space.dart';

/// Vertrag für die Kommunikation mit einem Memos-kompatiblen Server.
///
/// Die Oberfläche, Synchronisierung und Medienverwaltung verwenden nur diesen
/// Vertrag. Die konkrete HTTP- und JSON-Implementierung liegt in einem
/// versionsabhängigen Adapter unter `versions/`. Dadurch kann später eine
/// API v2 ergänzt werden, ohne die aufrufenden App-Bereiche umzuschreiben.
abstract interface class MemosApiContract {
  /// Ruft die Serverinformationen der Instanz ab.
  Future<Map<String, dynamic>> getInstanceProfile();

  /// Prüft, ob der Server erreichbar und die Anmeldung gültig ist.
  Future<void> ping();

  /// Lädt alle verfügbaren Arbeitsbereiche einschließlich weiterer Seiten.
  Future<List<MemoSpace>> listSpaces();

  /// Legt einen Arbeitsbereich auf dem Server an.
  Future<MemoSpace> createSpace(MemoSpace space);

  /// Aktualisiert die veränderbaren Felder eines Arbeitsbereichs.
  Future<MemoSpace> updateSpace(MemoSpace space);

  /// Löscht einen Arbeitsbereich auf dem Server.
  Future<void> deleteSpace(MemoSpace space);

  /// Lädt Notizen des angegebenen Serverstatus.
  Future<List<Note>> list({String state = 'NORMAL'});

  /// Erstellt eine private Notiz und liefert deren Server-ID zurück.
  Future<String> create(String content);

  /// Aktualisiert die angegebenen Felder einer bestehenden Notiz.
  Future<void> updateMemo(String id, Map<String, dynamic> fields);

  /// Ersetzt die Anlagen einer Notiz.
  Future<void> setMemoAttachments(
    String id,
    List<NoteAttachment> attachments,
  );

  /// Ersetzt die Verknüpfungen einer Notiz.
  Future<void> setMemoRelations(String id, List<MemoRelation> relations);

  /// Lädt eine lokale Datei in den Server-Anlagenspeicher.
  Future<NoteAttachment> uploadAttachment(PendingAttachment pending);

  /// Lädt den Inhalt einer Serveranlage herunter.
  Future<List<int>> downloadAttachment(String id);

  /// Löscht eine Notiz auf dem Server.
  Future<void> delete(String id);
}

/// Einheitlicher Fehler für fehlgeschlagene HTTP-Anfragen.
///
/// Der Statuscode und der vom Server gelieferte Antworttext bleiben erhalten,
/// damit die aufrufende Ebene Fehler gezielt behandeln oder protokollieren kann.
class MemosApiException implements Exception {
  /// Erstellt einen API-Fehler aus HTTP-Status und Antworttext.
  const MemosApiException(this.statusCode, this.message);

  /// HTTP-Statuscode der Serverantwort.
  final int statusCode;

  /// Antworttext des Servers.
  final String message;

  @override
  String toString() => 'HTTP $statusCode: $message';
}
