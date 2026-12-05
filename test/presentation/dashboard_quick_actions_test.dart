// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/presentation/screens/dashboard_page.dart';

import '../support/test_store.dart';

void main() {
  useFfiDatabase();
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStore store;

  setUp(() async {
    await sl.reset();
    store = TestStore.create();
    setupServiceLocator(
      databaseHelper: store.helper,
      aiInterpreter: AIInterpreter(),
    );
  });

  tearDown(() async {
    await sl.reset();
    await store.dispose();
  });

  testWidgets(
    'quick actions always lay out horizontally in a Row even on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Seed a product with inventory and 2+ days of sales for getBestSellers.
      // Real FFI SQLite I/O must run via tester.runAsync: inside the test's
      // fake-async zone those futures never complete and the test hangs.
      final productId = (await tester.runAsync(
            () => store.addProduct('Test Product', stock: 10, price: 1000),
          ))!;
      await tester.runAsync(
        () => store.recordSale(
          productId: productId,
          quantity: 2,
          unitPrice: 1000,
          daysAgo: 1,
        ),
      );
      await tester.runAsync(
        () => store.recordSale(
          productId: productId,
          quantity: 2,
          unitPrice: 1000,
          daysAgo: 2,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            onChanged: () {},
            onNewSale: () {},
            onOpenReports: () {},
            onOpenCredits: () {},
            onOpenProducts: () {},
            service: store.service,
          ),
        ),
      );

      // Pump to allow async initialization from material_ui and Dashboard's FutureBuilder
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // Let the Dashboard's real DB futures finish on the real event loop.
      // Repeated short runAsync drains + pumps also flush fake-async timers
      // so none are left pending at teardown.
      for (var i = 1; i <= 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump();
        if (find.byType(ListView).evaluate().isNotEmpty) break;
      }

      // The quick actions row sits below the fold of the lazy ListView on a
      // narrow viewport; scroll it into view before asserting.
      await tester.scrollUntilVisible(
        find.text('New sale'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('New sale'), findsOneWidget);
      expect(find.text('Products'), findsOneWidget);
      expect(find.text('Customer'), findsOneWidget);

      final quickActionsRowFinder = find.ancestor(
        of: find.text('New sale'),
        matching: find.byType(Row),
      );

      expect(quickActionsRowFinder, findsOneWidget);

      final expandedCount = find
          .descendant(of: quickActionsRowFinder, matching: find.byType(Expanded))
          .evaluate()
          .length;

      expect(expandedCount, equals(3));

      // The best-seller marquee schedules a 650ms timer that only checks
      // `mounted` after it fires. Unmount the tree first, then advance fake
      // time so the pending timer fires and exits without rescheduling;
      // otherwise the pending-timer invariant fails at teardown.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 700));
    },
  );
}