import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../../Daten/Modelle/task_doc.dart';
import '../../../Daten/Modelle/note_toc.dart';
import '../markdown_image_blocker.dart';
import '../../../Daten/language/locales.dart';

// Interaktive Listen (Aufgaben, Aufzählung, Nummerierung) in der Notizansicht.
//
// Aufbau, von außen nach innen:
//
//   TaskSegView      – eine zusammenhängende Liste (ein `TaskSeg`) samt
//                      „Erledigt“-Bereich; hält die gemeinsamen Aktionen
//   └─ _Level        – eine Ebene von Einträgen (Wurzel oder Unteraufgaben),
//                      bei aktivem „Assistierten Bearbeiten“ umsortierbar
//      └─ _TaskRow   – eine Zeile: Griff, Checkbox, Text, Menü
//
// Die Widgets ändern direkt die `Task`-Objekte des Dokumentmodells
// (`Daten/Modelle/task_doc.dart`) und melden jede Änderung über `onChanged` an den
// Notizbildschirm. Dieser schreibt die Segmente zurück in den Markdown-Text
// und plant das Speichern.

/// Gemeinsamer Zustand für das Bearbeiten von Listeneinträgen innerhalb einer Notiz.
///
/// Wird vom Notizbildschirm angelegt und an alle Listen der Notiz gereicht,
/// damit z. B. die Duplikatsuche auch Einträge aus anderen Listen findet.
class TaskEditCtx {
  /// Eben neu angelegter Eintrag (noch nicht bestätigt) – nur für ihn gibt es Vorschläge.
  Task? fresh;

  /// Alle Segmente der Notiz (für die Duplikatsuche).
  /// Als Funktion übergeben, weil sich die Segmentliste im Notizbildschirm
  /// ändert und hier immer der aktuelle Stand gebraucht wird.
  final List<Segment> Function() segments;

  /// Vorhandenen Eintrag statt eines neuen verwenden.
  /// Der Notizbildschirm öffnet dann [existing] wieder und verwirft [fresh].
  final void Function(Task fresh, Task existing) reuse;

  TaskEditCtx({required this.segments, required this.reuse});
}

/// Zählt erledigte Einträge samt aller Unteraufgaben (für „Erledigt (n)“).
int _countDone(List<Task> ts) =>
    ts.fold(0, (n, t) => n + (t.done ? 1 : 0) + _countDone(t.children));

/// Eine zusammenhängende Liste einer Notiz.
///
/// Bei Aufgabenlisten werden erledigte Einträge ausgeblendet und stattdessen
/// in einem einklappbaren Bereich „Erledigt (n)“ gezeigt – aber nur bei
/// aktivem „Assistierten Bearbeiten“.
class TaskSegView extends StatefulWidget {
  final TaskSeg seg;
  final TaskEditCtx edit;

  /// Wird nach jeder Änderung aufgerufen (Notiz neu serialisieren und speichern).
  final VoidCallback onChanged;

  /// Öffnet einen angetippten Link (die Prüfung der Schemata liegt im Notizbildschirm).
  final ValueChanged<String?> onOpenLink;
  final bool assistedEditingEnabled;
  final bool textEditable;
  final bool blockMarkdownImages;
  const TaskSegView({
    super.key,
    required this.seg,
    required this.edit,
    required this.onChanged,
    required this.onOpenLink,
    required this.assistedEditingEnabled,
    required this.textEditable,
    required this.blockMarkdownImages,
  });

  @override
  State<TaskSegView> createState() => _TaskSegViewState();
}

/// Zustand der Liste. Die Zeilen (`_TaskRow`) und Ebenen (`_Level`) rufen
/// die Aktionen dieser Klasse über `host` auf, damit Logik und Anzeige
/// getrennt bleiben.
class _TaskSegViewState extends State<TaskSegView> {
  TaskEditCtx get edit => widget.edit;

