/// Local Database Persistence Layer
/// 
/// Saves transactions and session data locally using SQLite
/// Syncs with backend PostgreSQL via WebSocket
/// Provides offline support and transaction history
library;

import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  late Database _db;
  bool _isInitialized = false;

  factory DatabaseService() {
    return _instance;
  }

  DatabaseService._internal();

  bool get isInitialized => _isInitialized;

  /// Initialize database
  Future<void> initialize() async {
    if (_isInitialized) return;

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'aelyx_charging.db');

    _db = await openDatabase(
      path,
      version: 1,
      onCreate: _createTables,
      onUpgrade: _upgradeTables,
    );

    _isInitialized = true;
    print('✅ Database initialized: $path');
  }

  /// Create database tables
  Future<void> _createTables(Database db, int version) async {
    // Transactions table
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        device_id TEXT NOT NULL,
        tx_hash TEXT UNIQUE,
        block_number INTEGER,
        status TEXT,
        amount REAL,
        energy_kwh REAL,
        payment_pol REAL,
        gas_used INTEGER,
        timestamp TEXT,
        synced_to_backend INTEGER DEFAULT 0,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    // Sessions table
    await db.execute('''
      CREATE TABLE sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        device_id TEXT NOT NULL,
        start_time TEXT,
        end_time TEXT,
        status TEXT,
        total_energy_kwh REAL,
        total_cost REAL,
        tx_hash TEXT,
        synced_to_backend INTEGER DEFAULT 0,
        created_at TEXT
      )
    ''');

    // Charger readings table (for sensor data logging)
    await db.execute('''
      CREATE TABLE charger_readings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        device_id TEXT NOT NULL,
        voltage REAL,
        current REAL,
        power_kw REAL,
        soc REAL,
        temperature REAL,
        timestamp TEXT,
        created_at TEXT
      )
    ''');

    // User settings table
    await db.execute('''
      CREATE TABLE user_settings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        setting_key TEXT UNIQUE,
        setting_value TEXT,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    // Wallet table
    await db.execute('''
      CREATE TABLE wallet (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        address TEXT UNIQUE,
        balance_pol REAL,
        total_charged_kwh REAL,
        total_spent REAL,
        last_sync TEXT,
        created_at TEXT,
        updated_at TEXT
      )
    ''');

    print('✅ Database tables created');
  }

  /// Upgrade database schema
  Future<void> _upgradeTables(Database db, int oldVersion, int newVersion) async {
    // Handle schema upgrades here
    print('⚠️ Database upgrade: $oldVersion -> $newVersion');
  }

  // ==================== TRANSACTION OPERATIONS ====================

  /// Save transaction to local database
  Future<int> saveTransaction(Map<String, dynamic> transaction) async {
    transaction['created_at'] = DateTime.now().toIso8601String();
    transaction['updated_at'] = DateTime.now().toIso8601String();
    transaction['synced_to_backend'] = 0;

    return await _db.insert('transactions', transaction);
  }

  /// Get all transactions
  Future<List<Map<String, dynamic>>> getTransactions() async {
    return await _db.query(
      'transactions',
      orderBy: 'created_at DESC',
    );
  }

  /// Get unsynced transactions (for offline support)
  Future<List<Map<String, dynamic>>> getUnsyncedTransactions() async {
    return await _db.query(
      'transactions',
      where: 'synced_to_backend = ?',
      whereArgs: [0],
    );
  }

  /// Mark transaction as synced
  Future<void> markTransactionSynced(int id) async {
    await _db.update(
      'transactions',
      {
        'synced_to_backend': 1,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Get transaction by hash
  Future<Map<String, dynamic>?> getTransactionByHash(String txHash) async {
    final results = await _db.query(
      'transactions',
      where: 'tx_hash = ?',
      whereArgs: [txHash],
      limit: 1,
    );
    return results.isNotEmpty ? results.first : null;
  }

  // ==================== SESSION OPERATIONS ====================

  /// Save charging session
  Future<int> saveSession(Map<String, dynamic> session) async {
    session['created_at'] = DateTime.now().toIso8601String();
    session['synced_to_backend'] = 0;

    return await _db.insert('sessions', session);
  }

  /// Get all sessions
  Future<List<Map<String, dynamic>>> getSessions() async {
    return await _db.query(
      'sessions',
      orderBy: 'created_at DESC',
    );
  }

  /// Update session
  Future<void> updateSession(int id, Map<String, dynamic> session) async {
    await _db.update(
      'sessions',
      session,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== CHARGER READINGS ====================

  /// Save charger reading (sensor data)
  Future<int> saveChargerReading(Map<String, dynamic> reading) async {
    reading['created_at'] = DateTime.now().toIso8601String();
    return await _db.insert('charger_readings', reading);
  }

  /// Get recent charger readings
  Future<List<Map<String, dynamic>>> getRecentReadings(
    String deviceId, {
    int limit = 100,
  }) async {
    return await _db.query(
      'charger_readings',
      where: 'device_id = ?',
      whereArgs: [deviceId],
      orderBy: 'created_at DESC',
      limit: limit,
    );
  }

  /// Clear old charger readings (keep only last 7 days)
  Future<void> clearOldReadings() async {
    final sevenDaysAgo = DateTime.now().subtract(Duration(days: 7)).toIso8601String();
    await _db.delete(
      'charger_readings',
      where: 'created_at < ?',
      whereArgs: [sevenDaysAgo],
    );
  }

  // ==================== SETTINGS ====================

  /// Save setting
  Future<void> setSetting(String key, String value) async {
    await _db.insert(
      'user_settings',
      {
        'setting_key': key,
        'setting_value': value,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Get setting
  Future<String?> getSetting(String key) async {
    final results = await _db.query(
      'user_settings',
      where: 'setting_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return results.isNotEmpty ? results.first['setting_value'] as String? : null;
  }

  // ==================== WALLET ====================

  /// Save wallet info
  Future<void> saveWallet(Map<String, dynamic> wallet) async {
    wallet['created_at'] = DateTime.now().toIso8601String();
    wallet['updated_at'] = DateTime.now().toIso8601String();

    await _db.insert(
      'wallet',
      wallet,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Get wallet info
  Future<Map<String, dynamic>?> getWallet(String address) async {
    final results = await _db.query(
      'wallet',
      where: 'address = ?',
      whereArgs: [address],
      limit: 1,
    );
    return results.isNotEmpty ? results.first : null;
  }

  /// Update wallet balance
  Future<void> updateWalletBalance(String address, double balance) async {
    await _db.update(
      'wallet',
      {
        'balance_pol': balance,
        'last_sync': DateTime.now().toIso8601String(),
      },
      where: 'address = ?',
      whereArgs: [address],
    );
  }

  // ==================== STATISTICS ====================

  /// Get statistics
  Future<Map<String, dynamic>> getStatistics() async {
    // Total transactions
    final txResult = await _db.rawQuery(
      'SELECT COUNT(*) as count, SUM(amount) as total FROM transactions WHERE status = "confirmed"'
    );

    // Total sessions
    final sessionResult = await _db.rawQuery(
      'SELECT COUNT(*) as count, SUM(total_energy_kwh) as total FROM sessions'
    );

    // Total cost
    final costResult = await _db.rawQuery(
      'SELECT SUM(total_cost) as total FROM sessions'
    );

    return {
      'total_transactions': (txResult.first['count'] as int?) ?? 0,
      'total_amount': (txResult.first['total'] as num?) ?? 0.0,
      'total_sessions': (sessionResult.first['count'] as int?) ?? 0,
      'total_energy_kwh': (sessionResult.first['total'] as num?) ?? 0.0,
      'total_cost': (costResult.first['total'] as num?) ?? 0.0,
    };
  }

  // ==================== MAINTENANCE ====================

  /// Clear all data (use with caution!)
  Future<void> clearAllData() async {
    await _db.delete('transactions');
    await _db.delete('sessions');
    await _db.delete('charger_readings');
    await _db.delete('user_settings');
    print('⚠️ All local data cleared');
  }

  /// Close database
  Future<void> close() async {
    await _db.close();
    _isInitialized = false;
  }

  /// Get database file size
  Future<int> getDatabaseSize() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'aelyx_charging.db');
    final file = File(path);
    if (await file.exists()) {
      return await file.length();
    }
    return 0;
  }
}


