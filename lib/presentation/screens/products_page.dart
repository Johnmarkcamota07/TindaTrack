import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/store_service.dart';
import '../../data/toast_helper.dart';
import '../widgets/store_ui_components.dart';
import 'stock_dialogs.dart';
import 'product_barcode_dialogs.dart';
import 'store_dialogs.dart';
import 'product_widgets.dart';
import 'store_helpers.dart';

class ProductsPage extends StatefulWidget {
  final VoidCallback onChanged;
  final int refreshRevision;
  const ProductsPage({
    super.key,
    required this.onChanged,
    this.refreshRevision = 0,
  });
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  String query = '';
  bool stockAlertsOnly = false;
  String _categoryFilter = 'All categories';
  String _productSort = 'name';
  Timer? _searchDebounce;
  late Future<List<Map<String, Object?>>> _productsFuture;

  @override
  void initState() {
    super.initState();
    _productsFuture = sl<StoreService>().products();
  }

  @override
  void didUpdateWidget(covariant ProductsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshRevision != widget.refreshRevision) {
      _productsFuture = sl<StoreService>().products();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => query = value);
    });
  }

  Future<void> _scanProductToEdit() async {
    final code = await showProductBarcodeScanner(context);
    if (!mounted || code == null) return;
    try {
      final product = await sl<StoreService>().productByBarcode(code);
      if (!mounted) return;
      if (product == null) {
        AppToast.error('No active product matches this barcode.');
        return;
      }
      final action = await showScannedProductActions(context, product);
      if (!mounted || action == null) return;
      switch (action) {
        case 'edit':
          await showProductDialog(context, widget.onChanged, product: product);
          break;
        case 'stock':
          await quantityDialog(context, product, widget.onChanged);
          break;
        case 'units':
          await unitsDialog(context, product);
          break;
        case 'history':
          await movementsDialog(context, product);
          break;
      }
    } catch (error) {
      if (mounted) AppToast.error('Could not find this product', description: error.toString());
    }
  }

  Widget _productActions(
    BuildContext context,
    Map<String, Object?> product,
  ) => PopupMenuButton<String>(
    tooltip: 'Product actions',
    onSelected: (action) async {
      switch (action) {
        case 'stock':
          await quantityDialog(context, product, widget.onChanged);
          break;
        case 'units':
          await unitsDialog(context, product);
          break;
        case 'history':
          await movementsDialog(context, product);
          break;
        case 'barcode':
          try {
            await showProductBarcodeDialog(context, product);
          } catch (error) {
            if (context.mounted) {
              AppToast.error('Could not create product barcode', description: error.toString());
            }
          }
          break;
        case 'delete':
          final confirmed = await confirmRecordDeletion(
            context,
            title: 'Archive product?',
            message:
                '${product['name']} will be removed from active products and saved with its stock history. Past sales and returns will remain intact.',
          );
          if (!confirmed || !context.mounted) return;
          try {
            await sl<StoreService>().archiveProduct(product['id'] as int);
            widget.onChanged();
            if (context.mounted) AppToast.success('Product moved to archive.');
          } catch (error) {
            if (context.mounted) {
              AppToast.error('Could not archive product', description: error.toString());
            }
          }
          break;
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'barcode', child: Text('Show barcode')),
      PopupMenuItem(value: 'stock', child: Text('Update stock')),
      PopupMenuItem(value: 'units', child: Text('Manage units')),
      PopupMenuItem(value: 'history', child: Text('Stock history')),
      PopupMenuItem(value: 'delete', child: Text('Delete product')),
    ],
  );

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: Colors.transparent,
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => showProductDialog(c, widget.onChanged),
      icon: const Icon(Icons.add),
      label: const Text('Add product'),
    ),
    body: Column(
      children: [
        pad(
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search products or stock',
                  ),
                  onChanged: _search,
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Scan barcode to manage product',
                onPressed: _scanProductToEdit,
                icon: const Icon(Icons.barcode_reader),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All products'),
                selected: !stockAlertsOnly,
                onSelected: (_) => setState(() => stockAlertsOnly = false),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.warning_amber_rounded, size: 17),
                label: const Text('Stock alerts'),
                selected: stockAlertsOnly,
                showCheckmark: false,
                onSelected: (_) => setState(() => stockAlertsOnly = true),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _productsFuture,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text('Could not load products: ${snapshot.error}'),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final allProducts = snapshot.data!;
              final categories =
                  allProducts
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
              final normalizedQuery = query.trim().toLowerCase();
              final rows = allProducts.where((product) {
                final matchesQuery =
                    normalizedQuery.isEmpty ||
                    [
                      product['name'],
                      product['category'],
                      product['barcode'],
                    ].whereType<String>().any(
                      (value) => value.toLowerCase().contains(normalizedQuery),
                    );
                final stock = product['stock'] as int;
                final reorder = product['reorder_level'] as int;
                final matchesCategory =
                    categorySelection == 'All categories' ||
                    product['category'] == categorySelection;
                return matchesQuery &&
                    matchesCategory &&
                    (!stockAlertsOnly || stock <= reorder);
              }).toList();
              rows.sort((a, b) {
                if (_productSort == 'category') {
                  final order = (a['category'] as String)
                      .toLowerCase()
                      .compareTo((b['category'] as String).toLowerCase());
                  if (order != 0) return order;
                }
                return (a['name'] as String).toLowerCase().compareTo(
                  (b['name'] as String).toLowerCase(),
                );
              });
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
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
                            DropdownMenuItem(
                              value: 'name',
                              child: Text('Name'),
                            ),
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
                    ),
                  ),
                  Expanded(
                    child: rows.isEmpty
                        ? EmptyState(
                            icon: stockAlertsOnly
                                ? Icons.check_circle_outline
                                : Icons.inventory_2_outlined,
                            title: stockAlertsOnly
                                ? 'No stock alerts'
                                : 'No products found',
                            body: stockAlertsOnly
                                ? 'All products are above their reorder levels.'
                                : 'Add a product or try a different search.',
                          )
                        : Card(
                            clipBehavior: Clip.antiAlias,
                            child: ListView.separated(
                              padding: const EdgeInsets.only(bottom: 4),
                              itemCount: rows.length,
                              separatorBuilder: (_, _) => const Divider(
                                height: 1,
                                indent: 78,
                                endIndent: 12,
                              ),
                              itemBuilder: (context, index) {
                                final product = rows[index];
                                final stock = product['stock'] as int;
                                final reorder = product['reorder_level'] as int;
                                final isOut = stock == 0;
                                final isLow = stock <= reorder;
                                final status = isOut
                                    ? 'Out of stock'
                                    : isLow
                                    ? 'Low stock'
                                    : 'In stock';
                                final statusColor = isOut
                                    ? AppTheme.errorRed
                                    : isLow
                                    ? AppTheme.accentOrange
                                    : AppTheme.inStockGreen;
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  leading: ProductAvatar(product),
                                  title: Text(
                                    product['name'] as String,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.headingFont,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${product['category']} · ${peso(product['selling_price_cents'] as int)}',
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 2,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Icon(
                                              isOut
                                                  ? Icons
                                                        .remove_shopping_cart_outlined
                                                  : Icons.inventory_2_outlined,
                                              size: 14,
                                              color: statusColor,
                                            ),
                                            Text(
                                              '$stock ${product['unit_type']} · reorder at $reorder',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                            ),
                                            Text(
                                              status,
                                              style: TextStyle(
                                                color: statusColor,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: .2,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  onTap: () => showProductDialog(
                                    context,
                                    widget.onChanged,
                                    product: product,
                                  ),
                                  trailing: _productActions(context, product),
                                );
                              },
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
