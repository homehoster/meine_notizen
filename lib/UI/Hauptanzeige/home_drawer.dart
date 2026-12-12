import 'package:material_ui/material_ui.dart';

import '../Helfer/Dialoge/space_dialogs.dart';
import '../Helfer/Dialoge/view_dialogs.dart';
import '../Einstellungen/settings_screen.dart';
import '../../Daten/language/locales.dart';
import '../Helfer/Zustand/app_state.dart';
import '../Helfer/app_version_text.dart';
import '../Helfer/menu_helpers.dart';

/// Ein Abschnitt des Seitenmenüs (Bereiche, Ansichten oder Tags).
class _DrawerSection {
  final String title;
  final IconData icon;
  final int count;
  final VoidCallback? onAdd;
  final Widget Function(BuildContext, int) itemBuilder;

  const _DrawerSection({
    required this.title,
    required this.icon,
    required this.count,
    required this.itemBuilder,
    this.onAdd,
  });

  /// Höhe, die der Abschnitt für alle Einträge bräuchte (Kopf + Zeilen).
  double get needed => 48.0 + count * 52.0;
}

/// Seitenmenü der Startseite.
///
/// Oben: Kopfbereich, „Alle Notizen“ und „Archiv“. In der Mitte teilen sich
/// Bereiche, Ansichten und Tags den Restplatz (leere Abschnitte geben ihren
/// Platz ab, volle sind scrollbar). Unten: Einstellungen mit App-Version.
class HomeDrawer extends StatelessWidget {
  final AppState state;

  const HomeDrawer({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Auswahl übernehmen und das Menü schließen.
    void select(NavigationTarget target) {
      state.select(target);
      Navigator.pop(context);
    }

    // Abschnittskopf im Stil der Einstellungen: Symbol + Titel in Primärfarbe.
    Widget sectionHeader(String title, IconData icon, VoidCallback? onAdd) {
      return SizedBox(
        height: 48,
        child: Row(
          children: [
            const SizedBox(width: 16),
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            if (onAdd != null)
              IconButton(
                tooltip: tr('section_add', {'title': title}),
                icon: const Icon(Icons.add),
                onPressed: onAdd,
              ),
          ],
        ),
      );
    }

    return SafeArea(
      child: Column(
        children: [
          SizedBox(
            height: 112,
            width: double.infinity,
            child: DrawerHeader(
              margin: EdgeInsets.zero,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'asset/icon/icon_professional_cold.png',
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.sticky_note_2_outlined,
                        size: 40,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('my_notes'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(tr('for_usememo')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.notes_outlined),
            title: Text(tr('all_notes')),
            selected: state.navigation.kind == NavigationKind.all,
            onTap: () => select(const NavigationTarget(NavigationKind.all)),
          ),
          ListTile(
            leading: const Icon(Icons.archive_outlined),
            title: Text(tr('archive')),
            selected: state.navigation.kind == NavigationKind.archive,
            onTap: () => select(const NavigationTarget(NavigationKind.archive)),
          ),
          const Divider(height: 1),
          // Mittlerer Bereich: Bereiche, Ansichten und Tags teilen sich den
          // gesamten Restplatz. Leere Abschnitte geben ihren Platz ab.
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final specs = <_DrawerSection>[
                  if (state.spacesSupported == true)
                    _DrawerSection(
                      title: tr('spaces'),
                      icon: Icons.folder_open_outlined,
                      count: state.spaces.length,
                      onAdd: () => editSpace(context, state),
                      itemBuilder: (context, index) {
                        final space = state.spaces[index];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(left: 16),
                          leading: Text(
                            space.emoji.isEmpty ? '📁' : space.emoji,
                            style: const TextStyle(fontSize: 20),
                          ),
                          title: Text(
                            space.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selected:
                              state.navigation.kind == NavigationKind.space &&
                              state.navigation.id == space.id,
                          onTap: () => select(
                            NavigationTarget(NavigationKind.space, space.id),
                          ),
                          trailing: PopupMenuButton<String>(
                            tooltip: tr('space_options'),
                            onSelected: (value) {
                              if (value == 'edit') {
                                editSpace(context, state, space: space);
                              } else if (value == 'delete') {
                                deleteSpace(context, state, space);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'edit',
                                child: menuLabel(
                                  Icons.edit_outlined,
                                  tr('edit'),
                                ),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: menuLabel(
                                  Icons.delete_outline,
                                  tr('delete'),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  _DrawerSection(
                    title: tr('views'),
                    icon: Icons.tune,
                    count: state.savedViews.length,
                    onAdd: () => editView(context, state),
                    itemBuilder: (context, index) {
                      final view = state.savedViews[index];
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.only(left: 16),
                        leading: Text(view.icon),
                        title: Text(
                          view.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected:
                            state.navigation.kind == NavigationKind.view &&
                            state.navigation.id == view.id,
                        onTap: () => select(
                          NavigationTarget(NavigationKind.view, view.id),
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: tr('view_options'),
                          onSelected: (value) {
                            if (value == 'edit') {
                              editView(context, state, view: view);
                            } else if (value == 'delete') {
                              state.deleteView(view.id);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'edit',
                              child: menuLabel(Icons.edit_outlined, tr('edit')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: menuLabel(
                                Icons.delete_outline,
                                tr('delete'),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  _DrawerSection(
                    title: tr('tags'),
                    icon: Icons.tag,
                    count: state.tags.length,
                    itemBuilder: (context, index) {
                      final tag = state.tags[index];
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.tag, size: 20),
                        title: Text(tag),
                        selected:
                            state.navigation.kind == NavigationKind.tag &&
                            state.navigation.id == tag,
                        onTap: () =>
                            select(NavigationTarget(NavigationKind.tag, tag)),
                      );
                    },
                  ),
                ].where((x) => x.count > 0 || x.onAdd != null).toList();

                // Platz fair verteilen: kleine Abschnitte bekommen, was sie
                // brauchen; der Rest geht an die größeren.
                const minHeight = 48.0 + 52.0 * 2;
                final order = [...specs]
                  ..sort((a, b) => a.needed.compareTo(b.needed));
                final heights = <_DrawerSection, double>{};
                var remaining = constraints.maxHeight;
                var left = order.length;
                for (final spec in order) {
                  final share = remaining / left;
                  var height = spec.needed < share ? spec.needed : share;
                  if (height < minHeight && spec.needed > height) {
                    height = spec.needed < minHeight ? spec.needed : minHeight;
                  }
                  heights[spec] = height;
                  remaining -= height;
                  left--;
                }

                return SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final spec in specs)
                        SizedBox(
                          height: heights[spec],
                          child: Column(
                            children: [
                              sectionHeader(spec.title, spec.icon, spec.onAdd),
                              if (spec.count > 0)
                                Expanded(
                                  child: ListView.builder(
                                    padding: EdgeInsets.zero,
                                    itemExtent: 52,
                                    itemCount: spec.count,
                                    itemBuilder: spec.itemBuilder,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          // Unten verankert: Einstellungen und App-Version.
          const Divider(height: 1),
          ListTile(
            dense: true,
            leading: const Icon(Icons.settings_outlined),
            title: Text(tr('settings')),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: AppVersionText(
              showBuild: false,
              prefix: 'meine Notizen v',
              style: TextStyle(color: Colors.grey[400], fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
