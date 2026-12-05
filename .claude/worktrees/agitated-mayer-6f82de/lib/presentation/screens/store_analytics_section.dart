import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/ai_interpreter.dart';
import '../../data/recommendation_engine.dart' show PurchaseSuggestion;
import '../../data/store_analytics.dart';
import '../../data/store_service.dart';

/// Forecast cards and accessible data tables shown in the Reports tab.
class StoreAnalyticsSection extends StatefulWidget {
  const StoreAnalyticsSection({super.key, required this.periodDays});

  final int periodDays;

  @override
  State<StoreAnalyticsSection> createState() => _StoreAnalyticsSectionState();
}

class _StoreAnalyticsSectionState extends State<StoreAnalyticsSection> {
  late Future<StoreAnalyticsSnapshot> _snapshot;

  @override
  void initState() {
    super.initState();
    _snapshot = _load();
  }

  @override
  void didUpdateWidget(covariant StoreAnalyticsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.periodDays != widget.periodDays) _snapshot = _load();
  }

  Future<StoreAnalyticsSnapshot> _load() =>
      sl<StoreAnalyticsService>().load(periodDays: widget.periodDays);

  @override
  Widget build(BuildContext context) => FutureBuilder<StoreAnalyticsSnapshot>(
    future: _snapshot,
    builder: (context, result) {
      if (result.hasError) {
        return _AnalyticsPanel(
          title: 'Sales and demand forecast',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Could not calculate the forecast from store data.'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(() => _snapshot = _load()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ),
            ],
          ),
        );
      }
      final snapshot = result.data;
      if (snapshot == null) {
        return const _AnalyticsPanel(
          title: 'Sales and demand forecast',
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AnalyticsPanel(
            title: 'Sales trend and forecast',
            subtitle:
                'Actual ${snapshot.periodDays} days · forecast next ${snapshot.periodDays} days',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    _LegendValue(
                      color: AppTheme.deepGreen,
                      label: 'Net sales',
                      value: MoneyUtils.formatCents(
                        snapshot.actualRevenueCents,
                      ),
                    ),
                    _LegendValue(
                      color: AppTheme.mint,
                      label: 'Projected',
                      value: MoneyUtils.formatCents(
                        snapshot.forecastRevenueCents,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _SalesTrendChart(snapshot: snapshot),
                const SizedBox(height: 8),
                Text(
                  'Forecast blends this window with the previous equal-length window (60% recent, 40% prior). With no earlier sales history, it uses the current pace. Returns are subtracted on their recorded dates.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          _AnalyticsPanel(
            title: 'Product demand and revenue',
            subtitle: 'Unit demand forecast and net sales revenue distribution for the selected period.',
            child: snapshot.products.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'There is not enough product sales data to show a demand chart yet.',
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _DemandLegend(),
                      const SizedBox(height: 10),
                      _ProductDemandBarChart(
                        products: snapshot.products.take(6).toList(),
                      ),
                      const SizedBox(height: 10),
                      _ProductRevenuePieChart(
                        products: snapshot.products,
                        periodDays: snapshot.periodDays,
                      ),
                    ],
                  ),
          ),
          _AISuggestedShoppingList(periodDays: snapshot.periodDays),
          _ForecastInsight(snapshot: snapshot),
        ],
      );
    },
  );
}

