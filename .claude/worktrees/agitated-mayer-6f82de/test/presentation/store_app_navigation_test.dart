import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tindatrack/core/di/service_locator.dart';
import 'package:tindatrack/data/ai_interpreter.dart';
import 'package:tindatrack/presentation/screens/store_app.dart';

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

  testWidgets('navigation keeps POS centered and adapts to compact phones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: StoreApp()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final navigationFinder = find.byType(BottomAppBar);
    for (final label in [
      'Home',
      'Chat',
      'Products',
      'Credits',
      'Reports',
      'Settings',
    ]) {
      expect(
        find.descendant(of: navigationFinder, matching: find.text(label)),
        findsOneWidget,
      );
    }

    expect(find.byTooltip('POS'), findsOneWidget);
    expect(
      find.descendant(of: find.byTooltip('POS'), matching: find.text('POS')),
      findsOneWidget,
    );
    final posButton = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(posButton.shape, isA<CircleBorder>());

    final homeLabel = tester.widget<Text>(find.text('Home'));
    final selectedLabelColor = homeLabel.style!.color;
    expect(selectedLabelColor, const Color(0xFF11C9A0));

    await tester.tap(
      find.descendant(of: navigationFinder, matching: find.text('Chat')),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.text('Home')).style!.color,
      const Color(0xFFE0ECE8),
    );
    expect(
      tester.widget<Text>(find.text('Chat')).style!.color,
      selectedLabelColor,
    );
    expect(find.text('TindaTrack assistant'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

    await tester.tap(find.byTooltip('POS'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('New sale'), findsOneWidget);

    await tester.tap(
      find.descendant(of: navigationFinder, matching: find.text('Products')),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('All products'), findsOneWidget);
    expect(find.text('Stock alerts'), findsOneWidget);

    await tester.tap(
      find.descendant(of: navigationFinder, matching: find.text('Home')),
    );
    await tester.pump(const Duration(seconds: 1));
    tester.view.physicalSize = const Size(320, 720);
    await tester.pump(const Duration(seconds: 1));
    for (final label in [
      'Home',
      'Chat',
      'Products',
      'Credits',
      'Reports',
      'Settings',
    ]) {
      expect(
        find.descendant(of: navigationFinder, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('navigation item labels are constrained to single line without wrapping', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: StoreApp()));
    await tester.pump(const Duration(seconds: 1));

    final navigationFinder = find.byType(BottomAppBar);
    final textWidgets = tester.widgetList<Text>(
      find.descendant(of: navigationFinder, matching: find.byType(Text)),
    );
    for (final text in textWidgets) {
      expect(text.maxLines, 1, reason: 'Label "${text.data}" must have maxLines: 1');
      expect(text.softWrap, isFalse, reason: 'Label "${text.data}" must have softWrap: false');
      expect(text.overflow, TextOverflow.ellipsis,
          reason: 'Label "${text.data}" must overflow as ellipsis');
    }
  });
}
