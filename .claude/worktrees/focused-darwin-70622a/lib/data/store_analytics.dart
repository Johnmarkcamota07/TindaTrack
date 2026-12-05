import 'database/database_helper.dart';
import 'recommendation_engine.dart';

/// Database-backed trend and demand forecasts for the Reports screen.
///
/// The forecasts are deliberately arithmetic and repeatable. The local model
/// only explains this snapshot; it never supplies chart values.
class StoreAnalyticsService {
  StoreAnalyticsService(DatabaseHelper helper)
    : _helper = helper,
      _recommendations = RecommendationEngine(helper);

  final DatabaseHelper _helper;
  final RecommendationEngine _recommendations;

  Future<StoreAnalyticsSnapshot> load({required int periodDays}) async {
    if (![7, 14, 30].contains(periodDays)) {
      throw ArgumentError.value(periodDays, 'periodDays', 'Use 7, 14, or 30.');
    }

    final db = await _helper.database;
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    final historyStart = todayStart.subtract(Duration(days: periodDays - 1));
    final tomorrow = todayStart.add(const Duration(days: 1));
    final previousStart = historyStart.subtract(Duration(days: periodDays));
    final historyStartIso = historyStart.toIso8601String();
    final tomorrowIso = tomorrow.toIso8601String();
    final previousStartIso = previousStart.toIso8601String();

    final results = await Future.wait<List<Map<String, Object?>>>([
      db.rawQuery(
        '''
        SELECT substr(created_at, 1, 10) AS day,
               COALESCE(SUM(total_amount_cents), 0) AS amount
        FROM sales
        WHERE created_at >= ? AND created_at < ?
        GROUP BY substr(created_at, 1, 10)
      ''',
        [historyStartIso, tomorrowIso],
      ),
      db.rawQuery(
        '''
        SELECT substr(created_at, 1, 10) AS day,
               COALESCE(SUM(total_refund_centavos), 0) AS amount
        FROM sale_returns
        WHERE created_at >= ? AND created_at < ?
        GROUP BY substr(created_at, 1, 10)
      ''',
        [historyStartIso, tomorrowIso],
      ),
      db.rawQuery(
        '''
        SELECT si.product_id,
               COALESCE(SUM(si.quantity * COALESCE(si.conversion_factor, 1)), 0) AS units,
               COALESCE(SUM(si.subtotal_cents), 0) AS revenue,
               COUNT(DISTINCT substr(s.created_at, 1, 10)) AS sales_days
        FROM sale_items si
        JOIN sales s ON s.id = si.sale_id
        WHERE s.created_at >= ? AND s.created_at < ?
        GROUP BY si.product_id
      ''',
        [historyStartIso, tomorrowIso],
      ),
      db.rawQuery(
        '''
        SELECT sri.product_id,
               COALESCE(SUM(sri.base_quantity), 0) AS units,
               COALESCE(SUM(sri.subtotal_centavos), 0) AS refund
        FROM sale_return_items sri
        JOIN sale_returns sr ON sr.id = sri.return_id
        WHERE sr.created_at >= ? AND sr.created_at < ?
        GROUP BY sri.product_id
      ''',
        [historyStartIso, tomorrowIso],
      ),
      db.rawQuery('''
        SELECT p.id, p.name, p.unit_type,
               COALESCE(i.current_stock_quantity, 0) AS stock,
               COALESCE(i.reorder_level, p.reorder_level, 5) AS reorder_level
        FROM products p
        LEFT JOIN inventory i ON i.product_id = p.id
        WHERE p.is_active = 1
      '''),
      db.rawQuery(
        '''
        SELECT COALESCE(SUM(total_amount_cents), 0) AS amount,
               COUNT(*) AS sale_count
        FROM sales
        WHERE created_at >= ? AND created_at < ?
      ''',
        [previousStartIso, historyStartIso],
      ),
      db.rawQuery(
        '''
        SELECT COALESCE(SUM(total_refund_centavos), 0) AS amount
        FROM sale_returns
        WHERE created_at >= ? AND created_at < ?
      ''',
        [previousStartIso, historyStartIso],
      ),
      db.rawQuery(
        '''
        SELECT si.product_id,
               COALESCE(SUM(si.quantity * COALESCE(si.conversion_factor, 1)), 0) AS units
        FROM sale_items si
        JOIN sales s ON s.id = si.sale_id
        WHERE s.created_at >= ? AND s.created_at < ?
        GROUP BY si.product_id
      ''',
        [previousStartIso, historyStartIso],
      ),
      db.rawQuery(
        '''
        SELECT sri.product_id,
               COALESCE(SUM(sri.base_quantity), 0) AS units,
               COALESCE(SUM(sri.subtotal_centavos), 0) AS refund
        FROM sale_return_items sri
        JOIN sale_returns sr ON sr.id = sri.return_id
        WHERE sr.created_at >= ? AND sr.created_at < ?
        GROUP BY sri.product_id
      ''',
        [previousStartIso, historyStartIso],
      ),
    ]);

    final settings = await _recommendations.getSettings();
    final purchaseSuggestions = await _recommendations
        .generateRecommendations();
    final recommendationByProduct = {
      for (final suggestion in purchaseSuggestions)
        suggestion.productId: suggestion,
    };

    final salesByDay = _amountsByDay(results[0]);
    final returnsByDay = _amountsByDay(results[1]);
    final actualSales = <SalesForecastPoint>[];
    var actualTotal = 0;
    for (var index = 0; index < periodDays; index++) {
      final day = historyStart.add(Duration(days: index));
      final key = _dayKey(day);
      final netAmount = (salesByDay[key] ?? 0) - (returnsByDay[key] ?? 0);
      actualTotal += netAmount;
      actualSales.add(SalesForecastPoint(day: day, amountCents: netAmount));
    }

    final hasPreviousPeriod =
        ((results[5].single['sale_count'] as num?)?.toInt() ?? 0) > 0;
    final previousRevenue =
        ((results[5].single['amount'] as num?)?.toInt() ?? 0) -
        ((results[6].single['amount'] as num?)?.toInt() ?? 0);
    // A simple weighted moving forecast: recent equal-length history has a
    // stronger weight, while the preceding window smooths short spikes.
    final projectedRevenue = !hasPreviousPeriod
        ? actualTotal
        : (actualTotal * .6 + previousRevenue * .4).round();
    final dailyBase = projectedRevenue ~/ periodDays;
    final dailyRemainder = projectedRevenue - dailyBase * periodDays;
    final forecastSales = List<SalesForecastPoint>.generate(
      periodDays,
      (index) => SalesForecastPoint(
        day: tomorrow.add(Duration(days: index)),
        amountCents:
            dailyBase +
            (index < dailyRemainder.abs() ? dailyRemainder.sign.toInt() : 0),
      ),
    );

    final salesByProduct = {
      for (final row in results[2]) row['product_id'] as int: row,
    };
    final returnsByProduct = {
      for (final row in results[3]) row['product_id'] as int: row,
    };
    final previousSalesByProduct = {
      for (final row in results[7]) row['product_id'] as int: row,
    };
    final previousReturnsByProduct = {
      for (final row in results[8]) row['product_id'] as int: row,
    };
    final products =
        results[4]
            .map((row) {
              final id = row['id'] as int;
              final sales = salesByProduct[id];
              final returned = returnsByProduct[id];
              final grossUnits = (sales?['units'] as num?)?.toInt() ?? 0;
              final returnedUnits = (returned?['units'] as num?)?.toInt() ?? 0;
              final returnedRevenue =
                  (returned?['refund'] as num?)?.toInt() ?? 0;
              final revenueCents =
                  (((sales?['revenue'] as num?)?.toInt() ?? 0) -
                          returnedRevenue)
                      .clamp(0, 1 << 30)
                      .toInt();
              final actualUnits = (grossUnits - returnedUnits)
                  .clamp(0, 1 << 30)
                  .toInt();
              final previousSales = previousSalesByProduct[id];
              final previousReturns = previousReturnsByProduct[id];
              final previousUnits =
                  ((previousSales?['units'] as num?)?.toInt() ?? 0) -
                  ((previousReturns?['units'] as num?)?.toInt() ?? 0);
              final projectedUnits = !hasPreviousPeriod
                  ? actualUnits
                  : (actualUnits * .6 + previousUnits.clamp(0, 1 << 30) * .4)
                        .round();
              final suggestion = recommendationByProduct[id];
              final salesDays = (sales?['sales_days'] as num?)?.toInt() ?? 0;
              return ProductDemandForecast(
                productId: id,
                productName: row['name'] as String,
                unitName: row['unit_type'] as String,
                actualUnits: actualUnits,
                revenueCents: revenueCents,
                projectedUnits: projectedUnits,
                currentStock: row['stock'] as int,
                reorderLevel: row['reorder_level'] as int,
                suggestedOrderUnits: suggestion?.effectiveQty ?? 0,
                salesDays: salesDays,
                hasLimitedHistory: salesDays < settings.minHistoryDays,
              );
            })
            .where(
              (item) =>
                  item.actualUnits > 0 ||
                  item.suggestedOrderUnits > 0 ||
                  item.revenueCents > 0,
            )
            .toList()
          ..sort((a, b) {
            final forecastOrder = b.projectedUnits.compareTo(a.projectedUnits);
            if (forecastOrder != 0) return forecastOrder;
            return b.suggestedOrderUnits.compareTo(a.suggestedOrderUnits);
          });

    return StoreAnalyticsSnapshot(
      periodDays: periodDays,
      actualSales: actualSales,
      forecastSales: forecastSales,
      products: products,
      actualRevenueCents: actualTotal,
      forecastRevenueCents: projectedRevenue,
      minimumHistoryDays: settings.minHistoryDays,
    );
  }

