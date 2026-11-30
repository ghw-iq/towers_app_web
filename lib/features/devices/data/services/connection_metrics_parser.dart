double? parseLinkSpeedMbps(String? value) {
  if (value == null || value.isEmpty) {
    return null;
  }

  final match = RegExp(
    r'^\s*([\d.]+)\s*(kbps|mbps|gbps|tbps)?\s*$',
    caseSensitive: false,
  ).firstMatch(value);
  if (match == null) {
    return null;
  }

  final speed = double.tryParse(match.group(1)!);
  if (speed == null) {
    return null;
  }
  return switch (match.group(2)?.toLowerCase()) {
    'kbps' => speed / 1000,
    'gbps' => speed * 1000,
    'tbps' => speed * 1000000,
    _ => speed,
  };
}