  /// Nach strukturellen Änderungen (hinzufügen, löschen, umsortieren):
  /// Eltern-Status abgleichen, neu zeichnen und die Notiz informieren.
  void _changed() {
    syncParents(widget.seg.roots);
    setState(() {});
    widget.onChanged();
  }

  /// Checkbox: Eintrag samt Unteraufgaben umschalten, Eltern nachziehen.
  void _toggle(Task t) {
    toggleTask(widget.seg.roots, t);
    setState(() {});
    widget.onChanged();
  }

  /// Text wurde getippt: Vorschläge aktualisieren und speichern.
  void _typed() {
    setState(() {});
    widget.onChanged();
  }

  /// Eingabe beendet (Fokus verloren).
  /// Leere Einträge ohne Unterpunkte werden entfernt, sonst wird der Text
  /// von Leerzeichen am Rand befreit.
  void _commit(Task t) {
    if (edit.fresh == t) edit.fresh = null;
    final text = t.text.trim();
    if (text.isEmpty && t.children.isEmpty) {
      removeTask(widget.seg.roots, t);
    } else {
      t.text = text;
    }
    _changed();
  }

  void _delete(Task t) {
    removeTask(widget.seg.roots, t);
    _changed();
  }

  /// Legt unter [parent] eine leere Unteraufgabe an und startet die Eingabe.
  void _addChild(Task parent) {
    final t = Task('');
    parent.children.add(t);
    edit.fresh = t;
    _changed();
  }

  /// Fügt direkt hinter [task] einen leeren Eintrag derselben Ebene ein.
  void _addSibling(List<Task> siblings, Task task) {
    final t = Task('');
    siblings.insert(siblings.indexOf(task) + 1, t);
    edit.fresh = t;
    _changed();
  }

  /// Zeilen des „Erledigt“-Bereichs: erledigte Einträge (und Eltern mit
  /// erledigten Kindern) samt Unteraufgaben, durchgestrichen und eingerückt.
  List<Widget> _doneRows(Task t, int depth) => [
    if (hasDoneTask(t))
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.only(left: 16.0 + depth * 24, right: 16),
        leading: Checkbox(
          // `null` = „teilweise“: nur ein Teil der Unteraufgaben ist erledigt.
          tristate: true,
          value: t.done
              ? true
              : t.children.any(hasDoneTask)
              ? null
              : false,
          onChanged: (_) => _toggle(t),
        ),
        title: MarkdownBody(
          data: removeHtmlAnchorTags(t.text),
          onTapLink: (text, href, title) => widget.onOpenLink(href),
          imageBuilder: widget.blockMarkdownImages
              ? blockedMarkdownImage
              : null,
          styleSheet: MarkdownStyleSheet(
            p: TextStyle(
              decoration: t.done ? TextDecoration.lineThrough : null,
              color: t.done ? Theme.of(context).disabledColor : null,
            ),
          ),
        ),
      ),
    for (final c in t.children) ..._doneRows(c, depth + 1),
  ];

  @override
  Widget build(BuildContext context) {
    // Den „Erledigt“-Bereich gibt es nur bei Aufgabenlisten, nicht bei
    // Aufzählungen und Nummerierungen.
    final isTaskList = widget.seg.type == TaskListType.task;
    final done = isTaskList
        ? widget.seg.roots.where(hasDoneTask).toList()
        : <Task>[];
    final doneCount = isTaskList ? _countDone(widget.seg.roots) : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Level(
          tasks: widget.seg.roots,
          host: this,
          assistedEditingEnabled: widget.assistedEditingEnabled,
        ),
        if (widget.assistedEditingEnabled && done.isNotEmpty)
          ExpansionTile(
            key: ObjectKey(widget.seg),
            title: Text(tr('done_count', {'count': '$doneCount'})),
            children: [for (final t in done) ..._doneRows(t, 0)],
          ),
      ],
    );
  }
}

