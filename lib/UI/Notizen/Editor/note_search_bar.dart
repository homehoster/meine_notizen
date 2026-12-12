import 'package:material_ui/material_ui.dart';

import '../../../Daten/language/locales.dart';

/// Alle Fundstellen von [query] in [text] (ohne Beachtung der Groß-/
/// Kleinschreibung) als Textbereiche. Leere Suche → keine Treffer.
List<TextSelection> findSearchMatches(String text, String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return const [];
  final expression = RegExp(RegExp.escape(trimmed), caseSensitive: false);
  return [
    for (final result in expression.allMatches(text))
      TextSelection(baseOffset: result.start, extentOffset: result.end),
  ];
}

/// Suchleiste innerhalb einer Notiz: Eingabefeld, Trefferzähler und
/// Vor-/Zurück-Pfeile.
///
/// Die Leiste zeigt nur an. Treffer berechnen ([findSearchMatches]) und zum
/// Treffer scrollen übernimmt der Notizbildschirm, weil er Editor und
/// Ansicht kennt.
class NoteSearchBar extends StatelessWidget {
  final TextEditingController controller;

  /// Anzahl der Treffer im gesamten Text.
  final int matchCount;

  /// Index des aktuellen Treffers, `-1` = noch keiner angesprungen.
  final int currentMatch;

  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const NoteSearchBar({
    super.key,
    required this.controller,
    required this.matchCount,
    required this.currentMatch,
    required this.onChanged,
    required this.onClear,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Column(
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('search_in_this_note'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: tr('clear_search'),
                      icon: const Icon(Icons.clear),
                      onPressed: onClear,
                    ),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          if (controller.text.trim().isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: Text(
                    matchCount == 0
                        ? tr('no_hits')
                        : currentMatch >= 0 && currentMatch < matchCount
                        ? tr('hit_of', {
                            'current': '${currentMatch + 1}',
                            'total': '$matchCount',
                          })
                        : tr('hits_count', {'count': '$matchCount'}),
                  ),
                ),
                IconButton(
                  tooltip: tr('prev_hit'),
                  onPressed: matchCount == 0 ? null : onPrevious,
                  icon: const Icon(Icons.keyboard_arrow_up),
                ),
                IconButton(
                  tooltip: tr('next_hit'),
                  onPressed: matchCount == 0 ? null : onNext,
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
