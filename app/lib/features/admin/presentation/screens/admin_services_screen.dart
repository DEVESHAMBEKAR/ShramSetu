import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../data/models/admin_models.dart';

class _ServiceIconOption {
  final String key;
  final String label;
  final IconData icon;

  const _ServiceIconOption({
    required this.key,
    required this.label,
    required this.icon,
  });
}

const List<_ServiceIconOption> _kServiceIconOptions = [
  _ServiceIconOption(key: 'electrical_services', label: 'Electrical', icon: Icons.electrical_services),
  _ServiceIconOption(key: 'plumbing', label: 'Plumbing', icon: Icons.plumbing),
  _ServiceIconOption(key: 'carpenter', label: 'Carpenter', icon: Icons.carpenter),
  _ServiceIconOption(key: 'format_paint', label: 'Painter', icon: Icons.format_paint),
  _ServiceIconOption(key: 'cleaning_services', label: 'Cleaning', icon: Icons.cleaning_services),
  _ServiceIconOption(key: 'elderly', label: 'Caregiver', icon: Icons.elderly),
  _ServiceIconOption(key: 'drive_eta', label: 'Driver', icon: Icons.drive_eta),
  _ServiceIconOption(key: 'yard', label: 'Gardener', icon: Icons.yard),
  _ServiceIconOption(key: 'ac_unit', label: 'AC & Cooling', icon: Icons.ac_unit),
  _ServiceIconOption(key: 'build', label: 'Appliance', icon: Icons.build),
  _ServiceIconOption(key: 'handyman', label: 'Handyman', icon: Icons.handyman),
  _ServiceIconOption(key: 'home_repair_service', label: 'Repair', icon: Icons.home_repair_service),
  _ServiceIconOption(key: 'solar_power', label: 'Solar', icon: Icons.solar_power),
  _ServiceIconOption(key: 'pest_control', label: 'Pest Care', icon: Icons.pest_control),
  _ServiceIconOption(key: 'security', label: 'Security', icon: Icons.security),
];

const List<String> _kServiceCategories = [
  'Home Maintenance',
  'Appliance Repair',
  'Cleaning',
  'Care',
  'Transport',
  'Construction',
  'Security & Safety',
  'Other',
];

class AdminServicesScreen extends StatefulWidget {
  const AdminServicesScreen({super.key});

  @override
  State<AdminServicesScreen> createState() => _AdminServicesScreenState();
}

class _AdminServicesScreenState extends State<AdminServicesScreen> {
  late Future<List<AdminService>> _servicesFuture;
  bool _isGlobalScope = false;
  String? _scopedFederationId;
  String? _scopedFederationName;

  @override
  void initState() {
    super.initState();
    _loadScopeInfo();
    _refreshData();
  }

  Future<void> _loadScopeInfo() async {
    try {
      final scope = DI.federationScopeService;
      if (scope == null) return;
      final isGlobal = await scope.hasGlobalScope();
      final fedIds = await scope.getAuthorizedFederationIds();
      String? fedId;
      String? fedName;
      if (!isGlobal && fedIds.isNotEmpty) {
        fedId = fedIds.first;
        final match = FederationModel.defaultFederations.where((f) => f.id == fedId).toList();
        fedName = match.isNotEmpty ? match.first.name : await scope.getScopeDescription();
      }
      if (mounted) {
        setState(() {
          _isGlobalScope = isGlobal;
          _scopedFederationId = fedId;
          _scopedFederationName = fedName;
        });
      }
    } catch (_) {}
  }

  void _refreshData() {
    setState(() {
      _servicesFuture = DI.adminRepo.getServices();
    });
  }

