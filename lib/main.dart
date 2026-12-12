import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import 'UI/Hauptanzeige/home_screen.dart';
import 'UI/Notiz/note_screen.dart';
import 'Daten/app_state.dart';
import 'UI/Helfer/theme.dart';
import 'core/locales.dart';

final navKey = GlobalKey<NavigatorState>();
const _widgetChannel = MethodChannel(
  'com.github.homehoster.meine_notizen/widget',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HomeWidget.setAppGroupId('group.com.github.homehoster.meine_notizen');
  final state = AppState();
  await state.init();
  runApp(ChangeNotifierProvider.value(value: state, child: const NotizApp()));
}

class NotizApp extends StatefulWidget {
  const NotizApp({super.key});
  @override
  State<NotizApp> createState() => _NotizAppState();
}

class _NotizAppState extends State<NotizApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _widgetChannel.setMethodCallHandler((call) async {
      if (call.method == 'openWidgetUri' && call.arguments is String) {
        _open(Uri.tryParse(call.arguments as String));
      }
    });
    _widgetChannel.invokeMethod<void>('ready');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    final state = context.read<AppState>();
    switch (lifecycle) {
      case AppLifecycleState.resumed:
        state.onForeground();
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        state.onBackground();
      default:
        break;
    }
  }

  void _open(Uri? uri) {
    if (uri == null ||
        !{'note', 'actions', 'new-note', 'home'}.contains(uri.host)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = navKey.currentState;
      final context = navKey.currentContext;
      if (navigator == null || context == null) return;
      if (uri.host == 'home') return;
      if (uri.host == 'actions') {
        showModalBottomSheet<void>(
          context: context,
          builder: (sheetContext) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.home_outlined),
                  title: Text(tr('open_my_notes')),
                  onTap: () => Navigator.pop(sheetContext),
                ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(tr('new_note')),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _createNote(context, navigator);
                  },
                ),
              ],
            ),
          ),
        );
        return;
      }
      if (uri.host == 'new-note') {
        _createNote(context, navigator);
        return;
      }
      if (uri.pathSegments.isEmpty) return;
      final n = context.read<AppState>().byId(uri.pathSegments.first);
      if (n != null) {
        navigator.push(MaterialPageRoute(builder: (_) => NoteScreen(note: n)));
      }
    });
  }

  Future<void> _createNote(
    BuildContext context,
    NavigatorState navigator,
  ) async {
    final note = await context.read<AppState>().create();
    if (context.mounted && navigator.mounted) {
      navigator.push(MaterialPageRoute(builder: (_) => NoteScreen(note: note)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // Nur Sprachen, für die Flutter Material-Texte mitbringt
    final materialSupported = [
      for (final c in Locales.available) Locale(c),
    ].where(GlobalMaterialLocalizations.delegate.isSupported).toList();

    final active = Locale(Locales.active);
    final effective = materialSupported.contains(active)
        ? active
        : const Locale('en');

    return MaterialApp(
      navigatorKey: navKey,
      title: tr('app_title'),
      locale: effective,        
      supportedLocales: materialSupported,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: switch (s.themeSelection) {
        AppTheme.system => ThemeMode.system,
        AppTheme.light || AppTheme.paper => ThemeMode.light,
        AppTheme.dark => ThemeMode.dark,
      },
      theme: buildAppTheme(
        Brightness.light,
        paper: s.themeSelection == AppTheme.paper,
      ),
      darkTheme: buildAppTheme(Brightness.dark),
      home: const HomeScreen(),
    );
  }
}
