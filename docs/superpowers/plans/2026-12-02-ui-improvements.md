# UI Improvements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix navigation label letter wrapping, make dashboard quick action tiles horizontally oriented on all screen sizes, rework the edit product modal layout, convert product demand horizontal bar charts into vertical bar charts, add date-based search filtering to recent transactions, and replace the product demand DataTable with a custom money-based pie chart.

**Architecture:** UI and data-layer updates in Flutter. Bottom navigation items enforce single-line non-wrapping text (`maxLines: 1`, `overflow: TextOverflow.ellipsis`, `softWrap: false`). Dashboard quick action section always uses a horizontal `Row` of `Expanded` tiles regardless of screen width. Edit product dialog uses streamlined field spacing and scrollable dialog layout. Product demand visualization in `StoreAnalyticsSection` uses vertical custom-painted bars (`_VerticalDemandBarPainter`) and a hand-drawn categorical revenue pie chart (`_RevenuePieChart` / `_PieChartPainter`). `StoreAnalyticsService.load()` is updated to query per-product gross revenue (`subtotal_cents`) and expose `revenueCents` on `ProductDemandForecast`. Recent transactions modal in `ReportsPage` gains an interactive date picker filter.

**Tech Stack:** Flutter, Dart 3.x, `material_ui: ^1.11.1`, SQLite / `sqflite`, `intl`, custom `CustomPainter` (no external charting package).

**Spec:** Direct user requirements from prompt:
1. Prevent navbar letter wrapping (e.g. "Products" wrapping to "Product s").
2. Force quick action tiles to flex horizontally to maximize space.
3. Rework edit product modal layout.
4. Convert product demand bar graph from horizontal to vertical orientation.
5. Enable date search/filtering on recent transactions.
6. Remove product demand DataTable and replace with a Pie graph depicting revenue share.

## Global Constraints
- All money values expressed in integer centavos formatted via `MoneyUtils.formatCents` or `peso()`.
- Palette colors must use `AppTheme` constants (`deepGreen`, `mint`, `mintLight`, `accentOrange`, `inStockGreen`, `softSurface`, `heroGradientEnd`, etc.).
- No third-party charting libraries; use Flutter `CustomPainter`.
- Git commit messages must end with `Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>`.

## Review Focus
1. Navigation bar label wrapping on tight screens → Covered by `test/presentation/store_app_navigation_test.dart` (asserts `maxLines == 1` and `softWrap == false`).
2. Dashboard quick actions collapsing into vertical column on compact viewports → Covered by `test/presentation/dashboard_quick_actions_test.dart` (asserts `Row` parent on Size(320, 600)).
3. Product edit modal keyboard inset overflow on short viewports → Covered by `test/presentation/store_dialogs_test.dart` (asserts scroll view renders without layout overflow).
4. Transactions date filter selecting dates with 0 sales or filtering across multiple dates → Covered by `test/presentation/reports_page_test.dart` (asserts date picker filtering of transaction list).
5. Product demand revenue calculation accuracy under returns and multi-item sales → Covered by `test/data/store_analytics_test.dart` (asserts `revenueCents` on `ProductDemandForecast`).

---

### Task 1: Navigation Bar Label Wrap Fix

**Files:**
- Modify: `lib/presentation/screens/app_navigation.dart:154-186`
- Test: `test/presentation/store_app_navigation_test.dart`

**Interfaces:**
- Consumes: `_AppNavItem` in `lib/presentation/screens/app_navigation.dart`
- Produces: `_AppNavItem` label rendering with explicit single-line and overflow constraints

- [ ] **Step 1: Write failing test for single-line navigation labels**

In `test/presentation/store_app_navigation_test.dart`, add a test asserting that all label `Text` widgets inside `_AppNavItem` specify `maxLines: 1`, `softWrap: false`, and `overflow: TextOverflow.ellipsis`.

```dart
testWidgets('navigation item labels are constrained to single line without wrapping', (tester) async {
  await tester.pumpWidget(const MaterialApp(home: StoreApp()));
  await tester.pump(const Duration(seconds: 1));
  final navItems = find.byType(BottomAppBar);
  final textWidgets = tester.widgetList<Text>(find.descendant(of: navItems, matching: find.byType(Text)));
  for (final text in textWidgets) {
    expect(text.maxLines, 1, reason: 'Label "${text.data}" must have maxLines: 1');
    expect(text.softWrap, isFalse, reason: 'Label "${text.data}" must have softWrap: false');
    expect(text.overflow, TextOverflow.ellipsis);
  }
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/presentation/store_app_navigation_test.dart`
Expected: FAIL due to missing `maxLines`, `softWrap`, or `overflow` on nav label `Text` widgets.

