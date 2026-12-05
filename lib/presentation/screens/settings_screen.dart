import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/store_service.dart';
import '../../data/ai_interpreter.dart';
import '../widgets/dialog_shell.dart';
import 'update_dialog.dart';

/// Settings page for TindaTrack.
///
/// Allows the store owner to toggle AI assistance on/off.
/// AI is advisory-only and disabled by default per the project plan
/// (NFR-09 AI safety).
class SettingsPage extends StatefulWidget {
  final StoreService? service;

  const SettingsPage({super.key, this.service});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _aiEnabled = false;
  bool _loading = true;
  String? _error;
  String _currencySymbol = MoneyUtils.currencySymbol;
  static const _currencies = <String, String>{
    '₱': 'Philippine peso (PHP)',
    r'$': 'US dollar (\$)',
    '€': 'Euro (€)',
    '£': 'British pound (£)',
    '¥': 'Japanese yen (¥)',
    '₹': 'Indian rupee (₹)',
  };
  static const _languages = <String, String>{
    'English': 'English',
    'Filipino': 'Filipino / Tagalog',
    'Taglish': 'Taglish',
    'Chinese': 'Chinese',
    'Spanish': 'Spanish',
    'French': 'French',
    'Portuguese': 'Portuguese',
    'German': 'German',
    'Italian': 'Italian',
    'Russian': 'Russian',
    'Japanese': 'Japanese',
    'Korean': 'Korean',
    'Vietnamese': 'Vietnamese',
    'Thai': 'Thai',
    'Indonesian': 'Indonesian',
    'Arabic': 'Arabic',
    'Turkish': 'Turkish',
    'Dutch': 'Dutch',
    'Polish': 'Polish',
    'Czech': 'Czech',
    'Romanian': 'Romanian',
    'Hungarian': 'Hungarian',
    'Greek': 'Greek',
    'Swedish': 'Swedish',
    'Danish': 'Danish',
    'Finnish': 'Finnish',
    'Norwegian': 'Norwegian',
    'Ukrainian': 'Ukrainian',
    'Hebrew': 'Hebrew',
    'Persian': 'Persian',
  };
  String _aiLanguage = AIInterpreter.defaultResponseLanguage;
  String _aiProvider = 'offline';
  bool _offlineModelInstalled = false;
  double? _modelDownloadProgress;
  StoreService get _service => widget.service ?? sl<StoreService>();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final enabled = await _service.isAIEnabled;
      final preferences = await SharedPreferences.getInstance();
      final currency =
          preferences.getString(MoneyUtils.currencyPreferenceKey) ?? '₱';
      final language =
          preferences.getString(AIInterpreter.languagePreferenceKey) ??
          AIInterpreter.defaultResponseLanguage;
      final provider =
          preferences.getString(AIInterpreter.providerPreferenceKey) ??
          'offline';
      final modelInstalled = await sl<AIInterpreter>()
          .isOfflineModelInstalled();
      if (!mounted) return;
      setState(() {
        _aiEnabled = enabled;
        _currencySymbol = currency;
        _aiLanguage = language;
        _aiProvider = provider;
        _offlineModelInstalled = modelInstalled;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load settings: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setCurrency(String? symbol) async {
    if (symbol == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(MoneyUtils.currencyPreferenceKey, symbol);
    if (!mounted) return;
    MoneyUtils.setCurrencySymbol(symbol);
    if (mounted) setState(() => _currencySymbol = symbol);
  }

  Future<void> _setAiLanguage(String? language) async {
    if (language == null) return;
    await sl<AIInterpreter>().setResponseLanguage(language);
    if (!mounted) return;
    if (mounted) setState(() => _aiLanguage = language);
  }

  Future<void> _setAiProvider(String? provider) async {
    if (provider == null) return;
    setState(() => _loading = true);
    try {
      await sl<AIInterpreter>().setProvider(provider);
      if (mounted) setState(() => _aiProvider = provider);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not change AI mode: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _downloadOfflineModel() async {
    final assistant = sl<AIInterpreter>();
    setState(() {
      _loading = true;
      _modelDownloadProgress = 0;
    });
    try {
      await assistant.downloadOfflineModel(
        onProgress: (progress) {
          if (mounted) setState(() => _modelDownloadProgress = progress);
        },
      );
      if (mounted) {
        setState(() {
          _offlineModelInstalled = true;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Model download failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _modelDownloadProgress = null;
        });
      }
    }
  }

  Future<void> _removeOfflineModel() async {
    setState(() => _loading = true);
    try {
      await sl<AIInterpreter>().deleteOfflineModel();
      if (mounted) setState(() => _offlineModelInstalled = false);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not remove model: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleAI(bool value) async {
    setState(() => _loading = true);
    try {
      await _service.setAIEnabled(value);
      if (mounted) setState(() => _aiEnabled = value);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save settings: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _exportDatabase() async {
    final shouldExport = await showConfirmDialog(
      context,
      title: 'Back up your store data?',
      message: 'A copy of your products, inventory, sales, and customer records will be saved as a database file.',
      confirmLabel: 'Create backup',
      cancelLabel: 'Cancel',
    );
    if (!shouldExport || !mounted) return;

    try {
      final backupPath = await _service.createBackup();
      Directory? downloadsDir;
      try {
        downloadsDir = await getDownloadsDirectory();
      } catch (_) {
        // Some platforms do not expose a public Downloads directory.
      }
      var savedPath = backupPath;
      if (downloadsDir != null) {
        final fileName =
            'tindatrack_backup_${DateTime.now().toIso8601String().replaceAll(':', '-')}.db';
        savedPath = p.join(downloadsDir.path, fileName);
        await File(backupPath).copy(savedPath);
        try {
          await File(backupPath).delete();
        } catch (_) {
          // The backup was already copied successfully; temporary cleanup is best effort.
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Backup saved to $savedPath')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Backup failed: $e')));
      }
    }
  }

  Future<void> _importDatabase() async {
    final shouldChooseFile = await showConfirmDialog(
      context,
      title: 'Restore store data',
      message: 'Choose a TindaTrack database backup (.db). Restoring replaces the data currently on this device.',
      confirmLabel: 'Choose backup',
      cancelLabel: 'Cancel',
    );
    if (!shouldChooseFile || !mounted) return;

    try {
      final selection = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['db'],
      );
      if (selection.isEmpty || !mounted) return;
      final selected = selection.single;
      final sourcePath = selected.path;
      if (sourcePath == null || sourcePath.isEmpty) {
        throw const FormatException('The selected backup file cannot be read.');
      }

      final confirmed = await showConfirmDialog(
        context,
        title: 'Replace current store data?',
        message: 'Restore ${selected.name}? Current data will be replaced by the contents of this backup.',
        confirmLabel: 'Restore',
        cancelLabel: 'Cancel',
        isDestructive: true,
      );
      if (!confirmed || !mounted) return;

      await _service.importBackup(sourcePath);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Database restored. Restart TindaTrack to refresh all screens.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Restore failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        if (_error != null)
          Card(
            color: AppTheme.errorTint,
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(_error!),
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Text(
            'STORE PREFERENCES',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Currency',
                  style: TextStyle(
                    fontFamily: AppTheme.headingFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Choose the symbol used to display amounts. Values are not converted.',
                  style: TextStyle(color: AppTheme.muted),
                ),
                const SizedBox(height: 16),
                InkWell(
                  onTap: () async {
                    final selected = await showSelectionDialog<String>(
                      context,
                      title: 'Currency',
                      options: _currencies.keys.toList(),
                      selected: _currencySymbol,
                      labelBuilder: (key) => _currencies[key]!,
                      saveLabel: 'Select',
                      cancelLabel: 'Cancel',
                    );
                    if (selected != null) await _setCurrency(selected);
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.currency_exchange_rounded),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_currencies[_currencySymbol]!),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(8, 20, 8, 4),
          child: Text(
            'ASSISTANT',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const CircleAvatar(
                  backgroundColor: AppTheme.mintLight,
                  child: Icon(Icons.auto_awesome, color: AppTheme.deepGreen),
                ),
                title: const Text(
                  'AI assistance',
                  style: TextStyle(
                    fontFamily: AppTheme.headingFont,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  _aiEnabled
                      ? (_aiProvider == 'online'
                            ? 'Uses the TindaTrack online AI service'
                            : 'Runs locally and works offline')
                      : 'Turn on to choose online or offline AI',
                ),
                value: _aiEnabled,
                onChanged: _loading ? null : _toggleAI,
              ),
              const Divider(height: 1, indent: 72),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'AI mode',
                      style: TextStyle(
                        fontFamily: AppTheme.headingFont,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: _loading
                          ? null
                          : () async {
                              final selected = await showSelectionDialog<String>(
                                context,
                                title: 'AI mode',
                                options: const ['online', 'offline'],
                                selected: _aiProvider,
                                labelBuilder: (value) {
                                  if (value == 'online') return 'Online AI';
                                  return 'Offline AI';
                                },
                                saveLabel: 'Select',
                                cancelLabel: 'Cancel',
                              );
                              if (selected != null) await _setAiProvider(selected);
                            },
                      child: InputDecorator(
                        decoration: const InputDecoration(),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _aiProvider == 'online'
                                  ? 'Online AI'
                                  : 'Offline AI  Beta',
                              style: TextStyle(
                                color: _loading
                                    ? AppTheme.muted
                                    : Theme.of(context).textTheme.bodyLarge?.color,
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _aiProvider == 'online'
                          ? (AIInterpreter.aiBaseUrl.isEmpty
                                ? 'Online service is not configured in this app build yet.'
                                : 'Your question and relevant store details are sent to Cloudflare Workers AI. Free-plan requests stop when the daily allowance is used, then reset the next day.')
                          : 'Offline Qwen model: about 491 MB, downloaded only when you choose it.',
                      style: const TextStyle(color: AppTheme.muted),
                    ),
                    if (_aiProvider == 'offline') ...[
                      const SizedBox(height: 8),
                      if (_modelDownloadProgress != null)
                        LinearProgressIndicator(value: _modelDownloadProgress),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _offlineModelInstalled
                                  ? 'Offline model installed'
                                  : 'Offline model not downloaded',
                            ),
                          ),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : (_offlineModelInstalled
                                      ? _removeOfflineModel
                                      : _downloadOfflineModel),
                            child: Text(
                              _offlineModelInstalled ? 'Remove' : 'Download',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, indent: 72),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Response language',
                      style: TextStyle(
                        fontFamily: AppTheme.headingFont,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: _loading
                          ? null
                          : () async {
                              final selected = await showSelectionDialog<String>(
                                context,
                                title: 'Response language',
                                options: _languages.keys.toList(),
                                selected: _aiLanguage,
                                labelBuilder: (key) => _languages[key]!,
                                saveLabel: 'Select',
                                cancelLabel: 'Cancel',
                              );
                              if (selected != null) await _setAiLanguage(selected);
                            },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.language_rounded),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_languages[_aiLanguage]!),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Card(
          color: AppTheme.softSurface,
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'TindaTrack calculates stock suggestions from sales, inventory, and your budget. AI only explains those results; it cannot change stock or place orders.',
              style: TextStyle(color: AppTheme.ink),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(8, 20, 8, 4),
          child: Text(
            'DATA & BACKUP',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.mintLight,
                  child: Icon(Icons.save_alt, color: AppTheme.deepGreen),
                ),
                title: const Text(
                  'Back up store data',
                  style: TextStyle(
                    fontFamily: AppTheme.headingFont,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: const Text('Save products, sales, and customers'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _exportDatabase,
              ),
              const Divider(height: 1, indent: 72),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.mintLight,
                  child: Icon(Icons.file_upload, color: AppTheme.deepGreen),
                ),
                title: const Text(
                  'Restore backup',
                  style: TextStyle(
                    fontFamily: AppTheme.headingFont,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: const Text('Replace data from a saved backup'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _importDatabase,
              ),
              const Divider(height: 1, indent: 72),
              const CheckForUpdatesTile(),
            ],
          ),
        ),
      ],
    );
  }
}