  Future<void> _openServiceDialog({AdminService? existing}) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _ServiceFormDialog(
        existing: existing,
        isGlobalScope: _isGlobalScope,
        scopedFederationId: _scopedFederationId,
        scopedFederationName: _scopedFederationName,
      ),
    );
    if (result == true && mounted) {
      _refreshData();
    }
  }

  Future<void> _confirmDeleteService(AdminService service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.delete_outline, color: AppColors.error),
            SizedBox(width: 8),
            Expanded(child: Text('Remove Service')),
          ],
        ),
        content: Text(
          'Remove "${service.name}" from ${service.federationName ?? 'the service catalog'}? '
          'Workers and customers will no longer see it as an active service option.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    try {
      await DI.adminRepo.deleteService(service.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.primary,
            content: Text('Removed "${service.name}" from catalog.'),
          ),
        );
        _refreshData();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Failed to remove service: $e'),
          ),
        );
      }
    }
  }

  Future<void> _toggleService(AdminService service) async {
    try {
      await DI.adminRepo.toggleServiceStatus(service.id);
      _refreshData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update service: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdminService>>(
      future: _servicesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              backgroundColor: AppColors.surface.withValues(alpha: 0.9),
              elevation: 1,
              title: Text('Service Catalog', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: AppColors.error),
                    const SizedBox(height: 12),
                    Text(
                      'Failed to load services: ${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _refreshData,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final services = snapshot.data ?? [];

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface.withValues(alpha: 0.9),
            elevation: 1,
            title: Text('Service Catalog', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ElevatedButton.icon(
                  onPressed: () => _openServiceDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Service'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: AppColors.primary),
                tooltip: 'Refresh Services',
                onPressed: _refreshData,
              ),
            ],
          ),
          body: Column(
            children: [
              _buildScopeHeader(services.length),
              Expanded(
                child: services.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.handyman_outlined, size: 48, color: AppColors.outline),
                            const SizedBox(height: 8),
                            Text('No services configured', style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant)),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 12,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => _openServiceDialog(),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add Service'),
                                ),
                                TextButton.icon(
                                  onPressed: _refreshData,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Refresh'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(AppSpacing.marginMobile),
                        itemCount: services.length,
                        itemBuilder: (context, index) {
                          final service = services[index];
                          return _buildServiceCard(service);
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildScopeHeader(int count) {
    final fedLabel = _scopedFederationName?.trim().isNotEmpty == true
        ? _scopedFederationName!
        : (_isGlobalScope ? 'All Federations (National Catalog)' : 'Cooperative Federation Catalog');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(AppSpacing.marginMobile, AppSpacing.spacingSm, AppSpacing.marginMobile, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          const Icon(Icons.corporate_fare, size: 18, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fedLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primary),
                ),
                Text(
                  '$count service${count == 1 ? '' : 's'} configured • Turn services On/Off, modify details, or add to federation',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceCard(AdminService service) {
    final isActive = service.status == ServiceStatus.active;
    final scopeLabel = (service.federationName != null && service.federationName!.isNotEmpty)
        ? service.federationName!
        : (service.federationId != null && service.federationId!.isNotEmpty
            ? service.federationId!
            : 'Global Catalog');

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.spacingSm),
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.radiusXl,
        border: Border.all(
          color: isActive ? AppColors.outlineVariant.withValues(alpha: 0.6) : AppColors.outlineVariant,
        ),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: isActive ? AppColors.surfaceContainerHigh : AppColors.surfaceContainerLow,
              borderRadius: AppRadius.radiusLg,
            ),
            child: Icon(
              _getIconData(service.icon),
              color: isActive ? AppColors.primary : AppColors.outline,
            ),
          ),
          const SizedBox(width: AppSpacing.spacingMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  service.name,
                  style: AppTypography.titleMd.copyWith(
                    color: isActive ? AppColors.primary : AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      isActive ? 'Active' : 'Inactive',
                      style: AppTypography.labelSm.copyWith(
                        color: isActive ? AppColors.onTertiaryContainer : AppColors.outline,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: service.isGlobal ? const Color(0xFFE3F2FD) : const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        scopeLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: service.isGlobal ? const Color(0xFF1565C0) : const Color(0xFF2E7D32),
                        ),
                      ),
                    ),
                    if (service.category != null && service.category!.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          service.category!,
                          style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
                if (service.description != null && service.description!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    service.description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 20, color: AppColors.primary),
            tooltip: 'Modify Service',
            visualDensity: VisualDensity.compact,
            onPressed: () => _openServiceDialog(existing: service),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.error),
            tooltip: 'Remove Service',
            visualDensity: VisualDensity.compact,
            onPressed: () => _confirmDeleteService(service),
          ),
          Switch(
            value: isActive,
            activeThumbColor: AppColors.primary,
            onChanged: (_) => _toggleService(service),
          ),
        ],
      ),
    );
  }

  static IconData _getIconData(String iconName) {
    for (final opt in _kServiceIconOptions) {
      if (opt.key == iconName) return opt.icon;
    }
    switch (iconName) {
      case 'bolt':
      case 'electric_bolt':
        return Icons.electrical_services;
      default:
        return Icons.home_repair_service;
    }
  }
}

class _ServiceFormDialog extends StatefulWidget {
  final AdminService? existing;
  final bool isGlobalScope;
  final String? scopedFederationId;
  final String? scopedFederationName;

  const _ServiceFormDialog({
    this.existing,
    required this.isGlobalScope,
    this.scopedFederationId,
    this.scopedFederationName,
  });

  @override
  State<_ServiceFormDialog> createState() => _ServiceFormDialogState();
}

