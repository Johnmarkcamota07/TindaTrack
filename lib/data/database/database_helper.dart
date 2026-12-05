import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  DatabaseHelper._internal() : _pathOverride = null;

  /// Opens the database at an explicit path. Used by automated tests.
  DatabaseHelper.atPath(String path) : _pathOverride = path;

  static final instance = DatabaseHelper._internal();
  factory DatabaseHelper() => instance;

  static const int schemaVersion = 13;

  final String? _pathOverride;
  Future<Database>? _opening;

  /// Cached so several screens asking at start-up share one open call.
  Future<Database> get database {
    final existing = _opening;
    if (existing != null) return existing;
    final opening = _open();
    _opening = opening;
    opening.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_opening, opening)) _opening = null;
      },
    );
    return opening;
  }

  /// Closes the connection. The next [database] call reopens the file.
  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening == null) return;
    try {
      final db = await opening;
      await db.close();
    } catch (_) {
      // Opening had already failed; there is nothing to close.
    }
  }

  Future<Database> _open() async {
    final path =
        _pathOverride ??
        join((await getApplicationDocumentsDirectory()).path, 'tindatrack.db');
    return openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final sql in schemaV2) {
          await db.execute(sql);
        }
        for (final sql in migrationV3) {
          await db.execute(sql);
        }
        for (final sql in migrationV4) {
          await db.execute(sql);
        }
        for (final sql in migrationV5) {
          await db.execute(sql);
        }
        for (final sql in migrationV6) {
          await db.execute(sql);
        }
        for (final sql in migrationV7) {
          await db.execute(sql);
        }
        await _syncReorderLevels(db);
        await db.execute(migrationV9.single);
        await db.execute(migrationV10.single);
        for (final sql in migrationV11) {
          await db.execute(sql);
        }
        for (final sql in migrationV12) {
          await db.execute(sql);
        }
        for (final sql in migrationV13) {
          await db.execute(sql);
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(settingsTable);
        }
        if (oldVersion < 3) {
          for (final sql in migrationV3) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 4) {
          for (final sql in migrationV4) {
            await db.execute(sql);
          }
        }
        // M5: notifications table. Run if upgrading from <5 OR if the table
        // doesn't exist (handles gap when oldVersion == 5 but migrationV5
        // was never applied, e.g., a v5 app that didn't include this migration).
        if (oldVersion < 5 || !await _hasTable(db, 'notifications')) {
          for (final sql in migrationV5) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 6) {
          for (final sql in migrationV6) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 7) {
          for (final sql in migrationV7) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 8) {
          if (!await _hasColumn(db, 'inventory', 'reorder_level')) {
            for (final sql in migrationV8) {
              await db.execute(sql);
            }
          }
          await _syncReorderLevels(db);
        }
        if (oldVersion < 9 &&
            !await _hasColumn(db, 'products', 'image_bytes')) {
          for (final sql in migrationV9) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 10) {
          await db.execute(migrationV10.single);
        }
        if (oldVersion < 11) {
          for (final sql in migrationV11) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 12) {
          for (final sql in migrationV12) {
            await db.execute(sql);
          }
        }
        if (oldVersion < 13) {
          for (final sql in migrationV13) {
            await db.execute(sql);
          }
        }
      },
    );
  }

  Future<bool> _hasColumn(
    DatabaseExecutor db,
    String table,
    String column,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    return columns.any((entry) => entry['name'] == column);
  }

  Future<bool> _hasTable(DatabaseExecutor db, String table) async {
    final result = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
      [table],
    );
    return result.isNotEmpty;
  }

  Future<void> _syncReorderLevels(DatabaseExecutor db) async {
    // v7's product column and the inventory copy can both contain values from
    // previous releases. Keep an explicit product value when it differs from
    // the migration default; otherwise preserve an owner-set inventory value.
    await db.execute('''
      UPDATE products
      SET reorder_level = COALESCE((
        SELECT CASE WHEN products.reorder_level != 5
                    THEN products.reorder_level
                    ELSE inventory.reorder_level END
        FROM inventory WHERE inventory.product_id = products.id
      ), products.reorder_level)
    ''');
    await db.execute('''
      UPDATE inventory
      SET reorder_level = COALESCE((
        SELECT products.reorder_level FROM products
        WHERE products.id = inventory.product_id
      ), inventory.reorder_level)
    ''');
  }

  static const String settingsTable =
      'CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)';

  /// The original schema. Kept verbatim so upgrades can be tested.
  static const List<String> schemaV2 = [
    '''CREATE TABLE products(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      barcode TEXT UNIQUE,
      name TEXT NOT NULL,
      category TEXT NOT NULL DEFAULT 'General',
      cost_price_cents INTEGER NOT NULL DEFAULT 0,
      selling_price_cents INTEGER NOT NULL DEFAULT 0,
      unit_type TEXT NOT NULL DEFAULT 'piece',
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL)''',
    '''CREATE TABLE inventory(
      product_id INTEGER PRIMARY KEY,
      current_stock_quantity INTEGER NOT NULL DEFAULT 0,
      last_restock_quantity INTEGER NOT NULL DEFAULT 0,
      reorder_level INTEGER NOT NULL DEFAULT 5 CHECK(reorder_level >= 0),
      updated_at TEXT NOT NULL,
      FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE CASCADE)''',
    '''CREATE TABLE customers(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      contact_number TEXT,
      current_credit_cents INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL)''',
    '''CREATE TABLE sales(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      receipt_number TEXT NOT NULL UNIQUE,
      total_amount_cents INTEGER NOT NULL,
      payment_type TEXT NOT NULL,
      customer_id INTEGER,
      created_at TEXT NOT NULL,
      FOREIGN KEY(customer_id) REFERENCES customers(id) ON DELETE SET NULL)''',
    '''CREATE TABLE sale_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER NOT NULL,
      product_id INTEGER NOT NULL,
      quantity INTEGER NOT NULL,
      unit_price_cents INTEGER NOT NULL,
      subtotal_cents INTEGER NOT NULL,
      FOREIGN KEY(sale_id) REFERENCES sales(id) ON DELETE CASCADE,
      FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE RESTRICT)''',
    '''CREATE TABLE stock_movements(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL,
      movement_type TEXT NOT NULL,
      quantity INTEGER NOT NULL,
      reference_quantity INTEGER,
      notes TEXT,
      created_at TEXT NOT NULL,
      FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE CASCADE)''',
    '''CREATE TABLE credit_transactions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      customer_id INTEGER NOT NULL,
      sale_id INTEGER,
      transaction_type TEXT NOT NULL,
      amount_cents INTEGER NOT NULL,
      balance_after_cents INTEGER NOT NULL,
      notes TEXT,
      created_at TEXT NOT NULL,
      FOREIGN KEY(customer_id) REFERENCES customers(id) ON DELETE CASCADE,
      FOREIGN KEY(sale_id) REFERENCES sales(id) ON DELETE SET NULL)''',
    settingsTable,
  ];

  /// M2.10: unit conversions, richer movement records, and database-level
  /// protection against negative stock.
  static const List<String> migrationV3 = [
    '''CREATE TABLE product_units(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL,
      unit_name TEXT NOT NULL,
      base_qty INTEGER NOT NULL CHECK(base_qty >= 1),
      created_at TEXT NOT NULL,
      UNIQUE(product_id, unit_name),
      FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE CASCADE)''',
    'ALTER TABLE stock_movements ADD COLUMN entered_quantity INTEGER',
    'ALTER TABLE stock_movements ADD COLUMN entered_unit TEXT',
    'ALTER TABLE stock_movements ADD COLUMN balance_after INTEGER',
    '''UPDATE stock_movements
       SET entered_quantity = ABS(quantity),
           entered_unit = (SELECT unit_type FROM products WHERE products.id = stock_movements.product_id)
       WHERE entered_quantity IS NULL''',
    '''CREATE TRIGGER trg_inventory_no_negative_update
       BEFORE UPDATE OF current_stock_quantity ON inventory
       WHEN NEW.current_stock_quantity < 0
       BEGIN SELECT RAISE(ABORT, 'Stock cannot go below zero.'); END''',
    '''CREATE TRIGGER trg_inventory_no_negative_insert
       BEFORE INSERT ON inventory
       WHEN NEW.current_stock_quantity < 0
       BEGIN SELECT RAISE(ABORT, 'Stock cannot go below zero.'); END''',
    '''CREATE TRIGGER trg_movement_not_zero
       BEFORE INSERT ON stock_movements
       WHEN NEW.quantity = 0
       BEGIN SELECT RAISE(ABORT, 'A stock movement cannot be zero.'); END''',
  ];

  /// Sale returns use the same cents-based schema as the POS and restore
  /// quantity through the inventory and stock movement tables.
  static const List<String> migrationV4 = [
    'ALTER TABLE sales ADD COLUMN status TEXT NOT NULL DEFAULT \'completed\'',
    'ALTER TABLE sale_items ADD COLUMN unit_name TEXT',
    'ALTER TABLE sale_items ADD COLUMN conversion_factor INTEGER NOT NULL DEFAULT 1',
    '''CREATE TABLE sale_returns(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER NOT NULL,
      customer_id INTEGER,
      reason TEXT NOT NULL,
      total_refund_centavos INTEGER NOT NULL CHECK(total_refund_centavos >= 0),
      cash_refund_centavos INTEGER NOT NULL DEFAULT 0 CHECK(cash_refund_centavos >= 0),
      credit_reversed_centavos INTEGER NOT NULL DEFAULT 0 CHECK(credit_reversed_centavos >= 0),
      created_at TEXT NOT NULL,
      FOREIGN KEY(sale_id) REFERENCES sales(id) ON DELETE RESTRICT,
      FOREIGN KEY(customer_id) REFERENCES customers(id) ON DELETE RESTRICT)''',
    '''CREATE TABLE sale_return_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      return_id INTEGER NOT NULL,
      sale_item_id INTEGER NOT NULL,
      product_id INTEGER NOT NULL,
      quantity INTEGER NOT NULL CHECK(quantity > 0),
      base_quantity INTEGER NOT NULL CHECK(base_quantity > 0),
      unit_price_centavos INTEGER NOT NULL CHECK(unit_price_centavos >= 0),
      subtotal_centavos INTEGER NOT NULL CHECK(subtotal_centavos >= 0),
      FOREIGN KEY(return_id) REFERENCES sale_returns(id) ON DELETE CASCADE,
      FOREIGN KEY(sale_item_id) REFERENCES sale_items(id) ON DELETE RESTRICT,
      FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE RESTRICT)''',
    'CREATE INDEX idx_sale_returns_sale_id ON sale_returns(sale_id)',
    'CREATE INDEX idx_sale_return_items_sale_item_id ON sale_return_items(sale_item_id)',
  ];

  /// M4.1: Daily notification system with deduplication and threshold
  /// re-evaluation support.
  static const List<String> migrationV5 = [
    '''CREATE TABLE notifications(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL,
      warning_type TEXT NOT NULL CHECK (warning_type IN ('low_stock', 'out_of_stock')),
      status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'resolved', 'dismissed')),
      issued_date TEXT NOT NULL,
      deduplication_key TEXT NOT NULL,
      resolved_at TEXT,
      created_at TEXT NOT NULL,
      FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE)''',
    'CREATE UNIQUE INDEX idx_notifications_dedup ON notifications(deduplication_key)',
    'CREATE INDEX idx_notifications_product_status ON notifications(product_id, status)',
    '''INSERT OR IGNORE INTO settings (key, value) VALUES
      ('recommendation_period_days', '14'),
      ('recommendation_lead_time_days', '7'),
      ('recommendation_safety_stock_days', '3'),
      ('recommendation_min_history_days', '3'),
      ('purchase_budget_cents', '500000'),
      ('ai_assistance_enabled', '0')''',
  ];

  /// M4.2: Purchase price history for accurate recommendation costing.
  static const List<String> migrationV6 = [
    '''CREATE TABLE purchase_price_history(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL,
      purchase_price_cents INTEGER NOT NULL CHECK(purchase_price_cents >= 0),
      unit_name TEXT NOT NULL,
      quantity INTEGER NOT NULL CHECK(quantity > 0),
      source TEXT NOT NULL DEFAULT 'manual',  -- 'manual', 'receipt_ocr', 'supplier'
      notes TEXT,
      created_at TEXT NOT NULL,
      FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE)''',
    'CREATE INDEX idx_purchase_price_product ON purchase_price_history(product_id, created_at DESC)',
  ];

  /// v7: Owner-configurable per-product reorder level replaces the
  /// percentage-based threshold. Existing products default to 5.
  static const List<String> migrationV7 = [
    'ALTER TABLE products ADD COLUMN reorder_level INTEGER NOT NULL DEFAULT 5 CHECK(reorder_level >= 0)',
  ];

  /// v8: Add reorder_level to inventory table for denormalized access
  /// (joined in product queries). Existing inventory records default to 5.
  static const List<String> migrationV8 = [
    'ALTER TABLE inventory ADD COLUMN reorder_level INTEGER NOT NULL DEFAULT 5 CHECK(reorder_level >= 0)',
  ];

  /// v9: Optional compressed product photos stored with the product record.
  static const List<String> migrationV9 = [
    'ALTER TABLE products ADD COLUMN image_bytes BLOB',
  ];

  /// v10: Normalize return movement enum names written by older releases.
  static const List<String> migrationV10 = [
    "UPDATE stock_movements SET movement_type = 'return_' WHERE movement_type = 'return'",
  ];

  /// v11: indexes for date-window reports and transaction-history joins.
  static const List<String> migrationV11 = [
    'CREATE INDEX IF NOT EXISTS idx_sales_created_at ON sales(created_at)',
    'CREATE INDEX IF NOT EXISTS idx_sales_created_payment ON sales(created_at, payment_type)',
    'CREATE INDEX IF NOT EXISTS idx_sale_items_sale_product ON sale_items(sale_id, product_id)',
    'CREATE INDEX IF NOT EXISTS idx_sale_items_product_sale ON sale_items(product_id, sale_id)',
    'CREATE INDEX IF NOT EXISTS idx_sale_returns_created_at ON sale_returns(created_at)',
    'CREATE INDEX IF NOT EXISTS idx_sale_return_items_return_product ON sale_return_items(return_id, product_id)',
    'CREATE INDEX IF NOT EXISTS idx_sale_return_items_product_return ON sale_return_items(product_id, return_id)',
    'CREATE INDEX IF NOT EXISTS idx_credit_transactions_customer_type_date ON credit_transactions(customer_id, transaction_type, created_at)',
  ];

  /// v12: snapshots for user-requested removal of live records.
  static const List<String> migrationV12 = [
    '''CREATE TABLE record_archive(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      record_type TEXT NOT NULL,
      record_id TEXT NOT NULL,
      summary TEXT NOT NULL,
      data_json TEXT NOT NULL,
      archived_at TEXT NOT NULL)''',
    'CREATE INDEX idx_record_archive_type_date ON record_archive(record_type, archived_at DESC)',
  ];

  /// v13: sync outbox. Records queued locally while offline and drained to
  /// the server when connectivity returns.
  static const List<String> migrationV13 = [
    '''CREATE TABLE sync_outbox(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      record_type TEXT NOT NULL,
      local_record_id TEXT NOT NULL,
      operation TEXT NOT NULL CHECK(operation IN ('upsert','delete')),
      payload_json TEXT NOT NULL,
      device_uuid TEXT NOT NULL,
      created_at TEXT NOT NULL,
      synced_at TEXT,
      attempts INTEGER NOT NULL DEFAULT 0,
      last_error TEXT,
      UNIQUE(record_type, local_record_id, operation))''',
    'CREATE INDEX idx_sync_outbox_pending ON sync_outbox(synced_at, created_at)',
  ];
}
