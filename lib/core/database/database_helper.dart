import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'database_factory.dart';
import '../../features/devices/data/models/device_model.dart';
import '../../features/towers/data/models/tower_model.dart';

class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const _databaseName = 'tower_monitor.db';
  static const _databaseVersion = 4;

  Future<Database>? _databaseFuture;

  Future<Database> get database async {
    final existing = _databaseFuture;
    if (existing != null) {
      return existing;
    }

    final opening = _openDatabase();
    _databaseFuture = opening;
    try {
      return await opening;
    } catch (_) {
      _databaseFuture = null;
      rethrow;
    }
  }

  Future<Database> _openDatabase() async {
    await initializeDatabaseFactory();
    final databasePath = join(await getDatabasesPath(), _databaseName);
    return openDatabase(
      databasePath,
      version: _databaseVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );
  }

  Future<void> _createSchema(Database db, int version) async {
    final batch = db.batch()
      ..execute('''
        CREATE TABLE towers (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE
        )
      ''')
      ..execute('''
        CREATE TABLE devices (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          tower_id INTEGER NOT NULL,
          name TEXT NOT NULL,
          manufacturer TEXT NOT NULL
            CHECK (manufacturer IN ('mikrotik', 'ubnt', 'mimosa')),
          device_role TEXT NOT NULL
            CHECK (device_role IN ('sector', 'ptp_link')),
          ip_address TEXT NOT NULL,
          port INTEGER NOT NULL CHECK (port BETWEEN 1 AND 65535),
          username TEXT,
          password TEXT,
          snmp_community TEXT,
          ccq_oid TEXT,
          connected_clients_oid TEXT,
          signal_dbm_oid TEXT,
          FOREIGN KEY (tower_id) REFERENCES towers (id) ON DELETE CASCADE,
          CHECK (snmp_community IS NOT NULL AND length(snmp_community) > 0)
        )
      ''')
      ..execute('CREATE INDEX devices_tower_id_idx ON devices (tower_id)')
      ..execute(
        'CREATE INDEX devices_role_idx ON devices (tower_id, device_role)',
      );

    await batch.commit(noResult: true);
  }

  Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE devices ADD COLUMN port INTEGER NOT NULL DEFAULT 8728',
      );
      await db.execute(
        "UPDATE devices SET port = 161 WHERE manufacturer IN ('ubnt', 'mimosa')",
      );
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE devices ADD COLUMN ccq_oid TEXT');
      await db.execute(
        'ALTER TABLE devices ADD COLUMN connected_clients_oid TEXT',
      );
      await db.execute('ALTER TABLE devices ADD COLUMN signal_dbm_oid TEXT');
    }
    if (oldVersion < 4) {
      await _migrateDevicesToSnmp(db);
    }
  }

  Future<void> _migrateDevicesToSnmp(Database db) async {
    await db.execute('''
      CREATE TABLE devices_snmp (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tower_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        manufacturer TEXT NOT NULL
          CHECK (manufacturer IN ('mikrotik', 'ubnt', 'mimosa')),
        device_role TEXT NOT NULL
          CHECK (device_role IN ('sector', 'ptp_link')),
        ip_address TEXT NOT NULL,
        port INTEGER NOT NULL CHECK (port BETWEEN 1 AND 65535),
        username TEXT,
        password TEXT,
        snmp_community TEXT NOT NULL CHECK (length(snmp_community) > 0),
        ccq_oid TEXT,
        connected_clients_oid TEXT,
        signal_dbm_oid TEXT,
        FOREIGN KEY (tower_id) REFERENCES towers (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      INSERT INTO devices_snmp (
        id, tower_id, name, manufacturer, device_role, ip_address, port,
        username, password, snmp_community, ccq_oid, connected_clients_oid,
        signal_dbm_oid
      )
      SELECT
        id, tower_id, name, manufacturer, device_role, ip_address,
        CASE WHEN manufacturer = 'mikrotik' THEN 161 ELSE port END,
        username, password,
        CASE
          WHEN manufacturer = 'mimosa'
            THEN COALESCE(NULLIF(snmp_community, ''), 'mimosa')
          ELSE COALESCE(NULLIF(snmp_community, ''), 'public')
        END,
        ccq_oid, connected_clients_oid, signal_dbm_oid
      FROM devices
    ''');
    await db.execute('DROP TABLE devices');
    await db.execute('ALTER TABLE devices_snmp RENAME TO devices');
    await db.execute('CREATE INDEX devices_tower_id_idx ON devices (tower_id)');
    await db.execute(
      'CREATE INDEX devices_role_idx ON devices (tower_id, device_role)',
    );
  }

  Future<int> insertTower(TowerModel tower) async {
    final values = tower.toMap()..remove('id');
    return (await database).insert('towers', values);
  }

  Future<int> updateTower(TowerModel tower) async {
    final id = tower.id;
    if (id == null) {
      throw ArgumentError.value(tower.id, 'tower.id', 'Must not be null');
    }

    return (await database).update(
      'towers',
      tower.toMap(),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteTower(int towerId) async {
    return (await database).delete(
      'towers',
      where: 'id = ?',
      whereArgs: [towerId],
    );
  }

  Future<TowerModel?> getTowerById(int towerId) async {
    final rows = await (await database).query(
      'towers',
      where: 'id = ?',
      whereArgs: [towerId],
      limit: 1,
    );
    return rows.isEmpty ? null : TowerModel.fromMap(rows.first);
  }

  Future<List<TowerModel>> getTowers() async {
    final rows = await (await database).query(
      'towers',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(TowerModel.fromMap).toList(growable: false);
  }

  Future<int> insertDevice(DeviceModel device) async {
    final values = device.toMap()..remove('id');
    return (await database).insert('devices', values);
  }

  Future<int> updateDevice(DeviceModel device) async {
    final id = device.id;
    if (id == null) {
      throw ArgumentError.value(device.id, 'device.id', 'Must not be null');
    }

    return (await database).update(
      'devices',
      device.toMap(),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteDevice(int deviceId) async {
    return (await database).delete(
      'devices',
      where: 'id = ?',
      whereArgs: [deviceId],
    );
  }

  Future<List<DeviceModel>> getDevicesForTower(
    int towerId, {
    DeviceRole? role,
  }) async {
    final rows = await (await database).query(
      'devices',
      where: role == null ? 'tower_id = ?' : 'tower_id = ? AND device_role = ?',
      whereArgs: [towerId, if (role != null) role.databaseValue],
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(DeviceModel.fromMap).toList(growable: false);
  }

  Future<DeviceModel?> getDeviceById(int deviceId) async {
    final rows = await (await database).query(
      'devices',
      where: 'id = ?',
      whereArgs: [deviceId],
      limit: 1,
    );
    return rows.isEmpty ? null : DeviceModel.fromMap(rows.first);
  }

  Future<int> deleteDeviceForTower(int towerId) async {
    return (await database).delete(
      'devices',
      where: 'tower_id = ?',
      whereArgs: [towerId],
    );
  }

  Future<String> exportBackupJson() async {
    final db = await database;
    final towers = await db.query('towers', orderBy: 'id');
    final devices = await db.query('devices', orderBy: 'id');

    return const JsonEncoder.withIndent('  ').convert({
      'format': 'tower_monitor_backup',
      'version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'towers': towers,
      'devices': devices,
    });
  }

  Future<void> restoreBackupJson(String source) async {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != 'tower_monitor_backup' ||
        decoded['version'] != 1 ||
        decoded['towers'] is! List ||
        decoded['devices'] is! List) {
      throw const FormatException('Unsupported or invalid backup file.');
    }

    final towerRows = _parseBackupRows(decoded['towers'] as List);
    final deviceRows = _parseBackupRows(decoded['devices'] as List);
    final towers = towerRows.map(TowerModel.fromMap).toList(growable: false);
    final devices = deviceRows.map(DeviceModel.fromMap).toList(growable: false);
    final towerIds = towers.map((tower) => tower.id).toSet();

    if (towers.any((tower) => tower.id == null) ||
        devices.any(
          (device) => device.id == null || !towerIds.contains(device.towerId),
        )) {
      throw const FormatException(
        'Backup contains missing IDs or devices without a valid tower.',
      );
    }

    final db = await database;
    await db.transaction((transaction) async {
      await transaction.delete('devices');
      await transaction.delete('towers');
      for (final tower in towers) {
        await transaction.insert('towers', tower.toMap());
      }
      for (final device in devices) {
        await transaction.insert('devices', device.toMap());
      }
    });
  }

  List<Map<String, Object?>> _parseBackupRows(List<dynamic> rows) {
    return rows
        .map((row) {
          if (row is! Map) {
            throw const FormatException('Backup contains an invalid data row.');
          }
          return Map<String, Object?>.from(row);
        })
        .toList(growable: false);
  }

  Future<void> close() async {
    final opening = _databaseFuture;
    if (opening == null) {
      return;
    }

    final db = await opening;
    await db.close();
    _databaseFuture = null;
  }
}
