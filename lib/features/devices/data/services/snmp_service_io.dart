import 'dart:io';

import 'package:dart_snmp/dart_snmp.dart';

import '../models/device_metrics.dart';
import '../models/device_model.dart';
import 'device_service_exceptions.dart';
import 'snmp_metric_oids.dart';

class SnmpServiceIo {
  SnmpServiceIo({
    this.port,
    this.timeout = const Duration(seconds: 5),
    this.retries = 2,
    this.maximumInterfaces = 128,
    Map<DeviceManufacturer, SnmpMetricOids> vendorMetricOids = const {},
  }) : _vendorMetricOids = Map.unmodifiable(vendorMetricOids);

  static const _ifDescrOid = '1.3.6.1.2.1.2.2.1.2';
  static const _ifTypeOid = '1.3.6.1.2.1.2.2.1.3';
  static const _ifSpeedOid = '1.3.6.1.2.1.2.2.1.5';
  static const _ifOperStatusOid = '1.3.6.1.2.1.2.2.1.8';
  static const _ifInOctetsOid = '1.3.6.1.2.1.2.2.1.10';
  static const _ifInErrorsOid = '1.3.6.1.2.1.2.2.1.14';
  static const _ifInDiscardsOid = '1.3.6.1.2.1.2.2.1.13';
  static const _ifOutOctetsOid = '1.3.6.1.2.1.2.2.1.16';
  static const _ifOutErrorsOid = '1.3.6.1.2.1.2.2.1.20';
  static const _ifOutDiscardsOid = '1.3.6.1.2.1.2.2.1.19';
  static const _ifHighSpeedOid = '1.3.6.1.2.1.31.1.1.1.15';
  static const _ifHCInOctetsOid = '1.3.6.1.2.1.31.1.1.1.6';
  static const _ifHCOutOctetsOid = '1.3.6.1.2.1.31.1.1.1.10';
  static const _sysDescrOid = '1.3.6.1.2.1.1.1.0';
  static const _sysObjectIdOid = '1.3.6.1.2.1.1.2.0';
  static const _sysUpTimeOid = '1.3.6.1.2.1.1.3.0';
  static const _versionProbeTimeout = Duration(seconds: 2);
  static const _ethernetCsmacd = 6;
  static const _mimosaEnterprisePrefix = '1.3.6.1.4.1.43356';
  static const _ubiquitiEnterprisePrefixes = [
    '1.3.6.1.4.1.41112',
    '1.3.6.1.4.1.10002.1',
  ];
  static const _mimosaMetrics = SnmpMetricOids(
    signalDbm: '1.3.6.1.4.1.43356.2.1.2.6.6.0',
    temperatureC: '1.3.6.1.4.1.43356.2.1.2.1.8.0',
    frequencyMHz: '1.3.6.1.4.1.43356.2.1.2.6.3.1.5.1',
    channelWidthMHz: '1.3.6.1.4.1.43356.2.1.2.6.3.1.3.1',
  );
  static const _ubntMetrics = SnmpMetricOids(
    ccqPercent: '1.3.6.1.4.1.41112.1.4.5.1.7.1',
    connectedClients: '1.3.6.1.4.1.41112.1.4.5.1.15.1',
    signalDbm: '1.3.6.1.4.1.41112.1.4.5.1.5.1',
    temperatureC: '1.3.6.1.4.1.41112.1.4.8.4.0',
    frequencyMHz: '1.3.6.1.4.1.41112.1.4.1.1.4.1',
    channelWidthMHz: '1.3.6.1.4.1.41112.1.4.5.1.14.1',
  );
  // AirOS MIB OIDs used by LibreNMS; per-device OIDs can override these.
  static const _mimosaFirmwareOid = '1.3.6.1.4.1.43356.2.1.2.1.3.0';
  static const _mimosaDeviceNameOid = '1.3.6.1.4.1.43356.2.1.2.1.1.0';
  static const _mimosaLinkUptimeOid = '1.3.6.1.4.1.43356.2.1.2.3.4.0';
  static const _mimosaPhyTxRateOid = '1.3.6.1.4.1.43356.2.1.2.7.1.0';
  static const _mimosaPhyRxRateOid = '1.3.6.1.4.1.43356.2.1.2.7.2.0';
  static const _mimosaPerTxRateOid = '1.3.6.1.4.1.43356.2.1.2.7.3.0';
  static const _mimosaPerRxRateOid = '1.3.6.1.4.1.43356.2.1.2.7.4.0';

