import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/errors/store_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/store_service.dart';
import '../../data/toast_helper.dart';
import 'product_barcode_dialogs.dart';
import 'store_helpers.dart' show peso;
import '../widgets/dialog_shell.dart';

/// Parses money text to cents, throwing StoreException with [message] on invalid input.
int _parseMoneyOrThrow(String text, String message) {
  try {
    return MoneyUtils.parseToCents(text);
  } on FormatException {
    throw StoreException(message);
  }
}

Future<void> showSaleReceipt(BuildContext context, int saleId) async {
  try {
    final result = await sl<StoreService>().saleReceipt(saleId);
    if (!context.mounted) return;
    final sale = result['sale'] as Map<String, Object?>;
    final items = result['items'] as List<Map<String, Object?>>;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => DialogShell(
        title: 'TindaTrack Store',
        subtitle:
            'Receipt ${sale['receipt_number']} · ${DateFormat('MMM d, yyyy · h:mm a').format(DateTime.parse(sale['created_at'] as String))}',
        content: Column(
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
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } catch (error) {
    if (context.mounted) AppToast.error('Could not open receipt: $error');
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
  final activities = await sl<StoreService>().customerCreditActivity(customerId);
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => DialogShell(
      title: customer['name'] as String,
      content: Column(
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
          const Gap(16),
          const Divider(),
          ...activities.map((activity) => ListTile(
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
              )),
          if (activities.isEmpty) ...[
            const Text('No credit activity recorded.'),
          ],
        ],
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
  final categoryRows = await sl<StoreService>().products();
  if (!c.mounted) return;
  final categories =
      categoryRows.map((row) => row['category'] as String? ?? 'General').toSet()
        ..add('General');
  final sortedCategories = categories.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  await showDialog<void>(
    context: c,
    builder: (ctx) => _ProductDialogWidget(
      product: product,
      sortedCategories: sortedCategories,
      onDone: done,
    ),
  );
}

class _ProductDialogWidget extends HookWidget {
  final Map<String, Object?>? product;
  final List<String> sortedCategories;
  final VoidCallback onDone;

  const _ProductDialogWidget({
    required this.product,
    required this.sortedCategories,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController(text: product?['name'] as String? ?? '');
    final barcode = useTextEditingController(
      text: product?['barcode'] as String? ?? '',
    );
    final cat = useTextEditingController(
      text: product?['category'] as String? ?? 'General',
    );
    final cost = useTextEditingController(
      text: product == null
          ? ''
          : ((product?['cost_price_cents'] as num?)?.toInt() ?? 0).toStringAsFixed(2),
    );
    final price = useTextEditingController(
      text: product == null
          ? ''
          : ((product?['selling_price_cents'] as num?)?.toInt() ?? 0).toStringAsFixed(2),
    );
    final stock = useTextEditingController(
      text: product?['stock']?.toString() ?? '0',
    );
    final reorderLevel = useTextEditingController(
      text: product?['reorder_level']?.toString() ?? '5',
    );
    final unit = product?['unit_type'] as String? ?? 'piece';
    final imageBytes = useState<Uint8List?>(product?['image_bytes'] as Uint8List?);
    final removeImage = useState(false);
    final customCategory = useState(false);
    final catText = useState(cat.text);

    if (catText.value.trim().isNotEmpty) {
      if (!sortedCategories.contains(catText.value.trim())) {
        customCategory.value = true;
      }
    }

    InputDecoration fieldDecoration(String label, {String? helper, int? helperMaxLines}) =>
        InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: helper != null ? 3 : null,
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

    Future<void> handleSave() async {
      // Validate required fields
      final nameText = name.text.trim();
      if (nameText.isEmpty) {
        throw const StoreException('Product name is required.');
      }

      final categoryText = catText.value.trim();
      if (categoryText.isEmpty) {
        throw const StoreException('Category is required.');
      }

      final costText = cost.text.trim();
      if (costText.isEmpty) {
        throw const StoreException('Cost price is required.');
      }
      final costCents = _parseMoneyOrThrow(costText, 'Enter a valid cost price.');

      final priceText = price.text.trim();
      if (priceText.isEmpty) {
        throw const StoreException('Selling price is required.');
      }
      final priceCents = _parseMoneyOrThrow(priceText, 'Enter a valid selling price.');

      final stockText = stock.text.trim();
      if (product == null) {
        // Opening stock is required only when adding new product
        if (stockText.isEmpty) {
          throw const StoreException('Opening stock is required.');
        }
      }

      final level = int.tryParse(reorderLevel.text.trim());
      if (level == null || level < 0) {
        throw const StoreException(
          'Enter a whole-number reorder level of zero or more.',
        );
      }

      await sl<StoreService>().saveProduct(
        id: product?['id'] as int?,
        barcode: barcode.text,
        name: nameText,
        category: categoryText,
        cost: costCents,
        price: priceCents,
        stock: int.tryParse(stock.text) ?? 0,
        reorderLevel: level,
        imageBytes: imageBytes.value,
        removeImage: removeImage.value,
      );
    }

    return FormDialogShell(
      title: product == null ? 'Add product' : 'Edit product',
      saveLabel: product == null ? 'Save product' : 'Save',
      onSave: handleSave,
      builder: (context, isSubmitting) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppTheme.mintLight,
                    borderRadius: BorderRadius.circular(16),
                    image: imageBytes.value == null
                        ? null
                        : DecorationImage(
                            image: MemoryImage(imageBytes.value!),
                            fit: BoxFit.cover,
                          ),
                  ),
                  child: imageBytes.value == null
                      ? const Icon(Icons.inventory_2_outlined, size: 28)
                      : null,
                ),
                const Gap(12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            try {
                              final selection = await FilePicker.pickFiles(
                                type: FileType.image,
                              );
                              if (selection.isEmpty) return;
                              final bytes = await selection.single.readAsBytes();
                              if (bytes.isEmpty) {
                                throw const FormatException(
                                  'Could not read that image.',
                                );
                              }
                              final resized = await compactImage(bytes);
                              imageBytes.value = resized;
                              removeImage.value = false;
                            } catch (error) {
                              if (context.mounted) {
                                AppToast.error('Could not add image: $error');
                              }
                            }
                          },
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      imageBytes.value == null ? 'Add photo' : 'Change photo',
                    ),
                  ),
                ),
                if (imageBytes.value != null)
                  IconButton(
                    tooltip: 'Remove photo',
                    onPressed: isSubmitting
                        ? null
                        : () {
                            imageBytes.value = null;
                            removeImage.value = true;
                          },
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
            const Gap(14),
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              enabled: !isSubmitting,
              decoration: fieldDecoration('Product name'),
            ),
            const Gap(10),
            TextField(
              controller: barcode,
              enabled: !isSubmitting,
              decoration: fieldDecoration(
                'Barcode / SKU',
                helper: 'Barcode is the printed code; SKU is your own product reference.',
              ).copyWith(
                suffixIcon: IconButton(
                  tooltip: 'Scan barcode',
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          try {
                            final scanned = await showProductBarcodeScanner(context);
                            if (scanned == null || !context.mounted) return;
                            barcode.text = scanned;
                          } catch (error) {
                            if (context.mounted) {
                              AppToast.error('Could not scan barcode: $error');
                            }
                          }
                        },
                  icon: const Icon(Icons.barcode_reader),
                ),
              ),
            ),
            const Gap(10),
            if (customCategory.value)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: cat,
                      textCapitalization: TextCapitalization.words,
                      enabled: !isSubmitting,
                      decoration: fieldDecoration('New category'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Choose existing category',
                    onPressed: isSubmitting
                        ? null
                        : () {
                            customCategory.value = false;
                            cat.text = 'General';
                            catText.value = 'General';
                          },
                    icon: const Icon(Icons.list_alt_rounded),
                  ),
                ],
              )
            else
              _CategorySelector(
                catText: catText,
                sortedCategories: sortedCategories,
                customCategory: customCategory,
                fieldDecoration: fieldDecoration,
                isSubmitting: isSubmitting,
              ),
            const Gap(10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: cost,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    enabled: !isSubmitting,
                    decoration: fieldDecoration(
                      'Cost (${MoneyUtils.displayCurrencySymbol.trim()})',
                    ),
                  ),
                ),
                const Gap(10),
                Expanded(
                  child: TextField(
                    controller: price,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    enabled: !isSubmitting,
                    decoration: fieldDecoration(
                      'Selling (${MoneyUtils.displayCurrencySymbol.trim()})',
                    ),
                  ),
                ),
              ],
            ),
            const Gap(10),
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
                      enabled: !isSubmitting,
                      decoration: fieldDecoration('Opening stock'),
                    ),
                  ),
                if (product == null) const Gap(10),
                Expanded(
                  child: TextField(
                    controller: reorderLevel,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    enabled: !isSubmitting,
                    decoration: fieldDecoration('Reorder level'),
                  ),
                ),
              ],
            ),
            const Gap(6),
            Text(
              'Stock is measured in $unit. Low-stock alerts appear at or below the reorder level.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategorySelector extends HookWidget {
  final ValueNotifier<String> catText;
  final List<String> sortedCategories;
  final ValueNotifier<bool> customCategory;
  final InputDecoration Function(String, {String? helper}) fieldDecoration;
  final bool isSubmitting;

  const _CategorySelector({
    required this.catText,
    required this.sortedCategories,
    required this.customCategory,
    required this.fieldDecoration,
    required this.isSubmitting,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: isSubmitting ? null : () async {
        final selected = await showSelectionDialog<String>(
          context,
          title: 'Select category',
          options: [
            ...sortedCategories,
            '+ New category',
          ],
          selected: catText.value,
          labelBuilder: (s) => s,
        );
        if (selected != null && context.mounted) {
          if (selected == '+ New category') {
            customCategory.value = true;
            catText.value = '';
          } else {
            catText.value = selected;
          }
        }
      },
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: fieldDecoration('Category'),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                catText.value,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: catText.value.isEmpty
                          ? AppTheme.muted
                          : AppTheme.ink,
                    ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: isSubmitting ? AppTheme.muted : AppTheme.ink,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showCustomerDialog(BuildContext c, VoidCallback done) async {
  await showDialog<void>(
    context: c,
    builder: (ctx) => _CustomerDialogWidget(onDone: done),
  );
}

class _CustomerDialogWidget extends HookWidget {
  final VoidCallback onDone;

  const _CustomerDialogWidget({required this.onDone});

  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController();
    final phone = useTextEditingController();

    Future<void> handleSave() async {
      if (name.text.trim().isEmpty) {
        throw const StoreException('Customer name is required.');
      }
      await sl<StoreService>().addCustomer(name.text.trim(), phone.text.trim());
    }

    return FormDialogShell(
      title: 'Add customer',
      saveLabel: 'Save',
      onSave: handleSave,
      builder: (context, isSubmitting) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            enabled: !isSubmitting,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const Gap(12),
          TextField(
            controller: phone,
            enabled: !isSubmitting,
            decoration: const InputDecoration(labelText: 'Contact number'),
          ),
        ],
      ),
    );
  }
}

