import 'package:material_ui/material_ui.dart';

import '../../Daten/language/locales.dart';

Widget blockedMarkdownImage(Uri _, String? _, String? alt) {
  final description = alt?.trim();
  return Text(
    description == null || description.isEmpty
        ? tr('image_blocked')
        : tr('image_blocked_alt', {'description': description}),
  );
}
