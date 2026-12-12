import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../Daten/Modelle/note.dart';
import '../../../Daten/language/locales.dart';
import '../Zustand/app_state.dart';

/// Dialog zum Suchen einer Notiz, mit der die aktuelle verknüpft werden soll.
///
/// Angeboten werden nur bereits synchronisierte Notizen (keine lokalen
/// `local-…`), nicht die Notiz selbst und keine bereits verknüpften.
/// Die gewählte Notiz wird per `Navigator.pop` zurückgegeben.
class MemoSearchDialog extends StatefulWidget {
  final String noteId;
  final Set<String> excludedIds;

  const MemoSearchDialog({
    super.key,
    required this.noteId,
    required this.excludedIds,
  });

  @override
  State<MemoSearchDialog> createState() => _MemoSearchDialogState();
}

class _MemoSearchDialogState extends State<MemoSearchDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final candidates = app.notes.where(
      (note) =>
          !note.deleted &&
          !note.isLocal &&
          note.id != widget.noteId &&
          !widget.excludedIds.contains(note.id),
    );
    final results = filterNotesByQuery(candidates, _query);

    return AlertDialog(
      title: Text(tr('link_note_title')),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: tr('search_notes'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text(
                        _query.trim().isEmpty
                            ? tr('no_notes_available')
                            : tr('no_matching_notes'),
                      ),
                    )
                  : ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final note = results[index];
                        return ListTile(
                          title: Text(
                            note.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: note.preview.isEmpty
                              ? null
                              : Text(
                                  note.preview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          onTap: () => Navigator.pop(context, note),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('cancel')),
        ),
      ],
    );
  }
}