  Map<String, int> _amountsByDay(List<Map<String, Object?>> rows) => {
    for (final row in rows)
      row['day'] as String: (row['amount'] as num).toInt(),
  };

  String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class StoreAnalyticsSnapshot {
  const StoreAnalyticsSnapshot({
    required this.periodDays,
    required this.actualSales,
    required this.forecastSales,
    required this.products,
    required this.actualRevenueCents,
    required this.forecastRevenueCents,
    required this.minimumHistoryDays,
  });

  final int periodDays;
  final List<SalesForecastPoint> actualSales;
  final List<SalesForecastPoint> forecastSales;
  final List<ProductDemandForecast> products;
  final int actualRevenueCents;
  final int forecastRevenueCents;
  final int minimumHistoryDays;

  bool get hasLimitedHistory =>
      products.isNotEmpty &&
      products.every((product) => product.hasLimitedHistory);
}

class SalesForecastPoint {
  const SalesForecastPoint({required this.day, required this.amountCents});

  final DateTime day;
  final int amountCents;
}

class ProductDemandForecast {
  const ProductDemandForecast({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.actualUnits,
    required this.revenueCents,
    required this.projectedUnits,
    required this.currentStock,
    required this.reorderLevel,
    required this.suggestedOrderUnits,
    required this.salesDays,
    required this.hasLimitedHistory,
  });

  final int productId;
  final String productName;
  final String unitName;
  final int actualUnits;
  final int revenueCents;
  final int projectedUnits;
  final int currentStock;
  final int reorderLevel;
  final int suggestedOrderUnits;
  final int salesDays;
  final bool hasLimitedHistory;
}
