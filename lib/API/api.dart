/// Öffentlicher Einstiegspunkt für die Serverkommunikation.
///
/// Andere App-Bereiche importieren ausschließlich diese Datei und arbeiten
/// gegen [MemosApiContract]. Die konkrete Implementierung wird zentral aus
/// `versions/` bereitgestellt. So bleibt ein späterer Versionswechsel auf die
/// API-Schicht begrenzt.
library memos_api;

export 'api_config.dart';
export 'api_contract.dart';
export 'api_factory.dart';
export 'versions/api_v1.dart';
