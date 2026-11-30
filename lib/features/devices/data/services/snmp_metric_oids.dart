/// Vendor-specific metric OIDs must be complete scalar OIDs, including
/// their instance suffix (usually `.0`).
class SnmpMetricOids {
  const SnmpMetricOids({
    this.ccqPercent,
    this.connectedClients,
    this.signalDbm,
    this.temperatureC,
    this.voltageV,
    this.frequencyMHz,
    this.channelWidthMHz,
  });

  final String? ccqPercent;
  final String? connectedClients;
  final String? signalDbm;
  final String? temperatureC;
  final String? voltageV;
  final String? frequencyMHz;
  final String? channelWidthMHz;
}
