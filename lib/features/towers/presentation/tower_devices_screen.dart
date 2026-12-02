import 'package:flutter/material.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../devices/data/models/device_metrics.dart';
import '../../devices/data/models/device_model.dart';
import '../../devices/data/services/snmp_service.dart';
import '../../devices/presentation/device_details_screen.dart';
import '../../devices/presentation/device_form_screen.dart';
import '../data/models/tower_model.dart';

class TowerDevicesScreen extends StatefulWidget {
  const TowerDevicesScreen({super.key, required this.tower});

  final TowerModel tower;

  @override
  State<TowerDevicesScreen> createState() => _TowerDevicesScreenState();
}

class _TowerDevicesScreenState extends State<TowerDevicesScreen> {
  final _database = DatabaseHelper.instance;
  final _snmpService = SnmpService();

  List<DeviceModel> _devices = const [];
  final Map<int, _DeviceProbe> _probes = {};
  bool _loading = true;
  bool _probing = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final devices = await _database.getDevicesForTower(widget.tower.id!);
      if (!mounted) {
        return;
      }
      setState(() {
        _devices = devices;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  Future<DeviceMetrics> _readMetrics(DeviceModel device) {
    return _snmpService.readMetrics(device);
  }

  Future<void> _probeAll() async {
    if (_probing || _devices.isEmpty) {
      return;
    }
    setState(() => _probing = true);
    for (final device in _devices) {
      if (!mounted) {
        return;
      }
      try {
        final metrics = await _readMetrics(device);
        setState(() {
          _probes[device.id!] = _DeviceProbe(
            isOnline: metrics.online,
            metrics: metrics,
          );
        });
      } catch (error) {
        setState(() {
          _probes[device.id!] = _DeviceProbe(
            isOnline: false,
            error: error.toString(),
          );
        });
      }
    }
    if (mounted) {
      setState(() => _probing = false);
    }
  }

  Future<void> _editDevice([DeviceModel? device]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            DeviceFormScreen(towerId: widget.tower.id!, device: device),
      ),
    );
    if (saved == true && mounted) {
      if (device?.id != null) {
        _probes.remove(device!.id);
      }
      await _loadDevices();
    }
  }