class _AnalyticsPanel extends StatelessWidget {
  const _AnalyticsPanel({
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontFamily: AppTheme.headingFont,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

class _LegendValue extends StatelessWidget {
  const _LegendValue({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 8),
      Text('$label: ', style: Theme.of(context).textTheme.bodySmall),
      Text(
        value,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontFamily: AppTheme.headingFont,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class _SalesTrendChart extends StatelessWidget {
  const _SalesTrendChart({required this.snapshot});

  final StoreAnalyticsSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final actualSpots = [
      for (var index = 0; index < snapshot.actualSales.length; index++)
        FlSpot(
          index.toDouble(),
          snapshot.actualSales[index].amountCents.toDouble(),
        ),
    ];
    final forecastSpots = <FlSpot>[];
    if (snapshot.forecastSales.isNotEmpty) {
      if (actualSpots.isNotEmpty) {
        forecastSpots.add(actualSpots.last);
      }
      for (var index = 0; index < snapshot.forecastSales.length; index++) {
        final x = actualSpots.isEmpty
            ? index.toDouble()
            : (actualSpots.length + index).toDouble();
        forecastSpots.add(
          FlSpot(x, snapshot.forecastSales[index].amountCents.toDouble()),
        );
      }
    }

    final values = [
      ...actualSpots.map((spot) => spot.y),
      ...forecastSpots.map((spot) => spot.y),
    ];
    if (values.isEmpty) {
      return const SizedBox(
        height: 160,
        child: Center(child: Text('No sales trend data yet.')),
      );
    }
    final minY = math.min(0.0, values.reduce(math.min));
    final measuredMax = values.reduce(math.max);
    final maxY = measuredMax <= minY ? minY + 1 : measuredMax;
    final maxX = math.max(
      1.0,
      (actualSpots.length + snapshot.forecastSales.length - 1).toDouble(),
    );
    final chartLines = <LineChartBarData>[
      if (actualSpots.isNotEmpty)
        LineChartBarData(
          spots: actualSpots,
          isCurved: true,
          preventCurveOverShooting: true,
          barWidth: 3,
          isStrokeCapRound: true,
          color: AppTheme.deepGreen,
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppTheme.mint.withAlpha(80), AppTheme.mint.withAlpha(0)],
            ),
          ),
          dotData: FlDotData(
            show: true,
            checkToShowDot: (spot, _) => spot.x == actualSpots.last.x,
            getDotPainter: (_, _, _, _) => FlDotCirclePainter(
              radius: 4.5,
              color: AppTheme.deepGreen,
              strokeWidth: 2,
              strokeColor: Colors.white,
            ),
          ),
        ),
      if (forecastSpots.isNotEmpty)
        LineChartBarData(
          spots: forecastSpots,
          isCurved: true,
          preventCurveOverShooting: true,
          barWidth: 3,
          isStrokeCapRound: true,
          dashArray: const [7, 5],
          gradient: LinearGradient(
            colors: [
              AppTheme.mint,
              Color.lerp(AppTheme.mint, Colors.white, .35)!,
            ],
          ),
          dotData: FlDotData(
            show: true,
            checkToShowDot: (spot, _) => spot.x == forecastSpots.last.x,
            getDotPainter: (_, _, _, _) => FlDotCirclePainter(
              radius: 4.5,
              color: AppTheme.mint,
              strokeWidth: 2,
              strokeColor: Colors.white,
            ),
          ),
        ),
    ];
    final actualLabel = snapshot.actualSales
        .map((point) => MoneyUtils.formatCents(point.amountCents))
        .join(', ');
    final forecastLabel = snapshot.forecastSales
        .map((point) => MoneyUtils.formatCents(point.amountCents))
        .join(', ');
    final semanticLabel =
        'Daily net sales for ${snapshot.periodDays} days, followed by a '
        '${snapshot.periodDays} day forecast. Actual sales: $actualLabel. '
        'Forecast: $forecastLabel';

    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              height: 142,
              width: double.infinity,
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: maxX,
                  minY: minY,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: (maxY - minY) / 3,
                    getDrawingHorizontalLine: (_) =>
                        FlLine(color: AppTheme.chartGrid, strokeWidth: 1),
                  ),
                  titlesData: const FlTitlesData(show: false),
                  borderData: FlBorderData(show: false),
                  lineTouchData: const LineTouchData(enabled: false),
                  lineBarsData: chartLines,
                ),
                duration: const Duration(milliseconds: 550),
                curve: Curves.easeOutCubic,
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4, left: 8, right: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [Text('Start'), Text('Today'), Text('Forecast')],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DemandLegend extends StatelessWidget {
  const _DemandLegend();

  @override
  Widget build(BuildContext context) => const Wrap(
    spacing: 16,
    children: [
      _LegendValue(color: AppTheme.deepGreen, label: 'Sold', value: ''),
      _LegendValue(color: AppTheme.mint, label: 'Forecast', value: ''),
    ],
  );
}

class _ProductDemandBarChart extends StatelessWidget {
  const _ProductDemandBarChart({required this.products});

  final List<ProductDemandForecast> products;

  @override
  Widget build(BuildContext context) {
    final maxUnits = products.fold<int>(
      0,
      (maximum, product) => math.max(
        maximum,
        math.max(product.actualUnits, product.projectedUnits),
      ),
    );
    final maxY = maxUnits == 0 ? 4.0 : (maxUnits * 1.2).ceilToDouble();
    final interval = math.max(1.0, (maxY / 4).ceilToDouble());
    final label = products
        .map(
          (product) =>
              '${product.productName}: ${MoneyUtils.formatNumber(product.actualUnits)} sold, ${MoneyUtils.formatNumber(product.projectedUnits)} forecast ${product.unitName}',
        )
        .join('. ');

    return Semantics(
      label: 'Product demand bar chart. $label',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 276,
          child: BarChart(
            BarChartData(
              minY: 0,
              maxY: maxY,
              alignment: BarChartAlignment.spaceAround,
              groupsSpace: 10,
              barTouchData: const BarTouchData(enabled: false),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: interval,
                getDrawingHorizontalLine: (_) =>
                    FlLine(color: AppTheme.chartGrid, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 38,
                    interval: interval,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      space: 6,
                      child: Text(
                        MoneyUtils.formatNumber(value.round()),
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: AppTheme.muted, fontSize: 10),
                      ),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 48,
                    getTitlesWidget: (value, meta) {
                      final index = value.toInt();
                      if (index < 0 || index >= products.length) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        space: 7,
                        child: SizedBox(
                          width: 54,
                          child: Text(
                            _shortProductName(products[index].productName),
                            maxLines: 2,
                            overflow: TextOverflow.clip,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppTheme.muted,
                                  fontSize: 9,
                                  height: 1.1,
                                ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barGroups: [
                for (var index = 0; index < products.length; index++)
                  BarChartGroupData(
                    x: index,
                    barsSpace: 4,
                    barRods: [
                      _demandRod(
                        products[index].actualUnits,
                        AppTheme.deepGreen,
                      ),
                      _demandRod(products[index].projectedUnits, AppTheme.mint),
                    ],
                  ),
              ],
            ),
            duration: const Duration(milliseconds: 550),
            curve: Curves.easeOutCubic,
          ),
        ),
      ),
    );
  }

  static BarChartRodData _demandRod(int units, Color color) => BarChartRodData(
    toY: units.toDouble(),
    width: 13,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
    gradient: LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: [color, Color.lerp(color, Colors.white, 0.35)!],
    ),
  );

  static String _shortProductName(String name) {
    final words = name.trim().split(RegExp(r'\s+'));
    return words.length <= 2 ? name : '${words[0]} ${words[1]}';
  }
}

class _RevenueSlice {
  const _RevenueSlice({
    required this.name,
    required this.revenueCents,
    required this.color,
  });

  final String name;
  final int revenueCents;
  final Color color;
}

class _ProductRevenuePieChart extends StatelessWidget {
  const _ProductRevenuePieChart({
    required this.products,
    required this.periodDays,
  });

  final List<ProductDemandForecast> products;
  final int periodDays;

  static const _colors = [
    AppTheme.deepGreen,
    AppTheme.mint,
    Color(0xFF3F8F83),
    Color(0xFFE5A34D),
    Color(0xFF6281A8),
    Color(0xFFB56F75),
  ];

  @override
  Widget build(BuildContext context) {
    final ranked = products.where((item) => item.revenueCents > 0).toList()
      ..sort((a, b) => b.revenueCents.compareTo(a.revenueCents));
    if (ranked.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('There is no positive product revenue to chart yet.'),
      );
    }

    final topProducts = ranked.take(5).toList();
    final otherRevenue = ranked
        .skip(topProducts.length)
        .fold<int>(0, (sum, item) => sum + item.revenueCents);
    final slices = <_RevenueSlice>[
      for (var index = 0; index < topProducts.length; index++)
        _RevenueSlice(
          name: topProducts[index].productName,
          revenueCents: topProducts[index].revenueCents,
          color: _colors[index],
        ),
      if (otherRevenue > 0)
        _RevenueSlice(
          name: 'Other products',
          revenueCents: otherRevenue,
          color: _colors.last,
        ),
    ];
    final totalRevenue = slices.fold<int>(
      0,
      (sum, slice) => sum + slice.revenueCents,
    );
    final screenWidth = MediaQuery.sizeOf(context).width;
    final chartSize = screenWidth < 360 ? 176.0 : 200.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Net product revenue over the last $periodDays days',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Text(
          "Net revenue shown: ${MoneyUtils.formatCents(totalRevenue)}",
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Center(
          child: ExcludeSemantics(
            child: SizedBox.square(
              dimension: chartSize,
              child: PieChart(
                PieChartData(
                  startDegreeOffset: -90,
                  sectionsSpace: 3,
                  centerSpaceRadius: 0,
                  sections: [
                    for (final slice in slices)
                      PieChartSectionData(
                        value: slice.revenueCents.toDouble(),
                        color: slice.color,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(slice.color, Colors.white, .18)!,
                            slice.color,
                          ],
                        ),
                        radius: chartSize * .44,
                        showTitle: false,
                        borderSide: const BorderSide(
                          color: Colors.white,
                          width: 1.5,
                        ),
                      ),
                  ],
                ),
                duration: const Duration(milliseconds: 550),
                curve: Curves.easeOutCubic,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final slice in slices)
          _RevenueSliceRow(slice: slice, totalRevenueCents: totalRevenue),
        const SizedBox(height: 6),
        Text(
          'Recorded refunds are subtracted. Smaller products are grouped as Other products.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _RevenueSliceRow extends StatelessWidget {
  const _RevenueSliceRow({
    required this.slice,
    required this.totalRevenueCents,
  });

  final _RevenueSlice slice;
  final int totalRevenueCents;

  @override
  Widget build(BuildContext context) {
    final share = slice.revenueCents / totalRevenueCents * 100;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: slice.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              slice.name,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                MoneyUtils.formatCents(slice.revenueCents),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamily: AppTheme.headingFont,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${share.toStringAsFixed(1)}% of sales',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShoppingListResult {
  const _ShoppingListResult({
    required this.items,
    required this.aiEnabled,
    required this.aiGenerated,
  });

  final List<PurchaseSuggestion> items;
  final bool aiEnabled;
  final bool aiGenerated;
}

class _AISuggestedShoppingList extends StatefulWidget {
  const _AISuggestedShoppingList({required this.periodDays});

  final int periodDays;

  @override
  State<_AISuggestedShoppingList> createState() =>
      _AISuggestedShoppingListState();
}

class _AISuggestedShoppingListState extends State<_AISuggestedShoppingList> {
  late Future<_ShoppingListResult> _list;

  @override
  void initState() {
    super.initState();
    _list = _load();
  }

  @override
  void didUpdateWidget(covariant _AISuggestedShoppingList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.periodDays != widget.periodDays) _list = _load();
  }

  Future<_ShoppingListResult> _load() async {
    final service = sl<StoreService>();
    final settings = await service.getRecommendationSettings();
    final budget =
        int.tryParse(settings['purchase_budget_cents'] ?? '') ?? 500000;
    final period =
        int.tryParse(settings['recommendation_period_days'] ?? '') ??
        widget.periodDays;
    final candidates = await service.getDeterministicPurchaseRecommendations();
    final enabled = await service.isAIEnabled;
    final items = candidates
        .where((item) => item.effectiveQty > 0)
        .take(8)
        .toList();
    if (items.isEmpty || !enabled) {
      return _ShoppingListResult(
        items: items,
        aiEnabled: enabled,
        aiGenerated: false,
      );
    }
    final assistant = sl<AIInterpreter>()..initialize(enabled: true);
    final ranked = await assistant.generateShoppingList(
      items,
      budgetCents: budget,
      periodDays: period,
    );
    return _ShoppingListResult(
      items: ranked,
      aiEnabled: enabled,
      aiGenerated: ranked.any((item) => item.aiExplanation != null),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_ShoppingListResult>(
    future: _list,
    builder: (context, result) {
      if (result.hasError) {
        return const _AnalyticsPanel(
          title: 'AI suggested shopping list',
          child: Text(
            'Could not prepare shopping suggestions from store data.',
          ),
        );
      }
      final data = result.data;
      if (data == null) {
        return const _AnalyticsPanel(
          title: 'AI suggested shopping list',
          child: LinearProgressIndicator(minHeight: 3),
        );
      }
      return _AnalyticsPanel(
        title: 'AI suggested shopping list',
        subtitle: data.aiGenerated
            ? 'AI prioritized these items from verified sales, stock, and budget figures.'
            : data.aiEnabled
            ? 'Store-calculated list is ready; AI ranking is unavailable right now.'
            : 'Enable on-device AI in Settings to get AI prioritization.',
        child: data.items.isEmpty
            ? const Text(
                'No purchase is suggested by current stock and sales data.',
              )
            : Column(
                children: [
                  for (var index = 0; index < data.items.length; index++) ...[
                    if (index > 0) const Divider(height: 1),
                    _ShoppingListRow(item: data.items[index], rank: index + 1),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'AI can prioritize and explain items. Suggested quantities and costs remain based on store sales, stock, and budget figures.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      );
    },
  );
}

class _ShoppingListRow extends StatelessWidget {
  const _ShoppingListRow({required this.item, required this.rank});

  final PurchaseSuggestion item;
  final int rank;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.fromLTRB(52, 0, 12, 12),
    leading: CircleAvatar(
      radius: 16,
      backgroundColor: AppTheme.mintLight,
      foregroundColor: AppTheme.deepGreen,
      child: Text(
        '$rank',
        style: const TextStyle(
          fontFamily: AppTheme.headingFont,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ),
    title: Text(
      item.productName,
      style: const TextStyle(
        fontFamily: AppTheme.headingFont,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
    ),
    subtitle: Text(
      'Order ${MoneyUtils.formatNumber(item.effectiveQty)} ${item.unitName} · '
      '${MoneyUtils.formatCents(item.effectiveCostCents)}',
      style: const TextStyle(color: AppTheme.deepGreen),
    ),
    children: [
      Text(
        item.aiExplanation ??
            (item.hasInsufficientHistory
                ? 'Limited sales history · review before ordering.'
                : 'Current stock: ${MoneyUtils.formatNumber(item.currentStock)} ${item.unitName}. Reorder level: ${MoneyUtils.formatNumber(item.warningLevel)}.'),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4),
      ),
    ],
  );
}

class _ForecastInsight extends StatefulWidget {
  const _ForecastInsight({required this.snapshot});

  final StoreAnalyticsSnapshot snapshot;

  @override
  State<_ForecastInsight> createState() => _ForecastInsightState();
}

class _ForecastInsightState extends State<_ForecastInsight> {
  late Future<String?> _insight;
  final ScrollController _explanationScrollController = ScrollController();
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _insight = _load();
  }

  @override
  void dispose() {
    _explanationScrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _ForecastInsight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot != widget.snapshot) _insight = _load();
  }

  Future<String?> _load() async {
    final service = sl<StoreService>();
    _enabled = await service.isAIEnabled;
    if (!_enabled) return null;
    final assistant = sl<AIInterpreter>()..initialize(enabled: true);
    return assistant.generateForecastInsight(widget.snapshot);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _insight,
    builder: (context, result) {
      final waiting = result.connectionState != ConnectionState.done;
      final text = !_enabled
          ? 'Turn on on-device AI in Settings to get a written explanation of this forecast.'
          : waiting
          ? 'Preparing an explanation from these store figures…'
          : result.data?.trim().isNotEmpty == true
          ? result.data!.trim()
          : 'The charts and figures are ready. The AI explanation is unavailable right now.';
      return Card(
        margin: const EdgeInsets.only(bottom: 16),
        color: AppTheme.mintLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          side: const BorderSide(color: AppTheme.aiCardBorder),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 18,
                    backgroundColor: AppTheme.deepGreen,
                    foregroundColor: AppTheme.mint,
                    child: Icon(Icons.auto_awesome_rounded, size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'AI analysis',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontFamily: AppTheme.headingFont,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.deepGreen,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.deepGreen,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'AI',
                      style: TextStyle(
                        fontFamily: AppTheme.headingFont,
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: Scrollbar(
                  controller: _explanationScrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _explanationScrollController,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(
                        text,
                        style: const TextStyle(
                          height: 1.45,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (waiting && _enabled) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 3),
              ],
            ],
          ),
        ),
      );
    },
  );
}
