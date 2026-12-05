# TindaTrack

Offline-first Flutter POS and inventory prototype for sari-sari stores.

## Implemented

- Local SQLite persistence for products, inventory, customers, sales, sale items, stock movements, credit transactions and unit conversions.
- Product creation and editing, stock-in (restock) and signed adjustments, percentage low-stock warnings, and dashboard alerts.
- **Unit conversions (M2.10):** define units such as `box = 12 piece`, then enter stock in boxes. Stock is always counted in the base unit; every movement keeps the entered amount, the entered unit and the resulting base quantity.
- **Stock history:** every change is a movement record (type, quantity, reason, balance after).
- **Inventory integrity check** (Settings): compares each stock level to its movement history and flags negative stock or missing records.
- Cash and customer-credit checkout in one atomic transaction (validates stock, records sale lines, deducts stock, updates credit).
- Partial/full credit payments, recent sales, and today's cash total.
- Philippine peso values stored as integer centavos.

## M2.10 - Inventory Integrity Verification

| Acceptance criterion | Where it is enforced / verified |
|---|---|
| Stock-in updates inventory correctly | `StoreService.changeStock` - `inventory_integrity_test.dart` (stock-in) |
| Adjustments create traceable movement records | movement row with reason + `balance_after` - (adjustments) |
| Invalid quantities are rejected | service validation + `UnitConversion` limits - (invalid quantities) |
| Negative stock is prevented | service check **and** SQLite triggers - (negative stock) |
| Unit conversions produce correct quantities | `UnitConversion.toBase` - `unit_conversion_test.dart`, (unit conversions) |
| Data survives app restart | real database file closed and reopened - (restart) |
| Automated tests verify the critical operations | `test/data/*`, `test/core/utils/*` |

POS checkout against this inventory is covered by `checkout_integration_test.dart` (TC-01, TC-02, TC-08).

## Known gaps against the project plan

PIN access, daily scheduled notifications, returns/refunds, configurable global threshold settings, and tested 7/14/30-day sales analytics remain unimplemented. Units are for entering stock only; the POS sells in base units. AI assistance is optional. Online mode sends the current prompt and app-supplied store context to the Cloudflare AI Worker; it does not use an OpenAI API key. Offline mode downloads the Qwen 0.5B model (about 491 MB) from Hugging Face only when requested, verifies its size and SHA-256, and stores it in app-private storage. Neither mode is enabled by default. Receipt OCR remains deferred.

## Optional AI service

The Android app sends online requests to a Cloudflare Worker. Deploy `server/cloudflare-worker` with Wrangler and configure the app at build time with `--dart-define=TINDATRACK_AI_BASE_URL=https://your-worker.workers.dev`. See `server/cloudflare-worker/README.md`. Workers AI Free has a daily usage cap; requests stop after the cap rather than creating a bill while the account remains on the Free plan.

Offline AI is selected in Settings and downloaded separately from the app. It requires about 491 MB of free storage and an internet connection for the one-time download. Afterward it runs locally.

## Run

```sh
flutter pub get
flutter run
```

## Test

```sh
flutter test
```

The database tests use `sqflite_common_ffi`, which needs the SQLite library on the development machine. If a test fails with a message about `sqlite3.dll` (Windows) or `libsqlite3` (Linux), install SQLite or copy `sqlite3.dll` next to the project and rerun.
