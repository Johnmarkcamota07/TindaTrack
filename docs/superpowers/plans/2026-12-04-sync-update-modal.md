# Sync Update Modal Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On every app open, check whether a sync update is pending (unsynced changes or a failed sync) and show a modal only in that case; otherwise the app stays completely silent.

**Architecture:** Two new files, layered: `SyncStartupCheck` (data layer) evaluates sync state and answers a single yes/no question with details; `SyncUpdateModal` (presentation) renders the modal from that answer. `main.dart` calls the check after the loading screen and shows the modal only when the answer is yes.

**Tech Stack:** Flutter, sqflite (existing `sync_outbox` table, schema v13), get_it (`sl`), existing `SyncCoordinator`/`SyncEngine`/`SyncOutbox` from `lib/data/sync/`.

**Spec:** User direction this session: "only a modal shows up if it needed an update, and everytime you open the app" and "this new update should be in a new file and not append to old files without permission". Builds on the sync skeleton in `lib/data/sync/` (device_identity, sync_outbox, sync_engine, sync_coordinator) built earlier this session.

## Global Constraints

- New logic goes in NEW files under `lib/data/sync/` and `lib/presentation/screens/`. Do not append to existing files without user permission.
- The only existing file this plan modifies is `lib/main.dart` (startup wiring) — ask the user before executing that task.
- The modal is informational + actionable; it must never block the POS from being used (user can dismiss it and keep selling).
- No sync happens automatically from the modal without the user's tap on "Sync now" — the coordinator already auto-syncs in the background; the modal is status, not a gate.
- Test convention: `sqflite_common_ffi` via `test/support/test_store.dart` (`useFfiDatabase()`), real SQLite files in temp dirs.
- `flutter analyze` must end with no errors (info-level lints acceptable).

## Review Focus

- App opened while fully synced and online → no modal, no flicker, no delay to startup. (Test: Task 1, `evaluate` returns `needed: false` when pendingCount is 0 and lastResult has no failures.)
- App opened with a pending backlog but sync already succeeded in background → no duplicate nagging; modal reflects live state, not a stale snapshot. (Test: Task 1, `evaluate` re-reads the outbox on every call.)
- Endpoint unreachable (transport exception) → modal still opens, shows the failure reason, app does not crash or hang. (Test: Task 2, widget test with a fake throwing transport.)
- User dismisses the modal → nothing re-shows it until the next app open. (Test: Task 3, modal state flag in `_TindaTrackAppState` is one-shot per startup.)
- Outbox table missing (fresh install on schema < 13, or migration error) → check returns `needed: false` instead of throwing. (Test: Task 1, evaluate against a db without the table.)

---

### Task 1: SyncStartupCheck — decide whether an update modal is needed

**Files:**
- Create: `lib/data/sync/sync_startup_check.dart`
- Test: `test/data/sync/sync_startup_check_test.dart`

**Interfaces:**
- Consumes: `SyncOutbox.pendingCount()` (returns `Future<int>` of unsynced entries), `SyncCoordinator.lastResult` (`SyncResult?` with `hasFailures` getter) — both already exist in `lib/data/sync/`.
- Produces: `class SyncStartupStatus { final bool needed; final int pendingCount; final String? reason; }` and `class SyncStartupCheck { Future<SyncStartupStatus> evaluate(); }`. Constructor: `SyncStartupCheck({required SyncOutbox outbox, SyncCoordinator? coordinator})`.

- [ ] **Step 1: Write the failing tests**

Create `test/data/sync/sync_startup_check_test.dart` (create the `test/data/sync/` directory). Use `useFfiDatabase()` from `test/support/test_store.dart` and a real `SyncOutbox` over a temp `DatabaseHelper.atPath(...)`, plus a `DeviceIdentity` backed by `SharedPreferences.setMockInitialValues({})`. Four tests:

```dart
test('no pending entries and no failures -> needed is false', () async {
  final check = SyncStartupCheck(outbox: outbox, coordinator: coordinator);
  final status = await check.evaluate();
  expect(status.needed, isFalse);
});

test('pending outbox entries -> needed is true with count and reason', () async {
  await outbox.enqueueUpsert(recordType: 'product', localRecordId: '1', payload: {'name': 'X'});
  final status = await check.evaluate();
  expect(status.needed, isTrue);
  expect(status.pendingCount, 1);
  expect(status.reason, isNotNull);
});

test('no pending entries but last sync failed -> needed is true with error reason', () async {
  coordinator.lastResult = const SyncResult(pushed: 0, failed: 3, error: 'Server returned 500');
  final status = await check.evaluate();
  expect(status.needed, isTrue);
  expect(status.pendingCount, 0);
  expect(status.reason, contains('Server returned 500'));
});

test('evaluate against a database without the sync_outbox table -> needed is false, no throw', () async {
  // Build a DatabaseHelper at a temp path, drop sync_outbox via raw SQL, then evaluate.
  final status = await check.evaluate();
  expect(status.needed, isFalse);
});
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/data/sync/sync_startup_check_test.dart`
Expected: FAIL — `SyncStartupCheck` is not defined.

- [ ] **Step 3: Implement `SyncStartupCheck` in `lib/data/sync/sync_startup_check.dart`**

`evaluate()` reads `outbox.pendingCount()` (wrapped in try/catch that returns `needed: false` when the table is missing — catch `DatabaseException` and check for "no such table") and `coordinator?.lastResult`. `needed = pendingCount > 0 || (lastResult?.hasFailures ?? false)`. `reason`: pending count message ("3 changes waiting to sync") or the last error string. No caching — each call re-reads state.

