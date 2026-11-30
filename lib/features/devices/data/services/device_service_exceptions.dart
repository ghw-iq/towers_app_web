class DeviceConnectionException implements Exception {
  const DeviceConnectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SnmpReadException implements Exception {
  const SnmpReadException(this.message);

  final String message;

  @override
  String toString() => message;
}
