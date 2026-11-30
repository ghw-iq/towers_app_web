import 'package:flutter/material.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/network/ip_address_validator.dart';
import '../../../core/widgets/app_feedback.dart';
import '../data/models/device_model.dart';
import '../data/services/mikrotik_service.dart';
import '../data/services/snmp_service.dart';

class DeviceFormScreen extends StatefulWidget {
  const DeviceFormScreen({super.key, required this.towerId, this.device});

  final int towerId;
  final DeviceModel? device;

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _ipController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _communityController;
  late final TextEditingController _ccqOidController;
  late final TextEditingController _clientsOidController;
  late final TextEditingController _signalOidController;
  DeviceManufacturer _manufacturer = DeviceManufacturer.mikrotik;
  DeviceRole _role = DeviceRole.sector;
  bool _obscurePassword = true;
  bool _saving = false;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    final device = widget.device;
    _manufacturer = device?.manufacturer ?? DeviceManufacturer.mikrotik;
    _role = device?.role ?? DeviceRole.sector;
    _nameController = TextEditingController(text: device?.name ?? '');
    _ipController = TextEditingController(text: device?.ipAddress ?? '');
    _portController = TextEditingController(
      text: (device?.port ?? _defaultPort(_manufacturer)).toString(),
    );
    _usernameController = TextEditingController(text: device?.username ?? '');
    _passwordController = TextEditingController(text: device?.password ?? '');
    _communityController = TextEditingController(
      text: device?.snmpCommunity ?? _defaultCommunity(_manufacturer),
    );
    _ccqOidController = TextEditingController(text: device?.ccqOid ?? '');
    _clientsOidController = TextEditingController(
      text: device?.connectedClientsOid ?? '',
    );
    _signalOidController = TextEditingController(
      text: device?.signalDbmOid ?? '',
    );
  }

  static int _defaultPort(DeviceManufacturer manufacturer) =>
      manufacturer == DeviceManufacturer.mikrotik ? 8728 : 161;

  static String _defaultCommunity(DeviceManufacturer manufacturer) =>
      manufacturer == DeviceManufacturer.mimosa ? 'mimosa' : 'public';

  @override
  void dispose() {
    _nameController.dispose();
    _ipController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _communityController.dispose();
    _ccqOidController.dispose();
    _clientsOidController.dispose();
    _signalOidController.dispose();
    super.dispose();
  }

  DeviceModel _buildDevice() {
    return DeviceModel(
      id: widget.device?.id,
      towerId: widget.towerId,
      name: _nameController.text.trim(),
      manufacturer: _manufacturer,
      role: _role,
      ipAddress: _ipController.text.trim(),
      port: int.parse(_portController.text.trim()),
      username: _manufacturer == DeviceManufacturer.mikrotik
          ? _usernameController.text.trim()
          : null,
      password: _manufacturer == DeviceManufacturer.mikrotik
          ? _passwordController.text
          : null,
      snmpCommunity: _manufacturer == DeviceManufacturer.mikrotik
          ? null
          : _communityController.text.trim(),
      ccqOid: _manufacturer == DeviceManufacturer.mikrotik
          ? null
          : _emptyToNull(_ccqOidController.text),
      connectedClientsOid: _manufacturer == DeviceManufacturer.mikrotik
          ? null
          : _emptyToNull(_clientsOidController.text),
      signalDbmOid: _manufacturer == DeviceManufacturer.mikrotik
          ? null
          : _emptyToNull(_signalOidController.text),
    );
  }

  static String? _emptyToNull(String value) =>
      value.trim().isEmpty ? null : value.trim();

  String? _requiredText(String? value, String fieldName) =>
      value == null || value.trim().isEmpty ? 'أدخل $fieldName' : null;

  String? _validateIp(String? value) {
    final address = value?.trim() ?? '';
    if (address.isEmpty) {
      return 'أدخل عنوان IP';
    }
    if (!isValidIpAddress(address)) {
      return 'أدخل عنوان IPv4 أو IPv6 صحيحاً';
    }
    return null;
  }

  String? _validatePort(String? value) {
    final port = int.tryParse(value?.trim() ?? '');
    if (port == null || port < 1 || port > 65535) {
      return 'المنفذ يجب أن يكون بين 1 و65535';
    }
    return null;
  }

  String? _validateOptionalOid(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    return RegExp(r'^\.?\d+(?:\.\d+)+$').hasMatch(value.trim())
        ? null
        : 'أدخل OID رقمياً مفصولاً بنقاط';
  }

  Future<void> _testConnection() async {
    if (_testing || _saving || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _testing = true);
    try {
      final device = _buildDevice();
      switch (_manufacturer) {
        case DeviceManufacturer.mikrotik:
          await const MikroTikService().testConnection(device);
        case DeviceManufacturer.ubnt:
        case DeviceManufacturer.mimosa:
          await SnmpService().testConnection(device);
      }
      if (mounted) {
        showAppMessage(context, 'نجح الاتصال وقراءة بيانات الجهاز.');
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'فشل اختبار الاتصال: $error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _testing || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _saving = true);
    try {
      final device = _buildDevice();
      if (device.id == null) {
        await DatabaseHelper.instance.insertDevice(device);
      } else {
        await DatabaseHelper.instance.updateDevice(device);
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        showAppMessage(context, 'تعذر حفظ الجهاز: $error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMikroTik = _manufacturer == DeviceManufacturer.mikrotik;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.device == null ? 'إضافة جهاز' : 'تعديل الجهاز'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 28),
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'اسم الجهاز',
                  hintText: 'مثال: السيكتور الشمالي 1',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                textInputAction: TextInputAction.next,
                validator: (value) => _requiredText(value, 'اسم الجهاز'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<DeviceManufacturer>(
                initialValue: _manufacturer,
                decoration: const InputDecoration(
                  labelText: 'الشركة المصنعة',
                  prefixIcon: Icon(Icons.business_outlined),
                ),
                items: const [
                  DropdownMenuItem(
                    value: DeviceManufacturer.mikrotik,
                    child: Text('MikroTik'),
                  ),
                  DropdownMenuItem(
                    value: DeviceManufacturer.ubnt,
                    child: Text('Ubiquiti (UBNT)'),
                  ),
                  DropdownMenuItem(
                    value: DeviceManufacturer.mimosa,
                    child: Text('Mimosa'),
                  ),
                ],
                onChanged: _saving || _testing
                    ? null
                    : (manufacturer) {
                        if (manufacturer == null) {
                          return;
                        }
                        final oldDefault = _defaultPort(_manufacturer);
                        final oldCommunityDefault = _defaultCommunity(
                          _manufacturer,
                        );
                        setState(() {
                          if (_portController.text == '$oldDefault') {
                            _portController.text =
                                '${_defaultPort(manufacturer)}';
                          }
                          if (_communityController.text ==
                              oldCommunityDefault) {
                            _communityController.text = _defaultCommunity(
                              manufacturer,
                            );
                          }
                          _manufacturer = manufacturer;
                        });
                      },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<DeviceRole>(
                initialValue: _role,
                decoration: const InputDecoration(
                  labelText: 'دور الجهاز',
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: const [
                  DropdownMenuItem(
                    value: DeviceRole.sector,
                    child: Text('سيكتور (Sector)'),
                  ),
                  DropdownMenuItem(
                    value: DeviceRole.ptpLink,
                    child: Text('رابط رئيسي (PTP Link)'),
                  ),
                ],
                onChanged: _saving || _testing
                    ? null
                    : (role) {
                        if (role != null) {
                          setState(() => _role = role);
                        }
                      },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ipController,
                decoration: const InputDecoration(
                  labelText: 'عنوان IP',
                  hintText: '192.168.1.1',
                  prefixIcon: Icon(Icons.lan_outlined),
                ),
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                validator: _validateIp,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _portController,
                decoration: InputDecoration(
                  labelText: isMikroTik ? 'منفذ API' : 'منفذ SNMP',
                  helperText: isMikroTik ? 'الافتراضي 8728' : 'الافتراضي 161',
                  prefixIcon: const Icon(Icons.settings_ethernet),
                ),
                keyboardType: TextInputType.number,
                textInputAction: isMikroTik
                    ? TextInputAction.next
                    : TextInputAction.done,
                validator: _validatePort,
              ),
              const SizedBox(height: 8),
              if (isMikroTik) ...[
                TextFormField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (value) => _requiredText(value, 'اسم المستخدم'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword
                          ? 'إظهار كلمة المرور'
                          : 'إخفاء كلمة المرور',
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                    ),
                  ),
                  textInputAction: TextInputAction.done,
                  validator: (value) => _requiredText(value, 'كلمة المرور'),
                ),
              ] else ...[
                TextFormField(
                  controller: _communityController,
                  decoration: InputDecoration(
                    labelText: 'SNMP Community',
                    hintText: _defaultCommunity(_manufacturer),
                    prefixIcon: Icon(Icons.vpn_key_outlined),
                    helperText: 'يفضل ضبط Community للقراءة فقط على الجهاز.',
                  ),
                  textInputAction: TextInputAction.done,
                  validator: (value) => _requiredText(value, 'SNMP Community'),
                ),
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('معرّفات OID لمقاييس الراديو'),
                  subtitle: const Text(
                    'اختياري — تختلف حسب الطراز والبرنامج الثابت',
                  ),
                  children: [
                    TextFormField(
                      controller: _ccqOidController,
                      decoration: const InputDecoration(
                        labelText: 'OID — CCQ (%)',
                        helperText: 'أدخل OID كاملاً مع رقم الـ instance.',
                      ),
                      validator: _validateOptionalOid,
                    ),
                    TextFormField(
                      controller: _clientsOidController,
                      decoration: const InputDecoration(
                        labelText: 'OID — عدد العملاء المتصلين',
                        helperText: 'أدخل OID كاملاً مع رقم الـ instance.',
                      ),
                      validator: _validateOptionalOid,
                    ),
                    TextFormField(
                      controller: _signalOidController,
                      decoration: const InputDecoration(
                        labelText: 'OID — قوة الإشارة (dBm)',
                        helperText: 'أدخل OID كاملاً مع رقم الـ instance.',
                      ),
                      validator: _validateOptionalOid,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: _testing || _saving ? null : _testConnection,
                icon: _testing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering),
                label: Text(
                  _testing ? 'جارٍ اختبار الاتصال...' : 'اختبار الاتصال',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _saving || _testing ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الجهاز'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
