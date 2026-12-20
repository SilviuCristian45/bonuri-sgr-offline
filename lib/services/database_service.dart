import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/sgr_voucher.dart';

/// Stratul de persistență locală SQLite (`bonuri_sgr.db`, schema v4).
///
/// Gestionează trei tabele:
/// - `vouchers` — toate bonurile SGR (inclusiv cele din coșul de gunoi cu `deletedAt != null`);
/// - `custom_stores` — magazine personalizate introduse de utilizator (folosite la autocomplete și OCR).
/// - `monthly_scans` — scanări gratuite consumate în fiecare lună calendaristică.
///
/// La adăugarea unei coloane noi în `vouchers`:
/// 1. Crește `_dbVersion` (ex. `2` -> `3`);
/// 2. Adaugă coloana atât în `_onCreate` (pentru instalări noi), cât și în `_onUpgrade` (`if (oldVersion < 3)`).
class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _dbName = 'bonuri_sgr.db';
  static const _dbVersion = 4;
  static const _vouchersTable = 'vouchers';
  static const _customStoresTable = 'custom_stores';
  static const _monthlyScansTable = 'monthly_scans';

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, _dbName);
    _database = await openDatabase(
      fullPath,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _database!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_vouchersTable (
        id TEXT PRIMARY KEY,
        storeName TEXT NOT NULL,
        branchLocation TEXT,
        amount REAL NOT NULL,
        issueDate TEXT NOT NULL,
        expiryDate TEXT NOT NULL,
        barcodeValue TEXT NOT NULL,
        barcodeType TEXT NOT NULL,
        imagePath TEXT,
        notes TEXT,
        isUsed INTEGER NOT NULL DEFAULT 0,
        usedAt TEXT,
        deletedAt TEXT,
        rawOcrText TEXT NOT NULL DEFAULT '',
        createdAt TEXT NOT NULL,
        updatedAt TEXT,
        imageBlobId TEXT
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
    await _createMonthlyScansTable(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE $_vouchersTable ADD COLUMN branchLocation TEXT',
      );
      await db.execute(
        'ALTER TABLE $_vouchersTable ADD COLUMN deletedAt TEXT',
      );
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE $_vouchersTable ADD COLUMN updatedAt TEXT',
      );
      await db.execute(
        'ALTER TABLE $_vouchersTable ADD COLUMN imageBlobId TEXT',
      );
      await db.execute(
        'UPDATE $_vouchersTable SET updatedAt = createdAt WHERE updatedAt IS NULL',
      );
    }
    if (oldVersion < 4) {
      await _createMonthlyScansTable(db);
    }
  }

  Future<void> _createMonthlyScansTable(Database db) => db.execute('''
    CREATE TABLE $_monthlyScansTable (
      month INTEGER PRIMARY KEY,
      count INTEGER NOT NULL
    )
  ''');

  Future<int> monthlyScanCount(int month) async {
    final db = await database;
    final rows = await db.query(
      _monthlyScansTable,
      columns: ['count'],
      where: 'month = ?',
      whereArgs: [month],
    );
    return rows.isEmpty ? 0 : rows.single['count'] as int;
  }

  Future<bool> tryRecordMonthlyScan(int month, int limit) async {
    final db = await database;
    return db.transaction((transaction) async {
      await transaction.insert(_monthlyScansTable, {
        'month': month,
        'count': 0,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final updated = await transaction.rawUpdate(
        'UPDATE $_monthlyScansTable SET count = count + 1 WHERE month = ? AND count < ?',
        [month, limit],
      );
      return updated == 1;
    });
  }

  /// Returnează toate bonurile. Implicit exclude coșul de gunoi (`deletedAt IS NULL`).
  Future<List<SgrVoucher>> getAllVouchers({bool includeDeleted = false}) async {
    final db = await database;
    final rows = await db.query(
      _vouchersTable,
      where: includeDeleted ? null : 'deletedAt IS NULL',
      orderBy: 'expiryDate ASC, createdAt DESC',
    );
    return rows.map(SgrVoucher.fromMap).toList();
  }

  /// Returnează bonurile aflate în coșul de gunoi („Șterse recent”), cele mai recente primele.
  Future<List<SgrVoucher>> getDeletedVouchers() async {
    final db = await database;
    final rows = await db.query(
      _vouchersTable,
      where: 'deletedAt IS NOT NULL',
      orderBy: 'deletedAt DESC',
    );
    return rows.map(SgrVoucher.fromMap).toList();
  }

  /// Marchează bonul ca șters temporar (soft-delete); imaginea de pe disc se păstrează până la purjare.
  Future<void> softDeleteVoucher(String id, DateTime deletedAt) async {
    final db = await database;
    final iso = deletedAt.toUtc().toIso8601String();
    await db.update(
      _vouchersTable,
      {
        'deletedAt': iso,
        'updatedAt': iso,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Scoate un bon din coșul de gunoi (`deletedAt = NULL`).
  Future<void> restoreVoucher(String id) async {
    final db = await database;
    await db.update(
      _vouchersTable,
      {
        'deletedAt': null,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Șterge definitiv bonurile aflate în coșul de gunoi mai vechi de [cutoff]
  /// și returnează lista lor pentru curățarea imaginilor de pe disc.
  Future<List<SgrVoucher>> purgeExpiredDeletedVouchers(DateTime cutoff) async {
    final db = await database;
    final rows = await db.query(
      _vouchersTable,
      where: 'deletedAt IS NOT NULL',
    );
    final expired = rows
        .map(SgrVoucher.fromMap)
        .where((v) => v.deletedAt != null && v.deletedAt!.isBefore(cutoff))
        .toList();

    for (final v in expired) {
      await db.delete(
        _vouchersTable,
        where: 'id = ?',
        whereArgs: [v.id],
      );
    }
    return expired;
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
  ///
  /// Comparația ignoră majusculele și **toate** spațiile (OCR-ul poate insera spații
  /// în mijlocul codului). Implicit caută doar bonurile active (care nu sunt în coș);
  /// cu [onlyDeleted] = `true` caută exclusiv în „Șterse recent”.
  Future<SgrVoucher?> findVoucherByBarcode(
    String barcodeValue, {
    String? excludeId,
    bool onlyDeleted = false,
  }) async {
    final normalized =
        barcodeValue.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    if (normalized.isEmpty) return null;

    final db = await database;
    final clauses = <String>[
      "REPLACE(REPLACE(REPLACE(LOWER(barcodeValue), ' ', ''), char(9), ''), char(10), '') = ?",
      onlyDeleted ? 'deletedAt IS NOT NULL' : 'deletedAt IS NULL',
    ];
    final whereArgs = <Object>[normalized];
    if (excludeId != null) {
      clauses.add('id != ?');
      whereArgs.add(excludeId);
    }

    final rows = await db.query(
      _vouchersTable,
      where: clauses.join(' AND '),
      whereArgs: whereArgs,
      orderBy: onlyDeleted ? 'deletedAt DESC' : null,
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
