import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../dialogs/space_dialogs.dart';
import '../models/note.dart';
import '../models/note_toc.dart';
import '../models/task_doc.dart';
import '../services/locales.dart';
import '../state/app_state.dart';
import '../components/markdown_image_blocker.dart';
import '../components/menu_helpers.dart';
import '../components/note_editor/note_attachment_section.dart';
import '../components/note_editor/note_location_section.dart';
import '../components/note_editor/note_media_actions.dart';
import '../components/note_editor/note_relation_section.dart';
import '../components/note_editor/note_search_bar.dart';
import '../components/note_editor/note_toolbar.dart';
import '../components/note_editor/note_suported_edit.dart';

const _compactFooterSectionExtent = 97.0;

/// Bildschirm zum Lesen und Bearbeiten einer Notiz.
///
/// Der Bildschirm koordiniert nur. Die Bausteine stehen in
/// `components/note_editor/`:
///  - `note_toolbar.dart`            – Markdown-Werkzeugleiste
///  - `note_search_bar.dart`         – Suche in der Notiz (UI und Treffersuche)
///  - `note_attachment_section.dart` – Anhänge, Uploads, Standort
///  - `note_location_section.dart`   – Standort-Zeile und „Standort hinzufügen“
///  - `note_relation_section.dart`   – verknüpfte Notizen
///  - `note_media_actions.dart`      – „+“-Menü, Datei/Bild/Audio/Zeichnung
/// Dialoge liegen in `dialogs/`. Interaktive Listen zeichnet
/// `components/note_editor/note_suported_edit.dart`.
///
/// Drei Modi (`mode`):
///  0 = Ansicht (Markdown gerendert, Listen direkt bearbeitbar)
///  1 = Editor  (wie Ansicht, Text direkt bearbeitbar)
///  2 = Markdown (Rohtext mit Werkzeugleiste)
class NoteScreen extends StatefulWidget {
  final Note note;
  const NoteScreen({super.key, required this.note});
  @override
  State<NoteScreen> createState() => _NoteScreenState();
}

class _NoteScreenState extends State<NoteScreen> {
  /// Rohtext der Notiz – die einzige Quelle der Wahrheit für den Inhalt.
  late final TextEditingController c;
  final TextEditingController _searchController = TextEditingController();
  late final AppState s;
  late final TaskEditCtx edit;
  final UndoHistoryController _undo = UndoHistoryController();

  /// Eigene Textfelder für Textabschnitte im Editor-Modus (Modus 1).
  final Map<TextSeg, TextEditingController> _viewTextControllers = {};
  final Map<Segment, GlobalKey> _segmentKeys = {};
  final ScrollController _viewScrollController = ScrollController();
  final ScrollController _editorScrollController = ScrollController();

  /// Der Text, in Textabschnitte und Listen zerlegt.
  List<Segment> segs = [];
  int mode = 0;
  bool _searchOpen = false;
  int _currentMatch = -1;

  /// Verzögertes lokales Speichern (600 ms nach der letzten Eingabe).
  Timer? _t;

  @override
  void initState() {
    super.initState();
    s = context.read<AppState>();
    c = TextEditingController(text: widget.note.content);
    segs = parseDoc(c.text);
    edit = TaskEditCtx(segments: () => segs, reuse: _reuse);
    // Neue, leere Notizen öffnen direkt im Markdown-Editor.
    mode = c.text.trim().isEmpty ? 2 : 0;
    s.onBeforeBackground = _saveNow;
  }

  @override
  void dispose() {
    _t?.cancel();
    if (s.onBeforeBackground == _saveNow) s.onBeforeBackground = null;
    // Lokal sichern, leere neue Notiz verwerfen, sonst sofort zum Server senden.
    s.finishEditing(widget.note, c.text);
    _searchController.dispose();
    for (final controller in _viewTextControllers.values) {
      controller.dispose();
    }
    _viewScrollController.dispose();
    _editorScrollController.dispose();
    c.dispose();
    _undo.dispose();
    super.dispose();
  }

  /// Speichert den aktuellen Text sofort lokal (z. B. beim Wechsel in den Hintergrund).
  Future<void> _saveNow() {
    _t?.cancel();
    return s.saveContent(widget.note, c.text);
  }

