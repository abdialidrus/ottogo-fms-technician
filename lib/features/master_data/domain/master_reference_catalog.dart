import '../../../domain/master_data.dart';
import '../../../domain/vehicle_download.dart';
import 'master_bundle_rows.dart';

/// Read-only reference projection, not a complete master bundle, persisted
/// cache, authorization grant or proof of freshness. No logo/user metadata.
final class MasterReferenceCatalog {
  MasterReferenceCatalog({
    required this.workspace,
    required this.organization,
    required Iterable<MasterVehicleModelRow> models,
    required Iterable<MasterVehicleTypeRow> types,
    required Iterable<MasterDataSourceRow> sources,
    required this.observedAt,
  }) : models = _unique(models), types = _unique(types), sources = _unique(sources) {
    if (organization.id != workspace.organizationId || workspace.groupId == null ||
        !organization.active || !observedAt.isUtc) {
      throw ArgumentError('Invalid scoped reference catalog.');
    }
  }

  final VehicleWorkspace workspace;
  final MasterOrganizationRow organization;
  final List<MasterVehicleModelRow> models;
  final List<MasterVehicleTypeRow> types;
  final List<MasterDataSourceRow> sources;
  final DateTime observedAt;

  static List<T> _unique<T extends MasterBundleRow>(Iterable<T> values) {
    final rows = List<T>.unmodifiable(values);
    if (rows.length > MasterBundleLimits.maxRecordsPerDataset ||
        rows.map((row) => row.id).toSet().length != rows.length) {
      throw ArgumentError('Duplicate or excessive reference rows.');
    }
    return rows;
  }

  /// Only references embedded in already scoped vehicles. Global model,
  /// type and data-source listings are not implied by vehicle membership.
  /// Conflicting duplicate observations fail closed rather than picking one.
  factory MasterReferenceCatalog.fromVehicles({
    required VehicleWorkspace expected,
    required Organization organization,
    required VehicleSnapshot snapshot,
  }) {
    if (!expected.matches(snapshot.workspace) || organization.id != expected.organizationId ||
        !organization.active) {
      throw ArgumentError('Reference scope mismatch.');
    }
    final models = <String, MasterVehicleModelRow>{};
    final types = <String, MasterVehicleTypeRow>{};
    for (final vehicle in snapshot.vehicles) {
      if (!expected.includes(vehicle)) throw ArgumentError('Vehicle scope mismatch.');
      if (vehicle.model case final model?) {
        final row = modelReference(model);
        final prior = models[row.id];
        if (prior != null && (prior.brand, prior.model, prior.active, prior.tankCapacityL,
            prior.defaultLowPercent, prior.defaultReserveL, prior.createdAt) !=
            (row.brand, row.model, row.active, row.tankCapacityL,
            row.defaultLowPercent, row.defaultReserveL, row.createdAt)) {
          throw ArgumentError('Conflicting model reference.');
        }
        models[row.id] = row;
      }
      if (vehicle.type case final type?) {
        final row = typeReference(type);
        final prior = types[row.id];
        if (prior != null && (prior.code, prior.name, prior.active, prior.marker, prior.createdAt) !=
            (row.code, row.name, row.active, row.marker, row.createdAt)) {
          throw ArgumentError('Conflicting type reference.');
        }
        types[row.id] = row;
      }
    }
    return MasterReferenceCatalog(workspace: expected,
      organization: organizationReference(organization),
      models: models.values, types: types.values, sources: const [],
      observedAt: snapshot.downloadedAt.toUtc());
  }

  static MasterOrganizationRow organizationReference(Organization organization) =>
    MasterOrganizationRow(id: organization.id, name: organization.name,
      code: organization.code, active: organization.active);

  static MasterVehicleModelRow modelReference(VehicleModel model) =>
    MasterVehicleModelRow(id: model.id, brand: model.brand, model: model.model,
      active: model.active, tankCapacityL: model.tankCapacityL,
      defaultLowPercent: model.defaultLowPercent, defaultReserveL: model.defaultReserveL,
      createdAt: model.createdAt?.toUtc());

  static MasterVehicleTypeRow typeReference(VehicleType type) =>
    MasterVehicleTypeRow(id: type.id, code: type.code, name: type.name,
      active: type.active, marker: type.marker, createdAt: type.createdAt?.toUtc());

  MasterDataSourceRow? source(String? id) {
    if (id == null) return null;
    for (final row in sources) {
      if (row.id == id) return row;
    }
    return null;
  }
}
