import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../../Daten/Modelle/note.dart';
import '../../../Daten/language/locales.dart';
import '../../Helfer/Zustand/app_state.dart';
import '../../Helfer/show_message.dart';

/// Zeile für den Standort einer Notiz: Koordinaten, Antippen öffnet die
/// Karte, Papierkorb entfernt den Standort.
class NoteLocationTile extends StatelessWidget {
  final Note note;
  final NoteLocation location;
  final bool compact;

  /// Öffnet den Kartenlink (nur geprüfte Schemata, siehe Notizbildschirm).
  final ValueChanged<String?> onOpenLink;

  const NoteLocationTile({
    super.key,
    required this.note,
    required this.location,
    required this.onOpenLink,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: compact,
      leading: const Icon(Icons.location_on_outlined),
      title: Text(
        location.placeholder.isEmpty ? tr('location') : location.placeholder,
      ),
      subtitle: Text(
        '${location.latitude.toStringAsFixed(5)}, '
        '${location.longitude.toStringAsFixed(5)}',
      ),
      trailing: IconButton(
        tooltip: tr('location_remove'),
        icon: const Icon(Icons.delete_outline),
        onPressed: note.busy
            ? null
            : () async {
                final state = context.read<AppState>();
                try {
                  await state.removeLocation(note);
                } catch (e) {
                  if (context.mounted) {
                    showMessage(
                      context,
                      tr('location_remove_failed', {'e': '$e'}),
                    );
                  }
                }
              },
      ),
      onTap: () => onOpenLink(
        'https://maps.google.com/?q=${location.latitude},${location.longitude}',
      ),
    );
  }
}

/// Fügt der Notiz den aktuellen Gerätestandort hinzu.
///
/// Ablauf: Rückfrage → Ortungsdienst prüfen → Berechtigung anfragen →
/// Position lesen → in der Notiz speichern. Der Standort wird nie ohne
/// Bestätigung erfasst.
Future<void> addCurrentLocation(
  BuildContext context,
  AppState state,
  Note note,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('location_add_title')),
      content: Text(tr('location_add_body')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('continue')),
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) return;
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (context.mounted) showMessage(context, tr('location_service_off'));
      return;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (context.mounted) {
        showMessage(
          context,
          permission == LocationPermission.deniedForever
              ? tr('location_denied_forever')
              : tr('location_denied'),
        );
      }
      return;
    }
    final position = await Geolocator.getCurrentPosition();
    await state.setLocation(
      note,
      NoteLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        placeholder: 'Aktueller Standort',
      ),
    );
  } catch (e) {
    if (context.mounted) {
      showMessage(context, tr('location_read_failed', {'e': '$e'}));
    }
  }
}
