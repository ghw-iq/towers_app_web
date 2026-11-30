import '../models/device_metrics.dart';
import '../models/device_model.dart';
import 'snmp_metric_oids.dart';
import 'snmp_service_stub.dart'
    if (dart.library.io) 'snmp_service_io.dart'
    as implementation;

export 'snmp_metric_oids.dart';
export 'device_service_exceptions.dart' show SnmpReadException;

class SnmpService {
  SnmpService({
    int? port,
    this.timeout = const Duration(seconds: 5),
    this.retries = 2,
    this.maximumInterfaces = 128,
    Map<DeviceManufacturer, SnmpMetricOids> vendorMetricOids = const {},
  }) : _delegate = implementation.SnmpServiceIo(
         port: port,
         timeout: timeout,
         retries: retries,
         maximumInterfaces: maximumInterfaces,
         vendorMetricOids: vendorMetricOids,
       );

  final Duration timeout;
  final int retries;
  final int maximumInterfaces;
  final implementation.SnmpServiceIo _delegate;

  Future<DeviceMetrics> readMetrics(
    DeviceModel device, {
    String? interfaceName,
    int? interfaceIndex,
  }) {
    return _delegate.readMetrics(
      device,
      interfaceName: interfaceName,
      interfaceIndex: interfaceIndex,
    );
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
}
