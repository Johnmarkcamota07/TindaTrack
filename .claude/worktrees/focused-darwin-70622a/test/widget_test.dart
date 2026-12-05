import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tindatrack/core/theme/app_theme.dart';
import 'package:tindatrack/presentation/screens/store_app.dart';

void main() {
  testWidgets('EmptyState shows its title and message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: EmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'No products yet',
            body: 'Add your first product to start tracking stock.',
          ),
        ),
      ),
    );

    expect(find.text('No products yet'), findsOneWidget);
    expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
  });
}
