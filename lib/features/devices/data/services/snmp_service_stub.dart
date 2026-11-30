import '../models/device_metrics.dart';
import '../models/device_model.dart';
import 'snmp_metric_oids.dart';

class SnmpServiceIo {
  SnmpServiceIo({
    int? port,
    Duration timeout = const Duration(seconds: 5),
    int retries = 2,
    int maximumInterfaces = 128,
    Map<DeviceManufacturer, SnmpMetricOids> vendorMetricOids = const {},
  });

  Future<DeviceMetrics> readMetrics(
    DeviceModel device, {
    String? interfaceName,
    int? interfaceIndex,
  }) {
    return Future.error(
      UnsupportedError(
        'اتصال SNMP المباشر عبر UDP غير متاح في تطبيق الويب. '
        'استخدم نسخة الهاتف أو سطح المكتب.',
      ),
    );
  }
}
