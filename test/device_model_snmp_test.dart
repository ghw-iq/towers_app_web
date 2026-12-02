import 'dart:io';

import 'package:dart_snmp/dart_snmp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tower_manager/features/devices/data/models/device_model.dart';
import 'package:tower_manager/features/devices/data/models/device_metrics.dart';
import 'package:tower_manager/features/devices/data/services/snmp_service_io.dart';

class _FakeMikroTikSnmpAgent {
  late final RawDatagramSocket _socket;

  int get port => _socket.port;

  Future<void> start() async {
    _socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    _socket.listen((_) {
      final datagram = _socket.receive();
      if (datagram == null) return;
      final request = Message.fromBytes(datagram.data);
      final requestOid = request.pdu.varbinds.single.oid.identifier!;
      final (responseOid, type, value) = _valueFor(requestOid);
      final response = Message(
        request.version,
        request.community,
        Pdu(
          PduType.getResponse,
          request.pdu.requestId,
          [Varbind(Oid.fromString(responseOid), type, value)],
        ),
      );
      _socket.send(response.encodedBytes, datagram.address, datagram.port);
    });
  }

  (String, VarbindType, Object?) _valueFor(String requestOid) {
    if (requestOid == '1.3.6.1.2.1.2.2.1.2') {
      return (
        '1.3.6.1.2.1.2.2.1.2.1',
        VarbindType.octetString,
        'ether1',
      );
    }
    if (requestOid == '1.3.6.1.2.1.2.2.1.2.1') {
      return (
        '1.3.6.1.2.1.2.2.1.3.1',
        VarbindType.integer,
        6,
      );
    }
    if (requestOid == '1.3.6.1.2.1.2.2.1.3') {
      return (
        '1.3.6.1.2.1.2.2.1.3.1',
        VarbindType.integer,
        6,
      );
    }
    if (requestOid == '1.3.6.1.2.1.2.2.1.3.1') {
      return (
        '1.3.6.1.2.1.2.2.1.5.1',
        VarbindType.gauge,
        1000000000,
      );
    }

    return switch (requestOid) {
      '1.3.6.1.2.1.1.1.0' => (
          requestOid,
          VarbindType.octetString,
          'RouterOS',
        ),
      '1.3.6.1.2.1.1.2.0' => (
          requestOid,
          VarbindType.oid,
          '1.3.6.1.4.1.14988.1',
        ),
      '1.3.6.1.2.1.1.3.0' => (
          requestOid,
          VarbindType.timeTicks,
          6000,
        ),
      '1.3.6.1.2.1.2.2.1.8.1' => (
          requestOid,
          VarbindType.integer,
          1,
        ),
      '1.3.6.1.2.1.31.1.1.1.15.1' => (
          requestOid,
          VarbindType.gauge,
          1000,
        ),
      '1.3.6.1.2.1.31.1.1.1.6.1' || '1.3.6.1.2.1.31.1.1.1.10.1' => (
          requestOid,
          VarbindType.counter64,
          100000,
        ),
      '1.3.6.1.2.1.2.2.1.14.1' ||
      '1.3.6.1.2.1.2.2.1.20.1' ||
      '1.3.6.1.2.1.2.2.1.13.1' ||
      '1.3.6.1.2.1.2.2.1.19.1' =>
        (
          requestOid,
          VarbindType.counter,
          0,
        ),
      _ => (requestOid, VarbindType.nullValue, null),
    };
  }

  void close() {
    _socket.close();
  }
}

void main() {
  test('MikroTik devices default to SNMP port and store the community', () {
    final device = DeviceModel(
      towerId: 1,
      name: 'Router',
      manufacturer: DeviceManufacturer.mikrotik,
      role: DeviceRole.sector,
      ipAddress: '192.0.2.1',
      snmpCommunity: 'public',
    );

    expect(device.port, 161);
    expect(device.snmpCommunity, 'public');
    expect(device.toMap()['username'], isNull);
    expect(device.toMap()['password'], isNull);
  });

  test('legacy MikroTik records are normalized from API to SNMP settings', () {
    final device = DeviceModel.fromMap({
      'id': 1,
      'tower_id': 1,
      'name': 'Router',
      'manufacturer': 'mikrotik',
      'device_role': 'sector',
      'ip_address': '192.0.2.1',
      'port': 8728,
      'username': 'admin',
      'password': 'legacy-password',
      'snmp_community': null,
      'ccq_oid': null,
      'connected_clients_oid': null,
      'signal_dbm_oid': null,
    });

    expect(device.port, 161);
    expect(device.snmpCommunity, 'public');
    expect(device.username, 'admin');
  });

  test('reads MikroTik interface metrics using the SNMP community', () async {
    final agent = _FakeMikroTikSnmpAgent();
    await agent.start();
    addTearDown(agent.close);

    final device = DeviceModel(
      towerId: 1,
      name: 'Router',
      manufacturer: DeviceManufacturer.mikrotik,
      role: DeviceRole.sector,
      ipAddress: '127.0.0.1',
      port: agent.port,
      snmpCommunity: 'public',
    );
    final metrics = await SnmpServiceIo(
      timeout: const Duration(seconds: 1),
      retries: 0,
    ).readMetrics(device);

    expect(metrics.online, isTrue);
    expect(metrics.interfaceName, 'ether1');
    expect(metrics.interfaceIsUp, isTrue);
    expect(metrics.lanSpeedMbps, 1000);
  });

  test('stores MikroTik Radio Name in connected subscriber data', () {
    const subscriber = ConnectedSubscriber(
      macAddress: 'F4:52:14:74:2B:74',
      radioName: 'FALAH-DADOS-MA',
      signalDbm: -57,
    );

    expect(subscriber.radioName, 'FALAH-DADOS-MA');
  });
}
