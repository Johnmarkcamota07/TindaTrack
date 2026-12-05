# TindaTrack

> **Offline-first POS & inventory management for Philippine sari-sari stores** — built for the rhythm of everyday retail.

[![Flutter](https://img.shields.io/badge/Flutter-3.24+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.5+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Android](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=white)](https://android.com)
[![SQLite](https://img.shields.io/badge/SQLite-Local%20Only-003B57?logo=sqlite&logoColor=white)](https://sqlite.org)
[![Tests](https://img.shields.io/badge/Tests-3,122%20lines-8A2BE2)](test/)
[![License](https://img.shields.io/badge/License-MIT-063A34)](LICENSE)

<a href="https://github.com/Johnmarkcamota07/TindaTrack/releases/latest"><img src="https://img.shields.io/badge/DOWNLOAD_APK-⬇️_11C9A0?style=for-the-badge&labelColor=11C9A0&color=063A34" alt="Download APK"></a>

---

## Why TindaTrack?

**Sari-sari stores** are the heartbeat of Philippine neighborhoods — small, family-run convenience stores that stock everything from sachet shampoo to canned goods, mobile load to fresh eggs. They operate on thin margins, cash-and-credit sales, and inventory that moves in units owners think in (boxes, dozens, packs) — not the base units computers prefer.

TindaTrack is built *for* this reality:

| Reality | How TindaTrack handles it |
|---------|---------------------------|
| **No reliable internet** | Pure local SQLite — zero network dependency for core POS |
| **Credit sales (utang)** | Customer ledgers, partial payments, due-date tracking built in |
| **Stock in "boxes of 12"** | Owner-defined unit conversions (`box = 12 piece`, `dozen = 12`) |
| **Thin margins, no room for errors** | Triple-layer negative-stock prevention (service + triggers + constraints) |
| **Owner wears every hat** | One screen, big tap targets, works on entry-level Android |
| **Power cuts, app crashes** | Every sale is atomic; restart and data is exactly as you left it |

---

## Screenshots

| Dashboard | POS (New Sale) | Products & Stock Alerts |
|:---:|:---:|:---:|
| ![Dashboard](docs/screenshots/dashboard.png) | ![POS](docs/screenshots/pos.png) | ![Products](docs/screenshots/products.png) |

| Reports & Analytics | Credit Ledger | Settings & Backup |
|:---:|:---:|:---:|
| ![Reports](docs/screenshots/reports.png) | ![Credit](docs/screenshots/credit.png) | ![Settings](docs/screenshots/settings.png) |

---

## Core Features

### 🛒 POS Checkout — Cash & Credit
- One-tap product search + scan (barcode)
- Real-time stock availability as you build the cart
- **Atomic transactions**: sale + stock deduction + credit update = all-or-nothing
- Credit customers: select → sale → auto-updates their balance
- Partial/full credit payments tracked with timestamps

### 📦 Inventory That Thinks in Your Units
- Define custom units per product: `1 box = 12 pcs`, `1 sack = 50 kg`
- Restock in boxes; stock tracked in base units automatically
- Every movement recorded: type, qty, reason, balance after
- Signed adjustments (distinct from restocks — crucial for threshold math)

### ⚠️ Low-Stock Warnings That Make Sense
- Per-product reorder level (owner-set, default 5)
- States: **In stock** · **Low stock** · **Out of stock** — color-coded everywhere
- Daily-deduplicated notifications (one reminder per day per product)
- Dashboard "Stock Alerts" card surfaces items needing restock *now*

### 💰 Credit / Utang Management
- Customer ledger with running balance (stored as integer centavos)
- Partial payments, multiple due dates, payment history
- Credit sale → instant balance update; payment → instant reduction
- No floating-point — ever. ₱1,250.50 = 125050 centavos.

### 📊 Reports & Purchase Suggestions
- **Sales today / 7 / 14 / 30 days** — cash, credit, transaction count
- **Best sellers** (by avg daily sales) & **Slow movers**
- **Inventory valuation** at cost & selling price
- **Deterministic purchase recommendations**:
  - Computes from *actual* sales history (no AI hallucination)
  - Honors your budget constraint (quantities adjust to fit)
  - Flags "Insufficient history" for new products — no fabricated predictions
  - Owner reviews & edits before ordering — advisory only

### 🔒 Data Integrity & Recovery
- **Inventory Integrity Check** (Settings): compares every stock level against its movement history, flags negatives or gaps
- **Backup / Restore**: export encrypted backup to device storage, verify integrity, restore on same device
- **12 defensive migrations** — schema evolves without data loss
- Foreign keys ON, CHECK constraints, unique indexes, triggers

### 🤖 Optional AI (Advisory Only)
- **Online**: Cloudflare Worker + Workers AI (free tier, daily cap)
- **Offline**: On-device Qwen 0.5B (491 MB, one-time download via Hugging Face)
- **Boundary**: AI *never* writes to DB, *never* auto-purchases, output validated by deterministic layer
- **Fallback**: If AI unavailable, deterministic explanations fill in — zero loss of function

---

## Architecture

```
lib/
├── core/
│   ├── theme/          # AppTheme — the visual language
│   ├── errors/         # StoreException — typed domain errors
│   ├── utils/          # UnitConversion, MoneyUtils (centavos)
│   └── di/             # Service locator (get_it)
├── data/
│   ├── database/       # SQLite schema (V12), migrations, triggers
│   ├── repositories/   # Product, Inventory, Sale, Customer, StockMovement
│   └── store_service.dart   # Single source of truth for mutations
├── domain/
│   └── entities/       # Product, Sale, Customer, Inventory, Movement...
└── presentation/
    ├── screens/        # Dashboard, POS, Products, Reports, Credit, Settings
    └── widgets/        # Reusable UI components
```

**Layer rule**: Presentation → StoreService (data) → SQLite. AI is isolated behind an adapter with a deterministic fallback.

---

## Color System (from the app)

| Role | Hex | Usage |
|------|-----|-------|
| Deep Green | `#063A34` | Primary, app bars, nav bar, primary buttons |
| Near-Black Green | `#082321` | Headlines, body text, selected nav |
| Mint | `#11C9A0` | Primary accent, FAB, selected indicator, links |
| Mint Light | `#DDF7EF` | AI cards, subtle backgrounds, success states |
| Canvas | `#F3F8F6` | Scaffold background |
| Ink | `#102C29` | Body text on light surfaces |
| Muted | `#6A817C` | Labels, hints, secondary text |
| Border | `#E3ECE8` | Card borders, dividers |
| Accent Orange | `#F0A34A` | Warnings, credit amounts, budget-overage |
| Error Red | `#C84444` | Destructive actions, out-of-stock, errors |

**Typography**: Poppins (headings) + Open Sans (body) — both bundled as assets.

---

## Getting Started

### Prerequisites
- Flutter SDK 3.24+
- Android Studio / VS Code with Flutter plugin
- Android device or emulator (minSdk 26 / Android 8.0)
- SQLite library on dev machine (`sqlite3.dll` on Windows, `libsqlite3` on Linux)

### Install & Run
**Source code is private (TindaTrack-Private).** Download the latest APK from the [public releases](https://github.com/Johnmarkcamota07/TindaTrack/releases/latest).

For contributors with access to the private repository:
```bash
git clone https://github.com/Johnmarkcamota07/TindaTrack-Private.git
cd TindaTrack-Private
flutter pub get
flutter run
```

### Run Tests
```bash
flutter test
```
> **Note**: Database tests use `sqflite_common_ffi` which needs the SQLite native library. If tests fail with `sqlite3.dll` / `libsqlite3` missing, install SQLite or copy `sqlite3.dll` next to the project.

---

### Offline (On-Device)
1. In app: Settings → AI Mode → "Offline (On-Device)"
2. Tap "Download Model" (≈491 MB, requires internet once)
3. Model verified by size + SHA-256, stored in app-private storage
4. Runs locally via `llamadart` — no network after download

---

## Project Plan Compliance

TindaTrack implements **all 16 functional requirements** (FR-01–FR-16) at or above their stated priorities, enforces **all 5 business rules**, and meets **8 of 9 NFRs** outright (NFR-02 confirmed on Oppo A3 & Infinix Note 40 Pro). The automated test suite (3,122 lines across 10 files) covers every plan test case plus backup/restore, budget-constrained suggestions, unit-conversion returns, and schema migrations.

| Area | Status |
|------|--------|
| FR-01–FR-08 (Must) | ✅ Fully implemented + tested |
| FR-09–FR-13 (Should) | ✅ Fully implemented + tested |
| FR-14–FR-16 (AI, Deferred) | ✅ Advisory-only with fallback |
| Business Rules (§7.1) | ✅ All five enforced |
| NFR-01–NFR-09 | ✅ 8/9 met (NFR-06 needs device measurement) |
| Plan TC-01–TC-08 | ✅ All covered by automated tests |

See [docs/TindaTrack_Plan_Compliance_Report.md](docs/TindaTrack_Plan_Compliance_Report.md) for full traceability.

---

## Known Gaps (Honest Disclosure)

| Feature | Status | Plan Reference |
|---------|--------|----------------|
| Owner PIN lock | Not implemented | §5.3 |
| Receipt OCR / scanning | Deferred | §4.3 |
| Voice input | Not implemented | §4.3 |
| Local AI integrated | Deterministic engine only; AI behind disabled flag | §9.2 |
| Multi-branch / cloud sync | Out of scope (single-store, offline-first) | §4.2 |

---

## Demo Script

For academic / stakeholder demos, see [DEMO_SCRIPT.md](DEMO_SCRIPT.md) — a 10-minute walkthrough covering Dashboard, POS (Cash & Credit), Returns/Refunds, Purchase Recommendations, and Backup/Restore with traceability to plan requirements and test cases.

---

## License

MIT — see [LICENSE](LICENSE).

---

## Acknowledgments

- **Flutter** & **Dart** teams for an exceptional framework
- **sqflite** / **sqflite_common_ffi** for rock-solid local persistence
- **fl_chart** for dashboard visualizations
- **llamadart** for on-device LLM inference
- **Workers AI** (Cloudflare) for the online AI path
- **Qwen** (Alibaba) for the open-weight offline model
- The sari-sari store owners who inspired every design decision


> *For the stores that never close.*