/// Eine Ebene von Einträgen: entweder die Wurzel der Liste oder die
/// Unteraufgaben eines Eintrags (rekursiv eingerückt).
class _Level extends StatelessWidget {
  final List<Task> tasks;
  final _TaskSegViewState host;
  final bool assistedEditingEnabled;
  const _Level({
    required this.tasks,
    required this.host,
    required this.assistedEditingEnabled,
  });

  @override
  Widget build(BuildContext context) {
    // Mit „Assistiertem Bearbeiten“ sind erledigte Einträge ausgeblendet
    // (sie stehen im Bereich „Erledigt“). Ohne zeigt die Liste alles.
    final visible = assistedEditingEnabled
        ? tasks.where((t) => !t.done).toList()
        : tasks;
    Widget item(int index) {
      final task = visible[index];
      return Column(
        key: ObjectKey(task),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TaskRow(task: task, siblings: tasks, index: index, host: host),
          if (task.children.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: _Level(
                tasks: task.children,
                host: host,
                assistedEditingEnabled: assistedEditingEnabled,
              ),
            ),
        ],
      );
    }

    // Ohne Bearbeitungshilfen: einfache Spalte, kein Drag-and-drop.
    if (!assistedEditingEnabled) {
      return Column(
        children: [for (var i = 0; i < visible.length; i++) item(i)],
      );
    }
    // Mit Bearbeitungshilfen: umsortierbar. Der Griff in der Zeile startet
    // das Ziehen (`buildDefaultDragHandles: false`); die Liste scrollt nicht
    // selbst, sondern liegt im ListView des Notizbildschirms.
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: visible.length,
      onReorderItem: (oldIndex, newIndex) {
        // Indizes beziehen sich nur auf die sichtbaren Einträge; ausgeblendete
        // (erledigte) behalten ihre Position.
        reorderVisible(tasks, (task) => !task.done, oldIndex, newIndex);
        host._changed();
      },
      itemBuilder: (context, index) => item(index),
    );
  }
}

/// Eine Zeile mit direkt bearbeitbarem Text (kein Popup).
///
/// Zwei Darstellungen: Im Ruhezustand wird der Text als Markdown gerendert
/// (Links, fett …), beim Antippen wird er zum Textfeld. Verliert das Feld den
/// Fokus, wird die Eingabe übernommen (`_commit`).
class _TaskRow extends StatefulWidget {
  final Task task;

  /// Die Liste, in der dieser Eintrag steht (für „Eintrag auf gleicher Ebene“).
  final List<Task> siblings;

  /// Position unter den sichtbaren Einträgen (für Nummerierung und Drag-Griff).
  final int index;
  final _TaskSegViewState host;
  const _TaskRow({
    required this.task,
    required this.siblings,
    required this.index,
    required this.host,
  });

