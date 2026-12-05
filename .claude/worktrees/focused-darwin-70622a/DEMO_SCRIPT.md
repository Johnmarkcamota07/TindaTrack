# TindaTrack Academic Demonstration Script

**Prepared for:** Project Instructor / Academic Evaluator
**Project:** TindaTrack — Offline-First POS & Inventory Management for Sari-Sari Stores
**Version:** 1.3 (M5 Build)
**Presenters:** John Mark M. Camota & Cydrex Niño M. Siton
**Date:** 2026-11-25

---

## Demo Overview (10 Minutes)

| Segment | Duration | What You'll See |
|---------|----------|-----------------|
| 1. Dashboard & Home Screen | 2 min | Metrics, low-stock alerts, recent sales |
| 2. POS Sale (Cash & Credit) | 2 min | Cart, stock deduction, atomic transaction |
| 3. Sales Return & Refund | 2 min | Original-price refund, stock restoration, credit reversal |
| 4. Purchase Recommendations | 2 min | Deterministic ADS engine, budget constraint |
| 5. Backup/Restore & Integrity | 2 min | Export backup, restore, integrity check |

---

## Segment 1: Dashboard & Home Screen (2 minutes)

**Goal:** Show the owner's daily view — key metrics and warnings.

**Steps:**
1. Launch app on Android device.
2. Observe home screen: "Good day, store owner" with date.
3. Three metric cards: Cash sales today, Outstanding utang (credit), Low stock items.
4. Stock alerts card: If products below threshold, shows warning (e.g., "Sardines 155g is almost out — 3 left · warn at 5").
5. Quick actions: New sale, Add product, Add customer.
6. Recent sales list: Receipt number, payment type, time, total.
7. Tap "Settings" → "Inventory integrity check" → run verification → "No issues found."

**What this demonstrates:**
- Offline-first dashboard with real-time data
- Low-stock threshold warnings (FR-12, FR-13)
- Home-screen notification area (FR-13)
- Daily dedup (FR-14 — at most one reminder per day)

---

## Segment 2: POS Sale — Cash & Credit (2 minutes)

**Goal:** Complete a sale with stock deduction and credit tracking.

**Steps:**
1. Tap "POS" tab → "New sale".
2. Search product (e.g., "Sardines 155g"). Tap `+` to add 2 units.
3. Observe stock availability decreases as cart increases (cannot oversell — TC-02).
4. Tap "Choose credit customer" → select "Juan Dela Cruz" (or create one).
5. Payment type switches to "Credit".
6. Tap "Complete sale" → toast "Sale recorded successfully."
7. Return to dashboard → "Outstanding utang" increased by sale total.
8. Repeat with cash sale → "Cash sales today" increased.

**What this demonstrates:**
- Atomic sales-to-stock transaction (FR-03, NFR-05)
- Stock cannot go below zero (FR-06)
- Credit sale linked to customer (FR-04)
- Integer minor units (centavos) — no floating-point (Section 6.3)

---

## Segment 3: Sales Return & Refund (M3.10) (2 minutes)

**Goal:** Show completed sale correction — refund + stock restoration without corruption.

**Steps:**
1. From dashboard "Recent sales", tap a completed cash sale receipt.
2. Return dialog opens showing original receipt items with quantities.
3. Adjust return quantity with `+`/`-` buttons (bounded by remaining returnable qty — 3.10.3, 3.10.4).
4. Select return reason from preset list ("Damaged / Defective", etc.) — 3.10.9.
5. Observe "Total Refund / Reversal" computes live from original sale prices — 3.10.6.
6. Tap "Confirm Return" → toast confirmation.
7. Return to dashboard → stock restored, sale status shows "partially_returned" or "returned".
8. Repeat with a credit sale → observe credit balance reversed; excess refund shown as cash if applicable — 3.10.7, 3.10.8.

**What this demonstrates:**
- All 10 M3.10 tasks implemented
- Original-price refunds (not current prices)
- Stock restoration via `stock_movements` type `'return'` (3.10.5)
- Reason + timestamp recorded (3.10.9)
- Atomic transaction: return + refund + stock restore commit together (Section 10.2)

---

## Segment 4: Purchase Recommendations (M4) (2 minutes)

**Goal:** Show deterministic purchase suggestions from actual sales history.

