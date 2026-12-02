import 'dart:async';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../data/models/device_metrics.dart';
import '../data/models/device_model.dart';
import '../data/services/snmp_service.dart';

class DeviceDetailsScreen extends ConsumerStatefulWidget {
  const DeviceDetailsScreen({super.key, required this.device});

  final DeviceModel device;

  @override
  ConsumerState<DeviceDetailsScreen> createState() =>
      _DeviceDetailsScreenState();
}

class _DeviceDetailsScreenState extends ConsumerState<DeviceDetailsScreen> {
  static const _refreshInterval = Duration(seconds: 3);

  late final SnmpService _snmpService;
  final List<_TrafficSample> _history = [];
  Timer? _timer;
  DeviceMetrics? _metrics;
  String? _lastError;
  bool _polling = false;
  int? _previousClientCount;
  bool _clientCountDropped = false;

  @override
  void initState() {
    super.initState();
    _snmpService = SnmpService();
    _refresh();
    _timer = Timer.periodic(_refreshInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_polling) {
      return;
    }
    _polling = true;
    try {
      final metrics = await _snmpService.readMetrics(widget.device);
      if (!mounted) {
        return;
      }
      setState(() {
        _metrics = metrics;
        _lastError = null;
        final currentClients = metrics.connectedClients;
        _clientCountDropped = widget.device.role == DeviceRole.sector &&
            _previousClientCount != null &&
            currentClients != null &&
            currentClients < _previousClientCount!;
        if (currentClients != null) {
          _previousClientCount = currentClients;
        }
        if (metrics.downloadMbps != null && metrics.uploadMbps != null) {
          _history.add(
            _TrafficSample(
              downloadMbps: metrics.downloadMbps!,
              uploadMbps: metrics.uploadMbps!,
            ),
          );
          if (_history.length > 30) {
            _history.removeAt(0);
          }
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => _lastError = error.toString());
      }
    } finally {
      _polling = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final metrics = _metrics;
    final isConnected = metrics?.online == true && _lastError == null;
    final subscribers =
        ref.watch(allSubscribersProvider).value ?? const <Subscriber>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.device.name),
        actions: [
          IconButton(
            tooltip: 'تحديث الآن',
            onPressed: _polling ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: colorScheme.primaryContainer,
                      child: Icon(
                        widget.device.manufacturer ==
                                DeviceManufacturer.mikrotik
                            ? Icons.router
                            : Icons.settings_input_antenna,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.device.ipAddress,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_manufacturerName(widget.device.manufacturer)}'
                            ' • ${_roleName(widget.device.role)}'
                            ' • Port ${widget.device.port}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    _StatusBadge(
                      label: metrics == null && _polling
                          ? 'جارٍ الفحص'
                          : isConnected
                              ? 'متصل'
                              : 'غير متصل',
                      color: metrics == null && _polling
                          ? colorScheme.outline
                          : isConnected
                              ? Colors.green
                              : colorScheme.error,
                    ),
                  ],
                ),
              ),
            ),
            if (_lastError != null) ...[
              const SizedBox(height: 8),
              Card(
                color: colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'تعذر تحديث القياسات: $_lastError',
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
              ),
            ],
            if (metrics?.warning != null) ...[
              const SizedBox(height: 8),
              Card(
                color: colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    metrics!.warning!,
                    style: TextStyle(color: colorScheme.onTertiaryContainer),
                  ),
                ),
              ),
            ],
            if (widget.device.role == DeviceRole.sector) ...[
              const SizedBox(height: 8),
              _SectorAlerts(
                metrics: metrics,
                clientCountDropped: _clientCountDropped,
              ),
            ],
            if (metrics?.detectedManufacturer != null ||
                metrics?.deviceDescription != null ||
                metrics?.sysObjectId != null ||
                metrics?.firmwareVersion != null) ...[
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    if (metrics?.detectedManufacturer != null)
                      ListTile(
                        leading: const Icon(Icons.business_outlined),
                        title: const Text('الشركة المكتشفة'),
                        subtitle: Text(
                          _manufacturerName(metrics!.detectedManufacturer!),
                        ),
                        dense: true,
                      ),
                    if (metrics?.deviceDescription != null)
                      ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: const Text('الجهاز / الوصف'),
                        subtitle: Text(metrics!.deviceDescription!),
                        dense: true,
                      ),
                    if (metrics?.sysObjectId != null)
                      ListTile(
                        leading: const Icon(Icons.fingerprint),
                        title: const Text('sysObjectID'),
                        subtitle: Text(metrics!.sysObjectId!),
                        dense: true,
                      ),
                    if (metrics?.firmwareVersion != null)
                      ListTile(
                        leading: const Icon(Icons.system_update_alt),
                        title: const Text('إصدار البرنامج الثابت'),
                        subtitle: Text(metrics!.firmwareVersion!),
                        dense: true,
                      ),
                  ],
                ),
              ),
            ],
            if (widget.device.manufacturer != DeviceManufacturer.mikrotik &&
                metrics != null &&
                metrics.ccqPercent == null &&
                metrics.connectedClients == null &&
                metrics.signalDbm == null &&
                metrics.frequencyMHz == null &&
                metrics.channelWidthMHz == null) ...[
              const SizedBox(height: 8),
              Text(
                'لم يُعِد الجهاز مقاييس راديو معروفة. تحقق من إصدار البرنامج '
                'الثابت أو أضف OID مخصصاً من شاشة التعديل.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'حالة منفذ LAN',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _LanStatusCard(metrics: metrics),
            const SizedBox(height: 14),
            Text(
              'الترافيك اللحظي',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'Download / Rx',
                    value: _formatMbps(metrics?.downloadMbps),
                    icon: Icons.south,
                    color: Colors.lightBlueAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'Upload / Tx',
                    value: _formatMbps(metrics?.uploadMbps),
                    icon: Icons.north,
                    color: Colors.orangeAccent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _TrafficChart(history: _history),
            const SizedBox(height: 14),
            Text(
              'بيانات الراديو',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'قوة الإشارة',
                    value: metrics?.signalDbm == null
                        ? '—'
                        : '${metrics!.signalDbm!.toStringAsFixed(1)} dBm',
                    icon: Icons.network_wifi,
                    color: Colors.purpleAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'التردد',
                    value: _formatMHz(metrics?.frequencyMHz),
                    icon: Icons.waves,
                    color: Colors.cyanAccent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'عرض القناة',
                    value: _formatMHz(metrics?.channelWidthMHz),
                    icon: Icons.settings_ethernet,
                    color: Colors.lightGreenAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'عملاء لاسلكيون',
                    value: metrics?.connectedClients?.toString() ?? '—',
                    icon: Icons.people_outline,
                    color: Colors.amberAccent,
                  ),
                ),
              ],
            ),
            if (metrics?.ccqPercent != null) ...[
              const SizedBox(height: 10),
              _MetricCard(
                label: 'CCQ',
                value: '${metrics!.ccqPercent!.toStringAsFixed(1)}%',
                icon: Icons.speed,
                color: Colors.tealAccent,
              ),
            ],
            if (widget.device.role == DeviceRole.sector) ...[
              const SizedBox(height: 14),
              Text(
                'المشتركون المتصلون بالسيكتور',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _ConnectedSubscribersCard(
                subscribers: metrics?.connectedSubscribers ?? const [],
                aggregateCount: metrics?.connectedClients,
                lanSpeedMbps: metrics?.lanSpeedMbps,
                registeredSubscribers: subscribers,
              ),
            ],
            if (metrics?.txPacketErrorRatePercent != null ||
                metrics?.rxPacketErrorRatePercent != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'PER Tx (خطأ الحزم)',
                      value: _formatPercent(metrics?.txPacketErrorRatePercent),
                      icon: Icons.north,
                      color: Colors.orangeAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricCard(
                      label: 'PER Rx (خطأ الحزم)',
                      value: _formatPercent(metrics?.rxPacketErrorRatePercent),
                      icon: Icons.south,
                      color: Colors.lightBlueAccent,
                    ),
                  ),
                ],
              ),
            ],
            if (metrics?.radioDownloadMbps != null ||
                metrics?.radioUploadMbps != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'PHY Rx',
                      value: _formatMbps(metrics?.radioDownloadMbps),
                      icon: Icons.south,
                      color: Colors.lightBlueAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricCard(
                      label: 'PHY Tx',
                      value: _formatMbps(metrics?.radioUploadMbps),
                      icon: Icons.north,
                      color: Colors.orangeAccent,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'صحة الجهاز والمنفذ',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'الحرارة',
                    value: metrics?.temperatureC == null
                        ? '—'
                        : '${metrics!.temperatureC!.toStringAsFixed(1)} °C',
                    icon: Icons.thermostat,
                    color: Colors.deepOrangeAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'الفولتية',
                    value: metrics?.voltageV == null
                        ? '—'
                        : '${metrics!.voltageV!.toStringAsFixed(2)} V',
                    icon: Icons.electrical_services,
                    color: Colors.yellowAccent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (metrics?.linkUptime != null) ...[
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'وقت تشغيل الرابط',
                      value: _formatUptime(metrics?.linkUptime),
                      icon: Icons.link,
                      color: Colors.tealAccent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricCard(
                      label: 'وقت تشغيل الجهاز',
                      value: _formatUptime(metrics?.uptime),
                      icon: Icons.timer_outlined,
                      color: Colors.cyanAccent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ] else
              _MetricCard(
                label: 'وقت تشغيل الجهاز',
                value: _formatUptime(metrics?.uptime),
                icon: Icons.timer_outlined,
                color: Colors.tealAccent,
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'أخطاء / Drops (Rx)',
                    value: _formatCounterPair(
                      metrics?.inputErrors,
                      metrics?.inputDrops,
                    ),
                    icon: Icons.error_outline,
                    color: Colors.redAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MetricCard(
                    label: 'أخطاء / Drops (Tx)',
                    value: _formatCounterPair(
                      metrics?.outputErrors,
                      metrics?.outputDrops,
                    ),
                    icon: Icons.warning_amber_outlined,
                    color: Colors.orangeAccent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              metrics == null
                  ? 'بانتظار أول قراءة...'
                  : 'آخر تحديث ${_formatTime(metrics.sampledAt)}'
                      ' • تحديث تلقائي كل 3 ثوانٍ',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (metrics == null && _polling)
              const Center(child: CircularProgressIndicator()),
            if (_lastError != null)
              Center(
                child: TextButton.icon(
                  onPressed: _polling ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectorAlerts extends StatelessWidget {
  const _SectorAlerts({
    required this.metrics,
    required this.clientCountDropped,
  });

  final DeviceMetrics? metrics;
  final bool clientCountDropped;

  @override
  Widget build(BuildContext context) {
    final warnings = <String>[];
    if (metrics?.ccqPercent != null && metrics!.ccqPercent! < 60) {
      warnings.add(
        'جودة الرابط CCQ منخفضة (${metrics!.ccqPercent!.toStringAsFixed(1)}%)؛ '
        'الحد الذكي: أقل من 60%.',
      );
    }
    if (metrics?.signalDbm != null && metrics!.signalDbm! < -60) {
      warnings.add(
        'إشارة السيكتور ضعيفة (${metrics!.signalDbm!.toStringAsFixed(1)} dBm)؛ '
        'الحد الذكي: أقل من -60 dBm.',
      );
    }
    if (clientCountDropped) {
      warnings.add(
        'انخفض عدد المشتركين المتصلين إلى '
        '${metrics?.connectedClients ?? 0}.',
      );
    }
    if (warnings.isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.notifications_active_outlined,
                color: colors.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تنبيهات السيكتور الذكية',
                    style: TextStyle(
                      color: colors.onErrorContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final warning in warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '• $warning',
                        style: TextStyle(color: colors.onErrorContainer),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectedSubscribersCard extends StatelessWidget {
  const _ConnectedSubscribersCard({
    required this.subscribers,
    required this.aggregateCount,
    required this.lanSpeedMbps,
    required this.registeredSubscribers,
  });

  final List<ConnectedSubscriber> subscribers;
  final int? aggregateCount;
  final double? lanSpeedMbps;
  final List<Subscriber> registeredSubscribers;

  @override
  Widget build(BuildContext context) {
    final countText =
        aggregateCount?.toString() ?? subscribers.length.toString();
    if (subscribers.isEmpty) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.people_outline),
          title: Text('$countText مشترك متصل'),
          subtitle: Text(
            lanSpeedMbps == null
                ? 'سرعة منفذ البورت غير متاحة'
                : 'البورت المقروء: ${lanSpeedMbps!.toStringAsFixed(lanSpeedMbps! % 1 == 0 ? 0 : 1)} Mbps',
          ),
        ),
      );
    }

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.people_outline),
            title: Text('$countText مشترك متصل'),
            subtitle: Text(
              lanSpeedMbps == null
                  ? 'سرعة منفذ البورت غير متاحة'
                  : 'البورت المقروء: ${lanSpeedMbps!.toStringAsFixed(lanSpeedMbps! % 1 == 0 ? 0 : 1)} Mbps',
            ),
          ),
          const Divider(height: 1),
          for (final subscriber in subscribers)
            Builder(
              builder: (context) {
                final matches = registeredSubscribers.where((item) {
                  final ipMatches = subscriber.ipAddress != null &&
                      item.ipAddress != null &&
                      item.ipAddress!.trim() == subscriber.ipAddress!.trim();
                  final macMatches = subscriber.macAddress != null &&
                      item.macAddress != null &&
                      item.macAddress!
                              .replaceAll('-', ':')
                              .toUpperCase()
                              .trim() ==
                          subscriber.macAddress!
                              .replaceAll('-', ':')
                              .toUpperCase()
                              .trim();
                  return ipMatches || macMatches;
                });
                final registered = matches.isEmpty ? null : matches.first;
                final displayName = registered?.fullName ??
                    subscriber.radioName ??
                    subscriber.hostName ??
                    subscriber.ipAddress ??
                    subscriber.macAddress ??
                    'تفاصيل غير متاحة';
                return ListTile(
                  leading: const Icon(Icons.router_outlined),
                  title: Text(displayName),
                  subtitle: Text(
                    [
                      if (subscriber.radioName != null &&
                          registered?.fullName != null)
                        'المشترك ${registered!.fullName}',
                      if (subscriber.radioName != null)
                        'Radio Name ${subscriber.radioName}',
                      if (subscriber.hostName != null &&
                          subscriber.ipAddress != null)
                        'IP ${subscriber.ipAddress}',
                      if (subscriber.hostName == null &&
                          subscriber.ipAddress != null)
                        'IP ${subscriber.ipAddress}',
                      if (subscriber.macAddress != null)
                        'MAC ${subscriber.macAddress}',
                      if (subscriber.signalDbm != null)
                        'إشارة ${subscriber.signalDbm!.toStringAsFixed(1)} dBm',
                      if (subscriber.downloadMbps != null)
                        'Rx ${_formatSubscriberMbps(subscriber.downloadMbps)}',
                      if (subscriber.uploadMbps != null)
                        'Tx ${_formatSubscriberMbps(subscriber.uploadMbps)}',
                    ].join(' • '),
                  ),
                  trailing: subscriber.signalDbm == null
                      ? null
                      : Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: subscriber.signalDbm!.abs() < 60
                                ? Colors.green
                                : Colors.red,
                            shape: BoxShape.circle,
                          ),
                        ),
                  dense: true,
                );
              },
            ),
        ],
      ),
    );
  }
}

