import 'package:material_ui/material_ui.dart';

import '../../../Daten/Modelle/note.dart';
import '../../../Daten/Modelle/space.dart';
import '../../../Daten/language/locales.dart';
import '../Zustand/app_state.dart';

/// Dialog zum Anlegen oder Bearbeiten eines Memos-Bereichs
/// (Name, Symbol, Beschreibung). Ohne [space] wird ein neuer angelegt.
Future<void> editSpace(
  BuildContext context,
  AppState state, {
  MemoSpace? space,
}) async {
  final title = TextEditingController(text: space?.title ?? '');
  final emoji = TextEditingController(text: space?.emoji ?? '');
  final description = TextEditingController(text: space?.description ?? '');
  final result = await showDialog<List<String>>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(space == null ? tr('space_create') : tr('space_edit')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('name')),
            ),
            TextField(
              controller: emoji,
              decoration: InputDecoration(labelText: tr('icon_emoji')),
            ),
            TextField(
              controller: description,
              maxLines: 3,
              decoration: InputDecoration(labelText: tr('description')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (title.text.trim().isNotEmpty) {
              Navigator.pop(context, [
                title.text.trim(),
                emoji.text.trim(),
                description.text.trim(),
              ]);
            }
          },
          child: Text(tr('save')),
        ),
      ],
    ),
  );
  title.dispose();
  emoji.dispose();
  description.dispose();
  if (result == null || !context.mounted) return;
  try {
    await state.saveSpace(
      MemoSpace(
        name: space?.name ?? '',
        title: result[0],
        emoji: result[1],
        description: result[2],
      ),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('space_save_failed', {'e': '$e'}))),
    );
  }
}

/// Löscht einen Bereich nach Rückfrage. Memos löscht serverseitig auch alle
/// Notizen des Bereichs – der Dialog nennt deren Anzahl.
Future<void> deleteSpace(
  BuildContext context,
  AppState state,
  MemoSpace space,
) async {
  final count = state.notes
      .where((note) => note.space == space.name && !note.deleted)
      .length;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('space_delete_title')),
      content: Text(tr('space_delete_body', {'count': '$count'})),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('space_delete_confirm')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await state.deleteSpace(space);
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('space_delete_failed', {'e': '$e'}))),
    );
  }
}

/// Auswahl eines Bereichs für eine Notiz (oder "kein Bereich").
///
/// Wird auf der Startseite (Notizmenü) und im Notizbildschirm verwendet. Beim
/// Wechsel in einen anderen Bereich fragt ein Dialog nach, weil die Notiz
/// dadurch für dessen Mitglieder sichtbar wird.
Future<void> chooseSpaceForNote(
  BuildContext context,
  AppState state,
  Note note,
) async {
  final selection = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.folder_off_outlined),
            title: Text(tr('no_space')),
            onTap: () => Navigator.pop(context, ''),
          ),
          for (final space in state.spaces)
            ListTile(
              leading: Text(space.emoji.isEmpty ? '📁' : space.emoji),
              title: Text(space.title),
              selected: note.space == space.name,
              onTap: () => Navigator.pop(context, space.name),
            ),
        ],
      ),
    ),
  );
  if (selection == null || !context.mounted) return;
  MemoSpace? selectedSpace;
  for (final space in state.spaces) {
    if (space.name == selection) selectedSpace = space;
  }
  if (selectedSpace != null && note.space != selectedSpace.name) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('move_to_space_title')),
        content: Text(
          tr('move_to_space_body', {'title': selectedSpace!.title}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('move')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
  }
  await state.assignSpace(note, selectedSpace);
}
