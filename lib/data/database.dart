import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/offer.dart';
import '../models/price_point.dart';
import '../models/product.dart';

class AppDatabase {
  static const _dbName = 'fiyat_takip.db';
  static const _dbVersion = 1;
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, _dbName);
    _db = await openDatabase(path, version: _dbVersion, onCreate: _onCreate);
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        target_price REAL,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE offers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        source TEXT NOT NULL,
        title TEXT NOT NULL,
        url TEXT NOT NULL,
        seller TEXT,
        active INTEGER NOT NULL DEFAULT 1,
        last_price REAL,
        currency TEXT NOT NULL DEFAULT 'TRY',
        last_checked_at TEXT,
        FOREIGN KEY(product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE price_history(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        offer_id INTEGER NOT NULL,
        price REAL NOT NULL,
        currency TEXT NOT NULL DEFAULT 'TRY',
        checked_at TEXT NOT NULL,
        FOREIGN KEY(offer_id) REFERENCES offers(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE alerts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        offer_id INTEGER,
        reason TEXT NOT NULL,
        sent_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_offers_product ON offers(product_id)');
    await db.execute('CREATE INDEX idx_history_offer_time ON price_history(offer_id, checked_at)');
  }

  // Products
  Future<int> insertProduct(Product product) async {
    final db = await database;
    return db.insert('products', product.toMap()..remove('id'));
  }

  Future<List<Product>> getProducts({bool? activeOnly}) async {
    final db = await database;
    final where = activeOnly == null ? null : 'active = ?';
    final args = activeOnly == null ? null : [activeOnly ? 1 : 0];
    final rows = await db.query('products', where: where, whereArgs: args, orderBy: 'created_at DESC');
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> getProduct(int id) async {
    final db = await database;
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  Future<void> updateProduct(Product product) async {
    final db = await database;
    await db.update('products', product.toMap()..remove('id'), where: 'id = ?', whereArgs: [product.id]);
  }

  Future<void> setProductActive(int id, bool active) async {
    final db = await database;
    await db.update('products', {'active': active ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteProduct(int id) async {
    final db = await database;
    await db.delete('price_history', where: 'offer_id IN (SELECT id FROM offers WHERE product_id = ?)', whereArgs: [id]);
    await db.delete('offers', where: 'product_id = ?', whereArgs: [id]);
    await db.delete('alerts', where: 'product_id = ?', whereArgs: [id]);
    await db.delete('products', where: 'id = ?', whereArgs: [id]);
  }

  // Offers
  Future<int> insertOffer(Offer offer) async {
    final db = await database;
    return db.insert('offers', offer.toMap()..remove('id'));
  }

  Future<List<Offer>> getOffersForProduct(int productId, {bool activeOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'offers',
      where: activeOnly ? 'product_id = ? AND active = 1' : 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'last_price IS NULL, last_price ASC',
    );
    return rows.map(Offer.fromMap).toList();
  }

  Future<void> updateOffer(Offer offer) async {
    final db = await database;
    await db.update('offers', offer.toMap()..remove('id'), where: 'id = ?', whereArgs: [offer.id]);
  }

  Future<void> setOfferActive(int id, bool active) async {
    final db = await database;
    await db.update('offers', {'active': active ? 1 : 0}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteOffer(int id) async {
    final db = await database;
    await db.delete('price_history', where: 'offer_id = ?', whereArgs: [id]);
    await db.delete('offers', where: 'id = ?', whereArgs: [id]);
  }

  // Price history
  Future<int> insertPricePoint(PricePoint point) async {
    final db = await database;
    return db.insert('price_history', point.toMap()..remove('id'));
  }

  Future<List<PricePoint>> getHistoryForOffer(int offerId, {int? limit}) async {
    final db = await database;
    final rows = await db.query('price_history', where: 'offer_id = ?', whereArgs: [offerId], orderBy: 'checked_at DESC', limit: limit);
    return rows.map(PricePoint.fromMap).toList();
  }

  Future<double?> minPriceForProduct(int productId, {int? days}) async {
    final db = await database;
    final args = <Object>[productId];
    var timeFilter = '';
    if (days != null) {
      final since = DateTime.now().subtract(Duration(days: days)).toIso8601String();
      timeFilter = 'AND h.checked_at >= ?';
      args.add(since);
    }
    final rows = await db.rawQuery('''
      SELECT MIN(h.price) as m
      FROM price_history h
      JOIN offers o ON o.id = h.offer_id
      WHERE o.product_id = ? $timeFilter
    ''', args);
    final v = rows.first['m'];
    if (v == null) return null;
    return (v as num).toDouble();
  }

  Future<List<Map<String, Object?>>> getRecentHistoryForProduct(int productId, {int limit = 50}) async {
    final db = await database;
    return db.rawQuery('''
      SELECT h.price, h.currency, h.checked_at, o.source, o.title
      FROM price_history h
      JOIN offers o ON o.id = h.offer_id
      WHERE o.product_id = ?
      ORDER BY h.checked_at DESC
      LIMIT ?
    ''', [productId, limit]);
  }

  // Alerts / dedupe
  Future<void> insertAlert({required int productId, int? offerId, required String reason}) async {
    final db = await database;
    await db.insert('alerts', {
      'product_id': productId,
      'offer_id': offerId,
      'reason': reason,
      'sent_at': DateTime.now().toIso8601String(),
    });
  }

  Future<DateTime?> lastAlertTime({required int productId, required String reason, int? offerId}) async {
    final db = await database;
    final rows = await db.query(
      'alerts',
      columns: ['sent_at'],
      where: offerId == null ? 'product_id = ? AND reason = ?' : 'product_id = ? AND reason = ? AND offer_id = ?',
      whereArgs: offerId == null ? [productId, reason] : [productId, reason, offerId],
      orderBy: 'sent_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.parse(rows.first['sent_at'] as String);
  }
}