  @override
  State<_TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<_TaskRow> {
  late final TextEditingController _c = TextEditingController(
    text: widget.task.text,
  );
  final FocusNode _f = FocusNode();

  /// `true` = Textfeld sichtbar, `false` = gerenderter Markdown-Text.
  late bool _editing;

  @override
  void initState() {
    super.initState();
    // Neu angelegte Einträge starten direkt im Eingabemodus.
    _editing =
        widget.host.widget.textEditable &&
        widget.host.edit.fresh == widget.task;
    _f.addListener(_onFocus);
    if (_editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _f.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _TaskRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Textbearbeitung wurde ausgeschaltet, während getippt wurde.
    if (!widget.host.widget.textEditable && _editing) {
      _editing = false;
      if (_f.hasFocus) widget.host._commit(widget.task);
    }
  }

  /// Fokus verloren → Eingabe übernehmen. Das geschieht erst nach dem
  /// Frame, damit ein kurzer Fokuswechsel (z. B. Tipp auf einen Vorschlag)
  /// die Eingabe nicht vorzeitig beendet.
  void _onFocus() {
    if (_f.hasFocus || !_editing) return;
    final host = widget.host;
    final t = widget.task;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_f.hasFocus) host._commit(t);
    });
  }

  @override
  void dispose() {
    _f.removeListener(_onFocus);
    _f.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final host = widget.host;
    final anyDone = t.children.any((c) => c.done);
    final canEdit = host.widget.assistedEditingEnabled;
    final canEditText = host.widget.textEditable;
    // Duplikat-Vorschläge gibt es nur für den eben neu angelegten Eintrag:
    // bis zu vier vorhandene Aufgaben, deren Text die Eingabe enthält.
    final matches = canEdit && host.edit.fresh == t
        ? findTasks(host.edit.segments(), t.text, exclude: t).take(4).toList()
        : const <Task>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Griff zum Umsortieren (Drag-and-drop).
            if (canEdit)
              ReorderableDragStartListener(
                index: widget.index,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.drag_indicator),
                ),
              ),
            // Aufgaben haben eine Checkbox; Aufzählungen „-“, Nummerierungen „1.“.
            if (host.widget.seg.type == TaskListType.task)
              Checkbox(
                // `null` = „teilweise“: nur ein Teil der Unteraufgaben ist erledigt.
                tristate: true,
                value: t.done
                    ? true
                    : anyDone
                    ? null
                    : false,
                onChanged: (_) => host._toggle(t),
              )
            else
              SizedBox(
                width: 48,
                child: Center(
                  child: Text(
                    host.widget.seg.type == TaskListType.numbered
                        ? '${widget.index + 1}.'
                        : '-',
                  ),
                ),
              ),
            Expanded(
              child: _editing
                  // Eingabemodus: einzeiliges Feld (Zeilenumbrüche sind
                  // gesperrt, weil jeder Eintrag genau eine Markdown-Zeile ist).
                  ? TextField(
                      controller: _c,
                      focusNode: _f,
                      maxLines: null,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [FilteringTextInputFormatter.deny('\n')],
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: tr('new_entry'),
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                      onChanged: (value) {
                        t.text = value;
                        host._typed();
                      },
                      onSubmitted: (_) => _f.unfocus(),
                      onTapOutside: (_) => _f.unfocus(),
                    )
                  // Ruhezustand: gerenderter Text; Antippen startet die Eingabe.
                  : GestureDetector(
                      onTap: canEditText
                          ? () => setState(() {
                              _editing = true;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _f.requestFocus();
                              });
                            })
                          : null,
                      child: MarkdownBody(
                        // Leerer Text würde die Zeile auf Höhe 0 schrumpfen.
                        data: removeHtmlAnchorTags(
                          t.text.isEmpty ? ' ' : t.text,
                        ),
                        onTapLink: (text, href, title) =>
                            host.widget.onOpenLink(href),
                        imageBuilder: host.widget.blockMarkdownImages
                            ? blockedMarkdownImage
                            : null,
                      ),
                    ),
            ),
            if (canEdit) ...[
              // „+“: neuer Eintrag auf gleicher Ebene direkt darunter.
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: tr('add_task_level'),
                onPressed: () => host._addSibling(widget.siblings, t),
              ),
              // Menü: Unteraufgabe anlegen oder Eintrag löschen.
              PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'c') host._addChild(t);
                  if (value == 'd') host._delete(t);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'c', child: Text(tr('add_subtask'))),
                  PopupMenuItem(
                    value: 'd',
                    child: Text(
                      tr('delete'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        // Vorschlagsliste „Bereits vorhanden“: Tipp übernimmt den vorhandenen
        // Eintrag (auch einen erledigten) und verwirft den neuen.
        if (matches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 8, bottom: 4),
            // Taps hier zählen als "im Textfeld", der Fokus bleibt erhalten.
            child: TextFieldTapRegion(
              child: Card(
                margin: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Text(
                        tr('already_exists'),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                    for (final m in matches)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          m.done
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          size: 20,
                        ),
                        title: Text(
                          m.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: m.done ? Text(tr('done_reopen')) : null,
                        onTap: () => host.edit.reuse(t, m),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
