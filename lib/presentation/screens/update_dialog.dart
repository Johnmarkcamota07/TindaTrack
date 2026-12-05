import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/sync/app_update_check.dart';
import '../../data/sync/app_update_installer.dart';
import '../widgets/dialog_shell.dart';

/// Shows a dialog to check for updates manually and handle installation.
/// Uses the existing AppUpdateCheck from GetIt (LazySingletonAsync).
Future<void> checkForUpdatesManually(BuildContext context) async {
  final check = await sl.getAsync<AppUpdateCheck>();
  final status = await check.evaluate();

  if (!context.mounted) return;

  if (!status.updateAvailable) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => DialogShell(
          title: 'No updates available',
          subtitle: 'You are running the latest version (${status.currentVersion}).',
          content: const SizedBox.shrink(),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    return;
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: !status.isCritical,
    builder: (dialogContext) => _AppUpdateDialog(
      status: status,
      currentVersion: status.currentVersion,
    ),
  );
}

/// Internal dialog widget for showing update details and handling download/install.
class _AppUpdateDialog extends HookWidget {
  const _AppUpdateDialog({
    required this.status,
    required this.currentVersion,
  });

  final AppUpdateStatus status;
  final String currentVersion;

  @override
  Widget build(BuildContext context) {
    final isDownloading = useState<bool>(false);
    final downloadProgress = useState<double?>(null);
    final errorMessage = useState<String?>(null);

    Future<void> handleDownloadAndInstall() async {
      if (status.downloadUrl == null) {
        errorMessage.value = 'No download URL available for this update.';
        return;
      }

      isDownloading.value = true;
      downloadProgress.value = 0.0;
      errorMessage.value = null;

      try {
        await AppUpdateInstaller.downloadAndInstall(
          downloadUrl: status.downloadUrl!,
          onProgress: (progress) {
            if (context.mounted) {
              downloadProgress.value = progress;
            }
          },
        );
        if (context.mounted) {
          Navigator.of(context).pop();
        }
      } catch (e) {
        if (context.mounted) {
          errorMessage.value = 'Installation failed: $e';
        }
      } finally {
        if (context.mounted) {
          isDownloading.value = false;
        }
      }
    }

    return DialogShell(
      title: status.isCritical ? 'Critical Update Available' : 'Update Available',
      subtitle: 'Version ${status.latestVersion} is ready to install (current: $currentVersion)',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (status.changelog != null && status.changelog!.isNotEmpty) ...[
            const Text(
              'What\'s new:',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(status.changelog!),
            const SizedBox(height: 16),
          ],
          if (errorMessage.value != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                errorMessage.value!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (isDownloading.value) ...[
            const Text(
              'Downloading update...',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: downloadProgress.value,
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
            const SizedBox(height: 8),
            Text(
              downloadProgress.value != null
                  ? '${(downloadProgress.value! * 100).toStringAsFixed(0)}%'
                  : 'Preparing download...',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
      actions: [
        if (!isDownloading.value)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Later'),
          ),
        if (!isDownloading.value)
          FilledButton(
            onPressed: status.downloadUrl != null ? handleDownloadAndInstall : null,
            child: Text(status.isCritical ? 'Install Now' : 'Download & Install'),
          ),
        if (isDownloading.value)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
      ],
    );
  }
}

/// A ListTile for the Settings screen to trigger manual update check.
class CheckForUpdatesTile extends StatelessWidget {
  const CheckForUpdatesTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const CircleAvatar(
        backgroundColor: AppTheme.mintLight,
        child: Icon(Icons.system_update_rounded, color: AppTheme.deepGreen),
      ),
      title: const Text(
        'Check for updates',
        style: TextStyle(
          fontFamily: AppTheme.headingFont,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: const Text('Manually check for app updates'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => checkForUpdatesManually(context),
    );
  }
}