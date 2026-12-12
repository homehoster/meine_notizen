import 'package:material_ui/material_ui.dart';

import '../../../Daten/language/locales.dart';

/// Werkzeugleiste des Markdown-Editors (horizontal scrollbar).
///
/// Enthält Rückgängig, Überschriften H1/H2, normalen Text, fett, kursiv,
/// Listen (nur bei „Assistiertem Bearbeiten“), Link, Code und Zitat.
/// Alle Buttons verändern direkt den Text im [controller]; danach wird
/// [onChanged] aufgerufen (löst das verzögerte Speichern aus).
class NoteToolbar extends StatelessWidget {
  final TextEditingController controller;
  final UndoHistoryController undoController;
  final bool assistedEditingEnabled;
  final VoidCallback onChanged;

  const NoteToolbar({
    super.key,
    required this.controller,
    required this.undoController,
    required this.assistedEditingEnabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget b(IconData i, String tip, VoidCallback f) =>
        IconButton(icon: Icon(i), tooltip: tip, onPressed: f);
    Widget h(String label, String tip, VoidCallback f, {bool bold = true}) =>
        Tooltip(
          message: tip,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: f,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ValueListenableBuilder<UndoHistoryValue>(
            valueListenable: undoController,
            builder: (_, v, _) => IconButton(
              icon: const Icon(Icons.undo),
              tooltip: tr('undo'),
              onPressed: v.canUndo ? undoController.undo : null,
            ),
          ),
          h('H1', tr('heading1'), () => _setHeading(1)),
          h('H2', tr('heading2'), () => _setHeading(2)),
          h('Abc', tr('normal_text'), () => _setHeading(0), bold: false),
          b(Icons.format_bold, tr('bold'), () => _wrap('**', '**')),
          b(Icons.format_italic, tr('italic'), () => _wrap('*', '*')),
          if (assistedEditingEnabled)
            b(
              Icons.format_list_bulleted,
              tr('bullet_list'),
              () => _linePrefix('- '),
            ),
          if (assistedEditingEnabled)
            b(
              Icons.format_list_numbered,
              tr('numbered_list'),
              () => _linePrefix('1. '),
            ),
          if (assistedEditingEnabled)
            b(
              Icons.check_box_outlined,
              tr('task'),
              () => _linePrefix('- [ ] '),
            ),
          b(Icons.link, 'Link', () => _wrap('[', '](https://)')),
          b(Icons.code, 'Code', () => _wrap('`', '`')),
          b(Icons.format_quote, tr('quote'), () => _linePrefix('> ')),
        ],
      ),
    );
  }

  /// Umschließt die Auswahl mit [a] und [b] (z. B. `**` für fett). Ohne
  /// Auswahl werden die Zeichen ans Ende gehängt.
  void _wrap(String a, String b) {
    final c = controller;
    final sel = c.selection;
    final t = c.text;
    if (!sel.isValid) {
      c.text = '$t$a$b';
    } else {
      final mid = t.substring(sel.start, sel.end);
      c.value = TextEditingValue(
        text: t.replaceRange(sel.start, sel.end, '$a$mid$b'),
        selection: TextSelection(
          baseOffset: sel.start + a.length,
          extentOffset: sel.start + a.length + mid.length,
        ),
      );
    }
    onChanged();
  }

  /// Setzt [prefix] an den Anfang der aktuellen Zeile (z. B. `- ` oder `> `).
  void _linePrefix(String prefix) {
    final c = controller;
    final t = c.text;
    final pos = c.selection.isValid ? c.selection.start : t.length;
    final ls = pos == 0 ? 0 : t.lastIndexOf('\n', pos - 1) + 1;
    c.value = TextEditingValue(
      text: t.replaceRange(ls, ls, prefix),
      selection: TextSelection.collapsed(offset: pos + prefix.length),
    );
    onChanged();
  }

  /// level 0 = normaler Text, 1 = H1, 2 = H2. Ersetzt eine vorhandene
  /// Überschrift der Zeile.
  void _setHeading(int level) {
    final c = controller;
    final t = c.text;
    final pos = c.selection.isValid ? c.selection.start : t.length;
    final ls = pos == 0 ? 0 : t.lastIndexOf('\n', pos - 1) + 1;
    var le = t.indexOf('\n', ls);
    if (le == -1) le = t.length;
    final line = t.substring(ls, le);
    final m = RegExp(r'^#{1,6}\s*').firstMatch(line);
    final stripped = m == null ? line : line.substring(m.end);
    final newLine = '${level == 0 ? '' : '${'#' * level} '}$stripped';
    final offset = (pos + newLine.length - line.length)
        .clamp(ls, ls + newLine.length)
        .toInt();
    c.value = TextEditingValue(
      text: t.replaceRange(ls, le, newLine),
      selection: TextSelection.collapsed(offset: offset),
    );
    onChanged();
  }
}
