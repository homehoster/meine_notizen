import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';

import '../../Helfer/Dialoge/drawing_dialog.dart';
import '../../../Daten/Modelle/note.dart';
import '../../../Daten/language/locales.dart';
import '../../Helfer/Zustand/app_state.dart';
import '../../Helfer/show_message.dart';

/// Einträge des „+“-Menüs im Notizbildschirm.
enum NoteAddAction {
  task,
  bullet,
  numbered,
  file,
  image,
  camera,
  drawing,
  markImage,
  audio,
  location,
  memoReference,
}

/// Zeigt das „+“-Menü als Bottom-Sheet und gibt die gewählte Aktion zurück
/// (`null` bei Abbruch). Die Listen-Einträge erscheinen nur bei aktivem
/// „Assistiertem Bearbeiten“.
Future<NoteAddAction?> showNoteAddMenu(
  BuildContext context, {
  required bool assistedEditingEnabled,
}) {
  return showModalBottomSheet<NoteAddAction>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (assistedEditingEnabled) ...[
                ListTile(
                  leading: const Icon(Icons.check_box_outlined),
                  title: Text(tr('add_task')),
                  onTap: () => Navigator.pop(context, NoteAddAction.task),
                ),
                ListTile(
                  leading: const Icon(Icons.format_list_bulleted),
                  title: Text(tr('add_bullet')),
                  onTap: () => Navigator.pop(context, NoteAddAction.bullet),
                ),
                ListTile(
                  leading: const Icon(Icons.format_list_numbered),
                  title: Text(tr('add_numbered')),
                  onTap: () => Navigator.pop(context, NoteAddAction.numbered),
                ),
                const Divider(height: 1),
              ],
              ListTile(
                leading: const Icon(Icons.attach_file),
                title: Text(tr('attach_file')),
                enabled: true,
                onTap: () => Navigator.pop(context, NoteAddAction.file),
              ),
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(tr('pick_image')),
                enabled: true,
                onTap: () => Navigator.pop(context, NoteAddAction.image),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(tr('take_photo')),
                enabled: true,
                onTap: () => Navigator.pop(context, NoteAddAction.camera),
              ),
              ListTile(
                leading: const Icon(Icons.brush_outlined),
                title: Text(tr('mark_image')),
                enabled: true,
                onTap: () => Navigator.pop(context, NoteAddAction.markImage),
              ),
              ListTile(
                leading: const Icon(Icons.draw_outlined),
                title: Text(tr('drawing')),
                enabled: true,
                onTap: () => Navigator.pop(context, NoteAddAction.drawing),
              ),
              ListTile(
                leading: const Icon(Icons.mic_none),
                title: Text(tr('record_audio')),
                enabled: true,
                onTap: () => Navigator.pop(context, NoteAddAction.audio),
              ),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: Text(tr('add_location')),
                onTap: () => Navigator.pop(context, NoteAddAction.location),
              ),
              ListTile(
                leading: const Icon(Icons.link),
                title: Text(tr('add_linked_note')),
                onTap: () =>
                    Navigator.pop(context, NoteAddAction.memoReference),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Medien zu einer Notiz hinzufügen: Datei, Bild, Foto, Zeichnung,
/// Markierung und Audioaufnahme.
///
/// Alle Ergebnisse werden als „ausstehende Anhänge“ gespeichert und beim
/// nächsten Senden hochgeladen – das funktioniert auch offline.
class NoteMediaActions {
  final AppState state;
  final Note note;

  NoteMediaActions({required this.state, required this.note});

  final ImagePicker _imagePicker = ImagePicker();

  /// MIME-Typ anhand der Dateiendung.
  static String mimeType(String filename) {
    final extension = p.extension(filename).toLowerCase();
    return switch (extension) {
      '.png' => 'image/png',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.gif' => 'image/gif',
      '.webp' => 'image/webp',
      '.svg' => 'image/svg+xml',
      '.pdf' => 'application/pdf',
      '.txt' => 'text/plain',
      '.md' => 'text/markdown',
      '.json' => 'application/json',
      '.csv' => 'text/csv',
      '.rtf' => 'application/rtf',
      '.doc' => 'application/msword',
      '.docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.xls' => 'application/vnd.ms-excel',
      '.xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      '.ppt' => 'application/vnd.ms-powerpoint',
      '.pptx' =>
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      '.zip' => 'application/zip',
      '.m4a' => 'audio/mp4',
      '.mp3' => 'audio/mpeg',
      '.aac' => 'audio/aac',
      '.wav' => 'audio/wav',
      '.ogg' => 'audio/ogg',
      '.flac' => 'audio/flac',
      '.mp4' => 'video/mp4',
      '.mov' => 'video/quicktime',
      '.3gp' => 'video/3gpp',
      _ => 'application/octet-stream',
    };
  }

  Future<void> _attachFile(
    BuildContext context,
    String path,
    String filename,
    String type,
  ) async {
    try {
      await state.addPendingAttachment(
        note,
        sourcePath: path,
        filename: filename,
        type: type,
      );
      if (context.mounted) showMessage(context, tr('attachment_added'));
    } catch (e) {
      if (context.mounted) {
        showMessage(context, tr('attachment_add_failed', {'e': '$e'}));
      }
    }
  }

  /// Beliebige Datei über den Systemdialog auswählen.
  Future<void> pickFile(BuildContext context) async {
    try {
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null || !context.mounted) return;
      final path = file.path;
      if (path != null) {
        await _attachFile(context, path, file.name, mimeType(file.name));
      } else {
        // Kein Dateipfad (z. B. Cloud-Anbieter): als Stream übernehmen.
        await state.addPendingStream(
          note,
          stream: file.readAsByteStream(),
          filename: file.name,
          type: mimeType(file.name),
        );
      }
    } catch (e) {
      if (context.mounted) {
        showMessage(context, tr('file_pick_failed', {'e': '$e'}));
      }
    }
  }

  /// Bild aus der Galerie oder per Kamera.
  Future<void> pickImage(BuildContext context, ImageSource source) async {
    try {
      final image = await _imagePicker.pickImage(source: source);
      if (image == null || !context.mounted) return;
      await _attachFile(
        context,
        image.path,
        p.basename(image.path),
        mimeType(image.name),
      );
    } catch (e) {
      if (context.mounted) {
        showMessage(context, tr('image_pick_failed', {'e': '$e'}));
      }
    }
  }

  /// Leere Zeichenfläche öffnen und das Ergebnis als PNG anhängen.
  Future<void> drawImage(BuildContext context) async {
    final bytes = await showDialog<Uint8List>(
      context: context,
      useSafeArea: true,
      builder: (_) => const DrawingDialog(),
    );
    if (bytes == null || !context.mounted) return;
    try {
      await state.addPendingBytes(
        note,
        bytes: bytes,
        filename: 'zeichnung-${DateTime.now().millisecondsSinceEpoch}.png',
        type: 'image/png',
      );
    } catch (e) {
      if (context.mounted) {
        showMessage(context, tr('drawing_save_failed', {'e': '$e'}));
      }
    }
  }

  /// Bild aus der Galerie wählen, darauf zeichnen („Markieren“) und anhängen.
  Future<void> markImage(BuildContext context) async {
    try {
      final image = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (image == null || !context.mounted) return;
      final source = await File(image.path).readAsBytes();
      if (!context.mounted) return;
      final marked = await showDialog<Uint8List>(
        context: context,
        useSafeArea: true,
        builder: (_) => DrawingDialog(backgroundBytes: source),
      );
      if (marked == null || !context.mounted) return;
      await state.addPendingBytes(
        note,
        bytes: marked,
        filename: 'markierung-${DateTime.now().millisecondsSinceEpoch}.png',
        type: 'image/png',
      );
    } catch (e) {
      if (context.mounted) {
        showMessage(context, tr('mark_failed', {'e': '$e'}));
      }
    }
  }

  /// Audioaufnahme mit Stopp-Dialog; die Datei wird als `.m4a` angehängt.
  Future<void> recordAudio(BuildContext context) async {
    final recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        if (context.mounted) showMessage(context, tr('mic_denied'));
        return;
      }
      final directory = await Directory.systemTemp.createTemp('notiz_audio_');
      final path = p.join(directory.path, 'aufnahme.m4a');
      await recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      if (!context.mounted) {
        await recorder.stop();
        return;
      }
      final savedPath = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('audio_title')),
          content: Text(tr('audio_running')),
          actions: [
            FilledButton.icon(
              icon: const Icon(Icons.stop),
              label: Text(tr('audio_stop')),
              onPressed: () async {
                final recorded = await recorder.stop();
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, recorded);
                }
              },
            ),
          ],
        ),
      );
      if (savedPath != null && context.mounted) {
        await _attachFile(
          context,
          savedPath,
          'aufnahme-${DateTime.now().millisecondsSinceEpoch}.m4a',
          'audio/mp4',
        );
      }
      if (await directory.exists()) await directory.delete(recursive: true);
    } catch (e) {
      if (context.mounted) {
        showMessage(context, tr('audio_failed', {'e': '$e'}));
      }
    } finally {
      await recorder.dispose();
    }
  }
}
