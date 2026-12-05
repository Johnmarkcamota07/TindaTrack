import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/money_utils.dart';
import '../../data/toast_helper.dart';

/// Legacy toast function - kept for backward compatibility.
/// Use AppToast instead.
@Deprecated('Use AppToast.error() instead')
void toast(BuildContext c, String s) {
  AppToast.error(s);
}

Future<bool> confirmRecordDeletion(
  BuildContext context, {
  required String title,
  required String message,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;

String peso(int cents) => MoneyUtils.formatCents(cents);

String dashboardAmount(int cents) {
  final sign = cents < 0 ? '-' : '';
  final amount = NumberFormat('#,##0.00').format(cents.abs() / 100);
  return '$sign${MoneyUtils.displayCurrencySymbol}$amount';
}

String timeGreeting(String morning, String afternoon, String evening) {
  final hour = DateTime.now().hour;
  if (hour < 12) return morning;
  if (hour < 18) return afternoon;
  return evening;
}

String dashboardGreeting(String language) => switch (language) {
  'English' => timeGreeting('Good morning', 'Good afternoon', 'Good evening'),
  'Filipino' => timeGreeting(
    'Magandang umaga',
    'Magandang hapon',
    'Magandang gabi',
  ),
  'Taglish' => timeGreeting(
    'Magandang umaga, Ka-Tinda',
    'Magandang hapon, Ka-Tinda',
    'Magandang gabi, Ka-Tinda',
  ),
  _ => 'Hello, Ka-Tinda',
};
