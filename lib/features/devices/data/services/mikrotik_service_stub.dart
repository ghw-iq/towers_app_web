import '../models/device_metrics.dart';
import '../models/device_model.dart';

class MikroTikServiceIo {
  const MikroTikServiceIo({
    int? port,
    bool useSsl = false,
    Duration timeout = const Duration(seconds: 5),
  });

  Future<DeviceMetrics> readMetrics(DeviceModel device) {
    return Future.error(
      UnsupportedError(
        'الاتصال المباشر بـ MikroTik API غير متاح في تطبيق الويب. '
        'استخدم نسخة الهاتف أو سطح المكتب.',
      ),
    );
  }
}