  final int? port;
  final Duration timeout;
  final int retries;
  final int maximumInterfaces;
  final Map<DeviceManufacturer, SnmpMetricOids> _vendorMetricOids;
  final Map<String, _CounterSample> _previousCounters = {};
  final Map<String, SnmpVersion> _versionCache = {};

  /// Reads standard IF-MIB data and optional vendor-specific radio metrics.
  ///
  /// SNMP requests issued by this service are read-only GET and WALK requests.
  /// Supply [interfaceName] or [interfaceIndex] when automatic Ethernet
  /// interface selection is not suitable for a device.
  Future<DeviceMetrics> readMetrics(
    DeviceModel device, {
    String? interfaceName,
    int? interfaceIndex,
  }) async {
    if (device.manufacturer == DeviceManufacturer.mikrotik) {
      throw ArgumentError.value(
        device.manufacturer,
        'device.manufacturer',
        'SnmpService supports UBNT and Mimosa devices.',
      );
    }
    if (device.manufacturer != DeviceManufacturer.ubnt &&
        device.manufacturer != DeviceManufacturer.mimosa) {
      throw ArgumentError.value(
        device.manufacturer,
        'device.manufacturer',
        'Unsupported SNMP device manufacturer.',
      );
    }
    if (maximumInterfaces < 1) {
      throw ArgumentError.value(
        maximumInterfaces,
        'maximumInterfaces',
        'Must be greater than zero.',
      );
    }
    if (device.snmpCommunity == null || device.snmpCommunity!.isEmpty) {
      throw ArgumentError('An SNMP community string is required.');
    }

    final target = await _resolveTarget(device.ipAddress);
    final session = await _createSession(target, device);

    try {
      final descriptions = interfaceIndex == null
          ? await _walkIndexedValues(session, _ifDescrOid)
          : {
              interfaceIndex: await _readValue(
                session,
                _instanceOid(_ifDescrOid, interfaceIndex),
                required: true,
              ),
            };
      final interfaceTypes = interfaceIndex == null
          ? await _walkIndexedValues(session, _ifTypeOid)
          : {
              interfaceIndex: await _readValue(
                session,
                _instanceOid(_ifTypeOid, interfaceIndex),
                required: true,
              ),
            };
      final selectedIndex = _selectEthernetIndex(
        descriptions,
        interfaceTypes,
        interfaceName: interfaceName,
        interfaceIndex: interfaceIndex,
      );
      final selectedName = descriptions[selectedIndex]?.toString();

      final interfaceStatus = await _readInteger(
        session,
        _instanceOid(_ifOperStatusOid, selectedIndex),
      );
      final highSpeedMbps = await _readInteger(
        session,
        _instanceOid(_ifHighSpeedOid, selectedIndex),
        required: false,
      );
      final speedBitsPerSecond = highSpeedMbps == null
          ? await _readInteger(
              session,
              _instanceOid(_ifSpeedOid, selectedIndex),
              required: false,
            )
          : highSpeedMbps * 1000000;

      final inOctets = await _readCounter(
        session,
        highCapacityOid: _instanceOid(_ifHCInOctetsOid, selectedIndex),
        fallbackOid: _instanceOid(_ifInOctetsOid, selectedIndex),
      );
      final outOctets = await _readCounter(
        session,
        highCapacityOid: _instanceOid(_ifHCOutOctetsOid, selectedIndex),
        fallbackOid: _instanceOid(_ifOutOctetsOid, selectedIndex),
      );
      final now = DateTime.now();
      final rates = _calculateRates(
        device: device,
        interfaceIndex: selectedIndex,
        timestamp: now,
        inOctets: inOctets,
        outOctets: outOctets,
      );

      final sysObjectId = _normalizeOid(
        await _readOptionalText(session, _sysObjectIdOid),
      );
      final sysDescription = await _readOptionalText(session, _sysDescrOid);
      final detectedManufacturer = _manufacturerForSysObjectId(sysObjectId);
      final metricManufacturer = detectedManufacturer ?? device.manufacturer;
      final defaults = switch (metricManufacturer) {
        DeviceManufacturer.mimosa => _mimosaMetrics,
        DeviceManufacturer.ubnt => _ubntMetrics,
        DeviceManufacturer.mikrotik => const SnmpMetricOids(),
      };
      final configuredMetrics =
          _vendorMetricOids[metricManufacturer] ??
          _vendorMetricOids[device.manufacturer] ??
          defaults;
      final vendorMetrics = SnmpMetricOids(
        ccqPercent: device.ccqOid ?? configuredMetrics.ccqPercent,
        connectedClients:
            device.connectedClientsOid ?? configuredMetrics.connectedClients,
        signalDbm: device.signalDbmOid ?? configuredMetrics.signalDbm,
        temperatureC: configuredMetrics.temperatureC,
        voltageV: configuredMetrics.voltageV,
        frequencyMHz: configuredMetrics.frequencyMHz,
        channelWidthMHz: configuredMetrics.channelWidthMHz,
      );
      final ccq = vendorMetrics.ccqPercent != null
          ? await _readOptionalMetric(session, vendorMetrics.ccqPercent)
          : null;
      final clients =
          device.role == DeviceRole.sector &&
              vendorMetrics.connectedClients != null
          ? await _readOptionalMetric(session, vendorMetrics.connectedClients)
          : null;
      final signal = await _readOptionalMetric(
        session,
        vendorMetrics.signalDbm,
        scale: metricManufacturer == DeviceManufacturer.mimosa ? 10 : 1,
      );
      final temperature = await _readOptionalMetric(
        session,
        vendorMetrics.temperatureC,
        scale: metricManufacturer == DeviceManufacturer.mimosa ? 10 : 1,
      );
      final voltage = await _readOptionalMetric(
        session,
        vendorMetrics.voltageV,
      );
      final frequency = await _readOptionalMetric(
        session,
        vendorMetrics.frequencyMHz,
      );
      final channelWidth = await _readOptionalMetric(
        session,
        vendorMetrics.channelWidthMHz,
      );
      final uptime = await _readUptime(session);
      final linkUptime = metricManufacturer == DeviceManufacturer.mimosa
          ? await _readUptime(session, _mimosaLinkUptimeOid)
          : null;
      final radioDownloadMbps = metricManufacturer == DeviceManufacturer.mimosa
          ? await _readOptionalMetric(
              session,
              _mimosaPhyRxRateOid,
              scale: 100000,
            )
          : null;
      final radioUploadMbps = metricManufacturer == DeviceManufacturer.mimosa
          ? await _readOptionalMetric(
              session,
              _mimosaPhyTxRateOid,
              scale: 100000,
            )
          : null;
      final txPacketErrorRatePercent =
          metricManufacturer == DeviceManufacturer.mimosa
          ? await _readOptionalMetric(session, _mimosaPerTxRateOid, scale: 100)
          : null;
      final rxPacketErrorRatePercent =
          metricManufacturer == DeviceManufacturer.mimosa
          ? await _readOptionalMetric(session, _mimosaPerRxRateOid, scale: 100)
          : null;
      final inputErrors = await _readInteger(
        session,
        _instanceOid(_ifInErrorsOid, selectedIndex),
        required: false,
      );
      final outputErrors = await _readInteger(
        session,
        _instanceOid(_ifOutErrorsOid, selectedIndex),
        required: false,
      );
      final inputDrops = await _readInteger(
        session,
        _instanceOid(_ifInDiscardsOid, selectedIndex),
        required: false,
      );
      final outputDrops = await _readInteger(
        session,
        _instanceOid(_ifOutDiscardsOid, selectedIndex),
        required: false,
      );
      final firmwareVersion = metricManufacturer == DeviceManufacturer.mimosa
          ? await _readOptionalText(session, _mimosaFirmwareOid)
          : null;
      final mimosaDeviceName = metricManufacturer == DeviceManufacturer.mimosa
          ? await _readOptionalText(session, _mimosaDeviceNameOid)
          : null;

      return DeviceMetrics(
        online: true,
        sampledAt: now,
        interfaceName: selectedName,
        interfaceIsUp: interfaceStatus == null ? null : interfaceStatus == 1,
        lanSpeedMbps: speedBitsPerSecond == null
            ? null
            : speedBitsPerSecond / 1000000,
        downloadMbps: rates.downloadMbps,
        uploadMbps: rates.uploadMbps,
        ccqPercent: ccq,
        connectedClients: clients?.round(),
        signalDbm: signal,
        detectedManufacturer: detectedManufacturer,
        sysObjectId: sysObjectId,
        deviceDescription: sysDescription ?? mimosaDeviceName,
        firmwareVersion: firmwareVersion,
        uptime: uptime,
        linkUptime: linkUptime,
        temperatureC: temperature,
        voltageV: voltage,
        frequencyMHz: frequency,
        channelWidthMHz: channelWidth,
        radioDownloadMbps: radioDownloadMbps,
        radioUploadMbps: radioUploadMbps,
        txPacketErrorRatePercent: txPacketErrorRatePercent,
        rxPacketErrorRatePercent: rxPacketErrorRatePercent,
        inputErrors: inputErrors,
        outputErrors: outputErrors,
        inputDrops: inputDrops,
        outputDrops: outputDrops,
      );
    } finally {
      session.close();
    }
  }

