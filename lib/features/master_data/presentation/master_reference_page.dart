import 'package:flutter/material.dart';

import '../../../core/design_system/components/app_empty_state.dart';
import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../l10n/field_labels.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../presentation/adaptive_layout.dart';
import '../domain/master_bundle_rows.dart';
import '../domain/master_reference_catalog.dart';

/// Display-only reference browser. Currently mounted only in explicit demo.
final class MasterReferencePage extends StatefulWidget {
  const MasterReferencePage({required this.catalog, super.key});
  final MasterReferenceCatalog catalog;
  @override
  State<MasterReferencePage> createState() => _MasterReferencePageState();
}

class _MasterReferencePageState extends State<MasterReferencePage> {
  final _search = TextEditingController();
  MasterDatasetKind? _filter;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _title(MasterBundleRow row) => switch (row) {
    MasterOrganizationRow(:final name) => name,
    MasterVehicleModelRow(:final brand, :final model) => '$brand $model',
    MasterVehicleTypeRow(:final name) => name,
    MasterDataSourceRow(:final name) => name,
  };

  String _code(MasterBundleRow row) => switch (row) {
    MasterOrganizationRow(:final code) => code,
    MasterVehicleModelRow(:final id) => id,
    MasterVehicleTypeRow(:final code) => code,
    MasterDataSourceRow(:final code) => code,
  };

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final catalog = widget.catalog;
    String label(MasterDatasetKind kind) => switch (kind) {
      MasterDatasetKind.organizations => s.workspaceOrganization,
      MasterDatasetKind.vehicleModels => s.masterVehicleModels,
      MasterDatasetKind.vehicleTypes => s.masterVehicleTypes,
      MasterDatasetKind.dataSources => s.masterDataSources,
    };
    final query = _search.text.trim().toLowerCase();
    final rows = <MasterBundleRow>[catalog.organization, ...catalog.models,
      ...catalog.types, ...catalog.sources].where((row) =>
      (_filter == null || row.kind == _filter) &&
      (query.isEmpty || [_title(row), _code(row), row.id].any((v) =>
        v.toLowerCase().contains(query)))).toList(growable: false);
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(s.masterReferences))),
      body: SafeArea(child: AdaptiveContent(child: ListView(
        padding: const EdgeInsets.all(16), children: [
          AppMessage(message: s.masterDemoNotice, tone: AppTone.info,
            icon: Icons.science_outlined),
          const SizedBox(height: 12),
          TextField(controller: _search, onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: s.masterSearch,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(tooltip: s.clearSearch,
                onPressed: () { _search.clear(); setState(() {}); },
                icon: const Icon(Icons.clear)))),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(label: Text(s.masterAll), selected: _filter == null,
              onSelected: (_) => setState(() => _filter = null)),
            for (final kind in MasterDatasetKind.values)
              ChoiceChip(label: Text(label(kind)), selected: _filter == kind,
                onSelected: (selected) => setState(() => _filter = selected ? kind : null)),
          ]),
          const SizedBox(height: 16),
          if (rows.isEmpty) AppEmptyState(title: s.masterEmpty,
            message: s.masterSearch, icon: Icons.search_off),
          for (final kind in MasterDatasetKind.values)
            if (rows.any((row) => row.kind == kind)) ...[
              AppSectionHeader(title: label(kind)),
              for (final row in rows.where((row) => row.kind == kind))
                Card(child: ListTile(title: Text(_title(row)), subtitle: Text(_code(row)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _ReferenceDetail(row: row, title: _title(row),
                      heading: label(kind), code: _code(row)))))),
              const SizedBox(height: 12),
            ],
        ]))));
  }
}

class _ReferenceDetail extends StatelessWidget {
  const _ReferenceDetail({required this.row, required this.title,
    required this.heading, required this.code});
  final MasterBundleRow row;
  final String title, heading, code;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    String number(double? value, String unit) =>
      value == null ? '—' : '${measurementLabel(value, language)} $unit';
    final active = switch (row) {
      MasterOrganizationRow(:final active) => active,
      MasterVehicleModelRow(:final active) => active,
      MasterVehicleTypeRow(:final active) => active,
      MasterDataSourceRow() => null,
    };
    final fields = <(String, String)>[
      (s.masterCode, code),
      (s.masterRecordId, row.id),
      if (active != null) (s.masterStatus, active ? s.assignmentHistoryActive : s.assignmentHistoryInactive),
      if (row case MasterVehicleModelRow(:final tankCapacityL, :final defaultLowPercent,
        :final defaultReserveL)) ...[
        (s.masterReferenceCapacity, number(tankCapacityL, 'L')),
        (s.masterLowPercent, number(defaultLowPercent, '%')),
        (s.masterReserve, number(defaultReserveL, 'L')),
      ],
      if (row case MasterDataSourceRow(:final type)) (s.masterSourceType, type),
    ];
    return Scaffold(appBar: AppBar(title: Text(s.demoPageTitle(heading))),
      body: SafeArea(child: AdaptiveContent(maxWidth: TechnicianLayout.formMaxWidth,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          AppSectionHeader(title: title),
          Text(s.masterDemoNotice),
          for (final (label, value) in fields)
            ListTile(title: Text(label), subtitle: Text(value)),
          if (row is MasterVehicleModelRow) Text(s.masterCapacityNotice),
        ]))));
  }
}
