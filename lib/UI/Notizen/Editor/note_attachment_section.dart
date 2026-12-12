import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../../Daten/Modelle/note.dart';
import '../../../Daten/language/locales.dart';
import '../../Helfer/Zustand/app_state.dart';
import '../../Helfer/show_message.dart';
import './note_location_section.dart';

/// Anhänge, ausstehende Uploads und Standort einer Notiz.
///
/// Zeigt Bilder als große Vorschau (nicht im [compact]-Modus), jeden Anhang
/// als Zeile mit Öffnen und Entfernen und – wenn vorhanden – den Standort.
/// Im [compact]-Modus steht alles in einer zweizeiligen,
/// scrollbaren Liste unter dem Textfeld.
///
/// Der Baustein ist zustandsbehaftet, weil er heruntergeladene Bilder
/// zwischenspeichert, damit sie beim Neuzeichnen nicht neu geladen werden.
class NoteAttachmentSection extends StatefulWidget {
  final Note note;
  final bool compact;
  final ValueChanged<String?> onOpenLink;

  const NoteAttachmentSection({
    super.key,
    required this.note,
    required this.onOpenLink,
    this.compact = false,
  });

  @override
  State<NoteAttachmentSection> createState() => _NoteAttachmentSectionState();
}

class _NoteAttachmentSectionState extends State<NoteAttachmentSection> {
  /// Bilddaten je Anhangs-ID (Future, damit auch Ladezustand gecacht ist).
  final Map<String, Future<Uint8List>> _attachmentBytes = {};

  AppState get _state => context.read<AppState>();

  /// Öffnet einen Server-Anhang: laden, in den Temp-Ordner schreiben und an
  /// das System übergeben. Dateinamen werden bereinigt.
  Future<void> _openAttachment(NoteAttachment attachment) async {
    try {
      final bytes = attachment.type.startsWith('image/')
          ? await _attachmentBytes.putIfAbsent(attachment.name, () async {
              return Uint8List.fromList(
                await _state.fetchAttachment(attachment.name),
              );
            })
          : Uint8List.fromList(await _state.fetchAttachment(attachment.name));
      final directory = await getTemporaryDirectory();
      final filename = p
          .basename(attachment.filename)
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File(
        p.join(
          directory.path,
          '${DateTime.now().microsecondsSinceEpoch}-${filename.isEmpty ? 'attachment' : filename}',
        ),
      );
      await file.writeAsBytes(bytes, flush: true);
      await _openWithOperatingSystem(file.path, attachment.type);
    } catch (e) {
      _attachmentBytes.remove(attachment.name);
      if (mounted) {
        showMessage(context, tr('attachment_open_failed', {'e': '$e'}));
      }
    }
  }

  Future<void> _openPendingAttachment(PendingAttachment attachment) async {
    try {
      await _openWithOperatingSystem(attachment.path, attachment.type);
    } catch (e) {
      if (mounted) {
        showMessage(context, tr('attachment_open_failed', {'e': '$e'}));
      }
    }
  }

  Future<void> _openWithOperatingSystem(String path, String type) async {
    final result = await OpenFilex.open(path, type: type);
    if (!mounted || result.type == ResultType.done) return;
    showMessage(
      context,
      result.type == ResultType.noAppToOpen
          ? tr('no_app_to_open')
          : tr('open_failed', {'message': result.message}),
    );
  }

