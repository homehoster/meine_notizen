import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:home_widget/home_widget.dart';

import '../../Daten/Modelle/note.dart';
import '../../core/locales.dart';
import '../../core/log.dart';

/// Hält das Android-Homescreen-Widget aktuell.
///
/// Das Widget liest Titel und Vorschau selbst aus der SQLite-Datenbank
/// (`NoteWidgetService.kt`). Diese Klasse erledigt nur, was Kotlin nicht kann
/// oder soll:
///  1. Für Notizen mit Bild ein kleines PNG-Thumbnail erzeugen und dessen Pfad
///     in den Widget-Daten (`HomeWidgetPreferences`) ablegen.
///  2. Das Widget per `HomeWidget.updateWidget` zum Neuzeichnen auffordern.
class WidgetService {
  /// [fetchAttachment] lädt bei Bedarf ein Serverbild (mit Cache).
  WidgetService(this._fetchAttachment);

  final Future<List<int>> Function(String name) _fetchAttachment;

  /// Aktualisiert Thumbnails für die angezeigten Notizen und das Widget.
  ///
  /// [visible] ist die sortierte Liste aller sichtbaren Notizen,
  /// [widgetIds] die Auswahl des Nutzers. Ist nichts ausgewählt, zeigt das
  /// Widget alle sichtbaren Notizen.
  Future<void> update({
    required List<Note> visible,
    required Set<String> widgetIds,
  }) async {
    try {
      final selected = visible
          .where((note) => widgetIds.contains(note.id))
          .toList();
      final values = selected.isEmpty ? visible : selected;
      for (final note in values) {
        await _imagePath(note);
      }
      await HomeWidget.updateWidget(
        androidName: 'NoteWidgetProvider',
        iOSName: 'NoteWidget',
      );
    } catch (e) {
      LogService.log('Widget konnte nicht aktualisiert werden: $e');
    }
  }

  /// Erzeugt (oder erneuert) das Thumbnail des ersten Bildes einer Notiz.
  ///
  /// Der Cache merkt sich die Bildquelle (`..._image_source`); bleibt sie
  /// gleich und die Datei existiert, wird nichts neu berechnet.
  Future<String?> _imagePath(Note note) async {
    final attachment = note.attachments.where(
      (item) => item.type.startsWith('image/'),
    );
    final pending = note.pendingAttachments.where(
      (item) => item.type.startsWith('image/'),
    );
    final serverImage = attachment.isEmpty ? null : attachment.first;
    final pendingImage = pending.isEmpty ? null : pending.first;
    final id = note.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final pathKey = 'note_${id}_image';
    final sourceKey = 'note_${id}_image_source';
    final cachedSource = await HomeWidget.getWidgetData<String>(sourceKey);
    final cachedPath = await HomeWidget.getWidgetData<String>(pathKey);

    // Kein Bild (mehr): alten Cache-Eintrag aufräumen.
    if (serverImage == null && pendingImage == null) {
      if (cachedPath != null) {
        await HomeWidget.saveWidgetData<String>(pathKey, null);
      }
      if (cachedSource != null) {
        await HomeWidget.saveWidgetData<String>(
          sourceKey,
          null,
          deleteFile: false,
        );
      }
      return null;
    }

    final source = serverImage?.name ?? pendingImage!.path;
    if (cachedSource == source &&
        cachedPath != null &&
        await File(cachedPath).exists()) {
      return cachedPath;
    }

    try {
      final Uint8List bytes = serverImage != null
          ? Uint8List.fromList(await _fetchAttachment(serverImage.name))
          : await File(pendingImage!.path).readAsBytes();
      final thumbnail = await _createThumbnail(bytes);
      final path = await HomeWidget.saveFile(
        pathKey,
        thumbnail,
        extension: 'png',
      );
      await HomeWidget.saveWidgetData<String>(
        sourceKey,
        source,
        deleteFile: false,
      );
      return path;
    } catch (e) {
      LogService.log(
        'Widget-Bild konnte nicht geladen werden (${note.id}): $e',
      );
      return null;
    }
  }

  /// Verkleinert ein Bild auf höchstens 192 × 128 Pixel und kodiert es als PNG.
  Future<Uint8List> _createThumbnail(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 192,
      targetHeight: 128,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (data == null) {
          throw FormatException(tr('widget_image_encode'));
        }
        return data.buffer.asUint8List();
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}