  Future<void> testConnection(
    DeviceModel device, {
    String? interfaceName,
    int? interfaceIndex,
  }) async {
    await readMetrics(
      device,
      interfaceName: interfaceName,
      interfaceIndex: interfaceIndex,
    );
  }

  Future<InternetAddress> _resolveTarget(String address) async {
    final parsed = InternetAddress.tryParse(address);
    if (parsed != null) {
      return parsed;
    }

    final resolved = await InternetAddress.lookup(address).timeout(timeout);
    if (resolved.isEmpty) {
      throw SocketException('Could not resolve SNMP host: $address');
    }
    return resolved.first;
  }

  Future<Snmp> _createSession(
    InternetAddress target,
    DeviceModel device,
  ) async {
    final preferredVersions = device.manufacturer == DeviceManufacturer.ubnt
        ? [SnmpVersion.v1, SnmpVersion.v2c]
        : [SnmpVersion.v2c, SnmpVersion.v1];
    final targetPort = port ?? device.port;
    final cacheKey = '${target.address}:$targetPort';
    final cachedVersion = _versionCache[cacheKey];
    final versions = cachedVersion == null
        ? preferredVersions
        : [
            cachedVersion,
            ...preferredVersions.where(
              (version) => version.value != cachedVersion.value,
            ),
          ];
    Object? lastError;

    for (final version in versions) {
      Snmp? session;
      try {
        session = await Snmp.createSession(
          target,
          community: device.snmpCommunity!,
          port: targetPort,
          retries: 0,
          timeout: _versionProbeTimeout,
          version: version,
          sourceAddress: target.type == InternetAddressType.IPv6
              ? InternetAddress.anyIPv6
              : InternetAddress.anyIPv4,
        );
        final response = await session
            .get(Oid.fromString(_sysDescrOid))
            .timeout(_versionProbeTimeout + const Duration(seconds: 1));
        if (response.pdu.error != PduError.noError ||
            response.pdu.varbinds.isEmpty) {
          throw SnmpReadException(
            'SNMP ${version.name} probe returned no sysDescr.0 value.',
          );
        }

        session.timeout = timeout;
        session.retries = retries;
        _versionCache[cacheKey] = version;
        return session;
      } catch (error) {
        lastError = error;
        session?.close();
      }
    }

    throw SnmpReadException(
      'No SNMP response from ${target.address}:$targetPort '
      'using v1 or v2c. Verify that the SNMP agent is enabled, the community '
      'is correct, and UDP port $targetPort is reachable. '
      'Last error: $lastError',
    );
  }

