enum DeviceManufacturer { mikrotik, ubnt, mimosa }

enum DeviceRole { sector, ptpLink }

extension DeviceManufacturerValue on DeviceManufacturer {
  String get databaseValue => switch (this) {
    DeviceManufacturer.mikrotik => 'mikrotik',
    DeviceManufacturer.ubnt => 'ubnt',
    DeviceManufacturer.mimosa => 'mimosa',
  };

  static DeviceManufacturer fromDatabaseValue(String value) => switch (value) {
    'mikrotik' => DeviceManufacturer.mikrotik,
    'ubnt' => DeviceManufacturer.ubnt,
    'mimosa' => DeviceManufacturer.mimosa,
    _ => throw ArgumentError.value(value, 'value', 'Unknown manufacturer'),
  };
}

extension DeviceRoleValue on DeviceRole {
  String get databaseValue => switch (this) {
    DeviceRole.sector => 'sector',
    DeviceRole.ptpLink => 'ptp_link',
  };

  static DeviceRole fromDatabaseValue(String value) => switch (value) {
    'sector' => DeviceRole.sector,
    'ptp_link' => DeviceRole.ptpLink,
    _ => throw ArgumentError.value(value, 'value', 'Unknown device role'),
  };
}

class DeviceModel {
  const DeviceModel({
    this.id,
    required this.towerId,
    required this.name,
    required this.manufacturer,
    required this.role,
    required this.ipAddress,
    int? port,
    this.username,
    this.password,
    this.snmpCommunity,
    this.ccqOid,
    this.connectedClientsOid,
    this.signalDbmOid,
  }) : port = port ?? 161;

  final int? id;
  final int towerId;
  final String name;
  final DeviceManufacturer manufacturer;
  final DeviceRole role;
  final String ipAddress;
  final int port;
  final String? username;
  final String? password;
  final String? snmpCommunity;
  final String? ccqOid;
  final String? connectedClientsOid;
  final String? signalDbmOid;

  factory DeviceModel.fromMap(Map<String, Object?> map) {
    final manufacturer = DeviceManufacturerValue.fromDatabaseValue(
      map['manufacturer'] as String,
    );
    final storedCommunity = map['snmp_community'] as String?;
    final isLegacyMikroTik =
        manufacturer == DeviceManufacturer.mikrotik &&
        (storedCommunity == null || storedCommunity.isEmpty);
    return DeviceModel(
      id: map['id'] as int?,
      towerId: map['tower_id'] as int,
      name: map['name'] as String,
      manufacturer: manufacturer,
      role: DeviceRoleValue.fromDatabaseValue(map['device_role'] as String),
      ipAddress: map['ip_address'] as String,
      port: isLegacyMikroTik ? 161 : map['port'] as int?,
      username: map['username'] as String?,
      password: map['password'] as String?,
      snmpCommunity: isLegacyMikroTik ? 'public' : storedCommunity,
      ccqOid: map['ccq_oid'] as String?,
      connectedClientsOid: map['connected_clients_oid'] as String?,
      signalDbmOid: map['signal_dbm_oid'] as String?,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'tower_id': towerId,
      'name': name,
      'manufacturer': manufacturer.databaseValue,
      'device_role': role.databaseValue,
      'ip_address': ipAddress,
      'port': port,
      'username': username,
      'password': password,
      'snmp_community': snmpCommunity,
      'ccq_oid': ccqOid,
      'connected_clients_oid': connectedClientsOid,
      'signal_dbm_oid': signalDbmOid,
    };
  }
}
