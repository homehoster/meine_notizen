import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../services/log.dart';
import '../state/app_state.dart';
import '../components/app_version_text.dart';
import '../components/language_section.dart';
import '../services/locales.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

final _schemeRe = RegExp(r'^(https?)://', caseSensitive: false);

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController url;
  late final TextEditingController token;
  late bool https;
  late bool allowHttp;
  late bool allowBadCertificates;
  bool busy = false;
  bool clearingLog = false;
  bool backupBusy = false;
  String? saveError;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    final saved = s.baseUrl.trim();
    https = !saved.toLowerCase().startsWith('http://');
    allowHttp = s.allowHttpEnabled;
    allowBadCertificates = s.allowBadCertificates;
    final host = saved.replaceFirst(_schemeRe, '');
    url = TextEditingController(text: host);
    token = TextEditingController(text: s.token);
    url.addListener(_syncSwitchFromUrl);
  }

  @override
  void dispose() {
    url.dispose();
    token.dispose();
    super.dispose();
  }

  /// Wird das Schema direkt in der URL-Zeile geändert, folgt der Schalter.
  void _syncSwitchFromUrl() {
    final raw = url.text.trim();
    final match = _schemeRe.firstMatch(raw);
    if (match != null) {
      final scheme = match.group(1)!.toLowerCase();
      final host = raw.substring(match.end);
      if (url.text != host) {
        url.removeListener(_syncSwitchFromUrl);
        url.text = host;
        url.selection = TextSelection.collapsed(offset: host.length);
        url.addListener(_syncSwitchFromUrl);
      }
      final next = scheme == 'https';
      if (next != https) {
        setState(() => https = next);
      }
      setState(() => allowHttp = scheme == 'http');
    }
  }

  /// Schalter umgelegt: Schema in der URL-Zeile ersetzen.
  void _setHttps(bool value) {
    final host = url.text.trim().replaceFirst(_schemeRe, '');
    setState(() {
      https = value;
      allowHttp = !value;
    });
    url.text = host;
  }

  /// Ergänzt ein fehlendes Schema passend zum Schalter und vereinheitlicht es.
  String _withScheme(String raw) {
    final t = raw.replaceAll(RegExp(r'\s+'), '');
    if (_schemeRe.hasMatch(t)) {
      return t.replaceFirstMapped(
        _schemeRe,
        (m) => '${m[1]!.toLowerCase()}://',
      );
    }
    return '${https ? 'https' : 'http'}://$t';
  }

  Future<void> _save() async {
    final s = context.read<AppState>();
    final msg = ScaffoldMessenger.of(context);
    setState(() {
      busy = true;
      saveError = null;
    });
    try {
      final u = _withScheme(url.text);
      await s.testConnection(
        u,
        token.text,
        allowHttp: allowHttp,
        allowBadCertificates: allowBadCertificates,
      );
      await s.saveSettings(
        u,
        token.text,
        allowHttp: allowHttp,
        allowBadCertificates: allowBadCertificates,
      );
      await s.sync();
      if (s.error != null) {
        throw Exception(s.error);
      }
      msg.showSnackBar(SnackBar(content: Text(tr('connected_saved'))));
    } catch (e) {
      if (mounted) {
        setState(() {
          saveError = tr('error_prefix', {'e': '$e'});
        });
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _clear() async {
    final s = context.read<AppState>();
    final msg = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('creds_delete_title')),
        content: Text(tr('creds_delete_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.clearServerSettings();
    if (!mounted) return;
    setState(() {
      https = true;
      allowHttp = false;
      allowBadCertificates = false;
    });
    url.text = '';
    token.clear();
    msg.showSnackBar(SnackBar(content: Text(tr('creds_deleted'))));
  }

  Future<void> _clearLog() async {
    final msg = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('log_delete_title')),
        content: Text(tr('log_delete_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => clearingLog = true);
    try {
      await LogService.clear();
      if (mounted) {
        msg.showSnackBar(SnackBar(content: Text(tr('log_deleted'))));
      }
    } catch (e) {
      if (mounted) {
        msg.showSnackBar(
          SnackBar(content: Text(tr('log_delete_failed', {'e': '$e'}))),
        );
      }
    } finally {
      if (mounted) setState(() => clearingLog = false);
    }
  }

  Future<void> _chooseBackupFolder() async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => backupBusy = true);
    try {
      await state.chooseBackupFolder();
      if (mounted && state.backupFolderUri != null) {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('backup_folder_saved'))),
        );
      }
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(tr('backup_folder_set_failed', {'error': '$error'})),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => backupBusy = false);
    }
  }

  Future<void> _exportBackup() async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => backupBusy = true);
    try {
      await state.exportBackupNow();
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(tr('export_saved'))));
      }
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('export_failed', {'error': '$error'}))),
        );
      }
    } finally {
      if (mounted) setState(() => backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    Directory? importTempDirectory;
    try {
      final selected = await FilePicker.pickFile(
        dialogTitle: tr('backup_select'),
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (selected == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('backup_import_title')),
          content: Text(tr('backup_import_body')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('import')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final state = context.read<AppState>();
      setState(() => backupBusy = true);
      final path = selected.path;
      if (path != null) {
        await state.importBackup(File(path));
      } else {
        importTempDirectory = await Directory.systemTemp.createTemp(
          'notiz_backup_import_',
        );
        final temporary = File(
          p.join(importTempDirectory.path, p.basename(selected.name)),
        );
        final sink = temporary.openWrite();
        try {
          var copiedBytes = 0;
          await for (final chunk in selected.readAsByteStream()) {
            copiedBytes += chunk.length;
            if (copiedBytes > 2 * 1024 * 1024 * 1024) {
              throw FileSystemException(tr('backup_too_large'));
            }
            sink.add(chunk);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        await state.importBackup(temporary);
      }
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(tr('backup_imported'))));
      }
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(tr('import_failed', {'error': '$error'}))),
        );
      }
    } finally {
      try {
        if (importTempDirectory != null && await importTempDirectory.exists()) {
          await importTempDirectory.delete(recursive: true);
        }
      } catch (error) {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(tr('temp_delete_failed', {'error': '$error'})),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => backupBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    final displayError = saveError ?? s.error;
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings'))),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            children: [
              _SectionHeader(
                title: tr('sec_sync'),
                icon: Icons.cloud_sync_outlined,
              ),
              _SubsectionHeader(
                title: tr('sec_connection'),
                icon: Icons.dns_outlined,
              ),
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      secondary: Icon(
                        https ? Icons.lock_outline : Icons.lock_open_outlined,
                        color: https ? null : scheme.error,
                      ),
                      title: Text(tr('use_https')),
                      subtitle: Text(https ? tr('https_on') : tr('https_off')),
                      value: https,
                      onChanged: _setHttps,
                    ),
                    if (!https)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: scheme.error,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                tr('http_warning'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (https)
                      SwitchListTile(
                        secondary: Icon(
                          allowBadCertificates
                              ? Icons.warning_amber_rounded
                              : Icons.verified_user_outlined,
                          color: allowBadCertificates ? scheme.error : null,
                        ),
                        title: Text(tr('allow_self_signed')),
                        subtitle: Text(
                          allowBadCertificates
                              ? tr('allow_self_signed_on')
                              : tr('allow_self_signed_off'),
                        ),
                        value: allowBadCertificates,
                        onChanged: (value) {
                          setState(() => allowBadCertificates = value);
                        },
                      ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextField(
                            controller: url,
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.link),
                              labelText: tr('server_url'),
                              hintText: 'memos.example.com',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: token,
                            obscureText: true,
                            enableSuggestions: false,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.key_outlined),
                              labelText: 'Access Token',
                              helperText: 'Memos → Settings → My Account',
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              icon: const Icon(Icons.check_circle_outline),
                              label: Text(
                                busy ? tr('checking') : tr('test_and_save'),
                              ),
                              onPressed: busy ? null : _save,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SubsectionHeader(
                title: tr('sec_credentials'),
                icon: Icons.vpn_key_outlined,
              ),
              Card(
                child: ListTile(
                  enabled: !busy,
                  leading: Icon(Icons.delete_outline, color: scheme.error),
                  title: Text(tr('delete_creds')),
                  subtitle: Text(tr('local_notes_kept')),
                  onTap: busy ? null : _clear,
                ),
              ),
              const SizedBox(height: 16),
              const LanguageSection(),
              const SizedBox(height: 16),
              _SectionHeader(
                title: tr('sec_appearance'),
                icon: Icons.palette_outlined,
              ),
              Card(
                child: RadioGroup<AppTheme>(
                  groupValue: s.themeSelection,
                  onChanged: (mode) {
                    if (mode != null) s.setTheme(mode);
                  },
                  child: Column(
                    children: [
                      RadioListTile<AppTheme>(
                        secondary: Icon(Icons.light_mode_outlined),
                        title: Text(tr('theme_light')),
                        value: AppTheme.light,
                      ),
                      RadioListTile<AppTheme>(
                        secondary: Icon(Icons.dark_mode_outlined),
                        title: Text(tr('theme_dark')),
                        value: AppTheme.dark,
                      ),
                      RadioListTile<AppTheme>(
                        secondary: Icon(Icons.menu_book_outlined),
                        title: Text(tr('theme_paper')),
                        subtitle: Text(tr('theme_paper_sub')),
                        value: AppTheme.paper,
                      ),
                      RadioListTile<AppTheme>(
                        secondary: Icon(Icons.settings_brightness_outlined),
                        title: Text(tr('theme_system')),
                        value: AppTheme.system,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SectionHeader(
                title: tr('sec_editing'),
                icon: Icons.edit_note_outlined,
              ),
              Card(
                child: SwitchListTile(
                  secondary: const Icon(Icons.playlist_add_check_outlined),
                  title: Text(tr('assisted_editing')),
                  subtitle: Text(tr('assisted_editing_sub')),
                  value: s.assistedEditingEnabled,
                  onChanged: s.setAssistedEditingEnabled,
                ),
              ),
              const SizedBox(height: 16),
              _SectionHeader(
                title: tr('sec_import_export'),
                icon: Icons.import_export_outlined,
              ),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      enabled: !backupBusy,
                      leading: Icon(
                        s.backupFolderError == null
                            ? Icons.folder_open_outlined
                            : Icons.warning_amber_rounded,
                        color: s.backupFolderError == null
                            ? null
                            : scheme.error,
                      ),
                      title: Text(tr('backup_folder_set')),
                      subtitle: Text(
                        s.backupFolderError ??
                            (s.backupFolderUri == null
                                ? tr('no_target')
                                : tr('folder_ok')),
                        style: s.backupFolderError == null
                            ? null
                            : TextStyle(color: scheme.error),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: backupBusy ? null : _chooseBackupFolder,
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.backup_outlined),
                      title: Text(tr('auto_backup')),
                      subtitle: Text(tr('auto_backup_sub')),
                      value: s.automaticBackupsEnabled,
                      onChanged: backupBusy || s.backupFolderUri == null
                          ? null
                          : (value) async {
                              try {
                                await s.setAutomaticBackupsEnabled(value);
                              } catch (error) {
                                if (mounted) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        tr('setting_failed', {
                                          'error': '$error',
                                        }),
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                    ),
                    ListTile(
                      enabled: !backupBusy && s.automaticBackupsEnabled,
                      leading: const Icon(Icons.history_outlined),
                      title: Text(tr('retained_versions')),
                      trailing: DropdownButton<int>(
                        value: s.backupRetentionCount,
                        onChanged: !s.automaticBackupsEnabled || backupBusy
                            ? null
                            : (value) {
                                if (value != null) {
                                  s.setBackupRetentionCount(value);
                                }
                              },
                        items: [
                          for (var count = 2; count <= 10; count++)
                            DropdownMenuItem(
                              value: count,
                              child: Text('$count'),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      enabled: !backupBusy && s.backupFolderUri != null,
                      leading: const Icon(Icons.save_alt_outlined),
                      title: Text(tr('export_now')),
                      subtitle: Text(tr('export_now_sub')),
                      onTap: backupBusy ? null : _exportBackup,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      enabled: !backupBusy,
                      leading: const Icon(Icons.folder_zip_outlined),
                      title: Text(tr('backup_import')),
                      subtitle: Text(tr('backup_import_sub')),
                      onTap: backupBusy ? null : _importBackup,
                    ),
                    if (backupBusy)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: LinearProgressIndicator(),
                      ),
                    if (s.backupError != null)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          s.backupError!,
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionHeader(
                title: tr('sec_privacy'),
                icon: Icons.privacy_tip_outlined,
              ),
              Card(
                child: SwitchListTile(
                  secondary: const Icon(Icons.hide_image_outlined),
                  title: Text(tr('block_images')),
                  subtitle: Text(tr('block_images_sub')),
                  value: s.blockMarkdownImages,
                  onChanged: s.setBlockMarkdownImages,
                ),
              ),
              const SizedBox(height: 16),
              _SectionHeader(
                title: tr('sec_diagnostics'),
                icon: Icons.bug_report_outlined,
              ),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.description_outlined),
                      title: Text(tr('logging_enable')),
                      subtitle: Text(tr('logging_sub')),
                      value: s.logEnabled,
                      onChanged: s.setLogEnabled,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(
                        Icons.share,
                        color: Colors.deepPurple,
                      ),
                      title: Text(tr('log_share')),
                      subtitle: Text(tr('log_share_sub')),
                      onTap: () async {
                        final msg = ScaffoldMessenger.of(context);
                        final ok = await LogService.share();
                        if (!ok) {
                          msg.showSnackBar(
                            SnackBar(content: Text(tr('no_logs'))),
                          );
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      enabled: !clearingLog,
                      leading: Icon(Icons.delete_outline, color: scheme.error),
                      title: Text(tr('log_delete')),
                      subtitle: Text(tr('log_delete_sub')),
                      onTap: clearingLog ? null : _clearLog,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionHeader(title: tr('sec_info'), icon: Icons.info_outline),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('my_notes'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      const AppVersionText(),
                      const SizedBox(height: 4),
                      Text(tr('about_text')),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (displayError != null)
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(8),
                color: scheme.errorContainer,
                child: ListTile(
                  leading: Icon(
                    Icons.error_outline,
                    color: scheme.onErrorContainer,
                  ),
                  title: Text(
                    displayError,
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: tr('cancel'),
                    onPressed: () {
                      setState(() => saveError = null);
                      s.dismissError();
                    },
                    icon: Icon(Icons.close, color: scheme.onErrorContainer),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SubsectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SubsectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8, top: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.secondary),
          const SizedBox(width: 6),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.secondary,
            ),
          ),
        ],
      ),
    );
  }
}
