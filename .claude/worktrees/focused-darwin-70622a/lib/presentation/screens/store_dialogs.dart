import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/errors/store_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/store_service.dart';
import 'product_barcode_dialogs.dart';
import 'store_helpers.dart';

Future<void> showSaleReceipt(BuildContext context, int saleId) async {
  try {
    final result = await sl<StoreService>().saleReceipt(saleId);
    if (!context.mounted) return;
    final sale = result['sale'] as Map<String, Object?>;
    final items = result['items'] as List<Map<String, Object?>>;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('TindaTrack Store'),
            Text(
              'Receipt ${sale['receipt_number']}',
              style: Theme.of(dialogContext).textTheme.bodyMedium,
            ),
            Text(
              DateFormat('MMM d, yyyy · h:mm a')
                  .format(DateTime.parse(sale['created_at'] as String)),
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(),
              for (final item in items)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(item['name'] as String),
                  subtitle: Text(
                    '${item['quantity']} ${item['unit_name']} × ${peso(item['unit_price_cents'] as int)}',
                  ),
                  trailing: Text(peso(item['subtotal_cents'] as int)),
                ),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Payment · ${(sale['payment_type'] as String).toUpperCase()}',
                  ),
                  Text(
                    peso(sale['total_amount_cents'] as int),
                    style: const TextStyle(
                      fontFamily: AppTheme.headingFont,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } catch (error) {
    if (context.mounted) toast(context, 'Could not open receipt: $error');
  }
}

Future<void> showCustomerCreditHistory(
  BuildContext context,
  Map<String, Object?> customer,
) async {
  final customerId = (customer['id'] as num).toInt();
  final creditCents = (customer['current_credit_cents'] as num).toInt();
  final balanceSummary = creditCents < 0
      ? 'Customer advance · ${peso(creditCents.abs())}'
      : creditCents == 0
      ? 'Settled · ${peso(0)}'
      : 'Total outstanding · ${peso(creditCents)}';
  final activities = await sl<StoreService>().customerCreditActivity(
    customerId,
  );
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      title: Text(customer['name'] as String),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              balanceSummary,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const Divider(height: 24),
            if (activities.isEmpty)
              const Text('No credit activity recorded.')
            else
              for (final activity in activities)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(switch (activity['transaction_type']) {
                    'charge' =>
                      'Utang${activity['receipt_number'] == null ? '' : ' · ${activity['receipt_number']}'}',
                    'return_reversal' => 'Return credit',
                    _ => 'Payment received',
                  }),
                  subtitle: Text(
                    DateFormat(
                      'MMM d, yyyy · h:mm a',
                    ).format(DateTime.parse(activity['created_at'] as String)),
                  ),
                  trailing: Text(
                    peso((activity['amount_cents'] as num).toInt()),
                    style: TextStyle(
                      color: activity['transaction_type'] == 'charge'
                          ? AppTheme.ink
                          : AppTheme.inStockGreen,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<void> showProductDialog(
  BuildContext c,
  VoidCallback done, {
  Map<String, Object?>? product,
}) async {
  final name = TextEditingController(text: product?['name'] as String? ?? '');
  final barcode = TextEditingController(
    text: product?['barcode'] as String? ?? '',
  );
  final cat = TextEditingController(
    text: product?['category'] as String? ?? 'General',
  );
  final cost = TextEditingController(
    text: product == null
        ? ''
        : ((product['cost_price_cents'] as int) / 100).toStringAsFixed(2),
  );
  final price = TextEditingController(
    text: product == null
        ? ''
        : ((product['selling_price_cents'] as int) / 100).toStringAsFixed(2),
  );
  final stock = TextEditingController(
    text: product?['stock']?.toString() ?? '0',
  );
  final reorderLevel = TextEditingController(
    text: product?['reorder_level']?.toString() ?? '5',
  );
  final unit = product?['unit_type'] as String? ?? 'piece';
  Uint8List? imageBytes = product?['image_bytes'] as Uint8List?;
  var removeImage = false;
  final categoryRows = await sl<StoreService>().products();
  if (!c.mounted) return;
  final categories =
      categoryRows.map((row) => row['category'] as String? ?? 'General').toSet()
        ..add('General');
  if (cat.text.trim().isNotEmpty) categories.add(cat.text.trim());
  final sortedCategories = categories.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  var customCategory = !categories.contains(cat.text);

  InputDecoration fieldDecoration(String label, {String? helper}) =>
      InputDecoration(
        labelText: label,
        helperText: helper,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppTheme.deepGreen, width: 1.5),
        ),
      );

  Future<Uint8List> compactImage(Uint8List input) async {
    final codec = await ui.instantiateImageCodec(
      input,
      targetWidth: 640,
      targetHeight: 640,
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (data == null) {
          throw const FormatException('Could not read that image.');
        }
        return data.buffer.asUint8List();
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  await showDialog(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final screen = MediaQuery.sizeOf(ctx);
        final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
        final dialogWidth = (screen.width - 32).clamp(280.0, 520.0);
        final dialogHeight = (screen.height - keyboard - 40).clamp(
          360.0,
          680.0,
        );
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
                        child: Text(
                          product == null ? 'Add product' : 'Edit product',
                          style: const TextStyle(
                            fontFamily: AppTheme.headingFont,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.ink,
                          ),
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
                      Row(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: AppTheme.mintLight,
                              borderRadius: BorderRadius.circular(16),
                              image: imageBytes == null
                                  ? null
                                  : DecorationImage(
                                      image: MemoryImage(imageBytes!),
                                      fit: BoxFit.cover,
                                    ),
                            ),
                            child: imageBytes == null
                                ? const Icon(
                                    Icons.inventory_2_outlined,
                                    size: 28,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                try {
                                  final selection = await FilePicker.pickFiles(
                                    type: FileType.image,
                                  );
                                  if (selection.isEmpty) return;
                                  final bytes = await selection.single
                                      .readAsBytes();
                                  if (bytes.isEmpty) {
                                    throw const FormatException(
                                      'Could not read that image.',
                                    );
                                  }
                                  final resized = await compactImage(bytes);
                                  setDialogState(() {
                                    imageBytes = resized;
                                    removeImage = false;
                                  });
                                } catch (error) {
                                  if (ctx.mounted) {
                                    toast(ctx, 'Could not add image: $error');
                                  }
                                }
                              },
                              icon: const Icon(Icons.photo_library_outlined),
                              label: Text(
                                imageBytes == null
                                    ? 'Add photo'
                                    : 'Change photo',
                              ),
                            ),
                          ),
                          if (imageBytes != null)
                            IconButton(
                              tooltip: 'Remove photo',
                              onPressed: () => setDialogState(() {
                                imageBytes = null;
                                removeImage = true;
                              }),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: name,
                        textCapitalization: TextCapitalization.words,
                        decoration: fieldDecoration('Product name'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: barcode,
                        decoration:
                            fieldDecoration(
                              'Barcode / SKU',
                              helper: 'Barcode is the printed code; SKU is your own product reference.',
                            ).copyWith(
                              suffixIcon: IconButton(
                                tooltip: 'Scan barcode',
                                onPressed: () async {
                                  try {
                                    final scanned =
                                        await showProductBarcodeScanner(ctx);
                                    if (scanned == null || !ctx.mounted) return;
                                    barcode.text = scanned;
                                    setDialogState(() {});
                                  } catch (error) {
                                    if (ctx.mounted) {
                                      toast(
                                        ctx,
                                        'Could not scan barcode: $error',
                                      );
                                    }
                                  }
                                },
                                icon: const Icon(Icons.barcode_reader),
                              ),
                            ),
                      ),
                      const SizedBox(height: 10),
                      if (customCategory)
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: cat,
                                textCapitalization: TextCapitalization.words,
                                decoration: fieldDecoration('New category'),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Choose existing category',
                              onPressed: () => setDialogState(() {
                                customCategory = false;
                                cat.text = 'General';
                              }),
                              icon: const Icon(Icons.list_alt_rounded),
                            ),
                          ],
                        )
                      else
                        DropdownButtonFormField<String>(
                          initialValue: cat.text,
                          decoration: fieldDecoration('Category'),
                          items: [
                            for (final category in sortedCategories)
                              DropdownMenuItem(
                                value: category,
                                child: Text(category),
                              ),
                            const DropdownMenuItem(
                              value: '__new_category__',
                              child: Text('+ New category'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value == '__new_category__') {
                              setDialogState(() {
                                customCategory = true;
                                cat.clear();
                              });
                            } else if (value != null) {
                              cat.text = value;
                            }
                          },
                        ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: cost,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: fieldDecoration(
                                'Cost (${MoneyUtils.displayCurrencySymbol.trim()})',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: price,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: fieldDecoration(
                                'Selling (${MoneyUtils.displayCurrencySymbol.trim()})',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (product == null)
                            Expanded(
                              child: TextField(
                                controller: stock,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: fieldDecoration('Opening stock'),
                              ),
                            ),
                          if (product == null) const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: reorderLevel,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: fieldDecoration('Reorder level'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Stock is measured in $unit. Low-stock alerts appear at or below the reorder level.',
                        style: Theme.of(ctx).textTheme.bodySmall
                            ?.copyWith(color: AppTheme.muted),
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
                            final level = int.tryParse(
                              reorderLevel.text.trim(),
                            );
                            if (level == null) {
                              throw const StoreException(
                                'Enter a whole-number reorder level of zero or more.',
                              );
                            }
                            await sl<StoreService>().saveProduct(
                              id: product?['id'] as int?,
                              barcode: barcode.text,
                              name: name.text,
                              category: cat.text,
                              cost: MoneyUtils.parseToCents(cost.text),
                              price: MoneyUtils.parseToCents(price.text),
                              stock: int.tryParse(stock.text) ?? 0,
                              reorderLevel: level,
                              imageBytes: imageBytes,
                              removeImage: removeImage,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            done();
                          } catch (error) {
                            if (ctx.mounted) {
                              toast(
                                ctx,
                                error.toString().replaceFirst(
                                  'Exception: ',
                                  '',
                                ),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.save_outlined),
                        label: Text(product == null ? 'Save product' : 'Save'),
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

Future<void> showCustomerDialog(BuildContext c, VoidCallback done) async {
  final name = TextEditingController(), phone = TextEditingController();
  await showDialog(
    context: c,
    builder: (ctx) => AlertDialog(
      title: const Text('Add customer'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          TextField(
            controller: phone,
            decoration: const InputDecoration(labelText: 'Contact number'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await sl<StoreService>().addCustomer(name.text, phone.text);
              if (ctx.mounted) Navigator.pop(ctx);
              done();
            } catch (e) {
              if (c.mounted) {
                toast(c, e.toString().replaceFirst('Exception: ', ''));
              }
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

Future<void> chooseCustomer(BuildContext c, ValueChanged<int?> choose) async {
  final rows = await sl<StoreService>().customers();
  if (!c.mounted) return;
  await showDialog(
    context: c,
    builder: (ctx) => AlertDialog(
      title: const Text('Choose customer'),
      content: SizedBox(
        width: 400,
        child: ListView(
          shrinkWrap: true,
          children: rows
              .map(
                (x) => ListTile(
                  title: Text(x['name'] as String),
                  subtitle: Text(
                    'Balance ${peso(x['current_credit_cents'] as int)}',
                  ),
                  onTap: () {
                    choose(x['id'] as int);
                    Navigator.pop(ctx);
                  },
                ),
              )
              .toList(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => showCustomerDialog(c, () => Navigator.pop(ctx)),
          child: const Text('Add customer'),
        ),
      ],
    ),
  );
}

Future<void> paymentDialog(
  BuildContext c,
  Map<String, Object?> x,
  VoidCallback done,
) async {
  final amount = TextEditingController();
  await showDialog(
    context: c,
    builder: (ctx) => AlertDialog(
      title: Text('Payment from ${x['name']}'),
      content: TextField(
        controller: amount,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText:
              'Amount (balance ${peso(x['current_credit_cents'] as int)})',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await sl<StoreService>().payment(
                x['id'] as int,
                MoneyUtils.parseToCents(amount.text),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              done();
            } catch (e) {
              if (c.mounted) {
                toast(c, e.toString().replaceFirst('Exception: ', ''));
              }
            }
          },
          child: const Text('Record'),
        ),
      ],
    ),
  );
}
