import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/sync/app_update_check.dart';

/// A modal dialog shown on app startup when a new app version is available.
///
/// Shows the version info, changelog, and "Update" / "Not Now" action buttons.
class AppUpdateModal extends StatelessWidget {
  const AppUpdateModal({
    required this.status,
    required this.onUpdate,
    required this.onNotNow,
    super.key,
  });

  /// The app update status from [AppUpdateCheck].
  final AppUpdateStatus status;

  /// Called when the user taps "Update".
  final VoidCallback onUpdate;

  /// Called when the user taps "Not Now".
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final isCritical = status.isCritical;

    return Dialog(
      backgroundColor: AppTheme.canvas,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: screen.height - 48,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header with title and close button
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isCritical ? 'Critical Update Available' : 'Update Available',
                          style: TextStyle(
                            fontFamily: AppTheme.headingFont,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: isCritical ? Colors.red.shade700 : AppTheme.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            _VersionBadge(
                              label: 'Current',
                              version: status.currentVersion,
                              isCurrent: true,
                            ),
                            _VersionBadge(
                              label: 'New',
                              version: status.latestVersion ?? '—',
                              isCurrent: false,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: onNotNow,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Changelog section
              if (status.changelog != null && status.changelog!.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isCritical ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
                            color: isCritical ? Colors.red.shade700 : AppTheme.deepGreen,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'What\'s new in ${status.latestVersion}',
                            style: const TextStyle(
                              fontFamily: AppTheme.headingFont,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        status.changelog!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.ink,
                          height: 1.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    'A new version (${status.latestVersion}) is available with improvements and bug fixes.',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppTheme.ink,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Action buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onNotNow,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        side: BorderSide(
                          color: isCritical ? Colors.red.shade300 : AppTheme.border,
                        ),
                        foregroundColor: isCritical ? Colors.red.shade700 : AppTheme.ink,
                        textStyle: const TextStyle(
                          fontFamily: AppTheme.headingFont,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Not Now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: onUpdate,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        backgroundColor: isCritical ? Colors.red.shade700 : AppTheme.deepGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: AppTheme.headingFont,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(isCritical ? 'Update Now' : 'Update'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small version badge showing "Current: 1.0.3" or "New: 1.0.4".
class _VersionBadge extends StatelessWidget {
  const _VersionBadge({
    required this.label,
    required this.version,
    required this.isCurrent,
  });

  final String label;
  final String version;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isCurrent ? AppTheme.muted.withValues(alpha: 0.1) : AppTheme.deepGreen.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isCurrent ? AppTheme.border : AppTheme.deepGreen.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isCurrent ? AppTheme.muted : AppTheme.deepGreen,
            ),
          ),
          Text(
            version,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: isCurrent ? AppTheme.ink : AppTheme.deepGreen,
            ),
          ),
        ],
      ),
    );
  }
}