  static DeviceManufacturer? _manufacturerForSysObjectId(String? sysObjectId) {
    if (sysObjectId == null) {
      return null;
    }
    if (_isInOidSubtree(_mimosaEnterprisePrefix, sysObjectId)) {
      return DeviceManufacturer.mimosa;
    }
    if (_ubiquitiEnterprisePrefixes.any(
      (prefix) => _isInOidSubtree(prefix, sysObjectId),
    )) {
      return DeviceManufacturer.ubnt;
    }
    return null;
  }

  static String? _normalizeOid(String? value) {
    final normalized = value?.trim().replaceFirst(RegExp(r'^\.\s*'), '');
    if (normalized == null || normalized.isEmpty) {
      return null;
    }
    return normalized.startsWith('.') ? normalized.substring(1) : normalized;
  }

  Future<String?> _readOptionalText(Snmp session, String oid) async {
    final value = await _readValue(session, oid, required: false);
    if (value == null) {
      return null;
    }
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  Future<Map<int, Object?>> _walkIndexedValues(
    Snmp session,
    String baseOid,
  ) async {
    final values = <int, Object?>{};
    var cursor = baseOid;
    // The package walk keeps traversing the MIB; bound GETNEXT to this column.
    while (true) {
      late final Message message;
      try {
        message = await session.getNext(Oid.fromString(cursor));
      } catch (error) {
        if (_isMissingOidError(error)) {
          break;
        }
        if (_isTimeoutError(error)) {
          throw SnmpReadException(
            'SNMP timed out while reading OID $cursor: $error',
          );
        }
        rethrow;
      }
      if (message.pdu.error != PduError.noError) {
        if (message.pdu.error == PduError.noSuchName) {
          break;
        }
        throw SnmpReadException(
          'SNMP GETNEXT failed for $baseOid at $cursor: ${message.pdu.error}.',
        );
      }

      if (message.pdu.varbinds.isEmpty) {
        break;
      }

      final binding = message.pdu.varbinds.first;
      if (binding.tag == VarbindType.endOfMibView.value) {
        break;
      }
      final oid = binding.oid.identifier;
      if (oid == null || !_isInOidSubtree(baseOid, oid)) {
        break;
      }
      if (oid == cursor) {
        throw SnmpReadException(
          'SNMP agent did not advance the OID while walking $baseOid.',
        );
      }

      final index = int.tryParse(oid.substring(baseOid.length + 1));
      if (index != null) {
        values[index] = binding.value;
        if (values.length > maximumInterfaces) {
          throw SnmpReadException(
            'The device exposes more than $maximumInterfaces interfaces; '
            'increase the interface limit or use a direct interface index.',
          );
        }
      }
      cursor = oid;
    }
    return values;
  }

  static bool _isInOidSubtree(String root, String candidate) =>
      candidate.startsWith('$root.');

  static bool _isTimeoutError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('timeout') || message.contains('timed out');
  }