**Steps:**
1. Tap "Reports" or navigate to recommendations (if UI added).
2. Set analysis period: 7 / 14 / 30 days (default 14).
3. Set budget (default ₱5,000).
4. Observe suggestions ranked by urgency:
   - Product name, current stock, warning level, ADS (avg daily sales), suggested qty, estimated cost.
   - "Insufficient history" badge for new products — no fabricated predictions (TC-12).
5. Change budget below total → watch suggested quantities adjust to fit (TC-13).
6. Observe total estimated cost vs. budget (red if over).

**What this demonstrates:**
- ADS calculation from real sales history (FR-15, FR-16)
- 7/14/30-day windows (FR-17)
- Budget constraint (FR-20)
- Owner can edit quantities — advisory only, no auto-ordering (FR-21)
- No AI decides quantities; deterministic engine only (Section 9.2)

---

## Segment 5: Backup, Restore & Integrity (TC-15) (2 minutes)

**Goal:** Show data recovery and integrity verification.

**Steps:**
1. Tap "Settings" → "Inventory integrity check" → "Run verification".
2. Observe "No issues found" (or list of issues with product names).
3. Tap "Backup & Restore" → "Create backup" → file saved to device storage.
4. Make a test change (add a product or record a sale).
5. Tap "Restore backup" → select backup file → confirmation dialog.
6. Verify test change is reverted; original data restored.
7. Observe "Data restored successfully" message.

**What this demonstrates:**
- Backup/export mechanism (Section 10.4)
- Backup integrity validation
- Restoration on same device
- Device-loss risk documented (Section 10.4)

---

## Traceability Matrix: Plan → Demo

| Plan Requirement | Demo Segment | Test Case |
|-----------------|--------------|-----------|
| FR-03 Cash sale atomic | Segment 2 | TC-01 |
| FR-04 Credit sale | Segment 2 | TC-08 |
| FR-05 Partial payment | Segment 2 | TC-08 |
| FR-06 Negative stock prevention | Segment 2 | TC-02 |
| FR-07 Returns + stock restoration | Segment 3 | TC-09 |
| FR-09 Default 10% threshold | Segment 1 | TC-03 |
| FR-12 Low-stock warning | Segment 1 | TC-06 |
| FR-14 Daily dedup notification | Segment 1 | TC-06 |
| FR-15 Sales summaries | Segment 1 | — |
| FR-16 Best/slow movers | Segment 4 | TC-11, TC-12 |
| FR-18 Purchase suggestions | Segment 4 | TC-11 |
| FR-20 Budget constraint | Segment 4 | TC-13 |
| FR-24 Unit conversion | Segment 2 | TC-10 |
| TC-15 Backup/restore | Segment 5 | TC-15 |
| TC-16 AI fallback | Segment 4 | TC-16 |

---

## Known Limitations (to disclose)

| Limitation | Status | Plan Reference |
|------------|--------|----------------|
| Owner PIN not implemented | Settings page shows "PIN access not implemented" | Section 5.3 |
| Receipt scanning/OCR deferred | Settings page shows "Deferred in project plan" | Section 4.3 |
| Voice input optional | Not implemented | Section 4.3 |
| Local AI not integrated | Deterministic engine only; AI behind disabled flag | Section 9.2 |
| Multi-branch/cloud sync out of scope | Single-store, offline-first | Section 4.2 |

---

## Instructor Evaluation Criteria (Section 18.1)

| Area | Criterion | Demo Evidence |
|------|-----------|---------------|
| Core POS | Cash + credit sales persist correctly | Segment 2 |
| Inventory | Stock movements, restocks, adjustments consistent | Segment 2, 3 |
| Early warnings | Threshold works from latest restock | Segment 1 |
| Notification cadence | One reminder per day, no duplicates | Segment 1 |
| Sales insights | Best/slow seller views from transactions | Segment 4 |
| Purchasing assistance | Editable suggestions within budget | Segment 4 |
| AI safety | Advisory only, owner-reviewed, no auto-mutation | Segment 4 |
| Offline use | Core workflows without internet | Segment 2 |
| Data recovery | Backup restores successfully | Segment 5 |
| Academic demonstration | Team explains architecture and decisions | This script |

---

## Emergency Fallbacks

| If this fails... | Do this instead... |
|------------------|-------------------|
| Device won't boot app | Run `flutter run` from VS Code; show logs |
| Backup/restore fails | Show SQLite file in device file manager manually |
| Recommendations empty | Insert test sales data via console first |
| Credit balance wrong | Verify `credit_transactions` table directly |
| UI not rendering | Show test results (`flutter test`) as evidence |

---

**End of Demo Script**