import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/errors/store_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/unit_conversion.dart';
import '../../data/store_service.dart';
import '../../domain/entities/integrity_report.dart';

void _say(BuildContext c, String message) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(message)));
}

String _msg(Object e) => e.toString().replaceFirst('Exception: ', '');

// Error messages are shown via SnackBar instead of inline text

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

  final qty = TextEditingController();
  final note = TextEditingController();
  var restock = true;
  int? unitId; // null means the base unit
  var selectedReason = 'Restock';

  await showDialog<void>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        int ratio = 1;
        for (final u in units) {
          if (u['id'] == unitId) ratio = u['base_qty'] as int;
        }
        final entered = int.tryParse(qty.text.trim());
        String? preview;
        int? newStock;
        if (entered != null && entered != 0) {
          try {
            final base = UnitConversion.toBase(entered, ratio);
            newStock = (p['stock'] as int) + (restock ? base.abs() : base);
            preview = '${base.abs()} $baseUnit';
          } on StoreException catch (e) {
            preview = e.message;
          }
        }

        final screen = MediaQuery.sizeOf(ctx);
        final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
        final dialogWidth = (screen.width - 32).clamp(280.0, 460.0).toDouble();
        final dialogHeight = (screen.height - keyboard - 48)
            .clamp(360.0, 620.0)
            .toDouble();
        final quickValues = restock ? [1, 5, 10] : [-5, -1, 1, 5, 10];
        return Dialog(
          backgroundColor: AppTheme.canvas,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 20,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SizedBox(
            width: dialogWidth,
            height: dialogHeight,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Update stock',
                              style: const TextStyle(
                                fontFamily: AppTheme.headingFont,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              p['name'] as String? ?? 'Product',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(ctx).textTheme.bodySmall
                                  ?.copyWith(color: AppTheme.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppTheme.border),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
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
                        selected: {restock},
                        onSelectionChanged: (selection) => setLocal(() {
                          restock = selection.first;
                          selectedReason = restock ? 'Restock' : '';
                          note.clear();
                          qty.clear();
                          unitId = null;
                        }),
                      ),
                      const SizedBox(height: 12),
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
                                    '${p['stock']} $baseUnit',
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
                      const SizedBox(height: 14),
                      const Text(
                        'Quick adjust',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final value in quickValues)
                            ActionChip(
                              label: Text(value > 0 ? '+$value' : '$value'),
                              onPressed: () {
                                qty.text = '$value';
                                setLocal(() {});
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: qty,
                        keyboardType: TextInputType.numberWithOptions(
                          signed: !restock,
                        ),
                        onChanged: (_) => setLocal(() {}),
                        decoration: InputDecoration(
                          labelText: restock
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
                        const SizedBox(height: 12),
                        const Text(
                          'Unit',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: Text(baseUnit),
                              selected: unitId == null,
                              onSelected: (_) => setLocal(() => unitId = null),
                            ),
                            for (final u in units)
                              ChoiceChip(
                                label: Text(
                                  '${u['unit_name']} (${u['base_qty']})',
                                ),
                                selected: unitId == u['id'],
                                onSelected: (_) =>
                                    setLocal(() => unitId = u['id'] as int),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        restock ? 'Reason (optional)' : 'Reason (required)',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final reason
                              in restock
                                  ? const ['Restock', 'Supplier delivery']
                                  : const [
                                      'Damaged',
                                      'Expired',
                                      'Count fix',
                                      'Other',
                                    ])
                            ChoiceChip(
                              label: Text(reason),
                              selected: selectedReason == reason,
                              onSelected: (_) => setLocal(() {
                                selectedReason = reason;
                                if (note.text.trim().isEmpty ||
                                    note.text == 'Restock' ||
                                    note.text == 'Supplier delivery' ||
                                    note.text == 'Damaged' ||
                                    note.text == 'Expired' ||
                                    note.text == 'Count fix' ||
                                    note.text == 'Other') {
                                  note.text = reason;
                                }
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: note,
                        decoration: InputDecoration(
                          labelText: restock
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
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppTheme.border),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          try {
                            final n = int.tryParse(qty.text.trim());
                            if (n == null) {
                              throw const StoreException(
                                'Enter a whole number.',
                              );
                            }
                            final movementNote = restock
                                ? note.text
                                : selectedReason == 'Other'
                                ? note.text
                                : note.text.trim().isEmpty
                                ? selectedReason
                                : note.text;
                            await sl<StoreService>().changeStock(
                              productId,
                              n,
                              restock: restock,
                              note: movementNote,
                              unitId: unitId,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            done();
                          } catch (error) {
                            if (ctx.mounted) _say(ctx, _msg(error));
                          }
                        },
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Save stock update'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Lets the owner define units such as "box = 12 piece".
Future<void> unitsDialog(BuildContext c, Map<String, Object?> p) async {
  final productId = p['id'] as int;
  final baseUnit = (p['unit_type'] as String?) ?? 'piece';
  var units = await sl<StoreService>().unitsFor(productId);
  if (!c.mounted) return;

  final name = TextEditingController();
  final ratio = TextEditingController();

  await showDialog<void>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        Future<void> reload() async {
          final fresh = await sl<StoreService>().unitsFor(productId);
          if (ctx.mounted) setLocal(() => units = fresh);
        }

        return Dialog(
          backgroundColor: AppTheme.canvas,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 20,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SizedBox(
            width: 460,
            height: MediaQuery.sizeOf(ctx).height.clamp(0.0, 660.0),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Manage units',
                              style: const TextStyle(
                                fontFamily: AppTheme.headingFont,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              p['name'] as String? ?? 'Product',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(ctx).textTheme.bodySmall
                                  ?.copyWith(color: AppTheme.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppTheme.border),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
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
                      const SizedBox(height: 14),
                      Text(
                        'Saved units',
                        style: Theme.of(ctx).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      if (units.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            'No additional units yet. Add one below.',
                            style: TextStyle(color: AppTheme.muted),
                          ),
                        ),
                      for (final u in units)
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
                              onPressed: () async {
                                try {
                                  await sl<StoreService>().deleteUnit(
                                    u['id'] as int,
                                  );
                                  await reload();
                                } catch (e) {
                                  if (ctx.mounted) _say(ctx, _msg(e));
                                }
                              },
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: name,
                        decoration: InputDecoration(
                          labelText: 'Unit name (for example, box)',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: ratio,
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
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppTheme.border),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Close'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            try {
                              final r = int.tryParse(ratio.text.trim());
                              if (r == null) {
                                throw const StoreException(
                                  'Enter a whole number.',
                                );
                              }
                              await sl<StoreService>().saveUnit(
                                productId: productId,
                                name: name.text,
                                baseQty: r,
                              );
                              await reload();
                              if (ctx.mounted) {
                                name.clear();
                                ratio.clear();
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                _say(ctx, _msg(e));
                              }
                            }
                          },
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Add unit'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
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
    builder: (ctx) => AlertDialog(
      title: Text('Stock history: ${p['name']}'),
      content: SizedBox(
        width: 400,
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
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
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
    failure = _msg(e);
  }
  if (!c.mounted) return;
  if (found == null) {
    _say(c, failure ?? 'Could not run the check.');
    return;
  }
  final report = found;

  await showDialog<void>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text(
        report.isHealthy ? 'Inventory is consistent' : 'Problems found',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Checked ${report.productsChecked} products.'),
            const SizedBox(height: 8),
            if (report.isHealthy)
              const Text('Every stock level matches its movement history.')
            else
              for (final issue in report.issues) Text('• $issue'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
