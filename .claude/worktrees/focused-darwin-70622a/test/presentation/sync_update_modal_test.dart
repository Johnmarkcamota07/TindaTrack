import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tindatrack/presentation/screens/sync_update_modal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'SyncUpdateModal shows pending changes message with correct count',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: SyncUpdateModal(
                pendingCount: 3,
                reason: '3 changes waiting to sync',
                onSyncNow: () {},
                onLater: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify the modal shows the pending count
      expect(find.text('3 changes waiting to sync'), findsOneWidget);
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    },
  );

  testWidgets(
    'SyncUpdateModal shows error message when sync failed',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: SyncUpdateModal(
                pendingCount: 0,
                reason: 'Server returned 500',
                onSyncNow: () {},
                onLater: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify the modal shows the error reason
      expect(find.text('Server returned 500'), findsOneWidget);
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    },
  );

  testWidgets(
    'SyncUpdateModal shows combined message for pending changes and sync failure',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: SyncUpdateModal(
                pendingCount: 2,
                reason: '2 changes waiting to sync; Network timeout',
                onSyncNow: () {},
                onLater: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify the modal shows the combined reason
      expect(find.text('2 changes waiting to sync; Network timeout'), findsOneWidget);
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    },
  );

  testWidgets(
    'SyncUpdateModal calls onSyncNow when Sync now button is tapped',
    (tester) async {
      bool syncNowCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: SyncUpdateModal(
                pendingCount: 1,
                reason: '1 change waiting to sync',
                onSyncNow: () => syncNowCalled = true,
                onLater: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Sync now'));
      await tester.pump();

      expect(syncNowCalled, isTrue);
    },
  );

  testWidgets(
    'SyncUpdateModal calls onLater when Later button is tapped',
    (tester) async {
      bool laterCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: SyncUpdateModal(
                pendingCount: 1,
                reason: '1 change waiting to sync',
                onSyncNow: () {},
                onLater: () => laterCalled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Later'));
      await tester.pump();

      expect(laterCalled, isTrue);
    },
  );

  testWidgets(
    'SyncUpdateModal uses app theme colors and styling',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF11C9A0),
              brightness: Brightness.light,
              primary: const Color(0xFF063A34),
            ),
          ),
          home: Scaffold(
            body: Center(
              child: SyncUpdateModal(
                pendingCount: 1,
                reason: '1 change waiting to sync',
                onSyncNow: () {},
                onLater: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify buttons exist and have expected text
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);

      // Verify the "Sync now" button uses FilledButton with deepGreen background
      final syncNowButtons = find.byType(FilledButton);
      expect(syncNowButtons, findsOneWidget);
      final syncNowButton = tester.widget<FilledButton>(syncNowButtons);
      final syncNowStyle = syncNowButton.style;
      expect(syncNowStyle?.backgroundColor?.resolve({}), const Color(0xFF063A34)); // AppTheme.deepGreen

      // Verify the "Later" button uses OutlinedButton with border color
      final laterButtons = find.byType(OutlinedButton);
      expect(laterButtons, findsOneWidget);
      final laterButton = tester.widget<OutlinedButton>(laterButtons);
      final laterStyle = laterButton.style;
      final borderSide = laterStyle?.side?.resolve({});
      expect(borderSide, isNotNull);
      expect(borderSide!.color, const Color(0xFFE3ECE8)); // AppTheme.border
    },
  );
}