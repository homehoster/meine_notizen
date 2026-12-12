import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:provider/provider.dart';

import '../../Daten/Modelle/note.dart';
import '../../Daten/Modelle/task_doc.dart';
import '../../Daten/language/locales.dart';
import '../Helfer/Zustand/app_state.dart';
import '../Notizen/markdown_image_blocker.dart';

final _headingRe = RegExp(r'^\s*#{1,6}\s+(.*)$');
final _doneLineRe = RegExp(r'^\s*[-*] \[[xX]\]');

/// Kompakte, schreibgeschützte Version des Ansichtsmodus für die Notizkarte:
/// Überschrift (falls die Notiz mit einer beginnt) + max. 5 Zeilen,
/// sonst die ersten 5 Zeilen. Erledigte Einträge sind wie in der Ansicht
/// ausgeblendet. Darunter bis zu drei Anhang-Vorschauen.
class NotePreview extends StatelessWidget {
  final Note note;
  final bool blockMarkdownImages;

  const NotePreview(this.note, this.blockMarkdownImages, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = note.content.split('\n');
    var i = lines.indexWhere((l) => l.trim().isNotEmpty);
    String? heading;
    if (i >= 0) {
      final m = _headingRe.firstMatch(lines[i]);
      if (m != null) {
        final h = m.group(1)!.trim();
        heading = h.isEmpty ? null : h;
        i++;
      }
    }
    final rest = i < 0
        ? <String>[]
        : lines
              .skip(i)
              .where((l) => l.trim().isNotEmpty && !_doneLineRe.hasMatch(l))
              .toList();
    final shown = rest.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (heading != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              heading,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        for (final seg in parseDoc(shown.join('\n')))
          if (seg is TextSeg)
            MarkdownBody(
              data: seg.text,
              softLineBreak: true,
              imageBuilder: blockMarkdownImages ? blockedMarkdownImage : null,
            )
          else
            TaskPreview(
              tasks: (seg as TaskSeg).roots,
              type: seg.type,
              depth: 0,
            ),
        if (rest.length > 5) Text('…', style: theme.textTheme.bodyMedium),
        if (note.attachments.isNotEmpty || note.pendingAttachments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final attachment in note.attachments.take(3))
                  HomeAttachmentPreview(
                    key: ValueKey(attachment.name),
                    attachment: attachment,
                  ),
                for (final attachment in note.pendingAttachments.take(
                  note.attachments.length >= 3
                      ? 0
                      : 3 - note.attachments.length,
                ))
                  HomeAttachmentPreview(
                    key: ValueKey(attachment.path),
                    pending: attachment,
                  ),
                if (note.attachments.length + note.pendingAttachments.length >
                    3)
                  Chip(
                    label: Text(
                      '+ ${note.attachments.length + note.pendingAttachments.length - 3}',
                    ),
                  ),
              ],
            ),
          ),
        if (heading == null && shown.isEmpty)
          Text(
            tr('empty_note'),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
      ],
    );
  }
}

/// Vorschau eines Anhangs auf der Notizkarte: Bilder als Thumbnail (Server-
/// Bild wird einmalig geladen), alles andere als Chip mit Dateinamen.
class HomeAttachmentPreview extends StatefulWidget {
  final NoteAttachment? attachment;
  final PendingAttachment? pending;

  const HomeAttachmentPreview({super.key, this.attachment, this.pending});

  @override
  State<HomeAttachmentPreview> createState() => _HomeAttachmentPreviewState();
}

class _HomeAttachmentPreviewState extends State<HomeAttachmentPreview> {
  Future<Uint8List>? _imageBytes;

  String get _filename =>
      widget.attachment?.filename ?? widget.pending!.filename;
  String get _type => widget.attachment?.type ?? widget.pending!.type;
  bool get _isImage => _type.startsWith('image/');

  @override
  void initState() {
    super.initState();
    final attachment = widget.attachment;
    if (attachment != null && attachment.type.startsWith('image/')) {
      _imageBytes = _loadImage(attachment);
    }
  }

  Future<Uint8List> _loadImage(NoteAttachment attachment) async {
    final bytes = await context.read<AppState>().fetchAttachment(
      attachment.name,
    );
    return Uint8List.fromList(bytes);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isImage) {
      return SizedBox(
        width: 220,
        child: Chip(
          avatar: Icon(
            _type.startsWith('audio/')
                ? Icons.audiotrack
                : Icons.insert_drive_file_outlined,
            size: 18,
          ),
          label: Text(_filename, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }

    final pending = widget.pending;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 160,
        height: 100,
        child: pending != null
            ? Image.file(
                File(pending.path),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined, size: 32),
              )
            : FutureBuilder<Uint8List>(
                future: _imageBytes,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Icon(Icons.broken_image_outlined, size: 32);
                  }
                  if (!snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }
                  return Image.memory(
                    snapshot.data!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined, size: 32),
                  );
                },
              ),
      ),
    );
  }
}

/// Zeigt Listeneinträge passend zum Listentyp:
/// Checkbox nur bei Aufgaben, „•“ bei Aufzählungen, „1.“ bei Nummerierungen.
class TaskPreview extends StatelessWidget {
  final List<Task> tasks;
  final TaskListType type;
  final int depth;
  const TaskPreview({
    super.key,
    required this.tasks,
    required this.type,
    required this.depth,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < tasks.length; index++) ...[
          Padding(
            padding: EdgeInsets.only(left: depth * 20.0, top: 2, bottom: 2),
            child: Row(
              children: [
                if (type == TaskListType.task)
                  Icon(
                    tasks[index].done
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    size: 18,
                  )
                else
                  SizedBox(
                    width: 18,
                    child: Text(
                      type == TaskListType.numbered ? '${index + 1}.' : '•',
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tasks[index].text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (tasks[index].children.isNotEmpty)
            TaskPreview(
              tasks: tasks[index].children,
              type: type,
              depth: depth + 1,
            ),
        ],
      ],
    );
  }
}
