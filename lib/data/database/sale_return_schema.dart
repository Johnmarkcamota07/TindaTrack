import 'package:sqflite/sqflite.dart';

/// Call inside DatabaseHelper._createTables(db) and DatabaseHelper.onUpgrade
class SaleReturnSchema {
  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sale_returns (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL,
        customer_id INTEGER,
        reason TEXT NOT NULL,
        total_refund_centavos INTEGER NOT NULL CHECK (total_refund_centavos >= 0),
        cash_refund_centavos INTEGER NOT NULL DEFAULT 0 CHECK (cash_refund_centavos >= 0),
        credit_reversed_centavos INTEGER NOT NULL DEFAULT 0 CHECK (credit_reversed_centavos >= 0),
        created_at TEXT NOT NULL,
        FOREIGN KEY (sale_id) REFERENCES sales (id) ON DELETE RESTRICT,
        FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE RESTRICT
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sale_return_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        return_id INTEGER NOT NULL,
        sale_item_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        quantity INTEGER NOT NULL CHECK (quantity > 0),
        base_quantity INTEGER NOT NULL CHECK (base_quantity > 0),
        unit_price_centavos INTEGER NOT NULL CHECK (unit_price_centavos >= 0),
        subtotal_centavos INTEGER NOT NULL CHECK (subtotal_centavos >= 0),
        FOREIGN KEY (return_id) REFERENCES sale_returns (id) ON DELETE CASCADE,
        FOREIGN KEY (sale_item_id) REFERENCES sale_items (id) ON DELETE RESTRICT,
        FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE RESTRICT
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sale_returns_sale_id ON sale_returns(sale_id);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sale_return_items_sale_item_id ON sale_return_items(sale_item_id);',
    );
  }
}
