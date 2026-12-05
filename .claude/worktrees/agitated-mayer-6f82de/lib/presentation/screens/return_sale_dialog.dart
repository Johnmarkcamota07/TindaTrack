import 'package:material_ui/material_ui.dart';
import '../../core/utils/money_utils.dart';
import '../../data/store_service.dart';
import '../../domain/entities/sale_return.dart';

class ReturnSaleDialog extends StatefulWidget {
  final StoreService storeService;
  final int saleId;

  const ReturnSaleDialog({
    super.key,
    required this.storeService,
    required this.saleId,
  });

  @override
  State<ReturnSaleDialog> createState() => _ReturnSaleDialogState();
}

class _ReturnSaleDialogState extends State<ReturnSaleDialog> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  Map<String, dynamic>? _sale;
  List<ReturnableSaleItem> _items = [];
  final Map<int, int> _selectedQuantities = {};
  final TextEditingController _reasonController = TextEditingController();
  String _selectedPresetReason = 'Damaged / Defective';

  static const _presetReasons = [
    'Damaged / Defective',
    'Wrong Item Purchased',
    'Expired Product',
    'Customer Changed Mind',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    _loadSale();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _loadSale() async {
    try {
      final data = await widget.storeService.getSaleDetailsForReturn(widget.saleId);
      if (!mounted) return;
      setState(() {
        _sale = data['sale'] as Map<String, dynamic>;
        _items = data['items'] as List<ReturnableSaleItem>;
        for (final item in _items) {
          _selectedQuantities[item.saleItemId] = 0;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  int get _computedRefundCentavos {
    int sum = 0;
    for (final item in _items) {
      final qty = _selectedQuantities[item.saleItemId] ?? 0;
      sum += qty * item.unitPriceCentavos;
    }
    return sum;
  }

  Future<void> _submitReturn() async {
    final reason = _selectedPresetReason == 'Other'
        ? _reasonController.text.trim()
        : (_reasonController.text.trim().isEmpty
            ? _selectedPresetReason
            : '$_selectedPresetReason - ${_reasonController.text.trim()}');

    if (_selectedPresetReason == 'Other' && reason.isEmpty) {
      setState(() => _error = 'Please enter a reason for the return.');
      return;
    }

    final inputs = _items
        .map((item) => ReturnItemInput(
              saleItemId: item.saleItemId,
              quantityToReturn: _selectedQuantities[item.saleItemId] ?? 0,
            ))
        .where((i) => i.quantityToReturn > 0)
        .toList();

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final record = await widget.storeService.processSaleReturn(
        saleId: widget.saleId,
        itemsToReturn: inputs,
        reason: reason,
      );
      if (!mounted) return;
      if (mounted) Navigator.of(context).pop(record);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final paymentType = (_sale?['payment_type'] as String? ?? 'cash').toUpperCase();

    return AlertDialog(
      title: Text('Return Items — Receipt #${widget.saleId} ($paymentType)'),
      content: SizedBox(
        width: double.maxFinite,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    ..._items.map((item) {
                      final maxQty = item.remainingReturnableQuantity;
                      final currentQty = _selectedQuantities[item.saleItemId] ?? 0;

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.productName),
                        subtitle: Text(
                          'Sold: ${item.originalQuantity} ${item.unitName} '
                          '• Returnable: $maxQty '
                          '• @ ${MoneyUtils.formatCents(item.unitPriceCentavos)}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: currentQty > 0
                                  ? () => setState(() =>
                                      _selectedQuantities[item.saleItemId] = currentQty - 1)
                                  : null,
                            ),
                            Text('$currentQty', style: const TextStyle(fontWeight: FontWeight.bold)),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: currentQty < maxQty
                                  ? () => setState(() =>
                                      _selectedQuantities[item.saleItemId] = currentQty + 1)
                                  : null,
                            ),
                          ],
                        ),
                      );
                    }),
                    const Divider(),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedPresetReason,
                      decoration: const InputDecoration(labelText: 'Return Reason'),
                      items: _presetReasons
                          .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedPresetReason = val);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _reasonController,
                      decoration: const InputDecoration(
                        labelText: 'Additional Notes (optional unless "Other")',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Total Refund / Reversal: ${MoneyUtils.formatCents(_computedRefundCentavos)}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: (_submitting || _computedRefundCentavos <= 0) ? null : _submitReturn,
          child: const Text('Confirm Return'),
        ),
      ],
    );
  }
}
