import 'api_config.dart';
import 'api_contract.dart';
import 'versions/api_v1.dart';

/// Erzeugt den Client für die konfigurierte API-Version.
///
/// Einzige Stelle, die eine konkrete Version kennt. Der Rest der App
/// arbeitet nur gegen [MemosApiContract].
MemosApiContract createMemosApi(
  String url,
  String token, {
  bool allowHttp = false,
  bool allowBadCertificates = false,
  MemosApiVersion version = MemosApiConfig.defaultVersion,
}) {
  switch (version) {
    case MemosApiVersion.v1:
      return MemosApi(
        url,
        token,
        allowHttp: allowHttp,
        allowBadCertificates: allowBadCertificates,
      );
  }
}
