import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/errors/store_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/unit_conversion.dart';
import '../../data/store_service.dart';
import '../../data/toast_helper.dart';
import '../../domain/entities/integrity_report.dart';
import '../widgets/dialog_shell.dart';

/// Restock (stock-in) or signed adjustment, optionally in a purchase unit.
Future<void> quantityDialog(
  BuildContext c,
  Map<String, Object?> p,
  VoidCallback done,
) async {
  final productId = p['id'] as int;
  final baseUnit = (p['unit_type'] as String?) ?? 'piece';
  final units = await sl<StoreService>().unitsFor(productId);
  if (!c.mounted) return;

  final initialRestock = true;
  final initialSelectedReason = 'Restock';

  await showDialog<void>(
    context: c,
    builder: (dialogContext) => _QuantityDialogWidget(
      productId: productId,
      product: p,
      baseUnit: baseUnit,
      units: units,
      initialRestock: initialRestock,
      initialSelectedReason: initialSelectedReason,
      onSaved: done,
    ),
  );
}

/// Lets the owner define units such as "box = 12 piece".
Future<void> unitsDialog(BuildContext c, Map<String, Object?> p) async {
  final productId = p['id'] as int;
  final baseUnit = (p['unit_type'] as String?) ?? 'piece';
  var units = await sl<StoreService>().unitsFor(productId);
  if (!c.mounted) return;

  await showDialog<void>(
    context: c,
    builder: (dialogContext) => _UnitsDialogWidget(
      productId: productId,
      product: p,
      baseUnit: baseUnit,
      initialUnits: units,
    ),
  );
}

/// Read-only audit trail for one product.
Future<void> movementsDialog(BuildContext c, Map<String, Object?> p) async {
  final rows = await sl<StoreService>().movementsFor(p['id'] as int);
  if (!c.mounted) return;
  final baseUnit = (p['unit_type'] as String?) ?? 'piece';

  await showDialog<void>(
    context: c,
    builder: (dialogContext) => DialogShell(
      title: 'Stock history: ${p['name']}',
      content: SizedBox(
        width: dialogWidth(dialogContext),
        child: rows.isEmpty
            ? const Text('No stock movements yet.')
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final m in rows)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${m['movement_type']}  '
                        '${(m['quantity'] as int) > 0 ? '+' : ''}${m['quantity']} $baseUnit',
                      ),
                      subtitle: Text(_movementDetail(m)),
                      trailing: m['balance_after'] == null
                          ? null
                          : Text('= ${m['balance_after']}'),
                    ),
                ],
              ),
      ),
      actions: [
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.pop(dialogContext),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    ),
  );
}

String _movementDetail(Map<String, Object?> m) {
  final parts = <String>[];
  final stamp = DateTime.tryParse(m['created_at'] as String? ?? '');
  if (stamp != null) parts.add(DateFormat('MMM d, h:mm a').format(stamp));
  final unit = m['entered_unit'] as String?;
  final entered = m['entered_quantity'];
  final qty = (m['quantity'] as int).abs();
  if (unit != null && entered != null && entered != qty) {
    parts.add('entered $entered $unit');
  }
  final notes = m['notes'] as String?;
  if (notes != null && notes.isNotEmpty) parts.add(notes);
  return parts.join(' · ');
}

/// Runs the inventory integrity check and shows the result.
Future<void> showIntegrityCheck(BuildContext c) async {
  IntegrityReport? found;
  String? failure;
  try {
    found = await sl<StoreService>().verifyInventoryIntegrity();
  } catch (e) {
    failure = e.toString().replaceFirst('Exception: ', '');
  }
  if (!c.mounted) return;
  if (found == null) {
    AppToast.error(failure ?? 'Could not run the check.');
    return;
  }
  final report = found;

  await showDialog<void>(
    context: c,
    builder: (dialogContext) => DialogShell(
      title: report.isHealthy ? 'Inventory is consistent' : 'Problems found',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Checked ${report.productsChecked} products.'),
            const Gap(8),
            if (report.isHealthy)
              const Text('Every stock level matches its movement history.')
            else
              for (final issue in report.issues) Text('• $issue'),
          ],
        ),
      ),
      actions: [
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.pop(dialogContext),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    ),
  );
}

/// Internal widget for QuantityDialog using FormDialogShell.
class _QuantityDialogWidget extends HookWidget {
  final int productId;
  final Map<String, Object?> product;
  final String baseUnit;
  final List<Map<String, Object?>> units;
  final bool initialRestock;
  final String initialSelectedReason;
  final VoidCallback onSaved;

