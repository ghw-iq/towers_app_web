bool isValidIpAddress(String value) {
  final address = value.trim();
  if (address.isEmpty) {
    return false;
  }

  if (address.contains(':')) {
    return _isValidIpv6(address);
  }
  return _isValidIpv4(address);
}

bool _isValidIpv4(String address) {
  final parts = address.split('.');
  if (parts.length != 4) {
    return false;
  }

  for (final part in parts) {
    if (part.isEmpty ||
        part.length > 3 ||
        (part.length > 1 && part.startsWith('0'))) {
      return false;
    }
    final octet = int.tryParse(part);
    if (octet == null || octet < 0 || octet > 255) {
      return false;
    }
  }
  return true;
}

bool _isValidIpv6(String address) {
  if (address.contains('%')) {
    return false;
  }

  final compressionIndex = address.indexOf('::');
  if (compressionIndex != -1 &&
      address.indexOf('::', compressionIndex + 2) != -1) {
    return false;
  }

  var addressWithoutIpv4 = address;
  var ipv4GroupCount = 0;
  if (address.contains('.')) {
    final lastColon = address.lastIndexOf(':');
    if (lastColon == -1 || !_isValidIpv4(address.substring(lastColon + 1))) {
      return false;
    }
    addressWithoutIpv4 = address.substring(0, lastColon);
    ipv4GroupCount = 2;
  }

  final hasCompression = addressWithoutIpv4.contains('::');
  final groups = addressWithoutIpv4.split(':');
  if (hasCompression) {
    groups.removeWhere((group) => group.isEmpty);
  } else if (groups.any((group) => group.isEmpty)) {
    return false;
  }

  if (groups.any(
    (group) => group.length > 4 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(group),
  )) {
    return false;
  }

  final totalGroups = groups.length + ipv4GroupCount;
  return hasCompression ? totalGroups < 8 : totalGroups == 8;
}
