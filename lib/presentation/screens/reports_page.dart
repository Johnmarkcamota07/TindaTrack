import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/recommendation_engine.dart'
    show BestSeller, InventoryValuation;
import '../../data/store_service.dart';
import '../../data/toast_helper.dart';
import '../widgets/store_ui_components.dart';
import 'store_analytics_section.dart';
import 'store_dialogs.dart';
import 'store_helpers.dart';

enum _TransactionSort { newest, year, month, day }

enum _TransactionMenuAction { newest, year, month, day, viewAll }

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  int _periodDays = 30;
  _TransactionSort _transactionSort = _TransactionSort.newest;
  DateTime? _transactionDate;
  late Future<List<Object?>> _reportFuture;

  DateTime _saleDate(Map<String, Object?> sale) =>
      DateTime.tryParse(sale['created_at'] as String? ?? '')?.toLocal() ??
      DateTime.fromMillisecondsSinceEpoch(0);

  List<Map<String, Object?>> _sortedSales(
    List<Map<String, Object?>> sales,
    _TransactionSort sort,
  ) {
    final selectedDate = _transactionDate;
    final result = sales.where((sale) {
      if (selectedDate == null) return true;
      final date = _saleDate(sale);
      return date.year == selectedDate.year &&
          date.month == selectedDate.month &&
          date.day == selectedDate.day;
    }).toList();
    result.sort((a, b) {
      final dateA = _saleDate(a);
      final dateB = _saleDate(b);
      switch (sort) {
        case _TransactionSort.year:
          final yearOrder = dateB.year.compareTo(dateA.year);
          return yearOrder != 0 ? yearOrder : dateB.compareTo(dateA);
        case _TransactionSort.month:
          final monthOrder = dateB.month.compareTo(dateA.month);
          if (monthOrder != 0) return monthOrder;
          final yearOrder = dateB.year.compareTo(dateA.year);
          return yearOrder != 0 ? yearOrder : dateB.compareTo(dateA);
        case _TransactionSort.day:
          final dayOrder = dateB.day.compareTo(dateA.day);
          return dayOrder != 0 ? dayOrder : dateB.compareTo(dateA);
        case _TransactionSort.newest:
          return dateB.compareTo(dateA);
      }
    });
    return result;
  }

  Future<void> _chooseTransactionDate(BuildContext context) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _transactionDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Find transactions by date',
    );
    if (!mounted || selected == null) return;
    setState(() => _transactionDate = selected);
  }

  String _sortLabel(_TransactionSort sort) => switch (sort) {
    _TransactionSort.newest => 'Newest',
    _TransactionSort.year => 'Year',
    _TransactionSort.month => 'Month',
    _TransactionSort.day => 'Day',
  };

  Widget _transactionSortMenu({VoidCallback? onViewAll}) =>
      PopupMenuButton<_TransactionMenuAction>(
        tooltip: 'Sort transactions',
        onSelected: (action) {
          if (action == _TransactionMenuAction.viewAll) {
            onViewAll?.call();
            return;
          }
          setState(() {
            _transactionSort = switch (action) {
              _TransactionMenuAction.newest => _TransactionSort.newest,
              _TransactionMenuAction.year => _TransactionSort.year,
              _TransactionMenuAction.month => _TransactionSort.month,
              _TransactionMenuAction.day => _TransactionSort.day,
              _TransactionMenuAction.viewAll => _transactionSort,
            };
          });
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: _TransactionMenuAction.newest,
            child: Text('Newest date first'),
          ),
          const PopupMenuItem(
            value: _TransactionMenuAction.year,
            child: Text('Sort by year'),
          ),
          const PopupMenuItem(
            value: _TransactionMenuAction.month,
            child: Text('Sort by month'),
          ),
          const PopupMenuItem(
            value: _TransactionMenuAction.day,
            child: Text('Sort by day'),
          ),
          if (onViewAll != null)
            const PopupMenuItem(
              value: _TransactionMenuAction.viewAll,
              child: Text('View all transactions'),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sort_rounded, size: 18),
              const SizedBox(width: 4),
              Text(_sortLabel(_transactionSort)),
            ],
          ),
        ),
      );

  Future<void> _showAllStockAlerts(
    BuildContext context,
    List<Map<String, Object?>> alerts,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppTheme.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .76,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppTheme.accentOrange,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'All stock alerts',
                      style: Theme.of(sheetContext).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    MoneyUtils.formatNumber(alerts.length),
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                itemCount: alerts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) =>
                    _stockAlertCard(context, alerts[index]),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _showAllTransactions(
    BuildContext context,
    List<Map<String, Object?>> sales,
  ) {
    final orderedSales = _sortedSales(sales, _transactionSort);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .76,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      color: AppTheme.deepGreen,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Recent transactions',
                        style: Theme.of(sheetContext).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      MoneyUtils.formatNumber(orderedSales.length),
                      style: Theme.of(sheetContext).textTheme.titleMedium
                          ?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: orderedSales.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final sale = orderedSales[index];
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: AppTheme.mintLight,
                        child: Icon(
                          Icons.receipt_long,
                          color: AppTheme.deepGreen,
                        ),
                      ),
                      title: Text(
                        sale['receipt_number'] as String,
                        style: const TextStyle(
                          fontFamily: AppTheme.headingFont,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(sale['payment_type'] as String),
                      trailing: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 104),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            peso(sale['total_amount_cents'] as int),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        showSaleReceipt(context, sale['id'] as int);
                      },
                      onLongPress: () async {
                        final confirmed = await confirmRecordDeletion(
                          sheetContext,
                          title: 'Delete transaction?',
                          message:
                              'Receipt ${sale['receipt_number']} and its related return records will be removed from active sales. A full snapshot will be saved to the archive and stock or credit balances will be corrected.',
                        );
                        if (!confirmed || !sheetContext.mounted) return;
                        try {
                          await sl<StoreService>().archiveAndDeleteSale(
                            sale['id'] as int,
                          );
                          if (sheetContext.mounted) Navigator.pop(sheetContext);
                          if (!mounted || !context.mounted) return;
                          setState(() => _reportFuture = _loadReport());
                          if (context.mounted) {
                            AppToast.success('Transaction moved to archive.');
                          }
                        } catch (error) {
                          if (sheetContext.mounted) {
                            AppToast.error('Could not delete transaction', description: error.toString());
                          }
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stockAlertCard(BuildContext context, Map<String, Object?> alert) {
    final out = alert['warning_type'] == 'out_of_stock';
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: out ? AppTheme.softRedTint : AppTheme.warmTint,
        foregroundColor: out ? AppTheme.errorRed : AppTheme.accentOrange,
        child: Icon(
          out ? Icons.remove_shopping_cart : Icons.warning_amber_rounded,
        ),
      ),
      title: Text(
        alert['product_name'] as String,
        style: const TextStyle(
          fontFamily: AppTheme.headingFont,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        '${MoneyUtils.formatNumber(alert['stock'] as int)} ${alert['unit_type']} in stock · reorder at ${MoneyUtils.formatNumber(alert['reorder_level'] as int)}',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: out ? AppTheme.softRedTint : AppTheme.warmTint,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          out ? 'Out' : 'Low',
          style: TextStyle(
            color: out ? AppTheme.errorRed : AppTheme.accentOrange,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _reportFuture = _loadReport();
    _loadSavedPeriod();
  }

  Future<void> _loadSavedPeriod() async {
    try {
      final settings = await sl<StoreService>().getRecommendationSettings();
      final period = int.tryParse(settings['recommendation_period_days'] ?? '');
      if (mounted &&
          period != null &&
          const [7, 14, 30].contains(period) &&
          period != _periodDays) {
        setState(() {
          _periodDays = period;
          _reportFuture = _loadReport(periodDays: period);
        });
      }
    } catch (_) {
      // Keep the supported default if saved settings cannot be loaded.
    }
  }

  Future<List<Object?>> _loadReport({int? periodDays}) async {
    final service = sl<StoreService>();
    return Future.wait([
      service.netSalesRevenueToday(),
      service.totalCredit(),
      service.estimatedGrossProfit(periodDays: periodDays ?? _periodDays),
      service.getBestSellers(days: periodDays ?? _periodDays, limit: 5),
      service.getInventoryValuation(),
      service.recentSales(),
      service.activeNotifications(),
    ]);
  }

  @override
  Widget build(BuildContext c) => FutureBuilder(
    future: _reportFuture,
    builder: (c, s) {
      if (s.hasError) {
        return Center(child: Text('Could not load reports: ${s.error}'));
      }
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final values = s.data!;
      final grossProfit = values[2] as int;
      final topSellers = values[3] as List<BestSeller>;
      final valuation = values[4] as InventoryValuation;
      final sales = values[5] as List<Map<String, Object?>>;
      final sortedSales = _sortedSales(sales, _transactionSort);
      final alerts = values[6] as List<Map<String, Object?>>;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Your store, in numbers',
            style: Theme.of(c).textTheme.headlineMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Sales and stock insights · selected period: $_periodDays days',
            style: Theme.of(c).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.softSurface,
              border: Border.all(color: AppTheme.border),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: MetricCard(
                        label: 'Net sales today',
                        value: peso(values[0] as int),
                        icon: Icons.payments_outlined,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: MetricCard(
                        label: 'Outstanding credits',
                        value: peso(values[1] as int),
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: MetricCard(
                        label: grossProfit < 0
                            ? 'Estimated gross loss · ${_periodDays}d'
                            : 'Estimated gross profit · ${_periodDays}d',
                        value: peso(grossProfit.abs()),
                        icon: grossProfit < 0
                            ? Icons.trending_down_rounded
                            : Icons.trending_up_rounded,
                        valueColor: grossProfit < 0
                            ? AppTheme.errorRed
                            : AppTheme.deepGreen,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: MetricCard(
                        label: 'Stock cost value',
                        value: peso(valuation.totalCostValueCents),
                        icon: Icons.inventory_2_outlined,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Estimated gross profit uses current product costs and recorded returns. Operating expenses and taxes are not included.',
              style: Theme.of(c).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 16),
          heading(
            'Sales and demand forecast',
            trailing: DropdownButton<int>(
              value: _periodDays,
              underline: const SizedBox.shrink(),
              items: const [7, 14, 30]
                  .map(
                    (days) => DropdownMenuItem(
                      value: days,
                      child: Text('$days days'),
                    ),
                  )
                  .toList(),
              onChanged: (days) async {
                if (days == null || days == _periodDays) return;
                await sl<StoreService>().updateRecommendationSetting(
                  'recommendation_period_days',
                  days.toString(),
                );
                if (!mounted) return;
                setState(() {
                  _periodDays = days;
                  _reportFuture = _loadReport(periodDays: days);
                });
              },
            ),
          ),
          const SizedBox(height: 8),
          StoreAnalyticsSection(
            key: ValueKey('analytics-$_periodDays'),
            periodDays: _periodDays,
          ),
          const SizedBox(height: 8),
          heading(
            'Stock alerts',
            trailing: alerts.length > 5
                ? TextButton.icon(
                    onPressed: () => _showAllStockAlerts(c, alerts),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(
                      'Go to all ${MoneyUtils.formatNumber(alerts.length)}',
                    ),
                  )
                : null,
          ),
          const SizedBox(height: 8),
          if (alerts.isEmpty)
            const Text('No active stock alerts.')
          else
            StoreListGroup(
              children: alerts
                  .take(5)
                  .map((alert) => _stockAlertCard(c, alert))
                  .toList(),
            ),
          const SizedBox(height: 12),
          heading('Best sellers'),
          const SizedBox(height: 8),
          if (topSellers.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.bar_chart_rounded),
                title: Text('No sales history yet'),
                subtitle: Text('Completed sales will appear in this report.'),
              ),
            )
          else
            StoreListGroup(
              children: topSellers.asMap().entries.map((entry) {
                final rank = entry.key + 1;
                final seller = entry.value;
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.mintLight,
                    foregroundColor: AppTheme.deepGreen,
                    child: Text(
                      '$rank',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  title: Text(
                    seller.productName,
                    style: const TextStyle(
                      fontFamily: AppTheme.headingFont,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '${MoneyUtils.formatNumber(seller.salesDays)} selling days · ${MoneyUtils.formatNumber(seller.ads, decimalDigits: 1)} per day',
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  trailing: Text(
                    '${MoneyUtils.formatNumber(seller.totalSold)} ${seller.unitName}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                );
              }).toList(),
            ),
          const SizedBox(height: 24),
          heading(
            'Recent transactions',
            trailing: _transactionSortMenu(
              onViewAll: sortedSales.length > 5
                  ? () => _showAllTransactions(c, sortedSales)
                  : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _chooseTransactionDate(c),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      _transactionDate == null
                          ? 'Choose day, month, and year'
                          : DateFormat('MMMM d, yyyy')
                                .format(_transactionDate!),
                    ),
                  ),
                ),
                if (_transactionDate != null)
                  IconButton(
                    tooltip: 'Clear date',
                    onPressed: () => setState(() => _transactionDate = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (sortedSales.isEmpty)
            Text(
              _transactionDate == null
                  ? 'Completed sales will appear here.'
                  : 'No transactions on this date.',
            )
          else
            StoreListGroup(
              children: sortedSales.take(5).map((sale) {
                return ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: AppTheme.mintLight,
                    child: Icon(Icons.receipt_long, color: AppTheme.deepGreen),
                  ),
                  title: Text(
                    sale['receipt_number'] as String,
                    style: const TextStyle(
                      fontFamily: AppTheme.headingFont,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(sale['payment_type'] as String),
                  trailing: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 104),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        peso(sale['total_amount_cents'] as int),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  onTap: () => showSaleReceipt(c, sale['id'] as int),
                  onLongPress: () async {
                    final confirmed = await confirmRecordDeletion(
                      c,
                      title: 'Delete transaction?',
                      message:
                          'Receipt ${sale['receipt_number']} and its related return records will be removed from active sales. A full snapshot will be saved to the archive and stock or credit balances will be corrected.',
                    );
                    if (!confirmed || !c.mounted) return;
                    try {
                      await sl<StoreService>().archiveAndDeleteSale(
                        sale['id'] as int,
                      );
                      if (!mounted || !c.mounted) return;
                      setState(() => _reportFuture = _loadReport());
                      if (c.mounted) {
                        AppToast.success('Transaction moved to archive.');
                      }
                    } catch (error) {
                      if (c.mounted) {
                        AppToast.error('Could not delete transaction', description: error.toString());
                      }
                    }
                  },
                );
              }).toList(),
            ),
        ],
      );
    },
  );
}
