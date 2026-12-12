import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../Helfer/Dialoge/memo_search_dialog.dart';
import '../../../Daten/Modelle/note.dart';
import '../../../Daten/language/locales.dart';
import '../../Helfer/Zustand/app_state.dart';
import '../../Helfer/show_message.dart';

/// Liste der Notizen, mit denen die aktuelle verknüpft ist (Memos-
/// „Referenzen“). Antippen öffnet die verknüpfte Notiz, das Symbol rechts
/// entfernt die Verknüpfung.
///
/// [onOpenNote] wird zum Öffnen verwendet, damit dieser Baustein den
/// Notizbildschirm nicht importieren muss.
class NoteRelationSection extends StatelessWidget {
  final Note note;
  final bool compact;
  final ValueChanged<Note> onOpenNote;

  const NoteRelationSection({
    super.key,
    required this.note,
    required this.onOpenNote,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();

    // Je verknüpfter Notiz nur eine Relation (Duplikate ausfiltern).
    final relationsById = <String, MemoRelation>{};
    for (final relation in note.relations) {
      if (relation.type != 'REFERENCE') continue;
      final id = relation.otherMemoId(note.id);
      if (id != null && id.isNotEmpty && id != note.id) {
        relationsById.putIfAbsent(id, () => relation);
      }
    }

    Widget tile(String id, MemoRelation relation) {
      final linkedNote = s.byId(id);
      final title =
          linkedNote?.title ?? relation.otherMemoSnippet(note.id) ?? 'Memo $id';
      return ListTile(
        dense: compact,
        leading: const Icon(Icons.sticky_note_2_outlined),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: linkedNote == null ? Text('Memo $id') : null,
        onTap: linkedNote == null ? null : () => onOpenNote(linkedNote),
        trailing: IconButton(
          tooltip: tr('link_remove'),
          icon: const Icon(Icons.link_off),
          onPressed: note.busy
              ? null
              : () async {
                  try {
                    await s.removeMemoReference(relation);
                  } catch (e) {
                    if (context.mounted) {
                      showMessage(
                        context,
                        tr('link_remove_failed', {'e': '$e'}),
                      );
                    }
                  }
                },
        ),
      );
    }

    final entries = relationsById.entries.toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        if (compact)
          SizedBox(
            height: 96,
            child: ListView(
              primary: false,
              children: [
                for (final entry in entries) tile(entry.key, entry.value),
              ],
            ),
          )
        else
          for (final entry in entries) tile(entry.key, entry.value),
      ],
    );
  }
}

/// Fragt nach einer Notiz und verknüpft sie mit [note].
///
/// Verknüpfungen gibt es nur zwischen bereits synchronisierten Notizen.
Future<void> addMemoReference(
  BuildContext context,
  AppState state,
  Note note,
) async {
  if (note.isLocal) {
    showMessage(context, tr('note_must_sync'));
    return;
  }
  final relatedNote = await showDialog<Note>(
    context: context,
    builder: (_) => MemoSearchDialog(
      noteId: note.id,
      excludedIds: note.relatedMemoIds.toSet(),
    ),
  );
  if (relatedNote == null || !context.mounted) return;
  try {
    await state.addMemoReference(note, relatedNote);
  } catch (e) {
    if (context.mounted) {
      showMessage(context, tr('link_add_failed', {'e': '$e'}));
    }
  }
}
