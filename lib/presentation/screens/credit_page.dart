import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/store_service.dart';
import '../../data/toast_helper.dart';
import '../widgets/store_ui_components.dart';
import 'store_dialogs.dart';
import 'store_helpers.dart';

class CreditPage extends StatefulWidget {
  final VoidCallback onChanged;
  const CreditPage({super.key, required this.onChanged});

  @override
  State<CreditPage> createState() => _CreditPageState();
}

class _CreditPageState extends State<CreditPage> {
  bool _showPaidArchive = false;
  String _customerSearch = '';

  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: Colors.transparent,
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search customers…',
                  prefixIcon: Icon(Icons.search),
                  filled: true,
                  isDense: true,
                ),
                onChanged: (value) => setState(() => _customerSearch = value),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Outstanding',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          icon: Icon(Icons.account_balance_wallet_outlined),
                        ),
                        ButtonSegment(
                          value: true,
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Paid archive',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          icon: Icon(Icons.archive_outlined),
                        ),
                      ],
                      selected: {_showPaidArchive},
                      onSelectionChanged: (selection) =>
                          setState(() => _showPaidArchive = selection.first),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Add customer',
                    onPressed: () => showCustomerDialog(c, widget.onChanged),
                    icon: const Icon(Icons.person_add_alt_1),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: sl<StoreService>().creditCustomers(
              paidArchive: _showPaidArchive,
            ),
            builder: (c, s) {
              if (s.hasError) {
                return Center(
                  child: Text('Could not load credits: ${s.error}'),
                );
              }
              if (!s.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final customers = s.data!
                  .where(
                    (customer) => (customer['name'] as String)
                        .toLowerCase()
                        .contains(_customerSearch.trim().toLowerCase()),
                  )
                  .toList();
              if (customers.isEmpty) {
                return EmptyState(
                  icon: _customerSearch.isNotEmpty
                      ? Icons.search_off
                      : _showPaidArchive
                      ? Icons.archive_outlined
                      : Icons.people_outline,
                  title: _customerSearch.isNotEmpty
                      ? 'No matching customers'
                      : _showPaidArchive
                      ? 'No paid records yet'
                      : 'No outstanding credit',
                  body: _customerSearch.isNotEmpty
                      ? 'Try a different name.'
                      : _showPaidArchive
                      ? 'Settled customer records are kept here.'
                      : 'Customers with an unpaid balance will appear here.',
                );
              }
              final outstandingTotal = customers.fold<int>(
                0,
                (total, customer) =>
                    total + (customer['current_credit_cents'] as num).toInt(),
              );
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: [
                  if (!_showPaidArchive) ...[
                    Card(
                      color: AppTheme.deepGreen,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          children: [
                            const CircleAvatar(
                              backgroundColor: AppTheme.mint,
                              child: Icon(
                                Icons.account_balance_wallet_outlined,
                                color: AppTheme.deepGreen,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'TOTAL OUTSTANDING',
                                    style: TextStyle(
                                      color: AppTheme.mintLight,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: .8,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    peso(outstandingTotal),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${customers.length} ${customers.length == 1 ? 'person' : 'people'}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  StoreListGroup(
                    children: customers.map((customer) {
                      final creditCents =
                          (customer['current_credit_cents'] as num).toInt();
                      final isAdvance = _showPaidArchive && creditCents < 0;
                      final balance = peso(creditCents.abs());
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: _showPaidArchive
                              ? AppTheme.mintLight
                              : AppTheme.warmTint,
                          foregroundColor: _showPaidArchive
                              ? AppTheme.deepGreen
                              : AppTheme.accentOrange,
                          child: Icon(
                            _showPaidArchive
                                ? Icons.person_outline
                                : Icons.person,
                          ),
                        ),
                        title: Text(
                          customer['name'] as String,
                          style: const TextStyle(
                            fontFamily: AppTheme.headingFont,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          _showPaidArchive
                              ? isAdvance
                                    ? 'Advance balance · tap to view history'
                                    : 'Paid · tap to view history'
                              : 'Tap to view credit history',
                        ),
                        onTap: () => showCustomerCreditHistory(c, customer),
                        onLongPress: () async {
                          final customerName = customer['name'] as String;
                          final confirmed = await confirmRecordDeletion(
                            c,
                            title: 'Delete customer?',
                            message:
                                '“$customerName” and their credit history will be removed from active records and saved to the archive. Any sales remain, but will no longer show a customer name.',
                          );
                          if (!confirmed || !c.mounted) return;
                          try {
                            await sl<StoreService>().archiveAndDeleteCustomer(
                              (customer['id'] as num).toInt(),
                            );
                            widget.onChanged();
                            if (c.mounted) {
                              AppToast.success('Customer moved to archive.');
                            }
                          } catch (error) {
                            if (c.mounted) {
                              AppToast.error('Could not delete customer', description: error.toString());
                            }
                          }
                        },
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 94),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  balance,
                                  style: TextStyle(
                                    color: _showPaidArchive
                                        ? isAdvance
                                              ? AppTheme.inStockGreen
                                              : AppTheme.ink
                                        : AppTheme.errorRed,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (!_showPaidArchive)
                              IconButton(
                                tooltip: 'Record payment',
                                onPressed: () => paymentDialog(
                                  c,
                                  customer,
                                  widget.onChanged,
                                ),
                                icon: const Icon(Icons.payments_outlined),
                              ),
                          ],
                        ),
                      );
                    }).toList(),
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
