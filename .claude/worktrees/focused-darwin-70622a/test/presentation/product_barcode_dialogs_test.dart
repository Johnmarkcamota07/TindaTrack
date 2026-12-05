// ignore_for_file: deprecated_member_use
import 'package:barcode_widget/barcode_widget.dart' as barcode_widget;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tindatrack/presentation/screens/product_barcode_dialogs.dart';

/// Fallback for the TDD task: `showProductBarcodeDialog` hangs under
/// `pumpAndSettle` (and persists even under bounded pumps) because
/// `material_ui`'s `Dialog` keeps a live transition alive in the test's
/// `FakeAsync` zone. Per the task spec, this fallback unit-tests the
/// capture-relevant subtree directly — `BarcodeCaptureLabel` — the exact
/// widget that production wraps in the `RepaintBoundary` that the
/// "Export barcode as PNG" button captures. No DB, no DI, no platform
/// mocks.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'BarcodeCaptureLabel inside its RepaintBoundary is a clean white square with black bars',
    (tester) async {
      // Mirror the production dialog body: RoundedCard container ->
      // RepaintBoundary -> BarcodeCaptureLabel. The RepaintBoundary
      // (barcodeImageKey in production) is what `toImage` captures, so
      // everything inside it must be the clean label.
      const barcode = 'TINDATRACK-PRODUCT-1';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: Container(
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.grey),
                ),
                child: RepaintBoundary(
                  child: BarcodeCaptureLabel(
                    data: barcode,
                    maxWidth: 300,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 1) BarcodeWidget is present in the capture subtree with the
      //    required color values.
      final barcodeFinder = find.byType(barcode_widget.BarcodeWidget);
      expect(barcodeFinder, findsOneWidget);
      final barcodeWidget =
          tester.widget<barcode_widget.BarcodeWidget>(barcodeFinder);
      expect(
        barcodeWidget.color,
        Colors.black,
        reason: 'Barcode bars must be black for scannable prints / exported PNGs',
      );
      expect(barcodeWidget.backgroundColor, Colors.white);
      expect(barcodeWidget.drawText, isTrue);

      // 2) The barcode must live inside a RepaintBoundary; that boundary is
      //    the captured region.
      Element? boundaryElement;
      tester.element(barcodeFinder).visitAncestorElements((ancestor) {
        if (ancestor.widget is RepaintBoundary) {
          boundaryElement = ancestor;
          return false;
        }
        return true;
      });
      expect(
        boundaryElement,
        isNotNull,
        reason: 'BarcodeCaptureLabel must sit inside a RepaintBoundary that is the export target',
      );
      final boundaryFinder = find.byWidget(boundaryElement!.widget);

      // 3) Inside the captured region, NO Container carries a corner radius
      //    or border — otherwise toImage bakes those pixels into the
      //    exported PNG.
      final containers = tester.widgetList<Container>(
        find.descendant(of: boundaryFinder, matching: find.byType(Container)),
      );
      expect(containers, isNotEmpty);
      for (final container in containers) {
        final decoration = container.decoration;
        if (decoration == null) continue;
        expect(
          decoration,
          isA<BoxDecoration>(),
          reason: 'Container decoration inside the RepaintBoundary must be a BoxDecoration',
        );
        final box = decoration as BoxDecoration;
        expect(
          box.borderRadius,
          isNull,
          reason: 'Exported capture must not clip corners with a radius',
        );
        expect(
          box.border,
          isNull,
          reason: 'Exported capture must not bake in the gray UI border',
        );
        // The white background of the label is allowed and required.
        expect(box.color, Colors.white);
      }
    },
  );
}