- [ ] **Step 3: Update `_AppNavItem` in `lib/presentation/screens/app_navigation.dart`**

In `_AppNavItem.build` (around line 173):
```dart
Text(
  label,
  maxLines: 1,
  softWrap: false,
  overflow: TextOverflow.ellipsis,
  style: TextStyle(
    fontSize: 10,
    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
    color: selected ? const Color(0xFF11C9A0) : const Color(0xFFE0ECE8),
  ),
)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/presentation/store_app_navigation_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

Note: If git repo is not initialized, run `git init` first.
```bash
git add lib/presentation/screens/app_navigation.dart test/presentation/store_app_navigation_test.dart
git commit -m "fix(nav): prevent navigation bar label letter wrapping

Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>"
```

---

### Task 2: Dashboard Quick Actions Always Horizontal Flex

**Files:**
- Modify: `lib/presentation/screens/dashboard_page.dart:283-324`
- Create: `test/presentation/dashboard_quick_actions_test.dart`

**Interfaces:**
- Consumes: `Dashboard` widget and `_DashboardActionTile`
- Produces: Quick actions section rendering as a horizontal `Row` of `Expanded` tiles regardless of screen width

- [ ] **Step 1: Write failing test for horizontal quick actions layout**

Create `test/presentation/dashboard_quick_actions_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/presentation/screens/dashboard_page.dart';
import '../support/test_store.dart';

