import 'package:material_ui/material_ui.dart';

/// Zeigt eine kurze Meldung (SnackBar) – aber nur, solange der [context]
/// noch zu einem eingebauten Widget gehört. So lässt sich der Helfer nach
/// `await`-Aufrufen gefahrlos verwenden.
void showMessage(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));
}
