import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../devices/data/models/device_model.dart';
import '../../devices/data/services/mikrotik_service.dart';
import '../../devices/data/services/snmp_service.dart';
import '../data/models/tower_model.dart';
import 'tower_devices_screen.dart';
import 'tower_name_dialog.dart';

class TowersScreen extends StatefulWidget {
  const TowersScreen({super.key});

  @override
  State<TowersScreen> createState() => _TowersScreenState();
}

class _TowersScreenState extends State<TowersScreen> {
  final _database = DatabaseHelper.instance;
  final _mikroTikService = const MikroTikService();
  final _snmpService = SnmpService();
  List<TowerModel> _towers = const [];
  Map<int, int> _deviceCounts = const {};
  final Map<int, _TowerHealth> _health = {};
  bool _backupBusy = false;
  bool _checkingHealth = false;
  bool _loadingTowers = true;
  String? _towerLoadError;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadTowers(showLoading: false);
  }

  Future<void> _reload() => _loadTowers();

  Future<void> _loadTowers({bool showLoading = true}) async {
    final generation = ++_loadGeneration;
    if (showLoading && mounted) {
      setState(() {
        _loadingTowers = true;
        _towerLoadError = null;
        _health.clear();
      });
    }

    try {
      final towers = await _database.getTowers();
      final counts = await Future.wait(
        towers.map((tower) async {
          final devices = await _database.getDevicesForTower(tower.id!);
          return MapEntry(tower.id!, devices.length);
        }),
      );
      if (!mounted || generation != _loadGeneration) {
        return;
      }

      setState(() {
        _towers = towers;
        _deviceCounts = Map.fromEntries(counts);
        _loadingTowers = false;
        _towerLoadError = null;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        _loadingTowers = false;
        _towerLoadError = error.toString();
      });
    }
  }

  Future<void> _checkAllTowers() async {
    if (_checkingHealth) {
      return;
    }
    setState(() {
      _checkingHealth = true;
      _health.clear();
    });
    try {
      final towers = await _database.getTowers();
      for (final tower in towers) {
        if (!mounted) {
          return;
        }
        var online = 0;
        var offline = 0;
        final errors = <String>[];
        final devices = await _database.getDevicesForTower(tower.id!);
        for (final device in devices) {
          if (!mounted) {
            return;
          }
          try {
            final metrics = await switch (device.manufacturer) {
              DeviceManufacturer.mikrotik => _mikroTikService.readMetrics(
                  device,
                ),
              DeviceManufacturer.ubnt ||
              DeviceManufacturer.mimosa =>
                _snmpService.readMetrics(device),
            };
            if (metrics.online) {
              online++;
            } else {
              offline++;
            }
          } catch (error) {
            offline++;
            errors.add('${device.name}: $error');
          }
        }
        if (mounted) {
          setState(() {
            _health[tower.id!] = _TowerHealth(
              online: online,
              offline: offline,
              errors: errors,
            );
          });
        }
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر فحص الأبراج: $error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _checkingHealth = false);
      }
    }
  }

  Future<void> _openTower(TowerModel tower) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TowerDevicesScreen(tower: tower)),
    );
    if (mounted) {
      await _reload();
    }
  }

  Future<void> _editTower([TowerModel? tower]) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => TowerNameDialog(
        title: tower == null ? 'إضافة برج' : 'تعديل البرج',
        initialName: tower?.name ?? '',
      ),
    );

    if (name == null || !mounted) {
      return;
    }
    try {
      if (tower == null) {
        await _database.insertTower(TowerModel(name: name));
      } else {
        await _database.updateTower(TowerModel(id: tower.id, name: name));
      }
      await _reload();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر حفظ البرج: $error', isError: true);
      }
    }
  }

  Future<void> _deleteTower(TowerModel tower) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف البرج؟'),
        content: Text('سيتم حذف «${tower.name}» وجميع الأجهزة المرتبطة به.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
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
      await _database.deleteTower(tower.id!);
      await _reload();
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر حذف البرج: $error', isError: true);
      }
    }
  }

  Future<bool> _confirmBackupExport() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('تصدير نسخة احتياطية'),
            content: const Text(
              'قد تحتوي النسخة على كلمات مرور MikroTik وبيانات SNMP. '
              'احفظ الملف وشاركه مع أشخاص موثوقين فقط.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('متابعة'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _exportBackup() async {
    if (_backupBusy || !await _confirmBackupExport() || !mounted) {
      return;
    }
    setState(() => _backupBusy = true);
    try {
      final json = await _database.exportBackupJson();
      final date = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      final fileName = 'tower-backup-$date.json';
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(json)),
              name: fileName,
              mimeType: 'application/json',
            ),
          ],
          fileNameOverrides: [fileName],
          subject: 'نسخة احتياطية لإدارة الأبراج',
        ),
      );
      if (mounted) {
        showAppMessage(context, 'تم إنشاء ملف النسخة الاحتياطية.');
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر تصدير البيانات: $error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _backupBusy = false);
      }
    }
  }

  Future<void> _importBackup() async {
    if (_backupBusy) {
      return;
    }
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'اختر ملف النسخة الاحتياطية',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (picked == null || !mounted) {
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('استعادة النسخة؟'),
          content: Text(
            'سيؤدي استيراد «${picked.name}» إلى استبدال جميع الأبراج '
            'والأجهزة الموجودة على هذا الهاتف.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('استبدال واستعادة'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        return;
      }

      setState(() => _backupBusy = true);
      final contents = utf8.decode(await picked.readAsBytes());
      await _database.restoreBackupJson(contents);
      if (mounted) {
        await _reload();
        if (mounted) {
          showAppMessage(context, 'تمت استعادة البيانات بنجاح.');
        }
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر استيراد النسخة: $error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _backupBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('أبراج الإنترنت'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'فحص حالة جميع الأجهزة',
            onPressed: _checkingHealth ? null : _checkAllTowers,
            icon: _checkingHealth
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_tethering),
          ),
          PopupMenuButton<String>(
            enabled: !_backupBusy,
            tooltip: 'النسخ الاحتياطي',
            onSelected: (action) {
              if (action == 'export') {
                _exportBackup();
              } else {
                _importBackup();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'export',
                child: ListTile(
                  leading: Icon(Icons.upload_file),
                  title: Text('تصدير JSON'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.download),
                  title: Text('استيراد JSON'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: _loadingTowers
          ? const Center(child: CircularProgressIndicator())
          : _towerLoadError != null
              ? _ErrorState(
                  message: 'تعذر تحميل الأبراج: $_towerLoadError',
                  onRetry: _reload,
                )
              : _towers.isEmpty
                  ? const _EmptyState(
                      icon: Icons.cell_tower,
                      title: 'لا توجد أبراج بعد',
                      message: 'أضف برجاً للبدء بتنظيم أجهزتك ومراقبتها.',
                    )
                  : RefreshIndicator(
                      onRefresh: _reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _towers.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final tower = _towers[index];
                          return _TowerCard(
                            tower: tower,
                            deviceCount: _deviceCounts[tower.id] ?? 0,
                            health: _health[tower.id],
                            onTap: () => _openTower(tower),
                            onEdit: () => _editTower(tower),
                            onDelete: () => _deleteTower(tower),
                          );
                        },
                      ),
                    ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editTower(),
        icon: const Icon(Icons.add),
        label: const Text('إضافة برج'),
      ),
    );
  }
}

class _TowerCard extends StatelessWidget {
  const _TowerCard({
    required this.tower,
    required this.deviceCount,
    required this.health,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final TowerModel tower;
  final int deviceCount;
  final _TowerHealth? health;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(
            Icons.cell_tower,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
        title: Text(
          tower.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$deviceCount جهاز'),
            const SizedBox(height: 3),
            Text(
              health == null
                  ? 'الحالة غير مفحوصة'
                  : 'متصل ${health!.online} • غير متصل ${health!.offline}',
            ),
            if (health?.errors.isNotEmpty == true)
              Text(
                health!.errors.first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) => action == 'edit' ? onEdit() : onDelete(),
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'edit', child: Text('تعديل')),
            PopupMenuItem(value: 'delete', child: Text('حذف')),
          ],
        ),
      ),
    );
  }
}

class _TowerHealth {
  const _TowerHealth({
    required this.online,
    required this.offline,
    required this.errors,
  });

  final int online;
  final int offline;
  final List<String> errors;
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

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
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
