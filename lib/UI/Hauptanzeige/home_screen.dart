import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../Daten/Modelle/note.dart';
import '../../Daten/language/locales.dart';
import '../Helfer/Zustand/app_state.dart';
import './home_drawer.dart';
import './note_card.dart';
import '../Notizen/note_screen.dart';
import '../Einstellungen/settings_screen.dart';

/// Öffnet eine Notiz im Notizbildschirm.
void openNote(BuildContext c, Note n) => Navigator.of(
  c,
).push(MaterialPageRoute(builder: (_) => NoteScreen(note: n)));

/// Startseite: Titelleiste mit Suche und Sync, Hinweis-Banner, Liste der
/// Notizkarten und der „+“-Knopf für neue Notizen.
///
/// Seitenmenü, Notizkarte und Dialoge stehen in eigenen Dateien:
///  - `UI/Hauptanzeige/home_drawer.dart`  – Seitenmenü
///  - `UI/Hauptanzeige/note_card.dart`    – Karte mit Aktionsmenü
///  - `UI/Hauptanzeige/note_preview.dart` – Vorschau auf der Karte
///  - `UI/Helfer/Dialoge/space_dialogs.dart`, `UI/Helfer/Dialoge/view_dialogs.dart`
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  bool _isSearchOpen = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Bei einer Suche wechselt die Ansicht zu „Alle Notizen“, damit alle
  /// aktiven Notizen durchsucht werden.
  void _searchChanged(String query) {
    if (query.trim().isNotEmpty &&
        context.read<AppState>().navigation.kind != NavigationKind.all) {
      context.read<AppState>().select(
        const NavigationTarget(NavigationKind.all),
      );
    }
    setState(() {});
  }

  void _toggleSearch() {
    if (_isSearchOpen) {
      _searchController.clear();
      setState(() => _isSearchOpen = false);
      return;
    }
    setState(() => _isSearchOpen = true);
  }

  Future<void> _disableAutomaticBackups(AppState state) async {
    try {
      await state.setAutomaticBackupsEnabled(false);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('backup_disable_failed', {'error': '$error'})),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final query = _searchController.text.trim();
    final notes = query.isEmpty
        ? s.selectedNotes
        : filterNotesByQuery(s.visible, query);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.screenTitle),
        actions: [
          IconButton(
            tooltip: _isSearchOpen ? tr('close_search') : tr('search_notes'),
            icon: Icon(_isSearchOpen ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          if (s.syncing)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(icon: const Icon(Icons.sync), onPressed: s.sync),
        ],
      ),
      drawer: Drawer(child: HomeDrawer(state: s)),
      body: Column(
        children: [
          // Einmaliger Hinweis (z. B. Backup-Probleme).
          if (s.notice != null)
            MaterialBanner(
              content: Text(s.notice!),
              actions: [
                TextButton(onPressed: s.dismissNotice, child: const Text('OK')),
              ],
            ),
          // Automatische Backups sind an, aber der Ordner ist nicht nutzbar.
          if (s.automaticBackupsEnabled && s.backupFolderError != null)
            MaterialBanner(
              content: Text(
                tr('backup_banner', {'error': '${s.backupFolderError}'}),
              ),
              leading: Icon(
                Icons.warning_amber_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                  child: Text(tr('renew_access')),
                ),
                TextButton(
                  onPressed: () => _disableAutomaticBackups(s),
                  child: Text(tr('deactivate')),
                ),
              ],
            ),
          // Letzter Sync-Fehler mit „Erneut“.
          if (s.error != null)
            MaterialBanner(
              content: Text(
                tr('sync_error', {'error': '${s.error}'}),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                TextButton(onPressed: s.sync, child: Text(tr('retry'))),
              ],
            ),
          if (_isSearchOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: _searchChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: tr('search_notes'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr('clear_search'),
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            _searchChanged('');
                          },
                        ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          Expanded(
            child: !s.configured && notes.isEmpty
                ? Center(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                      child: Text(tr('setup_server')),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: s.sync,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(top: 6, bottom: 96),
                      itemCount: notes.length,
                      itemBuilder: (ctx, i) => NoteCard(
                        note: notes[i],
                        state: s,
                        onOpen: () => openNote(ctx, notes[i]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final n = await s.create();
          if (context.mounted) openNote(context, n);
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
