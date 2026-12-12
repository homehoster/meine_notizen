import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../Helfer/Dialoge/space_dialogs.dart';
import '../../Daten/Modelle/note.dart';
import '../../Daten/language/locales.dart';
import '../Helfer/Zustand/app_state.dart';
import '../Helfer/menu_helpers.dart';
import './note_preview.dart';

/// Teilt den Memos-Link einer Notiz über das System-Teilen-Menü.
Future<void> shareNote(BuildContext context, AppState state, Note note) async {
  final uri = Uri.parse(
    '${state.baseUrl}/memos/${Uri.encodeComponent(note.id)}',
  );
  try {
    await SharePlus.instance.share(
      ShareParams(text: uri.toString(), subject: note.title),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('share_failed', {'e': '$e'}))),
    );
  }
}

/// Eine Notizkarte der Startseite: Vorschau links, Aktionsmenü und
/// Statussymbole (nicht synchronisiert, im Widget, Sichtbarkeit) rechts.
class NoteCard extends StatelessWidget {
  final Note note;
  final AppState state;

  /// Wird beim Antippen der Karte aufgerufen (öffnet die Notiz).
  final VoidCallback onOpen;

  const NoteCard({
    super.key,
    required this.note,
    required this.state,
    required this.onOpen,
  });

  /// Führt die im Notizmenü gewählte Aktion aus.
  Future<void> _onAction(BuildContext context, String value) async {
    final s = state;
    final n = note;
    switch (value) {
      case 'pin':
        await s.setPinned(n, !n.pinned);
      case 'archive':
        await s.archive(n);
      case 'restore':
        await s.restore(n);
      case 'space':
        await chooseSpaceForNote(context, s, n);
      case 'widget':
        await s.toggleWidget(n);
      case 'share':
        await shareNote(context, s, n);
      case 'delete':
        await s.deleteNote(n);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final n = note;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: NotePreview(n, s.blockMarkdownImages)),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<String>(
                    onSelected: (value) => _onAction(context, value),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'pin',
                        child: menuLabel(
                          Icons.push_pin_outlined,
                          n.pinned ? tr('unpin') : tr('pin'),
                        ),
                      ),
                      if (n.state == NoteState.normal)
                        PopupMenuItem(
                          value: 'archive',
                          child: menuLabel(
                            Icons.archive_outlined,
                            tr('archive_action'),
                          ),
                        )
                      else
                        PopupMenuItem(
                          value: 'restore',
                          child: menuLabel(
                            Icons.unarchive_outlined,
                            tr('restore'),
                          ),
                        ),
                      if (s.spacesSupported == true)
                        PopupMenuItem(
                          value: 'space',
                          child: menuLabel(
                            Icons.folder_open_outlined,
                            tr('assign_space'),
                          ),
                        ),
                      if (!n.isLocal)
                        PopupMenuItem(
                          value: 'share',
                          child: menuLabel(
                            Icons.share_outlined,
                            tr('share_link'),
                          ),
                        ),
                      PopupMenuItem(
                        value: 'widget',
                        child: menuLabel(
                          Icons.widgets_outlined,
                          s.widgetIds.contains(n.id)
                              ? tr('remove_from_widget')
                              : tr('show_in_widget'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: menuLabel(
                          Icons.delete_outline,
                          tr('delete'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Wolke: Änderungen noch nicht auf dem Server.
                  if (n.dirty) const Icon(Icons.cloud_off, size: 18),
                  // Notiz erscheint im Homescreen-Widget.
                  if (s.widgetIds.contains(n.id))
                    const Icon(Icons.widgets, size: 18),
                  Tooltip(
                    message: visibilityLabel(n.visibility),
                    child: Icon(visibilityIcon(n.visibility), size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
