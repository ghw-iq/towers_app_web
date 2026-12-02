import 'device_model.dart';

class DeviceMetrics {
  const DeviceMetrics({
    required this.online,
    required this.sampledAt,
    this.interfaceName,
    this.interfaceIsUp,
    this.lanSpeedMbps,
    this.downloadMbps,
    this.uploadMbps,
    this.ccqPercent,
    this.connectedClients,
    this.signalDbm,
    this.detectedManufacturer,
    this.sysObjectId,
    this.deviceDescription,
    this.firmwareVersion,
    this.uptime,
    this.linkUptime,
    this.temperatureC,
    this.voltageV,
    this.frequencyMHz,
    this.channelWidthMHz,
    this.radioDownloadMbps,
    this.radioUploadMbps,
    this.txPacketErrorRatePercent,
    this.rxPacketErrorRatePercent,
    this.inputErrors,
    this.outputErrors,
    this.inputDrops,
    this.outputDrops,
    this.warning,
    this.connectedSubscribers = const [],
  });

  final bool online;
  final DateTime sampledAt;
  final String? interfaceName;
  final bool? interfaceIsUp;
  final double? lanSpeedMbps;
  final double? downloadMbps;
  final double? uploadMbps;
  final double? ccqPercent;
  final int? connectedClients;
  final double? signalDbm;
  final DeviceManufacturer? detectedManufacturer;
  final String? sysObjectId;
  final String? deviceDescription;
  final String? firmwareVersion;
  final Duration? uptime;
  final Duration? linkUptime;
  final double? temperatureC;
  final double? voltageV;
  final double? frequencyMHz;
  final double? channelWidthMHz;
  final double? radioDownloadMbps;
  final double? radioUploadMbps;
  final double? txPacketErrorRatePercent;
  final double? rxPacketErrorRatePercent;
  final int? inputErrors;
  final int? outputErrors;
  final int? inputDrops;
  final int? outputDrops;
  final String? warning;
  final List<ConnectedSubscriber> connectedSubscribers;
}

class ConnectedSubscriber {
  const ConnectedSubscriber({
    this.ipAddress,
    this.macAddress,
    this.hostName,
    this.radioName,
    this.signalDbm,
    this.downloadMbps,
    this.uploadMbps,
  });

  final String? ipAddress;
  final String? macAddress;
  final String? hostName;
  final String? radioName;
  final double? signalDbm;
  final double? downloadMbps;
  final double? uploadMbps;
}
