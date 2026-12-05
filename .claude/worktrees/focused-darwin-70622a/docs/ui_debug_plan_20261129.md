# TindaTrack UI Debug Plan (2026-11-29)

Scope: all files under `lib/presentation/screens/` (`store_app.dart`, `app_navigation.dart`,
`settings_screen.dart`, `stock_dialogs.dart`, `return_sale_dialog.dart`), plus `lib/main.dart`,
`lib/core/theme/app_theme.dart`, and UI-relevant deps in `pubspec.yaml`.

Findings are ordered by priority: **P1 = likely user-visible bug**, **P2 = performance/UX risk**,
**P3 = cleanup / hardening**. Line numbers refer to the files as of this date.

---

## P1 — Likely bugs to verify first

### 1. "Other" return reason can be submitted empty
`return_sale_dialog.dart:82-86`
When the preset reason is **Other**, the final reason string is just
`_reasonController.text.trim()`. If the notes field is empty, `processSaleReturn` is called with
an **empty reason** even though the field label says "optional unless 'Other'".
**Debug/fix:** add validation in `_submitReturn()` — if `_selectedPresetReason == 'Other'` and the
text is empty, show an inline error (or `_error`) and don't call the service.

### 2. "Add unit" closes the whole Units dialog after one entry
`stock_dialogs.dart:241-244`
`saveUnit` → `name.clear()` / `ratio.clear()` → `Navigator.pop(ctx)` → `await reload()`.
The field-clearing implies the intent was to stay open for multiple units, but the dialog pops,
and `reload()` then runs after pop (its `setLocal` is guarded by `ctx.mounted`, so it's a no-op).
**Debug/fix:** remove the `Navigator.pop(ctx)` (keep the reload before it completes in-place), or
confirm closing-after-add is intended and delete the useless `clear()`/`reload()` calls.

### 3. Dashboard greeting ignores time of day
`store_app.dart` (~817-821, Dashboard hero card)
The greeting is always "Good morning!" (and its Filipino/Taglish variants) regardless of the
actual time. **Debug/fix:** compute greeting from `DateTime.now().hour`
(≤11 morning, ≤17 afternoon/evening boundary per app convention) and pick the localized strings.

### 4. Currency change does not propagate to already-open tabs
`settings_screen.dart:107-114` + `store_app.dart` IndexedStack
`MoneyUtils.setCurrencySymbol()` mutates a static, but `StoreApp` keeps tabs alive in an
`IndexedStack` with the `_visitedTabs` pattern — already-visited tabs never rebuild, so they keep
rendering the old currency symbol until the app restarts or the tab is recreated.
**Debug/fix:** verify by changing currency while the Products tab is open, then switching tabs.
Fix options: a `ChangeNotifier`/`ValueNotifier<String>` for the symbol that pages listen to, or
`InheritedWidget`/`provider` (already in pubspec) so `formatCents`-using widgets rebuild.

### 5. Settings page mutates global state as a side effect of loading
`settings_screen.dart:91-92`
`_loadSettings()` calls `MoneyUtils.setCurrencySymbol(...)` and
`sl<AIInterpreter>().setResponseLanguage(..., persist: false)` — i.e., merely *opening* Settings
overwrites the in-memory currency/language with persisted values, clobbering any unsaved in-memory
change (and re-applying language without persisting). **Debug/fix:** read values into local state
only; apply globals in `_setCurrency`/`_setAiLanguage` (which already do it).

### 6. Chat auto-scroll runs on error paths too
`store_app.dart` (ChatPage `_send`, post-frame callback after the `finally` block)
The scroll-to-bottom fires even when the send failed, which can yank the list while the error is
being shown. **Debug/fix:** move the scroll scheduling so it only runs on success (or only when a
message was actually appended).

---

## P2 — Performance / UX risks

### 7. Inline Futures in `build()` — re-query on every rebuild, spinner flash
Affects `Dashboard` (`_loadDashboard`), `ProductsPage` (`products(search: query)`), `PosPage`
(**two** product queries per build: one filtered list, one unfiltered for cart totals), and
`ReportsPage`. Every rebuild (keyboard open/close, setState, tab revisit) creates a new Future, so
FutureBuilder resets to the loading spinner and re-runs SQL.
Worst spots:
- `store_app.dart` ProductsPage search `TextField` triggers a fresh query **per keystroke** with no
  debounce.
- `store_app.dart` (~1547) PosPage cart-total FutureBuilder runs an *unfiltered* `products()`
  query on **every** build just to compute totals — O(all products) per keystroke/cart change.
**Debug/fix:** store futures in State (`late final _future = ...` in `initState`, refresh on
explicit events); for search, add a ~300 ms debounce; for POS totals, compute from a product list
held in State (or a lightweight price lookup) instead of a full query per build.

### 8. Chat history truncation to last 10 turns is silent
`store_app.dart` `_send` (history slice) — long conversations silently lose context, so the
assistant may "forget" mid-session. **Debug/fix:** acceptable if intentional; otherwise surface
via a "context cleared" hint or raise the window.

### 9. Archive cap (100 sessions) silently drops oldest
`store_app.dart` (ChatPage archive persistence) — oldest archived chats disappear without notice.
**Debug/fix:** fine for v1; optionally show count ("x/100") in the archive list.

### 10. Keyboard-open nav-bar hiding relies on viewInsets only
`store_app.dart` (`MediaQuery.viewInsetsOf(context).bottom > 0`) — on devices where the keyboard
animation lags or with third-party keyboards, the bar can flicker. Verify on a real Android device
with Gboard and a password manager keyboard.

### 11. Fixed 130 dp navigation area on small screens
`app_navigation.dart:18-22` — `SizedBox(height: 130)` (78 bar + FAB overhang) is not
scroll-safe/landscape-aware. On very short screens or landscape, the bar plus content can
overflow. Also `LayoutBuilder` + manual `left: (maxWidth - 72) / 2` centers the FAB; verify the
notch (`CircularNotchedRectangle`, notchMargin 6) aligns with the FAB on narrow widths.
**Debug/fix:** test on a small device (e.g. 360×640) and landscape; consider
`Stack(alignment: Alignment.bottomCenter)` instead of manual math.

### 12. Accessibility: 9 dp nav labels, hardcoded colors
`app_navigation.dart:104-106` — labels at `fontSize: 9`, unselected color `0xFFE0ECE8` and selected
POS color `0xFF08745D` are hardcoded rather than themed (`AppTheme`). Low contrast + no way to
retheme. **Debug/fix:** move colors into `AppTheme`, consider ≥10 dp labels, and check contrast
ratios.

---

## P3 — Cleanup / hardening

### 13. `material_ui` package, version `any`
`pubspec.yaml:23` declares `material_ui: any`; every UI file imports
`package:material_ui/material_ui.dart` instead of `package:flutter/material.dart`. It resolves and
compiles today, but: (a) an unpinned dependency can break the whole UI on any publish; (b) it
re-exports Material, which can mask missing imports during refactors.
**Debug/fix:** pin a version (`flutter pub upgrade --major-versions` then lock), or drop the
package and import `flutter/material.dart` directly (mechanical find/replace across 7 files).

### 14. Dead code: `InventoryPage` and unused `darkTheme`
- `store_app.dart` (~1401-1485): `InventoryPage` is never referenced in the tabs array — delete it
  (it still gets analyzed and can drift out of sync with `ProductsPage`).
- `app_theme.dart:119-141`: `darkTheme` is defined but `main.dart:44` only sets `theme:` — either
  wire a `themeMode` setting or delete it. Note the dark theme is incomplete (no nav-bar, button,
  or input themes), so if enabled it will look half-themed.

### 15. Unused dependencies in pubspec
`provider: ^6.1.1` and `go_router: ^13.2.0` are declared but the app uses manual `IndexedStack`
navigation and service locator. Verify with `dart pub deps` / grep; remove if unused (they add
build time and confusion).

### 16. Silent startup error swallowing
`main.dart:32-34` — the broad `catch (_)` hides currency/language load failures; if the AI asset
license read fails, users silently fall back to defaults. **Debug/fix:** at minimum
`debugPrint`/log the error so failures during development are visible.

### 17. `FilePicker.pickFiles` API shape
`settings_screen.dart:217` and `store_app.dart` (~2338, product image pick) call a static
`FilePicker.pickFiles(...)`. Older `file_picker` versions use `FilePicker.platform.pickFiles`.
The code presumably compiles against `file_picker: ^13.4.1`, but verify at runtime that picking a
`.db` file (Restore) and an image (product dialog) actually returns paths on Android — this is a
common source of "button does nothing" bugs. Also confirm the restore flow handles a user picking
a non-database file (the service should throw a friendly error).

### 18. Error strings shown raw
`return_sale_dialog.dart:66,112` set `_error = e.toString()` (displayed verbatim, includes
"Exception: "), while `stock_dialogs.dart` strips the prefix via `_msg()`. Unify: strip prefixes
or map `StoreException.message` to friendly text everywhere.

### 19. Stock dialog staleness
`stock_dialogs.dart:27,155` — `unitsFor(productId)` is loaded once when the dialog opens; if units
were edited in another dialog in the same session, the ChoiceChips are stale until reopened.
Minor; fix by reloading in the StatefulBuilder like `unitsDialog.reload()`.

---

## Suggested debug order (test pass)

1. **Run the app** on Android (or `flutter run`): change currency in Settings → switch to
   Products/POS → confirm old symbol persists (finding 4) and greeting stays "Good morning" (3).
2. **Return flow**: open a sale → Return → pick "Other" with empty notes → Confirm (1).
3. **Units dialog**: add two units in a row → dialog closes after the first (2).
4. **POS stress**: type in POS search with many products; watch for spinner flashes and lag (7).
5. **Chat**: force an AI error (disable AI mid-chat) → check scroll behavior (6) and error text (18).
6. **Restore flow**: pick a non-.db file, then a real backup → verify friendly errors and the
   "restart" path (17).
7. `flutter analyze` — expect dead-code/unused warnings for InventoryPage, darkTheme, unused deps.

Each fix is small and independent; findings 1, 2, 3, 5, 6 and 13's find/replace are safe
one-file edits, while 4 and 7 touch shared page state and deserve their own focused changes.