- [ ] **Step 4: Register in DI (`lib/core/di/service_locator.dart` — ASK USER FIRST, one block)**

Add after the `SyncCoordinator` registration, guarded by `if (!sl.isRegistered<SyncStartupCheck>())`:
`sl.registerLazySingleton<SyncStartupCheck>(() => SyncStartupCheck(outbox: sl<SyncOutbox>(), coordinator: sl<SyncCoordinator>()));` plus the import line. One import + one registration block, nothing else touched.

- [ ] **Step 5: Run tests to verify they pass**

Run: `flutter test test/data/sync/sync_startup_check_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 6: Commit**

```bash
git add lib/data/sync/sync_startup_check.dart test/data/sync/sync_startup_check_test.dart lib/core/di/service_locator.dart
git commit -m "feat: add sync startup check that decides when the update modal shows"
```

---

### Task 2: SyncUpdateModal — the modal widget

**Files:**
- Create: `lib/presentation/screens/sync_update_modal.dart`
- Test: `test/presentation/sync_update_modal_test.dart`

**Interfaces:**
- Consumes: `SyncStartupStatus` from Task 1 (`needed`, `pendingCount`, `reason`).
- Produces: `class SyncUpdateModal extends StatelessWidget { const SyncUpdateModal({super.key, required this.status, this.onSyncNow}); final SyncStartupStatus status; final VoidCallback? onSyncNow; }` — caller decides presentation (showDialog by the startup code in Task 3; the widget itself only renders).

- [ ] **Step 1: Write the failing widget test**

Create `test/presentation/sync_update_modal_test.dart`. Pump the widget inside a `MaterialApp` with a `SyncStartupStatus(needed: true, pendingCount: 3, reason: '3 changes waiting to sync')`. Assert: title text contains "Update", body mentions the pending count, a "Sync now" button exists and invoking `tester.tap` calls the `onSyncNow` callback, and a dismiss/close control exists. Second test: `pendingCount == 0` variant renders the error-reason text instead of a count.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/presentation/sync_update_modal_test.dart`
Expected: FAIL — `SyncUpdateModal` is not defined.

- [ ] **Step 3: Implement `SyncUpdateModal` in `lib/presentation/screens/sync_update_modal.dart`**

Follow the app's existing dialog style (match an existing screen's dialog in `lib/presentation/screens/` for colors/radius — read one before writing). Layout: icon or title "Update available", one line describing the state (`status.pendingCount > 0 ? '${status.pendingCount} change(s) waiting to sync' : status.reason`), a "Sync now" `FilledButton` that calls `onSyncNow` (disabled/null-safe when absent), and a text dismiss button ("Later"). No business logic in the widget.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/presentation/sync_update_modal_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/presentation/screens/sync_update_modal.dart test/presentation/sync_update_modal_test.dart
git commit -m "feat: add sync update modal widget"
```

---

### Task 3: Startup wiring — show the modal on app open only when needed

**Files:**
- Modify: `lib/main.dart` (≈10 lines in `_prepareStartup()`; ASK USER PERMISSION before this task — it is the only existing-file edit)
- Test: `test/presentation/sync_update_modal_test.dart` (append a startup-flow test in a new group)

**Interfaces:**
- Consumes: `SyncStartupCheck.evaluate()` (Task 1), `SyncUpdateModal` (Task 2), `sl<SyncCoordinator>().syncNow()` for the "Sync now" action.
- Produces: app-open behavior — modal after the loading screen only when `status.needed`; dismissed modal never re-shows this session.

- [ ] **Step 1: Write the failing startup test**

In `test/presentation/sync_update_modal_test.dart`, add a group that resets `sl` and registers a fake `SyncStartupCheck` returning a controlled `SyncStartupStatus`, then pumps `TindaTrackApp` past its loading screen. Two tests: (a) fake says `needed: false` → no `SyncUpdateModal` in the tree; (b) fake says `needed: true` → modal appears once, and dismissing it removes it and it does not reappear on the next frame.

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/presentation/sync_update_modal_test.dart`
Expected: startup group FAILs — main.dart has no modal wiring.

- [ ] **Step 3: Implement in `lib/main.dart`**

In `_TindaTrackAppState`: add `bool _syncModalShown = false;`. In `_prepareStartup()`, inside the existing `if (mounted)` block after the coordinator start (and before `setState`), one guarded block:

```dart
if (!_syncModalShown) {
  try {
    final status = await sl<SyncStartupCheck>().evaluate();
    if (status.needed && mounted && !_syncModalShown) {
      _syncModalShown = true;
      await showDialog(
        context: context,
        builder: (_) => SyncUpdateModal(
          status: status,
          onSyncNow: () => unawaited(sl<SyncCoordinator>().syncNow()),
        ),
      );
    }
  } catch (error) {
    debugPrint('Sync startup check failed: $error');
  }
}
```

`_syncModalShown` is set before `showDialog` so a rebuild never re-triggers it; the whole block is in its own try/catch so a sync failure can never block POS startup. Nothing else in main.dart changes.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/presentation/sync_update_modal_test.dart`
Expected: PASS, including the two startup tests.

- [ ] **Step 5: Full verification**

Run: `flutter analyze && flutter test`
Expected: analyze shows no errors; full suite passes.

- [ ] **Step 6: Commit**

```bash
git add lib/main.dart test/presentation/sync_update_modal_test.dart
git commit -m "feat: show sync update modal on app open only when a sync is needed"
```
