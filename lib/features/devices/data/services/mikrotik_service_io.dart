import 'package:router_os_client/router_os_client.dart';

import '../models/device_metrics.dart';
import '../models/device_model.dart';
import 'connection_metrics_parser.dart';
import 'device_service_exceptions.dart';

class MikroTikServiceIo {
  const MikroTikServiceIo({
    this.port,
    this.useSsl = false,
    this.timeout = const Duration(seconds: 5),
  });

  final int? port;
  final bool useSsl;
  final Duration timeout;

  /// Authenticates and reads RouterOS interface traffic and Ethernet link data.
  ///
  /// The API user should be assigned a read-only RouterOS policy.
  Future<DeviceMetrics> readMetrics(DeviceModel device) async {
    if (device.manufacturer != DeviceManufacturer.mikrotik) {
      throw ArgumentError.value(
        device.manufacturer,
        'device.manufacturer',
        'MikroTikService only supports MikroTik devices.',
      );
    }

    final username = device.username;
    final password = device.password;
    if (username == null ||
        username.isEmpty ||
        password == null ||
        password.isEmpty) {
      throw ArgumentError('MikroTik username and password are required.');
    }

    final client = RouterOSClient(
      address: device.ipAddress,
      user: username,
      password: password,
      useSsl: useSsl,
      port: port ?? device.port,
      timeout: timeout,
    );

    try {
      final loggedIn = await client.login();
      if (!loggedIn) {
        throw DeviceConnectionException(
          'RouterOS API login failed for ${device.ipAddress}. '
          'Check the address, credentials, API service, and read permissions.',
        );
      }

      final trafficRows = await client.talk('/interface/monitor-traffic', {
        'interface': 'all',
        'once': '',
      });
      final ethernetRows = await client.talk('/interface/ethernet/print', {
        '.proplist': 'name,rate,full-duplex,disabled,running',
      });
      final radio = await _readRadioMetrics(client);

      final ethernet = _selectFastestEthernet(ethernetRows);
      final interfaceName = ethernet?['name'];
      final traffic = trafficRows.firstWhere(
        (row) =>
            row['name'] == interfaceName || row['interface'] == interfaceName,
        orElse: () =>
            trafficRows.isEmpty ? const <String, String>{} : trafficRows.first,
      );
      final rxBitsPerSecond = _parseNumber(traffic['rx-bits-per-second']);
      final txBitsPerSecond = _parseNumber(traffic['tx-bits-per-second']);

      return DeviceMetrics(
        online: true,
        sampledAt: DateTime.now(),
        interfaceName: interfaceName,
        interfaceIsUp: _parseBoolean(ethernet?['running']),
        lanSpeedMbps: parseLinkSpeedMbps(ethernet?['rate']),
        downloadMbps: rxBitsPerSecond == null
            ? null
            : rxBitsPerSecond / 1000000,
        uploadMbps: txBitsPerSecond == null ? null : txBitsPerSecond / 1000000,
        ccqPercent: device.role == DeviceRole.sector ? radio.ccqPercent : null,
        connectedClients: device.role == DeviceRole.sector
            ? radio.connectedClients
            : null,
        signalDbm: device.role == DeviceRole.ptpLink ? radio.signalDbm : null,
        warning: radio.warning,
      );
    } finally {
      client.close();
    }
  }

  Future<void> testConnection(DeviceModel device) async {
    await readMetrics(device);
  }

  Future<_RadioMetrics> _readRadioMetrics(RouterOSClient client) async {
    try {
      final rows = await client.talk(
        '/interface/wireless/registration-table/print',
        {'.proplist': 'signal-strength,tx-ccq'},
      );
      return _parseRadioRows(rows);
    } on RouterOSTrapError catch (legacyError) {
      try {
        final rows = await client.talk(
          '/interface/wifi/registration-table/print',
          {'.proplist': 'signal,tx-ccq'},
        );
        return _parseRadioRows(rows, signalField: 'signal');
      } on RouterOSTrapError catch (wifiError) {
        return _RadioMetrics(
          warning:
              'تعذر قراءة بيانات الراديو من wireless أو wifi: '
              '$legacyError; $wifiError',
        );
      }
    }
  }

  _RadioMetrics _parseRadioRows(
    List<Map<String, String>> rows, {
    String signalField = 'signal-strength',
  }) {
    final ccqValues = rows
        .map((row) => _parsePercent(row['tx-ccq']))
        .whereType<double>()
        .toList(growable: false);
    final signalValues = rows
        .map((row) => _parseSignal(row[signalField]))
        .whereType<double>()
        .toList(growable: false);
    return _RadioMetrics(
      ccqPercent: ccqValues.isEmpty
          ? null
          : ccqValues.reduce((a, b) => a + b) / ccqValues.length,
      connectedClients: rows.length,
      signalDbm: signalValues.isEmpty ? null : signalValues.first,
    );
  }

  static double? _parsePercent(String? value) {
    if (value == null) {
      return null;
    }
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(value);
    return match == null ? null : double.tryParse(match.group(0)!);
  }

  static double? _parseSignal(String? value) => _parsePercent(value);

  static Map<String, String>? _selectFastestEthernet(
    List<Map<String, String>> interfaces,
  ) {
    final enabled = interfaces
        .where((row) => row['disabled'] != 'true')
        .toList(growable: false);
    if (enabled.isEmpty) {
      return null;
    }
    final running = enabled
        .where((row) => row['running'] == 'true')
        .toList(growable: false);
    final active = running.isEmpty ? enabled : running;

    active.sort((a, b) {
      final speedA = parseLinkSpeedMbps(a['rate']) ?? 0;
      final speedB = parseLinkSpeedMbps(b['rate']) ?? 0;
      return speedB.compareTo(speedA);
    });
    return active.first;
  }

  static bool? _parseBoolean(String? value) => switch (value?.toLowerCase()) {
    'true' || 'yes' => true,
    'false' || 'no' => false,
    _ => null,
  };

  static double? _parseNumber(String? value) {
    if (value == null) {
      return null;
    }
    return double.tryParse(value);
  }
}

class _RadioMetrics {
  const _RadioMetrics({
    this.ccqPercent,
    this.connectedClients,
    this.signalDbm,
    this.warning,
  });

  final double? ccqPercent;
  final int? connectedClients;
  final double? signalDbm;
  final String? warning;
}
