/// Zentrale Auswahl der verwendeten Memos-API-Version.
///
/// Die Auswahl ist absichtlich von den aufrufenden Bereichen getrennt. Sobald
/// eine zweite Implementierung vorhanden ist, kann die Auswahl hier oder über
/// eine spätere Laufzeitkonfiguration erfolgen.
enum MemosApiVersion {
  /// Derzeit unterstützte Memos-API-Implementierung.
  v1,
}

/// Standardkonfiguration für den API-Adapter.
class MemosApiConfig {
  const MemosApiConfig._();

  /// Version, die aktuell von der App verwendet wird.
  static const MemosApiVersion defaultVersion = MemosApiVersion.v1;
}