  int _selectEthernetIndex(
    Map<int, Object?> descriptions,
    Map<int, Object?> interfaceTypes, {
    String? interfaceName,
    int? interfaceIndex,
  }) {
    if (interfaceIndex != null) {
      if (!descriptions.containsKey(interfaceIndex)) {
        throw SnmpReadException(
          'SNMP interface index $interfaceIndex was not found.',
        );
      }
      return interfaceIndex;
    }

    final ethernetIndices = interfaceTypes.entries
        .where((entry) => _asInt(entry.value) == _ethernetCsmacd)
        .map((entry) => entry.key)
        .toList(growable: false);
    if (interfaceName != null) {
      final match = ethernetIndices.where(
        (index) =>
            descriptions[index]?.toString().toLowerCase() ==
            interfaceName.toLowerCase(),
      );
      if (match.isEmpty) {
        throw SnmpReadException(
          'Ethernet interface "$interfaceName" was not found.',
        );
      }
      return match.first;
    }

    if (ethernetIndices.isEmpty) {
      throw SnmpReadException(
        'No Ethernet interface was found in the device IF-MIB.',
      );
    }
    return ethernetIndices.first;
  }

  Future<int?> _readInteger(
    Snmp session,
    String oid, {
    bool required = true,
  }) async {
    final value = await _readValue(session, oid, required: required);
    return value == null ? null : _asInt(value);
  }

  Future<Duration?> _readUptime(
    Snmp session, [
    String oid = _sysUpTimeOid,
  ]) async {
    final value = await _readValue(session, oid, required: false);
    if (value == null) {
      return null;
    }
    if (value is Duration) {
      return value;
    }
    if (value is num) {
      return Duration(microseconds: value.toInt() * 10000);
    }

    final text = value.toString().trim();
    final ticks = BigInt.tryParse(text);
    if (ticks != null) {
      return Duration(microseconds: ticks.toInt() * 10000);
    }

    final match = RegExp(r'^(\d+):([0-5]?\d):([0-5]?\d)(?:\.(\d{1,6}))?$')
        .firstMatch(text);
    if (match == null) {
      throw SnmpReadException(
        'Expected sysUpTime as TimeTicks or a duration, received $value.',
      );
    }

    final fractionalSeconds = int.parse(
      (match.group(4) ?? '').padRight(6, '0'),
    );
    return Duration(
      hours: int.parse(match.group(1)!),
      minutes: int.parse(match.group(2)!),
      seconds: int.parse(match.group(3)!),
      microseconds: fractionalSeconds,
    );
  }

  Future<double?> _readOptionalMetric(
    Snmp session,
    String? oid, {
    double scale = 1,
  }) async {
    if (oid == null) {
      return null;
    }
    final value = await _readValue(session, oid, required: false);
    if (value == null) {
      return null;
    }
    if (value is num) {
      return value.toDouble() / scale;
    }
    final numericText = value.toString().replaceAll('%', '').trim();
    final parsed = double.tryParse(numericText);
    if (parsed == null) {
      throw SnmpReadException(
        'Expected a numeric vendor metric at OID $oid, received $value.',
      );
    }
    return parsed / scale;
  }