  /// Öffnet nur http, https und mailto; alles andere (intent:, file:, tel: …) wird blockiert.
  Future<void> _openLink(String? href) async {
    final msg = ScaffoldMessenger.of(context);
    final uri = href == null ? null : Uri.tryParse(href.trim());
    if (uri == null ||
        !const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
      msg.showSnackBar(SnackBar(content: Text(tr('link_blocked'))));
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        msg.showSnackBar(SnackBar(content: Text(tr('link_open_failed'))));
      }
    } catch (_) {
      msg.showSnackBar(SnackBar(content: Text(tr('link_open_failed'))));
    }
  }

  void _openNote(Note note) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => NoteScreen(note: note)));

  void _navigateToOffset(int offset) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (mode == 2) {
        _scrollEditorTo(offset);
      } else {
        _scrollViewTo(offset);
      }
    });
  }

  void _closeNoteFromDrawer() {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  void _handleMarkdownLink(String? href, NoteNavigation navigation) {
    final value = href?.trim();
    if (value != null && value.startsWith('#')) {
      late final String id;
      try {
        id = Uri.decodeComponent(value.substring(1));
      } on FormatException {
        _openLink(href);
        return;
      }
      final offset = navigation.anchorOffsets[id];
      if (offset != null) {
        _scrollViewTo(offset);
        return;
      }
    }
    _openLink(href);
  }

  /// Plant das lokale Speichern des Rohtextes ein.
  void _schedule() {
    _t?.cancel();
    _t = Timer(
      const Duration(milliseconds: 600),
      () => s.saveContent(widget.note, c.text),
    );
    if (mode == 2 && mounted) setState(() {});
  }

  /// Wird nach jeder Änderung an Listen/Textabschnitten aufgerufen:
  /// schreibt die Segmente zurück in den Rohtext und plant das Speichern.
  void _changed() {
    c.text = serializeDoc(segs);
    _currentMatch = -1;
    _schedule();
    if ((_searchOpen || mode == 1) && mounted) setState(() {});
  }

  void _setMode(int m) {
    if (m == mode) return;
    if (m != 2) {
      if (mode == 2) segs = parseDoc(c.text); // aus dem Rohtext neu einlesen
      edit.fresh = null;
      _syncViewTextControllers();
    }
    setState(() => mode = m);
  }

  /// Gleicht die Textfelder des Editor-Modus mit den aktuellen Segmenten ab.
  void _syncViewTextControllers() {
    final textSegments = segs.whereType<TextSeg>().toSet();
    for (final segment in _viewTextControllers.keys.toList()) {
      if (!textSegments.contains(segment)) {
        _viewTextControllers.remove(segment)?.dispose();
      }
    }
    for (final segment in textSegments) {
      final controller = _viewTextControllers[segment];
      if (controller == null) {
        _viewTextControllers[segment] = TextEditingController(
          text: segment.text,
        );
      } else if (controller.text != segment.text) {
        controller.value = TextEditingValue(
          text: segment.text,
          selection: TextSelection.collapsed(offset: segment.text.length),
        );
      }
    }
  }

  // --- Suche in der Notiz ----------------------------------------------------

  List<TextSelection> get _searchMatches =>
      findSearchMatches(c.text, _searchController.text);

  void _searchChanged(String value) {
    setState(() => _currentMatch = -1);
    if (value.trim().isNotEmpty) _navigateSearch(1);
  }

  void _clearSearchText() {
    _searchController.clear();
    _searchChanged('');
  }

  void _toggleSearch() {
    if (_searchOpen) {
      _searchController.clear();
      setState(() {
        _searchOpen = false;
        _currentMatch = -1;
      });
      return;
    }
    setState(() => _searchOpen = true);
  }

  /// Springt zum nächsten (`direction > 0`) oder vorherigen Treffer.
  void _navigateSearch(int direction) {
    final matches = _searchMatches;
    if (matches.isEmpty) {
      setState(() => _currentMatch = -1);
      return;
    }
    setState(() {
      if (direction > 0) {
        _currentMatch = (_currentMatch + 1) % matches.length;
      } else {
        _currentMatch = _currentMatch <= 0
            ? matches.length - 1
            : _currentMatch - 1;
      }
    });

    final match = matches[_currentMatch];
    if (mode == 2) {
      c.selection = match;
      _scrollEditorTo(match.start);
    } else {
      _scrollViewTo(match.start);
    }
  }

  /// Markdown-Modus: Zeilenposition des Treffers berechnen und dorthin scrollen.
  void _scrollEditorTo(int charOffset) {
    if (!_editorScrollController.hasClients) return;
    final painter = TextPainter(
      text: TextSpan(
        text: c.text,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: MediaQuery.sizeOf(context).width - 24);
    final dy = painter
        .getOffsetForCaret(TextPosition(offset: charOffset), Rect.zero)
        .dy;
    painter.dispose();
    final position = _editorScrollController.position;
    final target = (dy - position.viewportDimension * 0.3)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    _editorScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// Ansicht/Editor: Segment des Treffers finden und anteilig darin scrollen.
  void _scrollViewTo(int charOffset, {bool retry = true}) {
    if (!_viewScrollController.hasClients) return;
    var offset = 0;
    Segment? target;
    var segStart = 0;
    var segLength = 0;
    for (final segment in segs) {
      final length = serializeDoc([segment]).length;
      if (charOffset >= offset && charOffset < offset + length + 1) {
        target = segment;
        segStart = offset;
        segLength = length;
        break;
      }
      offset += length + 1;
    }

    final position = _viewScrollController.position;
    final box = target == null
        ? null
        : _segmentKeys[target]?.currentContext?.findRenderObject();

    if (box is! RenderBox || !box.attached) {
      // Segment ist noch nicht gebaut (weit unten): grob hinspringen, dann erneut versuchen.
      final total = c.text.isEmpty ? 1 : c.text.length;
      _viewScrollController.jumpTo(
        (position.maxScrollExtent * charOffset / total)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble(),
      );
      if (retry) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollViewTo(charOffset, retry: false);
        });
      }
      return;
    }

    final fraction = segLength == 0
        ? 0.0
        : ((charOffset - segStart) / segLength).clamp(0.0, 1.0);
    final reveal = RenderAbstractViewport.of(box)
        .getOffsetToReveal(box, 0.0)
        .offset;
    final goal =
        (reveal + box.size.height * fraction - position.viewportDimension * 0.3)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    _viewScrollController.animateTo(
      goal,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  // --- Textabschnitte und Listen in der Ansicht --------------------------------

  TextEditingController _viewController(TextSeg segment) => _viewTextControllers
      .putIfAbsent(segment, () => TextEditingController(text: segment.text));

  void _viewTextChanged(TextSeg segment, String value) {
    segment.text = value;
    _changed();
  }

  /// Neuer Eintrag ist ein Duplikat: bestehenden Eintrag wieder öffnen, neuen verwerfen.
  void _reuse(Task fresh, Task existing) {
    setState(() {
      for (final sg in segs) {
        if (sg is TaskSeg) removeTask(sg.roots, fresh);
      }
      reopenTask(segs, existing);
      edit.fresh = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    _changed();
  }

  /// Hängt einen leeren Eintrag an die letzte Liste gleichen Typs an
  /// (oder legt eine neue Liste an) und startet die Eingabe.
  void _addListItem(TaskListType type) {
    if (!s.assistedEditingEnabled) return;
    final t = Task('');
    setState(() {
      if (segs.isNotEmpty &&
          segs.last is TaskSeg &&
          (segs.last as TaskSeg).type == type) {
        (segs.last as TaskSeg).roots.add(t);
      } else {
        segs.add(TaskSeg([t], type: type));
      }
      edit.fresh = t;
    });
    _changed();
  }

  // --- „+“-Menü ----------------------------------------------------------------

  Future<void> _showAddMenu() async {
    final action = await showNoteAddMenu(
      context,
      assistedEditingEnabled: s.assistedEditingEnabled,
    );
    if (action == null || !mounted) return;
    final media = NoteMediaActions(state: s, note: widget.note);
    switch (action) {
      case NoteAddAction.task:
        _addListItem(TaskListType.task);
      case NoteAddAction.bullet:
        _addListItem(TaskListType.bullet);
      case NoteAddAction.numbered:
        _addListItem(TaskListType.numbered);
      case NoteAddAction.file:
        await media.pickFile(context);
      case NoteAddAction.image:
        await media.pickImage(context, ImageSource.gallery);
      case NoteAddAction.camera:
        await media.pickImage(context, ImageSource.camera);
      case NoteAddAction.drawing:
        await media.drawImage(context);
      case NoteAddAction.markImage:
        await media.markImage(context);
      case NoteAddAction.audio:
        await media.recordAudio(context);
      case NoteAddAction.location:
        await addCurrentLocation(context, s, widget.note);
      case NoteAddAction.memoReference:
        await addMemoReference(context, s, widget.note);
    }
  }

  // --- Inhalt --------------------------------------------------------------------

  Widget _body(bool blockMarkdownImages, NoteNavigation navigation) {
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (mode != 2) {
      final editing = mode == 1;
      return Column(
        children: [
          Expanded(
            child: SelectionArea(
              child: ListView(
                controller: _viewScrollController,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  for (final seg in segs)
                    KeyedSubtree(
                      key: _segmentKeys.putIfAbsent(seg, GlobalKey.new),
                      child: seg is TextSeg
                          ? (seg.text.trim().isEmpty && !editing
                                ? const SizedBox.shrink()
                                : editing
                                ? TextField(
                                    controller: _viewController(seg),
                                    maxLines: null,
                                    onChanged: (value) =>
                                        _viewTextChanged(seg, value),
                                    decoration: const InputDecoration(
                                      border: InputBorder.none,
                                    ),
                                  )
                                : MarkdownBody(
                                    data: removeHtmlAnchorTags(seg.text),
                                    onTapLink: (t, href, title) =>
                                        _handleMarkdownLink(href, navigation),
                                    imageBuilder: blockMarkdownImages
                                        ? blockedMarkdownImage
                                        : null,
                                  ))
                          : TaskSegView(
                              key: ObjectKey(seg),
                              seg: seg as TaskSeg,
                              edit: edit,
                              onChanged: _changed,
                              onOpenLink: (href) =>
                                  _handleMarkdownLink(href, navigation),
                              assistedEditingEnabled: s.assistedEditingEnabled,
                              textEditable: editing || s.assistedEditingEnabled,
                              blockMarkdownImages: blockMarkdownImages,
                            ),
                    ),
                ],
              ),
            ),
          ),
          if (!keyboardVisible)
            NoteAttachmentSection(
              note: widget.note,
              compact: true,
              onOpenLink: _openLink,
            ),
          if (!keyboardVisible)
            NoteRelationSection(
              note: widget.note,
              compact: true,
              onOpenNote: _openNote,
            ),
        ],
      );
    }
    return Column(
      children: [
        NoteToolbar(
          controller: c,
          undoController: _undo,
          assistedEditingEnabled: s.assistedEditingEnabled,
          onChanged: _schedule,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: c,
              scrollController: _editorScrollController,
              undoController: _undo,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              onChanged: (_) => _schedule(),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: tr('write_note'),
              ),
            ),
          ),
        ),
        if (!keyboardVisible)
          NoteAttachmentSection(
            note: widget.note,
            compact: true,
            onOpenLink: _openLink,
          ),
        if (!keyboardVisible)
          NoteRelationSection(
            note: widget.note,
            compact: true,
            onOpenNote: _openNote,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final blockMarkdownImages = app.blockMarkdownImages;
    final navigation = buildNoteNavigation(c.text);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hasCompactAttachments =
        !keyboardVisible &&
        (widget.note.attachments.isNotEmpty ||
            widget.note.pendingAttachments.isNotEmpty ||
            widget.note.location != null);
    final hasCompactMemoLinks =
        !keyboardVisible &&
        widget.note.relations.any((relation) {
          if (relation.type != 'REFERENCE') return false;
          final memoId = relation.otherMemoId(widget.note.id);
          return memoId != null &&
              memoId.isNotEmpty &&
              memoId != widget.note.id;
        });
    final compactFooterHeight =
        (hasCompactAttachments ? _compactFooterSectionExtent : 0.0) +
        (hasCompactMemoLinks ? _compactFooterSectionExtent : 0.0);
    final matchCount = _searchOpen ? _searchMatches.length : 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.note.isLocal ? tr('new_note') : tr('note')),
        actions: [
          IconButton(
            tooltip: _searchOpen ? tr('close_search') : tr('search_in_note'),
            icon: Icon(_searchOpen ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          // Sichtbarkeit der Notiz (privat / geschützt / öffentlich / Bereich).
          PopupMenuButton<String>(
            tooltip: tr('visibility_tooltip', {
              'label': visibilityLabel(widget.note.visibility),
            }),
            icon: Icon(visibilityIcon(widget.note.visibility)),
            onSelected: (visibility) async {
              await s.setVisibility(widget.note, visibility);
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'PRIVATE',
                child: menuLabel(
                  Icons.lock_outline,
                  tr('vis_private'),
                  style: widget.note.visibility == 'PRIVATE'
                      ? const TextStyle(fontWeight: FontWeight.bold)
                      : null,
                ),
              ),
              PopupMenuItem(
                value: 'PUBLIC',
                child: menuLabel(
                  Icons.public_outlined,
                  tr('vis_public'),
                  style: widget.note.visibility == 'PUBLIC'
                      ? const TextStyle(fontWeight: FontWeight.bold)
                      : null,
                ),
              ),
              PopupMenuItem(
                value: 'PROTECTED',
                child: menuLabel(
                  Icons.group_outlined,
                  tr('vis_protected'),
                  style: widget.note.visibility == 'PROTECTED'
                      ? const TextStyle(fontWeight: FontWeight.bold)
                      : null,
                ),
              ),
              if (widget.note.space != null)
                PopupMenuItem(
                  value: 'SPACE',
                  child: menuLabel(
                    Icons.folder_shared_outlined,
                    tr('vis_space'),
                    style: widget.note.visibility == 'SPACE'
                        ? const TextStyle(fontWeight: FontWeight.bold)
                        : null,
                  ),
                ),
            ],
          ),
          IconButton(
            icon: Icon(
              s.widgetIds.contains(widget.note.id)
                  ? Icons.widgets
                  : Icons.widgets_outlined,
            ),
            tooltip: tr('show_in_widget'),
            onPressed: () async {
              await s.toggleWidget(widget.note);
              setState(() {});
            },
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'pin':
                  s.setPinned(widget.note, !widget.note.pinned);
                case 'archive':
                  s.archive(widget.note);
                case 'restore':
                  s.restore(widget.note);
                case 'space':
                  chooseSpaceForNote(context, s, widget.note);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'pin',
                child: menuLabel(
                  Icons.push_pin_outlined,
                  widget.note.pinned ? tr('unpin') : tr('pin'),
                ),
              ),
              if (widget.note.state == NoteState.normal)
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
                  child: menuLabel(Icons.unarchive_outlined, tr('restore')),
                ),
              if (app.spacesSupported == true)
                PopupMenuItem(
                  value: 'space',
                  child: menuLabel(
                    Icons.folder_open_outlined,
                    tr('assign_space'),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Umschalter Ansicht / Editor / Markdown.
          Padding(
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(tr('view')),
                ),
                ButtonSegment(
                  value: 1,
                  icon: const Icon(Icons.edit_note),
                  label: Text(tr('mode_editor')),
                ),
                const ButtonSegment(
                  value: 2,
                  icon: Icon(Icons.code),
                  label: Text('Markdown'),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (v) => _setMode(v.first),
            ),
          ),
          if (_searchOpen)
            NoteSearchBar(
              controller: _searchController,
              matchCount: matchCount,
              currentMatch: _currentMatch,
              onChanged: _searchChanged,
              onClear: _clearSearchText,
              onPrevious: () => _navigateSearch(-1),
              onNext: () => _navigateSearch(1),
            ),
          Expanded(child: _body(blockMarkdownImages, navigation)),
        ],
      ),
      drawer: navigation.entries.isEmpty
          ? null
          : Drawer(
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: IconButton(
                        tooltip: tr('close_contents'),
                        icon: const Icon(Icons.arrow_back),
                        onPressed: _closeNoteFromDrawer,
                      ),
                      title: Text(
                        tr('table_of_contents'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        itemCount: navigation.entries.length,
                        itemBuilder: (context, index) {
                          final entry = navigation.entries[index];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsetsDirectional.only(
                              start: 16.0 + (entry.level - 1) * 16,
                              end: 16,
                            ),
                            title: Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _navigateToOffset(entry.offset),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
      floatingActionButton: mode != 2
          ? Padding(
              padding: EdgeInsets.only(bottom: compactFooterHeight),
              child: FloatingActionButton(
                onPressed: _showAddMenu,
                tooltip: tr('add_entry_tooltip'),
                child: const Icon(Icons.add),
              ),
            )
          : null,
    );
  }
}
