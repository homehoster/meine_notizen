// Generiert von apply_fix_v2.dart – nicht von Hand bearbeiten.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../Daten/language/locales.dart';
import '../Helfer/Zustand/app_state.dart';

class LanguageSection extends StatelessWidget {
  const LanguageSection({super.key});

  Future<void> _pick(BuildContext context, AppState state) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('language_choose')),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              // Systemsprache ist der Standard und immer oben.
              ListTile(
                title: Text(tr('theme_system')),
                trailing: state.language == 'system'
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(dialogContext, 'system'),
              ),
              for (final code in Locales.available)
                ListTile(
                  title: Text(Locales.nativeName(code)),
                  subtitle: Text(code),
                  trailing: state.language == code
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(dialogContext, code),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('cancel')),
          ),
        ],
      ),
    );
    if (selected != null) await state.setLanguage(selected);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
          child: Row(
            children: [
              Icon(Icons.language, size: 18, color: primary),
              const SizedBox(width: 6),
              Text(
                tr('settings_language'),
                style: TextStyle(fontWeight: FontWeight.bold, color: primary),
              ),
            ],
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.translate),
            title: Text(
              state.language == 'system'
                  ? tr('theme_system')
                  : Locales.nativeName(state.language),
            ),
            subtitle: Text(tr('language_hint')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pick(context, state),
          ),
        ),
      ],
    );
  }
}