  Future<void> _openDevice(DeviceModel device) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DeviceDetailsScreen(device: device),
      ),
    );
    if (mounted) {
      await _loadDevices();
    }
  }

  Future<void> _deleteDevice(DeviceModel device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الجهاز؟'),
        content: Text('سيتم حذف «${device.name}» من هذا البرج.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await _database.deleteDevice(device.id!);
      _probes.remove(device.id);
      await _loadDevices();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر حذف الجهاز: $error', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final links = _devices
        .where((device) => device.role == DeviceRole.ptpLink)
        .toList(growable: false);
    final sectors = _devices
        .where((device) => device.role == DeviceRole.sector)
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.tower.name),
        actions: [
          IconButton(
            tooltip: 'فحص اتصال الأجهزة',
            onPressed: _probing || _loading ? null : _probeAll,
            icon: _probing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_tethering),
          ),
          IconButton(
            tooltip: 'تحديث القائمة',
            onPressed: _loadDevices,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? _LoadError(message: _loadError!, onRetry: _loadDevices)
              : _devices.isEmpty
                  ? const _NoDevices()
                  : RefreshIndicator(
                      onRefresh: _loadDevices,
                      child: ListView(
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 96),
                        children: [
                          _SectionHeader(
                            icon: Icons.swap_horiz,
                            title: 'اللينكات الرئيسية (PTP)',
                            count: links.length,
                          ),
                          if (links.isEmpty)
                            const _SectionEmpty(
                                message: 'لا توجد لينكات رئيسية.')
                          else
                            ...links.map(_buildDeviceCard),
                          const SizedBox(height: 18),
                          _SectionHeader(
                            icon: Icons.wifi,
                            title: 'السيكتورات (Sectors)',
                            count: sectors.length,
                          ),
                          if (sectors.isEmpty)
                            const _SectionEmpty(message: 'لا توجد سيكتورات.')
                          else
                            ...sectors.map(_buildDeviceCard),
                        ],
                      ),
                    ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editDevice(),
        icon: const Icon(Icons.add),
        label: const Text('إضافة جهاز'),
      ),
    );
  }

  Widget _buildDeviceCard(DeviceModel device) {
    final probe = _probes[device.id];
    final hasSectorAlert = probe?.isOnline == true &&
        device.role == DeviceRole.sector &&
        ((probe?.metrics?.ccqPercent != null &&
                probe!.metrics!.ccqPercent! < 60) ||
            (probe?.metrics?.signalDbm != null &&
                probe!.metrics!.signalDbm! < -60));
    final statusColor = probe == null
        ? Theme.of(context).colorScheme.outline
        : hasSectorAlert
            ? Theme.of(context).colorScheme.error
            : probe.isOnline
                ? Colors.green
                : Theme.of(context).colorScheme.error;
    final statusLabel = probe == null
        ? 'غير مفحوص'
        : hasSectorAlert
            ? 'تنبيه ذكي'
            : probe.isOnline
                ? 'متصل'
                : 'غير متصل';

    return Card(
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => _openDevice(device),
        leading: Icon(
          device.manufacturer == DeviceManufacturer.mikrotik
              ? Icons.router
              : Icons.settings_input_antenna,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(device.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_manufacturerName(device.manufacturer)} • ${device.ipAddress}',
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.circle, size: 9, color: statusColor),
                const SizedBox(width: 6),
                Text(statusLabel),
              ],
            ),
            if (probe?.isOnline == true) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    'LAN ${_formatPortSpeed(probe!.metrics?.lanSpeedMbps)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (device.role == DeviceRole.sector)
                    Text(
                      'متصلون ${probe.metrics?.connectedClients ?? probe.metrics?.connectedSubscribers.length ?? 0}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Text(
                    'Signal ${_formatSignal(probe.metrics?.signalDbm)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (probe.metrics?.ccqPercent != null)
                    Text(
                      'CCQ ${probe.metrics!.ccqPercent!.toStringAsFixed(1)}%',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else if (probe.metrics?.txPacketErrorRatePercent != null ||
                      probe.metrics?.rxPacketErrorRatePercent != null)
                    Text(
                      'PER Tx ${_formatPercent(probe.metrics?.txPacketErrorRatePercent)}'
                      ' / Rx ${_formatPercent(probe.metrics?.rxPacketErrorRatePercent)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    Text('CCQ —', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
            if (probe?.error != null)
              Text(
                probe!.error!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (action) {
            if (action == 'edit') {
              _editDevice(device);
            } else if (action == 'delete') {
              _deleteDevice(device);
            } else {
              _openDevice(device);
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'details',
              child: ListTile(
                leading: Icon(Icons.monitor_heart_outlined),
                title: Text('التفاصيل'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'edit',
              child: ListTile(
                leading: Icon(Icons.edit_outlined),
                title: Text('تعديل'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'delete',
              child: ListTile(
                leading: Icon(Icons.delete_outline),
                title: Text('حذف'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _manufacturerName(DeviceManufacturer manufacturer) =>
      switch (manufacturer) {
        DeviceManufacturer.mikrotik => 'MikroTik',
        DeviceManufacturer.ubnt => 'Ubiquiti',
        DeviceManufacturer.mimosa => 'Mimosa',
      };

  String _formatPortSpeed(double? speedMbps) {
    if (speedMbps == null) {
      return 'غير متاح';
    }
    return '${speedMbps.toStringAsFixed(speedMbps % 1 == 0 ? 0 : 1)} Mbps';
  }

  String _formatSignal(double? signalDbm) =>
      signalDbm == null ? 'غير متاح' : '${signalDbm.toStringAsFixed(1)} dBm';

  String _formatPercent(double? value) =>
      value == null ? '—' : '${value.toStringAsFixed(1)}%';
}

class _DeviceProbe {
  const _DeviceProbe({required this.isOnline, this.metrics, this.error});

  final bool isOnline;
  final DeviceMetrics? metrics;
  final String? error;
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.count,
  });

  final IconData icon;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8, bottom: 4),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Chip(label: Text('$count')),
        ],
      ),
    );
  }
}

class _SectionEmpty extends StatelessWidget {
  const _SectionEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 4, 12),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.outline),
      ),
    );
  }
}

class _NoDevices extends StatelessWidget {
  const _NoDevices();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.router_outlined, size: 54),
            SizedBox(height: 14),
            Text('لا توجد أجهزة في هذا البرج'),
            SizedBox(height: 6),
            Text('أضف سيكتوراً أو رابط PTP للبدء.'),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('تعذر تحميل الأجهزة: $message', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              child: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