  const _QuantityDialogWidget({
    required this.productId,
    required this.product,
    required this.baseUnit,
    required this.units,
    required this.initialRestock,
    required this.initialSelectedReason,
    required this.onSaved,
  });

  @override
  Widget build(BuildContext context) {
    final restock = useState<bool>(initialRestock);
    final selectedReason = useState<String>(initialSelectedReason);
    final qtyController = useTextEditingController();
    final noteController = useTextEditingController();
    final unitId = useState<int?>(null);
    final shakeTrigger = useState<int>(0);

    int getRatio() {
      for (final u in units) {
        if (u['id'] == unitId.value) return u['base_qty'] as int;
      }
      return 1;
    }

    String? preview;
    int? newStock;
    final entered = int.tryParse(qtyController.text.trim());
    if (entered != null && entered != 0) {
      try {
        final base = UnitConversion.toBase(entered, getRatio());
        newStock = (product['stock'] as int) + (restock.value ? base.abs() : base);
        preview = '${base.abs()} $baseUnit';
      } on StoreException catch (e) {
        preview = e.message;
      }
    }

    final quickValues = restock.value ? [1, 5, 10] : [-5, -1, 1, 5, 10];

    Future<void> handleSave() async {
      final n = int.tryParse(qtyController.text.trim());
      if (n == null) {
        shakeTrigger.value++;
        AppToast.error('Enter a whole number.');
        return;
      }
      final movementNote = restock.value
          ? noteController.text
          : selectedReason.value == 'Other'
              ? noteController.text
              : noteController.text.trim().isEmpty
                  ? selectedReason.value
                  : noteController.text;
      try {
        await sl<StoreService>().changeStock(
          productId,
          n,
          restock: restock.value,
          note: movementNote,
          unitId: unitId.value,
        );
        if (context.mounted) {
          Navigator.of(context).pop();
          onSaved();
        }
      } catch (e) {
        if (context.mounted) {
          shakeTrigger.value++;
          AppToast.error(e.toString().replaceFirst('Exception: ', ''));
        }
      }
    }

    return FormDialogShell(
      title: 'Update stock',
      subtitle: product['name'] as String? ?? 'Product',
      saveLabel: 'Save stock update',
      cancelLabel: 'Cancel',
      builder: (context, isSubmitting) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                icon: Icon(Icons.add_box_outlined),
                label: Text('Add stock'),
              ),
              ButtonSegment(
                value: false,
                icon: Icon(Icons.tune_rounded),
                label: Text('Correct stock'),
              ),
            ],
            selected: {restock.value},
            onSelectionChanged: (selection) {
              restock.value = selection.first;
              selectedReason.value = restock.value ? 'Restock' : '';
              qtyController.clear();
              noteController.clear();
              unitId.value = null;
            },
          ),
          const Gap(12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.mintLight,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Current stock',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '${product['stock']} $baseUnit',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontFeatures: [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppTheme.deepGreen,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'New stock',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        newStock == null
                            ? '—'
                            : '$newStock $baseUnit',
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: AppTheme.deepGreen,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Gap(14),
          const Text(
            'Quick adjust',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const Gap(6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final value in quickValues)
                ActionChip(
                  label: Text(value > 0 ? '+$value' : '$value'),
                  onPressed: isSubmitting
                      ? null
                      : () {
                          qtyController.text = '$value';
                        },
                ),
            ],
          ),
          const Gap(12),
          TextField(
            controller: qtyController,
            enabled: !isSubmitting,
            keyboardType: TextInputType.numberWithOptions(
              signed: !restock.value,
            ),
            decoration: InputDecoration(
              labelText: restock.value
                  ? 'Quantity to add'
                  : 'Correction (+/-)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (units.isNotEmpty) ...[
            const Gap(12),
            const Text(
              'Unit',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const Gap(6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(baseUnit),
                  selected: unitId.value == null,
                  onSelected: isSubmitting
                      ? null
                      : (_) => unitId.value = null,
                ),
                for (final u in units)
                  ChoiceChip(
                    label: Text(
                      '${u['unit_name']} (${u['base_qty']})',
                    ),
                    selected: unitId.value == u['id'],
                    onSelected: isSubmitting
                        ? null
                        : (_) => unitId.value = u['id'] as int,
                  ),
              ],
            ),
          ],
          const Gap(12),
          Text(
            restock.value ? 'Reason (optional)' : 'Reason (required)',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const Gap(6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final reason in restock.value
                  ? const ['Restock', 'Supplier delivery']
                  : const [
                      'Damaged',
                      'Expired',
                      'Count fix',
                      'Other',
                    ])
                ChoiceChip(
                  label: Text(reason),
                  selected: selectedReason.value == reason,
                  onSelected: isSubmitting
                      ? null
                      : (_) {
                          selectedReason.value = reason;
                          if (noteController.text.trim().isEmpty ||
                              noteController.text == 'Restock' ||
                              noteController.text == 'Supplier delivery' ||
                              noteController.text == 'Damaged' ||
                              noteController.text == 'Expired' ||
                              noteController.text == 'Count fix' ||
                              noteController.text == 'Other') {
                            noteController.text = reason;
                          }
                        }),
            ],
          ),
          const Gap(10),
          TextField(
            controller: noteController,
            enabled: !isSubmitting,
            decoration: InputDecoration(
              labelText: restock.value
                  ? 'Note (optional)'
                  : 'Reason or note',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (preview != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Change: $preview',
                style: const TextStyle(color: AppTheme.muted),
              ),
            ),
          const Gap(8),
        ],
      ),
      onSave: handleSave,
    ).animate(key: ValueKey(shakeTrigger.value)).shakeX(
      amount: shakeTrigger.value == 0 ? 0 : 6,
      hz: 5,
      duration: 300.ms,
    );
  }
}