String _formatSubscriberMbps(double? value) {
  if (value == null) {
    return '—';
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} Mbps';
}

class _LanStatusCard extends StatelessWidget {
  const _LanStatusCard({required this.metrics});

  final DeviceMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    final speed = metrics?.lanSpeedMbps;
    final isDisconnected = metrics?.interfaceIsUp == false;
    final isGigabit = speed != null && speed >= 950;
    final isHundred = speed != null && speed >= 90 && speed <= 110;
    final color = isDisconnected
        ? Theme.of(context).colorScheme.error
        : isGigabit
            ? Colors.green
            : isHundred
                ? Colors.orange
                : Theme.of(context).colorScheme.primary;
    final speedText = isDisconnected
        ? 'LAN مفصول'
        : speed == null
            ? 'غير متاح'
            : '${speed.round()} Mbps';

    return Card(
      child: ListTile(
        leading: Icon(Icons.settings_ethernet, color: color),
        title: Text(speedText, style: TextStyle(color: color)),
        subtitle: Text(
          metrics?.interfaceName ??
              (isDisconnected ? 'تحقق من الكابل والمنفذ' : 'منفذ Ethernet'),
        ),
        trailing: metrics?.interfaceIsUp == null
            ? const Icon(Icons.help_outline)
            : Icon(
                metrics!.interfaceIsUp! ? Icons.check_circle : Icons.cancel,
                color: color,
              ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 10),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _TrafficChart extends StatelessWidget {
  const _TrafficChart({required this.history});

  final List<_TrafficSample> history;

  @override
  Widget build(BuildContext context) {
    if (history.length < 2) {
      return Card(
        child: SizedBox(
          height: 190,
          child: Center(
            child: Text(
              'يظهر الرسم بعد استقبال قراءتين للترافيك.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      );
    }

    final rxSpots = [
      for (var index = 0; index < history.length; index++)
        FlSpot(index.toDouble(), history[index].downloadMbps),
    ];
    final txSpots = [
      for (var index = 0; index < history.length; index++)
        FlSpot(index.toDouble(), history[index].uploadMbps),
    ];
    final maximumValue = history.fold<double>(
      0,
      (maxValue, sample) =>
          math.max(maxValue, math.max(sample.downloadMbps, sample.uploadMbps)),
    );
    final maxY = maximumValue <= 0 ? 1.0 : maximumValue * 1.2;
    return Card(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 20, 12),
        child: Column(
          children: [
            SizedBox(
              height: 190,
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: (history.length - 1).toDouble(),
                  minY: 0,
                  maxY: maxY,
                  gridData: const FlGridData(show: true),
                  borderData: FlBorderData(show: false),
                  titlesData: const FlTitlesData(
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: rxSpots,
                      isCurved: true,
                      color: Colors.lightBlueAccent,
                      barWidth: 2,
                      dotData: const FlDotData(show: false),
                    ),
                    LineChartBarData(
                      spots: txSpots,
                      isCurved: true,
                      color: Colors.orangeAccent,
                      barWidth: 2,
                      dotData: const FlDotData(show: false),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Legend(color: Colors.lightBlueAccent, label: 'Rx Mbps'),
                const SizedBox(width: 20),
                _Legend(color: Colors.orangeAccent, label: 'Tx Mbps'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _TrafficSample {
  const _TrafficSample({required this.downloadMbps, required this.uploadMbps});

  final double downloadMbps;
  final double uploadMbps;
}

String _manufacturerName(DeviceManufacturer manufacturer) =>
    switch (manufacturer) {
      DeviceManufacturer.mikrotik => 'MikroTik',
      DeviceManufacturer.ubnt => 'UBNT',
      DeviceManufacturer.mimosa => 'Mimosa',
    };

String _roleName(DeviceRole role) => switch (role) {
      DeviceRole.sector => 'Sector',
      DeviceRole.ptpLink => 'PTP',
    };

String _formatMbps(double? value) {
  if (value == null) {
    return '—';
  }
  return value.abs() < 1
      ? '${(value * 1000).toStringAsFixed(1)} kbps'
      : '${value.toStringAsFixed(2)} Mbps';
}

String _formatPercent(double? value) =>
    value == null ? '—' : '${value.toStringAsFixed(2)}%';

String _formatMHz(double? value) =>
    value == null ? '—' : '${value.toStringAsFixed(1)} MHz';

String _formatCounterPair(int? errors, int? drops) =>
    errors == null && drops == null
        ? '—'
        : 'Errors ${errors ?? '—'} • Drops ${drops ?? '—'}';

String _formatUptime(Duration? uptime) {
  if (uptime == null) {
    return '—';
  }
  final days = uptime.inDays;
  final hours = uptime.inHours.remainder(24);
  final minutes = uptime.inMinutes.remainder(60);
  return days > 0
      ? '${days}d ${hours}h ${minutes}m'
      : '${uptime.inHours}h ${minutes}m';
}

String _formatTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  final second = local.second.toString().padLeft(2, '0');
  return '$hour:$minute:$second';
}
