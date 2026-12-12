import 'package:material_ui/material_ui.dart';

import '../../../Daten/Modelle/saved_view.dart';
import '../../../Daten/language/locales.dart';
import '../Zustand/app_state.dart';

/// Dialog zum Anlegen oder Bearbeiten einer gespeicherten Ansicht
/// (Name, Symbol und Filter für Text, Tag, Anheften, Anhänge, Standort).
/// Ohne [view] wird eine neue Ansicht angelegt.
///
/// Ansichten sind rein lokal; Memos kennt dafür keinen Endpunkt.
Future<void> editView(
  BuildContext context,
  AppState state, {
  SavedView? view,
}) async {
  final name = TextEditingController(text: view?.name ?? '');
  final icon = TextEditingController(text: view?.icon ?? '◉');
  final textContains = TextEditingController(text: view?.textContains ?? '');
  final tag = TextEditingController(text: view?.tag ?? '');
  // Dreiwertige Filter ("egal" / ja / nein) als Textwerte für die Dropdowns.
  var pinned = view?.pinned == null
      ? 'any'
      : view!.pinned!
      ? 'pinned'
      : 'notPinned';
  var attachments = view?.hasAttachments == null
      ? 'any'
      : view!.hasAttachments!
      ? 'yes'
      : 'no';
  var location = view?.hasLocation == null
      ? 'any'
      : view!.hasLocation!
      ? 'yes'
      : 'no';
  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(view == null ? tr('view_create') : tr('view_edit')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('name')),
              ),
              TextField(
                controller: icon,
                decoration: InputDecoration(labelText: tr('icon_emoji')),
              ),
              TextField(
                controller: textContains,
                decoration: InputDecoration(
                  labelText: tr('view_text_contains'),
                ),
              ),
              TextField(
                controller: tag,
                decoration: InputDecoration(labelText: tr('view_tag')),
              ),
              DropdownButtonFormField<String>(
                initialValue: pinned,
                decoration: InputDecoration(labelText: tr('pin')),
                items: [
                  DropdownMenuItem(value: 'any', child: Text(tr('any'))),
                  DropdownMenuItem(
                    value: 'pinned',
                    child: Text(tr('only_pinned')),
                  ),
                  DropdownMenuItem(
                    value: 'notPinned',
                    child: Text(tr('not_pinned')),
                  ),
                ],
                onChanged: (value) =>
                    setDialogState(() => pinned = value ?? 'any'),
              ),
              DropdownButtonFormField<String>(
                initialValue: attachments,
                decoration: InputDecoration(labelText: tr('attachments')),
                items: [
                  DropdownMenuItem(value: 'any', child: Text(tr('any'))),
                  DropdownMenuItem(
                    value: 'yes',
                    child: Text(tr('with_attachments')),
                  ),
                  DropdownMenuItem(
                    value: 'no',
                    child: Text(tr('without_attachments')),
                  ),
                ],
                onChanged: (value) =>
                    setDialogState(() => attachments = value ?? 'any'),
              ),
              DropdownButtonFormField<String>(
                initialValue: location,
                decoration: InputDecoration(labelText: tr('location')),
                items: [
                  DropdownMenuItem(value: 'any', child: Text(tr('any'))),
                  DropdownMenuItem(
                    value: 'yes',
                    child: Text(tr('with_location')),
                  ),
                  DropdownMenuItem(
                    value: 'no',
                    child: Text(tr('without_location')),
                  ),
                ],
                onChanged: (value) =>
                    setDialogState(() => location = value ?? 'any'),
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
              if (name.text.trim().isNotEmpty) {
                Navigator.pop(context, {
                  'name': name.text.trim(),
                  'icon': icon.text.trim(),
                  'text': textContains.text.trim(),
                  'tag': tag.text.trim(),
                  'pinned': pinned,
                  'attachments': attachments,
                  'location': location,
                });
              }
            },
            child: Text(tr('save')),
          ),
        ],
      ),
    ),
  );
  name.dispose();
  icon.dispose();
  textContains.dispose();
  tag.dispose();
  if (result == null || !context.mounted) return;
  await state.saveView(
    SavedView(
      id: view?.id ?? 'view-${DateTime.now().microsecondsSinceEpoch}',
      name: result['name']!,
      icon: result['icon']!.isEmpty ? '◉' : result['icon']!,
      textContains: result['text']!.isEmpty ? null : result['text'],
      tag: result['tag']!.isEmpty ? null : result['tag'],
      pinned: switch (result['pinned']) {
        'pinned' => true,
        'notPinned' => false,
        _ => null,
      },
      hasAttachments: switch (result['attachments']) {
        'yes' => true,
        'no' => false,
        _ => null,
      },
      hasLocation: switch (result['location']) {
        'yes' => true,
        'no' => false,
        _ => null,
      },
    ),
  );
}
