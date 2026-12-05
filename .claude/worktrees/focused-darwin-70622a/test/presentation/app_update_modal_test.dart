import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tindatrack/data/sync/app_update_check.dart';
import 'package:tindatrack/presentation/screens/app_update_modal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AppUpdateModal shows version badges and update available message',
    (tester) async {
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '1.0.4',
        changelog: '- modified ...\n- fixed ...',
        isCritical: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify the modal shows version badges (each badge has two Text widgets: label and version)
      expect(find.text('Current: '), findsOneWidget);
      expect(find.text('1.0.3'), findsOneWidget);
      expect(find.text('New: '), findsOneWidget);
      expect(find.text('1.0.4'), findsOneWidget);

      // Verify the title
      expect(find.text('Update Available'), findsOneWidget);

      // Verify changelog is displayed
      expect(find.byWidgetPredicate((widget) => widget is Text && widget.data?.contains('- modified ...') == true), findsOneWidget);
      expect(find.byWidgetPredicate((widget) => widget is Text && widget.data?.contains('- fixed ...') == true), findsOneWidget);

      // Verify buttons
      expect(find.text('Not Now'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
    },
  );

  testWidgets(
    'AppUpdateModal shows critical update styling',
    (tester) async {
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '2.0.0',
        changelog: '- security fix',
        isCritical: true,
        downloadUrl: 'https://play.store/app',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify critical title
      expect(find.text('Critical Update Available'), findsOneWidget);

      // Verify buttons show critical text
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Not Now'), findsOneWidget);
    },
  );

  testWidgets(
    'AppUpdateModal shows fallback message when no changelog',
    (tester) async {
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '1.0.4',
        changelog: null,
        isCritical: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify fallback message
      expect(find.text('A new version (1.0.4) is available with improvements and bug fixes.'), findsOneWidget);
    },
  );

  testWidgets(
    'AppUpdateModal calls onUpdate when Update button is tapped',
    (tester) async {
      bool updateCalled = false;
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '1.0.4',
        changelog: '- modified ...',
        isCritical: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: AppUpdateModal(
                status: status,
                onUpdate: () => updateCalled = true,
                onNotNow: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Update'));
      await tester.pump();

      expect(updateCalled, isTrue);
    },
  );

  testWidgets(
    'AppUpdateModal calls onNotNow when Not Now button is tapped',
    (tester) async {
      bool notNowCalled = false;
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '1.0.4',
        changelog: '- modified ...',
        isCritical: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () => notNowCalled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Not Now'));
      await tester.pump();

      expect(notNowCalled, isTrue);
    },
  );

  testWidgets(
    'AppUpdateModal calls onNotNow when close icon is tapped',
    (tester) async {
      bool notNowCalled = false;
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '1.0.4',
        changelog: '- modified ...',
        isCritical: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Center(
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () => notNowCalled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      expect(notNowCalled, isTrue);
    },
  );

  testWidgets(
    'AppUpdateModal uses correct button styles',
    (tester) async {
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '1.0.4',
        changelog: '- modified ...',
        isCritical: false,
      );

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
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify button types
      final updateButtons = find.byType(FilledButton);
      expect(updateButtons, findsOneWidget);

      final notNowButtons = find.byType(OutlinedButton);
      expect(notNowButtons, findsOneWidget);

      // Verify FilledButton uses deepGreen background
      final updateButton = tester.widget<FilledButton>(updateButtons);
      final updateStyle = updateButton.style;
      expect(updateStyle?.backgroundColor?.resolve({}), const Color(0xFF063A34)); // AppTheme.deepGreen

      // Verify OutlinedButton has border
      final notNowButton = tester.widget<OutlinedButton>(notNowButtons);
      final notNowStyle = notNowButton.style;
      final borderSide = notNowStyle?.side?.resolve({});
      expect(borderSide, isNotNull);
      expect(borderSide!.color, const Color(0xFFE3ECE8)); // AppTheme.border
    },
  );

  testWidgets(
    'AppUpdateModal critical version uses red styling',
    (tester) async {
      final status = AppUpdateStatus(
        updateAvailable: true,
        currentVersion: '1.0.3',
        latestVersion: '2.0.0',
        changelog: '- security fix',
        isCritical: true,
      );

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
              child: AppUpdateModal(
                status: status,
                onUpdate: () {},
                onNotNow: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify FilledButton uses red background for critical
      final updateButtons = find.byType(FilledButton);
      final updateButton = tester.widget<FilledButton>(updateButtons);
      final updateStyle = updateButton.style;
      expect(updateStyle?.backgroundColor?.resolve({}), Colors.red.shade700);

      // Verify OutlinedButton uses red border for critical
      final notNowButtons = find.byType(OutlinedButton);
      final notNowButton = tester.widget<OutlinedButton>(notNowButtons);
      final notNowStyle = notNowButton.style;
      final borderSide = notNowStyle?.side?.resolve({});
      expect(borderSide, isNotNull);
      expect(borderSide!.color, Colors.red.shade300);
    },
  );
}