  Future<Object?> _readValue(
    Snmp session,
    String oid, {
    required bool required,
  }) async {
    late final Message response;
    try {
      response = await session.get(Oid.fromString(oid));
    } catch (error) {
      if (!required && _isMissingOidError(error)) {
        return null;
      }
      if (_isTimeoutError(error)) {
        throw SnmpReadException(
          'SNMP timed out while reading OID $oid: $error',
        );
      }
      rethrow;
    }
    if (response.pdu.error != PduError.noError) {
      if (!required && response.pdu.error == PduError.noSuchName) {
        return null;
      }
      throw SnmpReadException(
        'SNMP GET failed for OID $oid: ${response.pdu.error}.',
      );
    }
    if (response.pdu.varbinds.isEmpty) {
      if (!required) {
        return null;
      }
      throw SnmpReadException('SNMP returned no value for OID $oid.');
    }

    final binding = response.pdu.varbinds.first;
    if (binding.tag == VarbindType.noSuchInstance.value ||
        binding.tag == VarbindType.noSuchObject.value) {
      if (!required) {
        return null;
      }
      throw SnmpReadException('The device does not expose OID $oid.');
    }
    return binding.value;
  }

  static bool _isMissingOidError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('nosuchname') ||
        message.contains('nosuchobject') ||
        message.contains('nosuchinstance');
  }

  Future<BigInt> _readCounter(
    Snmp session, {
    required String highCapacityOid,
    required String fallbackOid,
  }) async {
    final highCapacity = await _readValue(
      session,
      highCapacityOid,
      required: false,
    );
    if (highCapacity != null) {
      return _asBigInt(highCapacity);
    }

    final fallback = await _readValue(session, fallbackOid, required: true);
    return _asBigInt(fallback!);
  }

  _TrafficRates _calculateRates({
    required DeviceModel device,
    required int interfaceIndex,
    required DateTime timestamp,
    required BigInt inOctets,
    required BigInt outOctets,
  }) {
    final key = '${device.id ?? device.ipAddress}:$interfaceIndex';
    final current = _CounterSample(timestamp, inOctets, outOctets);
    final previous = _previousCounters[key];
    _previousCounters[key] = current;

    if (previous == null) {
      return const _TrafficRates();
    }
    final elapsedSeconds =
        timestamp.difference(previous.timestamp).inMicroseconds / 1000000;
    if (elapsedSeconds <= 0) {
      return const _TrafficRates();
    }

    final inDelta = _counterDelta(previous.inOctets, inOctets);
    final outDelta = _counterDelta(previous.outOctets, outOctets);
    if (inDelta == null || outDelta == null) {
      return const _TrafficRates();
    }
    return _TrafficRates(
      downloadMbps: inDelta.toDouble() * 8 / elapsedSeconds / 1000000,
      uploadMbps: outDelta.toDouble() * 8 / elapsedSeconds / 1000000,
    );
  }

  static BigInt? _counterDelta(BigInt previous, BigInt current) {
    if (current >= previous) {
      return current - previous;
    }

    const counter32Maximum = 4294967295;
    if (previous <= BigInt.from(counter32Maximum)) {
      return BigInt.from(counter32Maximum) - previous + current + BigInt.one;
    }
    return null;
  }

  static String _instanceOid(String baseOid, int index) => '$baseOid.$index';

  static int _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    final parsed = int.tryParse(value.toString());
    if (parsed == null) {
      throw SnmpReadException(
        'Expected an integer SNMP value, received $value.',
      );
    }
    return parsed;
  }

  static BigInt _asBigInt(Object? value) {
    if (value is BigInt) {
      return value;
    }
    if (value is int) {
      return BigInt.from(value);
    }
    final parsed = BigInt.tryParse(value.toString());
    if (parsed == null) {
      throw SnmpReadException('Expected an SNMP counter, received $value.');
    }
    return parsed;
  }
}

class _CounterSample {
  const _CounterSample(this.timestamp, this.inOctets, this.outOctets);

  final DateTime timestamp;
  final BigInt inOctets;
  final BigInt outOctets;
}

class _TrafficRates {
  const _TrafficRates({this.downloadMbps, this.uploadMbps});

  final double? downloadMbps;
  final double? uploadMbps;
}