  /// Rückfrage vor dem Entfernen. [local] = noch nicht hochgeladen.
  Future<bool> _confirmRemoveAttachment(
    String filename, {
    required bool local,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('attachment_remove_title')),
          content: Text(
            ('${tr('attachment_removed_note', {'filename': filename})} ${tr(local ? 'attachment_remove_local' : 'attachment_remove_remote')}'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('remove')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _removeAttachment(NoteAttachment attachment) async {
    if (!await _confirmRemoveAttachment(attachment.filename, local: false) ||
        !mounted) {
      return;
    }
    try {
      await _state.removeAttachment(widget.note, attachment);
      _attachmentBytes.remove(attachment.name);
    } catch (e) {
      if (mounted) {
        showMessage(context, tr('attachment_remove_failed', {'e': '$e'}));
      }
    }
  }

  Future<void> _removePendingAttachment(PendingAttachment attachment) async {
    if (!await _confirmRemoveAttachment(attachment.filename, local: true) ||
        !mounted) {
      return;
    }
    try {
      await _state.removePendingAttachment(widget.note, attachment);
      if (attachment.uploadedName case final name?) {
        _attachmentBytes.remove(name);
      }
    } catch (e) {
      if (mounted) {
        showMessage(context, tr('attachment_remove_failed', {'e': '$e'}));
      }
    }
  }

  String _formatSize(int size) {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Große Bildvorschau eines Server-Anhangs (mit Ladeanzeige und Fehler-
  /// zustand samt „Neu laden“).
  Widget _imageAttachmentPreview(NoteAttachment attachment) {
    final future = _attachmentBytes.putIfAbsent(attachment.name, () async {
      return Uint8List.fromList(await _state.fetchAttachment(attachment.name));
    });
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: InkWell(
        onTap: () => _openAttachment(attachment),
        child: SizedBox(
          width: double.infinity,
          height: 240,
          child: FutureBuilder<Uint8List>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.broken_image_outlined),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr('image_load_failed', {'error': '${snapshot.error}'}),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('reload'),
                      onPressed: () {
                        _attachmentBytes.remove(attachment.name);
                        setState(() {});
                      },
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return Image.memory(
                snapshot.data!,
                fit: BoxFit.contain,
                errorBuilder: (_, error, _) =>
                    const Center(child: Icon(Icons.broken_image_outlined)),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Bildvorschau einer noch nicht hochgeladenen lokalen Datei.
  Widget _pendingImagePreview(PendingAttachment attachment) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: SizedBox(
      width: double.infinity,
      height: 240,
      child: Image.file(
        File(attachment.path),
        fit: BoxFit.contain,
        errorBuilder: (_, error, _) =>
            const Center(child: Icon(Icons.broken_image_outlined)),
      ),
    ),
  );

  Widget _attachmentTile(NoteAttachment attachment, {bool compact = false}) =>
      ListTile(
        dense: compact,
        leading: Icon(
          attachment.type.startsWith('image/')
              ? Icons.image_outlined
              : attachment.type.startsWith('audio/')
              ? Icons.audiotrack
              : Icons.insert_drive_file_outlined,
        ),
        title: Text(
          attachment.filename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text('${attachment.type} · ${_formatSize(attachment.size)}'),
        trailing: IconButton(
          tooltip: tr('attachment_remove_tooltip'),
          icon: const Icon(Icons.delete_outline),
          onPressed: widget.note.busy
              ? null
              : () => _removeAttachment(attachment),
        ),
        onTap: widget.note.busy ? null : () => _openAttachment(attachment),
      );

  Widget _pendingTile(PendingAttachment pending, {bool compact = false}) =>
      ListTile(
        dense: compact,
        leading: const Icon(Icons.cloud_upload_outlined),
        title: Text(
          pending.filename,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          pending.uploadedName == null
              ? tr('sync_pending')
              : tr('upload_link_pending'),
        ),
        trailing: IconButton(
          tooltip: tr('attachment_remove_tooltip'),
          icon: const Icon(Icons.delete_outline),
          onPressed: widget.note.busy
              ? null
              : () => _removePendingAttachment(pending),
        ),
        onTap: widget.note.busy ? null : () => _openPendingAttachment(pending),
      );

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final compact = widget.compact;
    if (note.attachments.isEmpty &&
        note.pendingAttachments.isEmpty &&
        note.location == null) {
      return const SizedBox.shrink();
    }

    final items = <Widget>[
      for (final attachment in note.attachments) ...[
        if (!compact && attachment.type.startsWith('image/'))
          _imageAttachmentPreview(attachment),
        _attachmentTile(attachment, compact: compact),
      ],
      for (final pending in note.pendingAttachments) ...[
        if (!compact && pending.type.startsWith('image/'))
          _pendingImagePreview(pending),
        _pendingTile(pending, compact: compact),
      ],
      if (note.location case final location?)
        NoteLocationTile(
          note: note,
          location: location,
          compact: compact,
          onOpenLink: widget.onOpenLink,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        if (compact)
          SizedBox(height: 96, child: ListView(primary: false, children: items))
        else
          ...items,
      ],
    );
  }
}
