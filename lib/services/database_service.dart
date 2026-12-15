import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/sgr_voucher.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _dbName = 'bonuri_sgr.db';
  static const _dbVersion = 1;
  static const _vouchersTable = 'vouchers';
  static const _customStoresTable = 'custom_stores';

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);
    _database = await openDatabase(
      fullPath,
      version: _dbVersion,
      onCreate: _onCreate,
    );
    return _database!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_vouchersTable (
        id TEXT PRIMARY KEY,
        storeName TEXT NOT NULL,
        amount REAL NOT NULL,
        issueDate TEXT NOT NULL,
        expiryDate TEXT NOT NULL,
        barcodeValue TEXT NOT NULL,
        barcodeType TEXT NOT NULL,
        imagePath TEXT,
        notes TEXT,
        isUsed INTEGER NOT NULL DEFAULT 0,
        usedAt TEXT,
        rawOcrText TEXT NOT NULL DEFAULT '',
        createdAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE $_customStoresTable (
        name TEXT PRIMARY KEY,
        createdAt TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_vouchers_expiry ON $_vouchersTable(expiryDate)',
    );
    await db.execute(
      'CREATE INDEX idx_vouchers_store ON $_vouchersTable(storeName)',
    );
  }

  Future<List<SgrVoucher>> getAllVouchers() async {
    final db = await database;
    final rows = await db.query(
      _vouchersTable,
      orderBy: 'expiryDate ASC, createdAt DESC',
    );
    return rows.map(SgrVoucher.fromMap).toList();
  }

  Future<SgrVoucher?> getVoucherById(String id) async {
    final db = await database;
    final rows = await db.query(
      _vouchersTable,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return SgrVoucher.fromMap(rows.first);
  }

  /// Caută în SQLite un bon existent cu același `barcodeValue` (nevid).
  Future<SgrVoucher?> findVoucherByBarcode(
    String barcodeValue, {
    String? excludeId,
  }) async {
    final normalized = barcodeValue.trim().toLowerCase();
    if (normalized.isEmpty) return null;

    final db = await database;
    final where = excludeId != null
        ? 'LOWER(TRIM(barcodeValue)) = ? AND id != ?'
        : 'LOWER(TRIM(barcodeValue)) = ?';
    final whereArgs = excludeId != null ? [normalized, excludeId] : [normalized];

    final rows = await db.query(
      _vouchersTable,
      where: where,
      whereArgs: whereArgs,
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return SgrVoucher.fromMap(rows.first);
  }

  Future<void> insertVoucher(SgrVoucher voucher) async {
    final db = await database;
    await db.insert(
      _vouchersTable,
      voucher.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateVoucher(SgrVoucher voucher) async {
    final db = await database;
    await db.update(
      _vouchersTable,
      voucher.toMap(),
      where: 'id = ?',
      whereArgs: [voucher.id],
    );
  }

  Future<void> deleteVoucher(String id) async {
    final db = await database;
    await db.delete(
      _vouchersTable,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteAllVouchers() async {
    final db = await database;
    await db.delete(_vouchersTable);
  }

  Future<List<String>> getCustomStores() async {
    final db = await database;
    final rows = await db.query(
      _customStoresTable,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map((r) => r['name'] as String).toList();
  }

  Future<void> addCustomStore(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final db = await database;
    await db.insert(
      _customStoresTable,
      {
        'name': trimmed,
        'createdAt': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> deleteAllCustomStores() async {
    final db = await database;
    await db.delete(_customStoresTable);
  }
}
