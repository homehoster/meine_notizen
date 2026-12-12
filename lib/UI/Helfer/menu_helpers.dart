import 'package:material_ui/material_ui.dart';

import '../../Daten/language/locales.dart';

/// Zeile für Menüeinträge: Symbol, Abstand, Text.
///
/// Früher in `home_screen.dart` und `note_screen.dart` jeweils doppelt
/// vorhanden.
Widget menuLabel(IconData icon, String label, {TextStyle? style}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(icon, size: 18, color: style?.color),
    const SizedBox(width: 12),
    Text(label, style: style),
  ],
);

/// Symbol zur Memos-Sichtbarkeit (`PRIVATE`, `PROTECTED`, `PUBLIC`, `SPACE`).
IconData visibilityIcon(String visibility) => switch (visibility) {
  'PUBLIC' => Icons.public_outlined,
  'PROTECTED' => Icons.group_outlined,
  'SPACE' => Icons.folder_shared_outlined,
  _ => Icons.lock_outline,
};

/// Übersetzte Bezeichnung zur Memos-Sichtbarkeit.
String visibilityLabel(String visibility) => switch (visibility) {
  'PUBLIC' => tr('vis_public'),
  'PROTECTED' => tr('vis_protected'),
  'SPACE' => tr('vis_space'),
  _ => tr('vis_private'),
};
