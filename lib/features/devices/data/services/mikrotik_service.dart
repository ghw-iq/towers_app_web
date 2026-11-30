import '../models/device_metrics.dart';
import '../models/device_model.dart';
import 'connection_metrics_parser.dart' as parser;
import 'mikrotik_service_stub.dart'
    if (dart.library.io) 'mikrotik_service_io.dart'
    as implementation;

export 'device_service_exceptions.dart' show DeviceConnectionException;

class MikroTikService {
  const MikroTikService({
    this.port,
    this.useSsl = false,
    this.timeout = const Duration(seconds: 5),
  });

  final int? port;
  final bool useSsl;
  final Duration timeout;

  Future<DeviceMetrics> readMetrics(DeviceModel device) {
    return implementation.MikroTikServiceIo(
      port: port,
      useSsl: useSsl,
      timeout: timeout,
    ).readMetrics(device);
  }

  Future<void> testConnection(DeviceModel device) async {
    await readMetrics(device);
  }

  static double? parseLinkSpeedMbps(String? value) =>
      parser.parseLinkSpeedMbps(value);
}