class _ServiceFormDialogState extends State<_ServiceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late String _selectedCategory;
  late String _selectedIcon;
  late bool _isActive;
  String? _selectedFederationId;
  bool _isSaving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');

    final existingCategory = e?.category?.trim();
    _selectedCategory = (existingCategory != null && _kServiceCategories.contains(existingCategory))
        ? existingCategory
        : _kServiceCategories.first;

    final existingIcon = _normalizeIconKey(e?.icon);
    _selectedIcon = existingIcon;
    _isActive = e?.isActive ?? true;

    if (e != null) {
      _selectedFederationId = e.federationId;
    } else if (!widget.isGlobalScope && widget.scopedFederationId != null) {
      _selectedFederationId = widget.scopedFederationId;
    } else {
      _selectedFederationId = null;
    }
  }

  String _normalizeIconKey(String? icon) {
    if (icon == null || icon.isEmpty) return 'build';
    if (icon == 'bolt' || icon == 'electric_bolt') return 'electrical_services';
    final exists = _kServiceIconOptions.any((o) => o.key == icon);
    return exists ? icon : 'build';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  String? _resolveFederationName(String? fedId) {
    if (fedId == null || fedId.isEmpty) return null;
    if (fedId == widget.scopedFederationId && widget.scopedFederationName != null) {
      return widget.scopedFederationName;
    }
    final match = FederationModel.defaultFederations.where((f) => f.id == fedId).toList();
    return match.isNotEmpty ? match.first.name : null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final fedId = _selectedFederationId;
      final fedName = _resolveFederationName(fedId);

      if (_isEditing) {
        await DI.adminRepo.updateService(
          widget.existing!.id,
          name: _nameCtrl.text.trim(),
          icon: _selectedIcon,
          category: _selectedCategory,
          description: _descCtrl.text.trim(),
          federationId: fedId,
          federationName: fedName,
          isActive: _isActive,
        );
      } else {
        await DI.adminRepo.addService(
          name: _nameCtrl.text.trim(),
          icon: _selectedIcon,
          category: _selectedCategory,
          description: _descCtrl.text.trim(),
          federationId: fedId,
          federationName: fedName,
          isActive: _isActive,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF2E7D32),
            content: Text(
              _isEditing
                  ? 'Updated "${_nameCtrl.text.trim()}" (${_isActive ? 'ON' : 'OFF'}).'
                  : 'Added "${_nameCtrl.text.trim()}" to catalog (${_isActive ? 'ON' : 'OFF'}).',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Failed to save service: $e'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 720),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _isEditing ? Icons.edit_outlined : Icons.add_business_outlined,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _isEditing ? 'Modify Service' : 'Add Service to Federation',
                        style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    labelText: 'Service Name *',
                    hintText: 'e.g. AC & Fridge Repair, Solar Panel Tech',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().length < 2) {
                      return 'Enter a valid service name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _selectedCategory,
                  decoration: InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: _kServiceCategories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedCategory = v);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Description (Optional)',
                    hintText: 'Short summary visible to customers & artisans',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.isGlobalScope)
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: _selectedFederationId,
                    decoration: InputDecoration(
                      labelText: 'Assign to Federation',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All Federations (Global Catalog)', overflow: TextOverflow.ellipsis),
                      ),
                      ...FederationModel.defaultFederations.map(
                        (f) => DropdownMenuItem<String?>(
                          value: f.id,
                          child: Text(f.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) => setState(() => _selectedFederationId = v),
                  )
                else if (widget.scopedFederationId != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA5D6A7)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.corporate_fare, size: 18, color: Color(0xFF2E7D32)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _isEditing && _selectedFederationId == null
                                ? 'Scope: Global Catalog Service'
                                : 'Federation: ${widget.scopedFederationName ?? widget.scopedFederationId}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1B5E20),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                Text(
                  'Select Service Icon',
                  style: AppTypography.labelMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _kServiceIconOptions.map((opt) {
                    final selected = opt.key == _selectedIcon;
                    return ChoiceChip(
                      selected: selected,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(opt.icon, size: 16, color: selected ? Colors.white : AppColors.primary),
                          const SizedBox(width: 5),
                          Text(opt.label, style: TextStyle(fontSize: 11, color: selected ? Colors.white : AppColors.primary)),
                        ],
                      ),
                      selectedColor: AppColors.primary,
                      backgroundColor: AppColors.surfaceContainerLowest,
                      onSelected: (_) => setState(() => _selectedIcon = opt.key),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Material(
                  color: _isActive ? const Color(0xFFE8F5E9) : const Color(0xFFF5F5F5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: _isActive ? const Color(0xFFA5D6A7) : AppColors.outlineVariant),
                  ),
                  child: SwitchListTile(
                    value: _isActive,
                    activeThumbColor: const Color(0xFF2E7D32),
                    onChanged: (v) => setState(() => _isActive = v),
                    title: Text(
                      'Service Active (Turn On / Off)',
                      style: AppTypography.bodyMd.copyWith(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      _isActive
                          ? 'Turned ON — Visible to customers immediately'
                          : 'Turned OFF — Saved in catalog as inactive',
                      style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(_isEditing ? Icons.save_outlined : Icons.add_circle_outline),
                    label: Text(
                      _isEditing ? 'Save Service Changes' : 'Add Service to Catalog',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