Future<void> chooseCustomer(BuildContext c, ValueChanged<int?> choose) async {
  final rows = await sl<StoreService>().customers();
  if (!c.mounted) return;

  await showDialog<void>(
    context: c,
    builder: (ctx) => DialogShell(
      title: 'Choose customer',
      content: ListView(
        shrinkWrap: true,
        children: rows
            .map(
              (x) => ListTile(
                title: Text(x['name'] as String),
                subtitle: Text('Balance ${peso(x['current_credit_cents'] as int)}'),
                onTap: () {
                  choose(x['id'] as int);
                  Navigator.pop(ctx);
                },
              ),
            )
            .toList(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            showCustomerDialog(c, () {});
          },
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
  await showDialog<void>(
    context: c,
    builder: (ctx) => _PaymentDialogWidget(
      customer: x,
      onDone: done,
    ),
  );
}

class _PaymentDialogWidget extends HookWidget {
  final Map<String, Object?> customer;
  final VoidCallback onDone;

  const _PaymentDialogWidget({
    required this.customer,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final amount = useTextEditingController();
    final balance = peso(customer['current_credit_cents'] as int);

    Future<void> handleSave() async {
      if (amount.text.trim().isEmpty) {
        throw const StoreException('Amount is required.');
      }
      await sl<StoreService>().payment(
        customer['id'] as int,
        MoneyUtils.parseToCents(amount.text),
      );
    }

    return FormDialogShell(
      title: 'Payment from ${customer['name']}',
      saveLabel: 'Record',
      onSave: handleSave,
      builder: (context, isSubmitting) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            enabled: !isSubmitting,
            decoration: InputDecoration(
              labelText: 'Amount (balance $balance)',
            ),
          ),
        ],
      ),
    );
  }
}