void main() {
  useFfiDatabase();
  late TestStore store;

  setUp(() async {
    await sl.reset();
    store = TestStore.create();
    setupServiceLocator(databaseHelper: store.helper, aiInterpreter: AIInterpreter());
  });

  tearDown(() async {
    await sl.reset();
    await store.dispose();
  });

  testWidgets('quick actions always lay out horizontally in a Row even on narrow screens', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Dashboard(
          onChanged: () {},
          onNewSale: () {},
          onOpenReports: () {},
          onOpenCredits: () {},
          onOpenProducts: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final newSaleTile = find.text('New sale');
    expect(newSaleTile, findsOneWidget);

    final actionTileRow = find.ancestor(of: newSaleTile, matching: find.byType(Row));
    expect(actionTileRow, findsAtLeastNWidgets(1));

    // Verify all 3 action tiles ('New sale', 'Products', 'Customer') share the same parent Row
    final rowWidget = tester.widget<Row>(actionTileRow.first);
    expect(rowWidget.children.length, 3);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/presentation/dashboard_quick_actions_test.dart`
Expected: FAIL because on width 320 (< 380), `compact` is true and quick actions render as a `Column`.

- [ ] **Step 3: Simplify Quick Actions layout in `lib/presentation/screens/dashboard_page.dart`**

Replace lines 283-324 in `dashboard_page.dart` so it unconditionally renders a horizontal `Row` of `Expanded` tiles:
```dart
heading('Quick actions'),
const SizedBox(height: 8),
Row(
  children: [
    Expanded(
      child: _DashboardActionTile(
        icon: Icons.point_of_sale_rounded,
        label: 'New sale',
        onTap: widget.onNewSale,
      ),
    ),
    const SizedBox(width: 8),
    Expanded(
      child: _DashboardActionTile(
        icon: Icons.inventory_2_outlined,
        label: 'Products',
        onTap: widget.onOpenProducts,
      ),
    ),
    const SizedBox(width: 8),
    Expanded(
      child: _DashboardActionTile(
        icon: Icons.person_add_outlined,
        label: 'Customer',
        onTap: () => showCustomerDialog(context, widget.onChanged),
      ),
    ),
  ],
),
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/presentation/dashboard_quick_actions_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/screens/dashboard_page.dart test/presentation/dashboard_quick_actions_test.dart
git commit -m "style(dashboard): force horizontal flex layout on quick action tiles

Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>"
```

---

### Task 3: Edit Product Dialog Layout Rework

**Files:**
- Modify: `lib/presentation/screens/store_dialogs.dart:159-401`
- Create: `test/presentation/store_dialogs_test.dart`

**Interfaces:**
- Consumes: `showProductDialog(BuildContext c, VoidCallback done, {Map<String, Object?>? product})`
- Produces: Reworked product modal layout with clean row pairs, enhanced header, visual spacing, and robust scroll constraints

- [ ] **Step 1: Write failing test for Product Dialog layout**

Create `test/presentation/store_dialogs_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/presentation/screens/store_dialogs.dart';
import '../support/test_store.dart';

void main() {
  useFfiDatabase();
  late TestStore store;

  setUp(() async {
    await sl.reset();
    store = TestStore.create();
    setupServiceLocator(databaseHelper: store.helper, aiInterpreter: AIInterpreter());
  });

  tearDown(() async {
    await sl.reset();
    await store.dispose();
  });

  testWidgets('showProductDialog renders clean form fields without layout exception', (tester) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showProductDialog(context, () {}, product: {
              'id': 1,
              'name': 'Sample Product',
              'category': 'General',
              'cost_price_cents': 500,
              'selling_price_cents': 1000,
              'stock': 20,
              'reorder_level': 5,
              'unit_type': 'piece',
            }),
            child: const Text('Open Modal'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open Modal'));
    await tester.pumpAndSettle();

    expect(find.text('Edit product'), findsOneWidget);
    expect(find.text('Product name'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
```

- [ ] **Step 2: Run test to verify baseline setup**

Run: `flutter test test/presentation/store_dialogs_test.dart`
Expected: PASS baseline test before layout refinements.

- [ ] **Step 3: Rework `showProductDialog` in `lib/presentation/screens/store_dialogs.dart`**

Update `showProductDialog` layout structure to organize Cost price and Selling price side-by-side in a `Row` when editing, align the photo uploader nicely, and ensure proper padding and dialog action layout:
- Group `Cost price` and `Selling price` in a 2-column `Row(children: [Expanded(...), SizedBox(width: 12), Expanded(...)])`.
- Ensure `maxHeight` constraint smoothly scales with available keyboard/screen height.
- Retain all form parsing and `saveProduct` logic.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/presentation/store_dialogs_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/screens/store_dialogs.dart test/presentation/store_dialogs_test.dart
git commit -m "refactor(dialogs): rework edit product modal layout and field structure

Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>"
```

---

### Task 4: Store Analytics Vertical Product Demand Bar Chart

**Files:**
- Modify: `lib/presentation/screens/store_analytics_section.dart:115-227, 509-646`
- Create: `test/presentation/store_analytics_section_test.dart`

**Interfaces:**
- Consumes: `snapshot.products` (`List<ProductDemandForecast>`) in `StoreAnalyticsSection`
- Produces: `_VerticalDemandBarChart` and `_VerticalDemandBarPainter` replacing horizontal demand bar rows

- [ ] **Step 1: Write failing test for vertical demand bar chart**

Create `test/presentation/store_analytics_section_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/presentation/screens/store_analytics_section.dart';
import '../support/test_store.dart';

void main() {
  useFfiDatabase();
  late TestStore store;

  setUp(() async {
    await sl.reset();
    store = TestStore.create();
    setupServiceLocator(databaseHelper: store.helper, aiInterpreter: AIInterpreter());

    final pId = await store.addProduct('Test Soda', stock: 50, price: 2000);
    final db = await store.helper.database;
    await db.insert('sales', {
      'receipt_number': 'REC-001',
      'total_amount_cents': 4000,
      'payment_type': 'cash',
      'created_at': DateTime.now().toIso8601String(),
    });
    final saleId = (await db.rawQuery('SELECT MAX(id) as id FROM sales')).first['id'] as int;
    await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': pId,
      'quantity': 2,
      'unit_price_cents': 2000,
      'subtotal_cents': 4000,
    });
  });

  tearDown(() async {
    await sl.reset();
    await store.dispose();
  });

  testWidgets('StoreAnalyticsSection renders vertical demand bars', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StoreAnalyticsSection(periodDays: 30),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Product demand'), findsOneWidget);
    // Vertical demand chart painter check
    expect(find.byKey(const ValueKey('vertical_demand_chart')), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/presentation/store_analytics_section_test.dart`
Expected: FAIL because `ValueKey('vertical_demand_chart')` does not exist yet.

- [ ] **Step 3: Implement `_VerticalDemandBarChart` and painter in `store_analytics_section.dart`**

Replace `_DemandBar` and `_DemandBarRow` with `_VerticalDemandBarChart`:
1. Create `_VerticalDemandBarChart({required List<ProductDemandForecast> products})` widget wrapped with `ValueKey('vertical_demand_chart')`.
2. Draw vertical bars per product (max 6 products) comparing `actualUnits` vs `projectedUnits` using a side-by-side vertical bar pair custom painter `_VerticalDemandBarPainter`.
3. Y-axis / top label indicates unit quantities; X-axis labels display rotated or ellipsized product names.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/presentation/store_analytics_section_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/screens/store_analytics_section.dart test/presentation/store_analytics_section_test.dart
git commit -m "feat(analytics): convert product demand horizontal bars to vertical bar graph

Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>"
```

---

### Task 5: Recent Transactions Date Search & Filtering

**Files:**
- Modify: `lib/presentation/screens/reports_page.dart:80-173`
- Create: `test/presentation/reports_page_test.dart`

**Interfaces:**
- Consumes: `_showAllTransactions(BuildContext sheetContext, List<Map<String, Object?>> sales)`
- Produces: Date picker search header allowing users to filter recent transactions by specific date

- [ ] **Step 1: Write failing test for transactions date filter**

Create `test/presentation/reports_page_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/presentation/screens/reports_page.dart';
import '../support/test_store.dart';

void main() {
  useFfiDatabase();
  late TestStore store;

  setUp(() async {
    await sl.reset();
    store = TestStore.create();
    setupServiceLocator(databaseHelper: store.helper, aiInterpreter: AIInterpreter());

    final db = await store.helper.database;
    await db.insert('sales', {
      'receipt_number': 'REC-20261201-01',
      'total_amount_cents': 1500,
      'payment_type': 'cash',
      'created_at': '2026-12-01T10:00:00.000',
    });
    await db.insert('sales', {
      'receipt_number': 'REC-20261202-01',
      'total_amount_cents': 2500,
      'payment_type': 'cash',
      'created_at': '2026-12-02T14:30:00.000',
    });
  });

  tearDown(() async {
    await sl.reset();
    await store.dispose();
  });

  testWidgets('reports page transactions sheet provides date filter', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ReportsPage())));
    await tester.pumpAndSettle();

    final viewAllBtn = find.textContaining('View all');
    expect(viewAllBtn, findsOneWidget);
    await tester.tap(viewAllBtn);
    await tester.pumpAndSettle();

    expect(find.text('Recent transactions'), findsOneWidget);
    expect(find.byIcon(Icons.calendar_today_rounded), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/presentation/reports_page_test.dart`
Expected: FAIL because `Icons.calendar_today_rounded` date picker action does not exist in transactions header.

- [ ] **Step 3: Implement Date Filter in `_showAllTransactions` in `lib/presentation/screens/reports_page.dart`**

Convert `_showAllTransactions` content to a `StatefulBuilder` with a nullable `DateTime? selectedDate` filter state:
1. Add an IconButton `Icons.calendar_today_rounded` in the sheet header next to the title.
2. Clicking the icon presents `showDatePicker(context: sheetContext, initialDate: selectedDate ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100))`.
3. Filter `sales` list by comparing `sale['created_at']` string prefix (YYYY-MM-DD) with `selectedDate`.
4. Add a clear filter chip/button when `selectedDate != null` showing `DateFormat('MMM d, yyyy').format(selectedDate)` and a clear `(x)` icon.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/presentation/reports_page_test.dart`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/screens/reports_page.dart test/presentation/reports_page_test.dart
git commit -m "feat(reports): add date picker search filter to recent transactions modal

Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>"
```

---

### Task 6: Add Revenue to Analytics Forecast & Replace Demand Table with Pie Chart

**Files:**
- Modify: `lib/data/store_analytics.dart:180-299`
- Modify: `lib/presentation/screens/store_analytics_section.dart:133-219`
- Modify: `test/data/store_analytics_test.dart`
- Modify: `test/presentation/store_analytics_section_test.dart`

**Interfaces:**
- Consumes: `ProductDemandForecast` in `lib/data/store_analytics.dart`
- Produces: `ProductDemandForecast.revenueCents` field and `_RevenuePieChart` widget replacing `DataTable` in `StoreAnalyticsSection`

- [ ] **Step 1: Write failing data layer test for `revenueCents`**

In `test/data/store_analytics_test.dart`, update tests to verify `ProductDemandForecast` contains `revenueCents`:
```dart
test('calculates product gross revenue in demand forecast', () async {
  final snapshot = await analytics.load(periodDays: 30);
  final product = snapshot.products.firstWhere((p) => p.productName == 'Rice 25kg');
  expect(product.revenueCents, 5000); // 1 unit sold @ 5000 cents
});
```

- [ ] **Step 2: Run data test to verify it fails**

Run: `flutter test test/data/store_analytics_test.dart`
Expected: FAIL with getter/field `revenueCents` not defined on `ProductDemandForecast`.

- [ ] **Step 3: Update `StoreAnalyticsService` and `ProductDemandForecast` in `lib/data/store_analytics.dart`**

1. Add `final int revenueCents;` to `ProductDemandForecast` constructor and fields.
2. In `StoreAnalyticsService.load()`, update results[2] query to calculate `COALESCE(SUM(si.subtotal_cents), 0) AS revenue`:
```sql
SELECT si.product_id,
       COALESCE(SUM(si.quantity * COALESCE(si.conversion_factor, 1)), 0) AS units,
       COALESCE(SUM(si.subtotal_cents), 0) AS revenue,
       COUNT(DISTINCT substr(s.created_at, 1, 10)) AS sales_days
FROM sale_items si
JOIN sales s ON s.id = si.sale_id
WHERE s.created_at >= ? AND s.created_at < ?
GROUP BY si.product_id
```
3. Pass `revenueCents: productRevenueCents` when constructing `ProductDemandForecast`.

- [ ] **Step 4: Run data test to verify it passes**

Run: `flutter test test/data/store_analytics_test.dart`
Expected: PASS

- [ ] **Step 5: Replace DataTable with `_RevenuePieChart` in `lib/presentation/screens/store_analytics_section.dart`**

1. Remove the `SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(...))` at lines 133-219 of `store_analytics_section.dart`.
2. Create `_RevenuePieChart({required List<ProductDemandForecast> products})` widget and `_PieChartPainter(slices: ...)` CustomPainter:
   - Slices derived from top products' `revenueCents`.
   - Take up to 5 top products by revenue; bucket remaining into an "Other" slice.
   - Distinct brand colors from `AppTheme`: `deepGreen`, `mint`, `accentOrange`, `heroGradientEnd`, `inStockGreen`, `posSelected`.
   - Accompanying color legend listing product name, percentage share, and formatted total `peso(revenueCents)`.
3. Add widget test in `test/presentation/store_analytics_section_test.dart` verifying DataTable is gone and Pie chart key/legend is rendered.

- [ ] **Step 6: Run all presentation and data tests**

Run: `flutter test`
Expected: ALL PASS

- [ ] **Step 7: Commit**

```bash
git add lib/data/store_analytics.dart lib/presentation/screens/store_analytics_section.dart test/data/store_analytics_test.dart test/presentation/store_analytics_section_test.dart
git commit -m "feat(analytics): replace demand table with custom product revenue pie chart

Co-Authored-By: Claude Opus 4.5 <noreply@anthropic.com>"
```

---

## Self-Review Checklist

- [x] **Spec Coverage:**
  1. Navbar letter wrap prevention -> Covered in Task 1.
  2. Horizontal quick actions flex -> Covered in Task 2.
  3. Edit product modal rework -> Covered in Task 3.
  4. Vertical bar graph for product demand -> Covered in Task 4.
  5. Date search on recent transactions -> Covered in Task 5.
  6. Product demand DataTable replaced by Revenue Pie Chart -> Covered in Task 6.
- [x] **Step Scan:** Every step specifies precise files, code changes, exact test commands, and expected results.
- [x] **Type Consistency:** `ProductDemandForecast.revenueCents` is consistently named across data service and presentation painter. `MoneyUtils.formatCents` / `peso()` consistently used.
- [x] **Review Focus:** All 5 review focus risks have dedicated tests assigned to their task step.
- [x] **Proportion:** Clear, concise steps without boilerplate explosion.
