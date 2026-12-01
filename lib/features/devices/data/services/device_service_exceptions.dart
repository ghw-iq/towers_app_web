class SnmpReadException implements Exception {
  const SnmpReadException(this.message);

  final String message;

  @override
  String toString() => message;
}
