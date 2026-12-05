import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/store_service.dart';
import '../../data/toast_helper.dart';
import 'product_widgets.dart';
import 'product_barcode_dialogs.dart';
import 'store_dialogs.dart';
import '../widgets/store_ui_components.dart';
import 'store_helpers.dart';

class PosPage extends StatefulWidget {
  final VoidCallback onChanged;
  final int refreshRevision;
  const PosPage({super.key, required this.onChanged, this.refreshRevision = 0});
  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> {
  final cart = <int, int>{};
  int? customer;
  String search = '';
  String _categoryFilter = 'All categories';
  String _productSort = 'name';
  late Future<List<Map<String, Object?>>> _productsFuture;

  @override
  void initState() {
    super.initState();
    _productsFuture = sl<StoreService>().products();
  }

  Future<void> _scanProductForCheckout() async {
    final code = await showProductBarcodeScanner(context);
    if (!mounted || code == null) return;
    try {
      final product = await sl<StoreService>().productByBarcode(code);
      if (!mounted) return;
      if (product == null) {
        AppToast.error('No active product matches this barcode.');
        return;
      }

      final productId = product['id'] as int;
      final stock = (product['stock'] as num).toInt();
      final quantityInCart = cart[productId] ?? 0;
      if (quantityInCart >= stock) {
        AppToast.error('${product['name']} has no more stock available.');
        return;
      }

      setState(() {
        cart[productId] = quantityInCart + 1;
        _productsFuture = sl<StoreService>().products();
      });
      AppToast.success('${product['name']} added to cart.');
    } catch (error) {
      if (mounted) toast(context, 'Could not add this product: $error');
    }
  }

  @override
  void didUpdateWidget(covariant PosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshRevision != widget.refreshRevision) {
      _productsFuture = sl<StoreService>().products();
    }
  }

