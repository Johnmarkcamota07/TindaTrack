# Fix barcode PNG export (visually broken image)

## Primary goal

Exporting a product barcode as PNG produces a clean, scannable, print-ready image that matches the on-screen preview: opaque white background edge to edge, black bars, no transparent/black corners, no dialog border artifacts.

## How this serves the primary goal

Every phase below exists to remove one class of visual defect from the exported file or to prove it is gone. Anything not about the exported file's correctness is out of scope.

## Root causes identified (from code inspection)

Source of truth: `lib/presentation/screens/product_barcode_dialogs.dart:76-171`

1. **Transparent rounded corners** — the RepaintBoundary wraps a `Container` with `borderRadius: BorderRadius.circular(20)`. `toImage` captures the rectangular bounds; the four corner regions outside the radius are never painted, so the PNG has transparent corners (many viewers render them black). Lines 78-84.
2. **Non-black bars** — `color: AppTheme.deepGreen` (0xFF063A34) at line 93. Exported barcodes should be pure black for scanners/printers; green tint reads as "wrong."
3. **Dialog chrome baked in** — `Border.all(color: AppTheme.border)` (light gray, line 83) is part of the captured widget, so the export carries a UI border that a printed label shouldn't have.
4. **Fixed pixelRatio 3 without considering devicePixelRatio** (line 143) — secondary; capture may look soft or aliased vs. screen, but is minor next to 1-3.

## Phase 0: Documentation discovery

> **How this serves the primary goal:** Confirm the exact `RenderRepaintBoundary.toImage` and `BarcodeWidget` APIs before touching the code, so the fix uses real methods instead of invented ones.

- Re-verify `barcode_widget` 2.0.4 `BarcodeWidget` parameters from the installed package source (open the package in the IDE or read `%LOCALAPPDATA%\Pub\Cache\git\...` / hosted cache: `barcode_widget-2.0.4/lib/src/widget.dart`). Confirm: `color`, `backgroundColor`, `padding`, `decoration` (does it accept a `Decoration`?), `drawText`, `width`, `height`, `style`.
- Re-verify `RenderRepaintBoundary.toImage({required double pixelRatio})` semantics from Flutter docs: captures the boundary's size in logical pixels × pixelRatio; transparency where nothing is painted.
- Produce an "Allowed APIs" list: only parameters documented in the installed package versions.

**Anti-pattern guards:** Do not assume `BarcodeWidget` has a `decoration` parameter; check first. Do not use the `screenshot` package (not in pubspec; adding deps is out of scope).

## Phase 1: Make the captured region export-clean (test first)

> **How this serves the primary goal:** The biggest visual defect — transparent corners and baked-in border — lives in the captured subtree; restructuring it makes the export opaque and chrome-free.

1. **Test (TDD):** In `test/presentation/`, create `product_barcode_dialogs_test.dart`. Widget-test the dialog with `sqflite_common_ffi`-style isolation used by `test/data/store_analytics_test.dart` (see `test/data/store_analytics_test.dart` for the `DatabaseHelper.atPath` + FFI pattern) and a stubbed `StoreService` if DI allows. Assert the widget inside the `RepaintBoundary` is an opaque, square-cornered white container: no `BorderRadius` on the captured container, background `Colors.white` fills the full boundary, no `Border.all` inside the boundary. (If asserting widget structure directly is too brittle, at minimum assert a widget test pumps the dialog and the export key resolves.)
2. **Implement:**
   - Move the visual card styling OUT of the RepaintBoundary: keep rounded corners + border on a wrapper OUTSIDE the boundary, and put a plain square `Container(color: Colors.white, padding: ...)` INSIDE the boundary. (Keeps the on-screen look unchanged; changes only what is captured.)
   - Change barcode `color: AppTheme.deepGreen` → `Colors.black` in the dialog (line 93) so the export has black bars. Keep the on-screen preview identical in spirit — black bars are standard and match the mockup expectation of a scannable label.
3. **Verify:** `flutter test test/presentation/` passes; `flutter analyze` clean.

**Anti-pattern guards:** Don't change the data string or scanner logic. Don't add a `screenshot` dependency.

## Phase 2: Fix capture quality

> **How this serves the primary goal:** A correct-but-blurry export is still a wrong export; capture sharpness must match the screen.

1. In `_exportBarcodeImage` (line 132), replace the hard-coded `pixelRatio: 3` with `MediaQuery.devicePixelRatioOf(dialogContext).clamp(3.0, 4.0)` if the context is available at capture time, or pass the device pixel ratio in from the dialog. (Pick whichever the API check in Phase 0 supports; simplest: keep 3 but ensure it's applied after layout settles.)
2. Keep the single `endOfFrame` await, but also guard: if `debugNeedsLayout` or renderObject size is zero, throw the existing friendly error rather than exporting a blank image.

**Verify:** Manual run in the app (`flutter run -d windows`): open a product's barcode dialog, export, open the PNG — corners opaque white, no gray border, black bars, text readable.

## Phase 3: Verification

> **How this serves the primary goal:** Prove the exported file — not just the code — is now correct.

1. Run full test suite: `flutter test`.
2. `flutter analyze` — no new warnings.
3. Manual golden check in the running app: export a barcode, open the PNG in a viewer with a dark background (to expose transparency) — background must be white edge to edge, bars black, quiet zones intact, scannable (scan with the in-app scanner from the exported image on a second device/screen if possible).
4. Grep for anti-patterns: no `screenshot` package added; no `BorderRadius` inside the RepaintBoundary.

## Out of scope

- Redesigning the export to match `report.png` (circle + name + price label) — user chose "visually broken," not "doesn't match mockup."
- Changing barcode data format, scanner behavior, or adding dependencies.
