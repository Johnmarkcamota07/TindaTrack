import 'package:sqflite/sqflite.dart';

import 'database/database_helper.dart';

/// Deterministic purchase recommendation engine.
/// Uses actual sales history, current stock, and owner-defined budget.
/// No AI — pure arithmetic with transparent, explainable logic.
class RecommendationEngine {
  RecommendationEngine(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  /// Fetches recommendation settings from the settings table.
  Future<RecommendationSettings> getSettings() async {
    final db = await _db;
    final rows = await db.query(
      'settings',
      where: 'key IN (?,?,?,?,?)',
      whereArgs: [
        'recommendation_period_days',
        'recommendation_lead_time_days',
        'recommendation_safety_stock_days',
        'recommendation_min_history_days',
        'purchase_budget_cents',
      ],
    );

    final map = {
      for (final r in rows) r['key'] as String: r['value'] as String,
    };

    return RecommendationSettings(
      periodDays: int.tryParse(map['recommendation_period_days'] ?? '') ?? 14,
      leadTimeDays:
          int.tryParse(map['recommendation_lead_time_days'] ?? '') ?? 7,
      safetyStockDays:
          int.tryParse(map['recommendation_safety_stock_days'] ?? '') ?? 3,
      minHistoryDays:
          int.tryParse(map['recommendation_min_history_days'] ?? '') ?? 3,
      budgetCents: int.tryParse(map['purchase_budget_cents'] ?? '') ?? 500000,
    );
  }

  /// Updates a recommendation setting.
  Future<void> updateSetting(String key, String value) async {
    final db = await _db;
    await db.update(
      'settings',
      {'value': value},
      where: 'key = ?',
      whereArgs: [key],
    );
  }

  /// Generates purchase recommendations for all active products.
  Future<List<PurchaseSuggestion>> generateRecommendations() async {
    final settings = await getSettings();
    final db = await _db;

    // Get all active products with inventory
    final products = await db.rawQuery('''
      SELECT p.id, p.name, p.unit_type, p.cost_price_cents, p.selling_price_cents,
             i.current_stock_quantity, i.reorder_level
      FROM products p
      JOIN inventory i ON i.product_id = p.id
      WHERE p.is_active = 1
    ''');

    if (products.isEmpty) return [];

    // Compute sales metrics for the period
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    final periodStart = todayStart.subtract(
      Duration(days: settings.periodDays - 1),
    );
    final periodEnd = todayStart.add(const Duration(days: 1));

    final salesMetrics = await db.rawQuery(
      '''
      SELECT si.product_id,
             SUM(si.quantity * COALESCE(si.conversion_factor, 1)) AS total_qty,
             COUNT(DISTINCT substr(s.created_at, 1, 10)) AS sales_days,
             AVG(si.quantity * COALESCE(si.conversion_factor, 1) * 1.0) AS avg_qty_per_sale
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      WHERE s.created_at >= ? AND s.created_at < ?
      GROUP BY si.product_id
    ''',
      [periodStart.toIso8601String(), periodEnd.toIso8601String()],
    );

    final returnMetrics = await db.rawQuery(
      '''
      SELECT sri.product_id, SUM(sri.base_quantity) AS returned_qty
      FROM sale_return_items sri
      JOIN sale_returns sr ON sr.id = sri.return_id
      WHERE sr.created_at >= ? AND sr.created_at < ?
      GROUP BY sri.product_id
    ''',
      [periodStart.toIso8601String(), periodEnd.toIso8601String()],
    );
    final returnedByProduct = {
      for (final row in returnMetrics)
        row['product_id'] as int: (row['returned_qty'] as num).toInt(),
    };

    final metricsByProduct = {
      for (final m in salesMetrics)
        m['product_id'] as int: {
          ...m,
          'net_qty':
              ((m['total_qty'] as num).toInt() -
                      (returnedByProduct[m['product_id'] as int] ?? 0))
                  .clamp(0, 1 << 30)
                  .toInt(),
        },
    };

    // Get latest purchase price for each product (from purchase price history or cost_price)
    final purchasePrices = await db.rawQuery('''
      SELECT product_id, purchase_price_cents
      FROM purchase_price_history
      WHERE id IN (
        SELECT MAX(id) FROM purchase_price_history GROUP BY product_id
      )
    ''');
    final latestPurchasePrice = {
      for (final p in purchasePrices)
        p['product_id'] as int: p['purchase_price_cents'] as int,
    };

    final suggestions = <PurchaseSuggestion>[];

    for (final p in products) {
      final productId = p['id'] as int;
      final currentStock = p['current_stock_quantity'] as int;
      final reorderLevel = p['reorder_level'] as int;

      final metrics = metricsByProduct[productId];
      final hasMetrics = metrics != null;
      final totalQty = hasMetrics ? (metrics['net_qty'] as int) : 0;
      final salesDays = hasMetrics ? (metrics['sales_days'] as num).toInt() : 0;

      // Average Daily Sales (ADS)
      final ads = salesDays > 0 ? totalQty / salesDays : 0.0;

      // Check if we have sufficient history
      final hasInsufficientHistory = salesDays < settings.minHistoryDays;

      // Estimated demand = ADS * (lead time + safety stock)
      final estimatedDemand =
          (ads * (settings.leadTimeDays + settings.safetyStockDays)).ceil();

      // Suggested quantity = max(0, estimated demand - current stock)
      final suggestedQty = estimatedDemand > currentStock
          ? estimatedDemand - currentStock
          : 0;

      // Use latest purchase price, fallback to cost_price, fallback to selling_price * 0.7
      int purchasePrice =
          latestPurchasePrice[productId] ?? p['cost_price_cents'] as int;
      if (purchasePrice <= 0) {
        purchasePrice = ((p['selling_price_cents'] as int) * 0.7).round();
      }

      final estimatedCost = suggestedQty * purchasePrice;

      // Basis explanation
      String basis;
      if (hasInsufficientHistory) {
        basis =
            'Insufficient sales history ($salesDays days < ${settings.minHistoryDays} required). Using conservative estimate.';
      } else {
        basis =
            '${settings.periodDays}-day ADS=${ads.toStringAsFixed(1)}, leadTime=${settings.leadTimeDays}d, safetyStock=${settings.safetyStockDays}d';
      }

      // Urgency score for ranking: lower stock relative to reorder level = higher urgency
      // Also factor in ADS (faster movers = higher priority)
      double urgencyScore = 0;
      // Reorder level is a fixed quantity threshold now
      urgencyScore =
          (reorderLevel - currentStock) / (reorderLevel > 0 ? reorderLevel : 1);
      urgencyScore += ads * 0.1; // Faster movers get slight boost

      suggestions.add(
        PurchaseSuggestion(
          productId: productId,
          productName: p['name'] as String,
          unitName: p['unit_type'] as String,
          currentStock: currentStock,
          warningLevel: reorderLevel,
          ads: ads,
          salesDays: salesDays,
          hasInsufficientHistory: hasInsufficientHistory,
          suggestedQty: suggestedQty,
          purchasePriceCents: purchasePrice,
          estimatedCostCents: estimatedCost,
          basis: basis,
          urgencyScore: urgencyScore,
        ),
      );
    }

    // Rank by urgency (highest first), then by ADS (highest first)
    suggestions.sort((a, b) {
      final urgencyCompare = b.urgencyScore.compareTo(a.urgencyScore);
      if (urgencyCompare != 0) return urgencyCompare;
      return b.ads.compareTo(a.ads);
    });

    // Apply budget constraint
    var remainingBudget = settings.budgetCents;
    for (final s in suggestions) {
      if (s.estimatedCostCents <= remainingBudget) {
        remainingBudget -= s.estimatedCostCents;
      } else {
        // Adjust quantity to fit remaining budget
        if (s.purchasePriceCents <= 0) {
          s.adjustedQty = 0;
          s.adjustedCostCents = 0;
          continue;
        }
        final maxQty = remainingBudget ~/ s.purchasePriceCents;
        if (maxQty > 0) {
          s.adjustedQty = maxQty;
          s.adjustedCostCents = maxQty * s.purchasePriceCents;
          remainingBudget -= s.adjustedCostCents!;
        } else {
          s.adjustedQty = 0;
          s.adjustedCostCents = 0;
        }
      }
    }

    return suggestions;
  }

  /// Gets sales history for a specific product (for drill-down).
  Future<List<DailySales>> getProductSalesHistory(
    int productId,
    int days,
  ) async {
    final db = await _db;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDate = today.subtract(Duration(days: days - 1));
    final endDate = today.add(const Duration(days: 1));

    final rows = await db.rawQuery(
      '''
      SELECT substr(s.created_at, 1, 10) AS sale_date,
             SUM(si.quantity) AS qty,
             SUM(si.subtotal_cents) AS revenue
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      WHERE si.product_id = ? AND s.created_at >= ? AND s.created_at < ?
      GROUP BY substr(s.created_at, 1, 10)
      ORDER BY sale_date
    ''',
      [productId, startDate.toIso8601String(), endDate.toIso8601String()],
    );

    return rows
        .map(
          (r) => DailySales(
            date: r['sale_date'] as String,
            quantity: (r['qty'] as num).toInt(),
            revenueCents: (r['revenue'] as num).toInt(),
          ),
        )
        .toList();
  }

  /// Gets slow-moving products (low/no sales in period).
  Future<List<SlowMover>> getSlowMovers(int days) async {
    final db = await _db;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDate = today.subtract(Duration(days: days - 1));
    final endDate = today.add(const Duration(days: 1));

    // Products with inventory but minimal sales
    final rows = await db.rawQuery(
      '''
      SELECT p.id, p.name, p.unit_type, i.current_stock_quantity,
             COALESCE(SUM(si.quantity * COALESCE(si.conversion_factor, 1)), 0) AS total_sold
      FROM products p
      JOIN inventory i ON i.product_id = p.id
      LEFT JOIN sale_items si ON si.product_id = p.id AND si.sale_id IN (
        SELECT id FROM sales WHERE created_at >= ? AND created_at < ?
      )
      LEFT JOIN sales s ON s.id = si.sale_id
      WHERE p.is_active = 1
      GROUP BY p.id, p.name, p.unit_type, i.current_stock_quantity
      HAVING total_sold <= 2
      ORDER BY total_sold ASC, i.current_stock_quantity DESC
    ''',
      [startDate.toIso8601String(), endDate.toIso8601String()],
    );

    return rows
        .map(
          (r) => SlowMover(
            productId: r['id'] as int,
            productName: r['name'] as String,
            unitName: r['unit_type'] as String,
            currentStock: r['current_stock_quantity'] as int,
            totalSold: (r['total_sold'] as num).toInt(),
          ),
        )
        .toList();
  }

  /// Gets best-selling products (highest ADS).
  Future<List<BestSeller>> getBestSellers(int days, {int limit = 10}) async {
    final db = await _db;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDate = today.subtract(Duration(days: days - 1));
    final endDate = today.add(const Duration(days: 1));

    final rows = await db.rawQuery(
      '''
      SELECT p.id, p.name, p.unit_type,
             SUM(si.quantity * COALESCE(si.conversion_factor, 1)) AS total_qty,
             COUNT(DISTINCT substr(s.created_at, 1, 10)) AS sales_days,
             AVG(si.quantity * COALESCE(si.conversion_factor, 1) * 1.0) AS avg_qty_per_sale
      FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      JOIN products p ON p.id = si.product_id
      WHERE s.created_at >= ? AND s.created_at < ? AND p.is_active = 1
      GROUP BY p.id, p.name, p.unit_type
      HAVING sales_days >= 1
      ORDER BY (SUM(si.quantity * COALESCE(si.conversion_factor, 1)) * 1.0 / sales_days) DESC
      LIMIT ?
    ''',
      [startDate.toIso8601String(), endDate.toIso8601String(), limit],
    );

    return rows
        .map(
          (r) => BestSeller(
            productId: r['id'] as int,
            productName: r['name'] as String,
            unitName: r['unit_type'] as String,
            totalSold: (r['total_qty'] as num).toInt(),
            salesDays: (r['sales_days'] as num).toInt(),
            ads:
                (r['total_qty'] as num).toDouble() /
                (r['sales_days'] as num).toDouble(),
          ),
        )
        .toList();
  }

  /// Gets inventory valuation (current stock × cost price).
  Future<InventoryValuation> getInventoryValuation() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT p.id, p.name, p.unit_type, p.cost_price_cents, p.selling_price_cents,
             i.current_stock_quantity
      FROM products p
      JOIN inventory i ON i.product_id = p.id
      WHERE p.is_active = 1 AND i.current_stock_quantity > 0
    ''');

    int totalCostValue = 0;
    int totalRetailValue = 0;
    final items = <ValuationItem>[];

    for (final r in rows) {
      final stock = r['current_stock_quantity'] as int;
      final cost = r['cost_price_cents'] as int;
      final retail = r['selling_price_cents'] as int;
      final costValue = stock * cost;
      final retailValue = stock * retail;
      totalCostValue += costValue;
      totalRetailValue += retailValue;
      items.add(
        ValuationItem(
          productId: r['id'] as int,
          productName: r['name'] as String,
          unitName: r['unit_type'] as String,
          quantity: stock,
          costPriceCents: cost,
          sellingPriceCents: retail,
          costValueCents: costValue,
          retailValueCents: retailValue,
        ),
      );
    }

    return InventoryValuation(
      totalCostValueCents: totalCostValue,
      totalRetailValueCents: totalRetailValue,
      itemCount: items.length,
      items: items,
    );
  }
}

/// Settings for the recommendation engine (persisted in settings table).
class RecommendationSettings {
  const RecommendationSettings({
    required this.periodDays,
    required this.leadTimeDays,
    required this.safetyStockDays,
    required this.minHistoryDays,
    required this.budgetCents,
  });

  final int periodDays; // 7, 14, or 30
  final int leadTimeDays; // Days to wait for delivery
  final int safetyStockDays; // Extra days of buffer
  final int minHistoryDays; // Minimum sales days for reliable ADS
  final int budgetCents; // Owner's purchasing budget
}

/// A single purchase recommendation.
class PurchaseSuggestion {
  PurchaseSuggestion({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.currentStock,
    required this.warningLevel,
    required this.ads,
    required this.salesDays,
    required this.hasInsufficientHistory,
    required this.suggestedQty,
    required this.purchasePriceCents,
    required this.estimatedCostCents,
    required this.basis,
    required this.urgencyScore,
    this.aiExplanation,
  });

  final int productId;
  final String productName;
  final String unitName;
  final int currentStock;
  final int warningLevel;
  final double ads;
  final int salesDays;
  final bool hasInsufficientHistory;
  final int suggestedQty;
  final int purchasePriceCents;
  final int estimatedCostCents;
  final String basis;
  final double urgencyScore;
  final String? aiExplanation;

  // Adjusted by budget constraint
  int? adjustedQty;
  int? adjustedCostCents;

  int get effectiveQty => adjustedQty ?? suggestedQty;
  int get effectiveCostCents => adjustedCostCents ?? estimatedCostCents;
  bool get wasAdjusted => adjustedQty != null && adjustedQty != suggestedQty;

  PurchaseSuggestion withAiExplanation(String explanation) {
    return PurchaseSuggestion(
        productId: productId,
        productName: productName,
        unitName: unitName,
        currentStock: currentStock,
        warningLevel: warningLevel,
        ads: ads,
        salesDays: salesDays,
        hasInsufficientHistory: hasInsufficientHistory,
        suggestedQty: suggestedQty,
        purchasePriceCents: purchasePriceCents,
        estimatedCostCents: estimatedCostCents,
        basis: basis,
        urgencyScore: urgencyScore,
        aiExplanation: explanation,
      )
      ..adjustedQty = adjustedQty
      ..adjustedCostCents = adjustedCostCents;
  }
}

/// Daily sales record for a product.
class DailySales {
  const DailySales({
    required this.date,
    required this.quantity,
    required this.revenueCents,
  });

  final String date; // YYYY-MM-DD
  final int quantity;
  final int revenueCents;
}

/// Slow-moving product.
class SlowMover {
  const SlowMover({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.currentStock,
    required this.totalSold,
  });

  final int productId;
  final String productName;
  final String unitName;
  final int currentStock;
  final int totalSold;
}

/// Best-selling product.
class BestSeller {
  const BestSeller({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.totalSold,
    required this.salesDays,
    required this.ads,
  });

  final int productId;
  final String productName;
  final String unitName;
  final int totalSold;
  final int salesDays;
  final double ads;
}

/// Inventory valuation snapshot.
class InventoryValuation {
  const InventoryValuation({
    required this.totalCostValueCents,
    required this.totalRetailValueCents,
    required this.itemCount,
    required this.items,
  });

  final int totalCostValueCents;
  final int totalRetailValueCents;
  final int itemCount;
  final List<ValuationItem> items;
}

/// Single item in inventory valuation.
class ValuationItem {
  const ValuationItem({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.quantity,
    required this.costPriceCents,
    required this.sellingPriceCents,
    required this.costValueCents,
    required this.retailValueCents,
  });

  final int productId;
  final String productName;
  final String unitName;
  final int quantity;
  final int costPriceCents;
  final int sellingPriceCents;
  final int costValueCents;
  final int retailValueCents;
}