  Future<void> _editProductQuantity(Map<String, Object?> product) async {
    final productId = product['id'] as int;
    if ((product['stock'] as int) <= 0) return;
    final selectedQuantity = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (_) => _PosQuantitySheet(
        product: product,
        initialQuantity: cart[productId] ?? 0,
      ),
    );
    if (!mounted || selectedQuantity == null) return;
    setState(() {
      if (selectedQuantity == 0) {
        cart.remove(productId);
      } else {
        cart[productId] = selectedQuantity;
      }
    });
  }

  Future<void> _reviewCart(List<Map<String, Object?>> products) async {
    final productById = {
      for (final product in products) product['id'] as int: product,
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final entries = cart.entries
              .where(
                (entry) =>
                    entry.value > 0 && productById.containsKey(entry.key),
              )
              .toList();
          final total = entries.fold<int>(0, (sum, entry) {
            final product = productById[entry.key]!;
            return sum + entry.value * (product['selling_price_cents'] as int);
          });
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.zero,
              child: SizedBox(
                height: MediaQuery.sizeOf(sheetContext).height * .70,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.max,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Review cart',
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${entries.fold<int>(0, (sum, item) => sum + item.value)} items',
                      ),
                      const SizedBox(height: 12),
                      if (entries.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 30),
                          child: Text('Your cart is empty.'),
                        )
                      else
                        Flexible(
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: entries.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              final product = productById[entry.key]!;
                              final lineTotal =
                                  entry.value *
                                  (product['selling_price_cents'] as int);
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: ProductAvatar(product),
                                title: Text(
                                  product['name'] as String,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.headingFont,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  '${entry.value} × ${peso(product['selling_price_cents'] as int)}',
                                  style: const TextStyle(
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 92,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          peso(lineTotal),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip:
                                          'Remove ${product['name']} from cart',
                                      onPressed: () {
                                        setState(() => cart.remove(entry.key));
                                        setSheetState(() {});
                                      },
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      const Divider(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Total',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            peso(total),
                            style: Theme.of(sheetContext).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: entries.isEmpty
                            ? null
                            : () {
                                Navigator.pop(sheetContext);
                                _checkout();
                              },
                        icon: const Icon(Icons.point_of_sale_rounded),
                        label: Text(
                          'Charge sale · ${peso(total)}',
                          style: const TextStyle(
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      OutlinedButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('Continue shopping'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _checkout() async {
    try {
      await sl<StoreService>().checkout(Map.from(cart), customerId: customer);
      if (!mounted) return;
      cart.clear();
      customer = null;
      widget.onChanged();
      setState(() {});
      if (mounted) AppToast.success('Sale recorded successfully.');
    } catch (e) {
      if (mounted) {
        AppToast.error(e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final bottomInset = MediaQuery.paddingOf(c).bottom;
    return Column(
      children: [
        pad(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'New sale',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: 'Search or scan product…',
                  suffixIcon: IconButton(
                    tooltip: 'Scan barcode to add to checkout',
                    onPressed: _scanProductForCheckout,
                    icon: const Icon(Icons.barcode_reader),
                  ),
                  filled: true,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onChanged: (v) => setState(() => search = v),
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, Object?>>>(
                future: _productsFuture,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) return const SizedBox.shrink();
                  final categories =
                      snapshot.data!
                          .map(
                            (product) =>
                                product['category'] as String? ?? 'General',
                          )
                          .toSet()
                          .toList()
                        ..sort(
                          (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                        );
                  final categorySelection = categories.contains(_categoryFilter)
                      ? _categoryFilter
                      : 'All categories';
                  return Row(
                    children: [
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: categorySelection,
                          underline: const SizedBox.shrink(),
                          items: [
                            const DropdownMenuItem(
                              value: 'All categories',
                              child: Text('All categories'),
                            ),
                            for (final category in categories)
                              DropdownMenuItem(
                                value: category,
                                child: Text(category),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _categoryFilter = value);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      DropdownButton<String>(
                        value: _productSort,
                        underline: const SizedBox.shrink(),
                        items: const [
                          DropdownMenuItem(value: 'name', child: Text('Name')),
                          DropdownMenuItem(
                            value: 'category',
                            child: Text('Category'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _productSort = value);
                          }
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _productsFuture,
            builder: (c, s) {
              if (s.hasError) {
                return Center(
                  child: Text('Could not load products: ${s.error}'),
                );
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final availableCategories = s.data!
                  .map((product) => product['category'] as String? ?? 'General')
                  .toSet();
              final categorySelection =
                  availableCategories.contains(_categoryFilter)
                  ? _categoryFilter
                  : 'All categories';
              final needle = search.trim().toLowerCase();
              final items = s.data!.where((p) {
                final matchesSearch =
                    needle.isEmpty ||
                    [p['name'], p['category'], p['barcode']]
                        .whereType<String>()
                        .any((v) => v.toLowerCase().contains(needle));
                final matchesCategory =
                    categorySelection == 'All categories' ||
                    p['category'] == categorySelection;
                return matchesSearch && matchesCategory;
              }).toList();
              items.sort((a, b) {
                if (_productSort == 'category') {
                  final categoryOrder = (a['category'] as String)
                      .toLowerCase()
                      .compareTo((b['category'] as String).toLowerCase());
                  if (categoryOrder != 0) return categoryOrder;
                }
                return (a['name'] as String).toLowerCase().compareTo(
                  (b['name'] as String).toLowerCase(),
                );
              });
              if (items.isEmpty) {
                return const Center(
                  child: Text('No products match your search.'),
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: MediaQuery.sizeOf(c).width < 360
                      ? 2
                      : MediaQuery.sizeOf(c).width < 600
                      ? 3
                      : 4,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  mainAxisExtent: MediaQuery.sizeOf(c).width < 360 ? 200 : 190,
                ),
                itemCount: items.length,
                itemBuilder: (c, i) {
                  final p = items[i];
                  final id = p['id'] as int;
                  final qty = cart[id] ?? 0;
                  final stock = p['stock'] as int;
                  final lowStock =
                      stock > 0 &&
                      stock <= (p['inventory_reorder_level'] as int);
                  final outOfStock = stock == 0;
                  return Semantics(
                    button: true,
                    enabled: !outOfStock,
                    label:
                        '${p['name']}, ${peso(p['selling_price_cents'] as int)}, $stock available',
                    onLongPressHint: 'Open product details and edit quantity',
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(15),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: outOfStock
                            ? null
                            : () => setState(
                                () => cart[id] = qty >= stock ? qty : qty + 1,
                              ),
                        onLongPress: outOfStock
                            ? null
                            : () => _editProductQuantity(p),
                        child: Ink(
                          decoration: BoxDecoration(
                            color: outOfStock
                                ? Colors.white
                                : lowStock
                                ? AppTheme.warmTintStrong
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: lowStock
                                  ? AppTheme.accentOrange
                                  : AppTheme.border,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 56,
                                  height: 52,
                                  child: PosProductImage(product: p),
                                ),
                                const SizedBox(height: 4),
                                Expanded(
                                  child: ClipRect(
                                    child: Center(
                                      child: Text(
                                        p['name'] as String,
                                        textAlign: TextAlign.center,
                                        maxLines: 3,
                                        overflow: TextOverflow.clip,
                                        style: const TextStyle(
                                          color: AppTheme.ink,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFamily: AppTheme.headingFont,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  outOfStock
                                      ? 'Out of stock'
                                      : peso(p['selling_price_cents'] as int),
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  style: TextStyle(
                                    color: outOfStock
                                        ? AppTheme.muted
                                        : AppTheme.deepGreen,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (qty > 0) ...[
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.mint,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '×$qty',
                                      style: const TextStyle(
                                        color: AppTheme.nearBlackGreen,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        // Pinned bottom bar: cart chip + checkout + utang shortcut
        Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppTheme.border)),
          ),
          padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset > 0 ? 8 : 12),
          child: FutureBuilder(
            future: _productsFuture,
            builder: (c, s) {
              final rows = s.data ?? [];
              final total = rows.fold<int>(
                0,
                (sum, p) =>
                    sum +
                    (cart[p['id']] ?? 0) * (p['selling_price_cents'] as int),
              );
              final itemCount = cart.values.fold<int>(0, (a, b) => a + b);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (itemCount > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.mintLight,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.shopping_cart_outlined,
                            size: 16,
                            color: AppTheme.nearBlackGreen,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
                            style: const TextStyle(
                              color: AppTheme.nearBlackGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _reviewCart(rows),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 12,
                                horizontal: 4,
                              ),
                              child: Text(
                                'Review cart · ${peso(total)}  ›',
                                style: const TextStyle(
                                  color: AppTheme.nearBlackGreen,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.deepGreen,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: total == 0 ? null : () => _reviewCart(rows),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                itemCount == 0
                                    ? 'Checkout · ${peso(total)}'
                                    : 'Review $itemCount items · ${peso(total)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Material(
                          color: AppTheme.mint,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: total == 0 ? null : () => _reviewCart(rows),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Text(
                                'Checkout',
                                style: TextStyle(
                                  color: total == 0
                                      ? AppTheme.nearBlackGreen.withValues(
                                          alpha: .5,
                                        )
                                      : AppTheme.nearBlackGreen,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      customer == null
                                          ? 'Cash sale'
                                          : 'Charge to credit (utang)',
                                      style: const TextStyle(
                                        color: AppTheme.ink,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      customer == null
                                          ? 'Payment on the spot'
                                          : 'Due dates tracked',
                                      style: const TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () => chooseCustomer(
                                  c,
                                  (id) => setState(() => customer = id),
                                ),
                                child: Text(
                                  customer == null ? 'Credit' : 'Change',
                                  style: const TextStyle(
                                    color: AppTheme.deepGreen,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              if (customer != null)
                                GestureDetector(
                                  onTap: () => setState(() => customer = null),
                                  child: const SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Center(
                                      child: Icon(Icons.close, size: 20),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PosQuantitySheet extends StatefulWidget {
  const _PosQuantitySheet({
    required this.product,
    required this.initialQuantity,
  });

  final Map<String, Object?> product;
  final int initialQuantity;

  @override
  State<_PosQuantitySheet> createState() => _PosQuantitySheetState();
}

class _PosQuantitySheetState extends State<_PosQuantitySheet> {
  late final TextEditingController _quantityController;
  late int _quantity;

  int get _stock => widget.product['stock'] as int;

  @override
  void initState() {
    super.initState();
    _quantity = widget.initialQuantity.clamp(0, _stock);
    _quantityController = TextEditingController(text: '$_quantity');
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  void _setQuantity(int value) {
    setState(() {
      _quantity = value.clamp(0, _stock);
      _quantityController.value = TextEditingValue(
        text: '$_quantity',
        selection: TextSelection.collapsed(offset: '$_quantity'.length),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unit = product['unit_type'] ?? 'piece';
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: PosProductImage(product: product),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product['name'] as String,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${product['category'] ?? 'Product'} · $unit',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              peso(product['selling_price_cents'] as int),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppTheme.deepGreen,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$_stock $unit available',
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Decrease quantity',
                  onPressed: _quantity == 0
                      ? null
                      : () => _setQuantity(_quantity - 1),
                  icon: const Icon(Icons.remove),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 104,
                  child: TextField(
                    controller: _quantityController,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Quantity',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (value) {
                      final parsed = int.tryParse(value) ?? 0;
                      setState(() => _quantity = parsed.clamp(0, _stock));
                    },
                    onSubmitted: (_) => _setQuantity(_quantity),
                  ),
                ),
                const SizedBox(width: 12),
                IconButton.filledTonal(
                  tooltip: 'Increase quantity',
                  onPressed: _quantity >= _stock
                      ? null
                      : () => _setQuantity(_quantity + 1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, _quantity),
              child: const Text('Add to cart'),
            ),
          ],
        ),
      ),
    );
  }
}