/// Internal widget for UnitsDialog using FormDialogShell.
class _UnitsDialogWidget extends HookWidget {
  final int productId;
  final Map<String, Object?> product;
  final String baseUnit;
  final List<Map<String, Object?>> initialUnits;

  const _UnitsDialogWidget({
    required this.productId,
    required this.product,
    required this.baseUnit,
    required this.initialUnits,
  });

  @override
  Widget build(BuildContext context) {
    final units = useState<List<Map<String, Object?>>>(initialUnits);
    final nameController = useTextEditingController();
    final ratioController = useTextEditingController();
    final shakeTrigger = useState<int>(0);

    Future<void> reload() async {
      final fresh = await sl<StoreService>().unitsFor(productId);
      if (context.mounted) units.value = fresh;
    }

    Future<void> handleAddUnit() async {
      final r = int.tryParse(ratioController.text.trim());
      if (r == null) {
        shakeTrigger.value++;
        AppToast.error('Enter a whole number.');
        return;
      }
      try {
        await sl<StoreService>().saveUnit(
          productId: productId,
          name: nameController.text,
          baseQty: r,
        );
        await reload();
        if (context.mounted) {
          nameController.clear();
          ratioController.clear();
        }
      } catch (e) {
        if (context.mounted) {
          shakeTrigger.value++;
          AppToast.error(e.toString().replaceFirst('Exception: ', ''));
        }
      }
    }

    return FormDialogShell(
      title: 'Manage units',
      subtitle: product['name'] as String? ?? 'Product',
      saveLabel: 'Add unit',
      cancelLabel: 'Close',
      builder: (context, isSubmitting) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.mintLight,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              'Stock and sales use $baseUnit. Added units are shortcuts for entering quantities, such as 1 box = 12 $baseUnit.',
            ),
          ),
          const Gap(14),
          Text(
            'Saved units',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const Gap(6),
          if (units.value.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'No additional units yet. Add one below.',
                style: TextStyle(color: AppTheme.muted),
              ),
            ),
          for (final u in units.value)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: ListTile(
                dense: true,
                title: Text(
                  '1 ${u['unit_name']} = ${u['base_qty']} $baseUnit',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                trailing: IconButton(
                  tooltip: 'Remove unit',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          try {
                            await sl<StoreService>().deleteUnit(u['id'] as int);
                            await reload();
                          } catch (e) {
                            if (context.mounted) {
                              AppToast.error(e.toString().replaceFirst('Exception: ', ''));
                            }
                          }
                        },
                ),
              ),
            ),
          const Gap(8),
          TextField(
            controller: nameController,
            enabled: !isSubmitting,
            decoration: InputDecoration(
              labelText: 'Unit name (for example, box)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const Gap(10),
          TextField(
            controller: ratioController,
            enabled: !isSubmitting,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'How many $baseUnit in one?',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const Gap(8),
        ],
      ),
      onSave: handleAddUnit,
    ).animate(key: ValueKey(shakeTrigger.value)).shakeX(
      amount: shakeTrigger.value == 0 ? 0 : 6,
      hz: 5,
      duration: 300.ms,
    );
  }
}