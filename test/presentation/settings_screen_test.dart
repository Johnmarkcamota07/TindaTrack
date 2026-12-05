import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/presentation/screens/settings_screen.dart';
import 'package:tindatrack/presentation/screens/store_app.dart';
import 'package:tindatrack/data/recommendation_engine.dart';

import '../support/test_store.dart';

void main() {
  useFfiDatabase();
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestStore store;

  setUp(() => store = TestStore.create());
  tearDown(() => store.dispose());

  testWidgets('backup action opens a confirmation UI', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsPage(service: store.service)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Back up store data'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Back up store data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back up store data'));
    await tester.pumpAndSettle();

    expect(find.text('Back up your store data?'), findsOneWidget);
    expect(find.text('Create backup'), findsOneWidget);
  });

  testWidgets('restore action opens a file selection explanation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsPage(service: store.service)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Restore backup'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Restore backup'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore backup'));
    await tester.pumpAndSettle();

    expect(find.text('Restore store data'), findsOneWidget);
    expect(find.text('Choose backup'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Restore store data'), findsNothing);
  });

  testWidgets('recommendations show fixed quantity and honest AI placeholder', (
    tester,
  ) async {
    final suggestion = PurchaseSuggestion(
      productId: 1,
      productName: 'Rice',
      unitName: 'piece',
      currentStock: 2,
      warningLevel: 5,
      ads: 1.5,
      salesDays: 5,
      hasInsufficientHistory: false,
      suggestedQty: 10,
      purchasePriceCents: 500,
      estimatedCostCents: 5000,
      basis: '14-day ADS=1.5, leadTime=7d, safetyStock=3d',
      urgencyScore: 0.8,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecommendationCard(suggestion: suggestion, showAiArea: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Suggested order: 10 piece'), findsOneWidget);
    expect(
      find.textContaining('An AI explanation is unavailable right now'),
      findsOneWidget,
    );
  });
}
