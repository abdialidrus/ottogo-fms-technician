enum MasterFailureKind { invalidResponse, inconsistentPagination, downloadLimit, scopeMismatch, storage }
class MasterFailure implements Exception {
  const MasterFailure(this.kind);
  final MasterFailureKind kind;
}

abstract interface class MasterRecord {
  String get id;
}

class Organization implements MasterRecord {
  const Organization({required this.id, required this.name, required this.code,
    required this.active, this.logo, this.autoRequestEnabled, this.deactivationReason});
  @override
  final String id;
  final String name, code;
  final bool active;
  final String? logo, deactivationReason;
  final bool? autoRequestEnabled;
}

class VehicleModel implements MasterRecord {
  const VehicleModel({required this.id, required this.brand, required this.model,
    required this.active, this.tankCapacityL, this.defaultLowPercent,
    this.defaultReserveL, this.createdAt});
  @override
  final String id;
  final String brand, model;
  final bool active;
  final double? tankCapacityL, defaultLowPercent, defaultReserveL;
  final DateTime? createdAt;
}

class VehicleType implements MasterRecord {
  const VehicleType({required this.id, required this.code, required this.name,
    required this.active, this.marker, this.createdAt});
  @override
  final String id;
  final String code, name;
  final bool active;
  final String? marker;
  final DateTime? createdAt;
}

class DataSource implements MasterRecord {
  const DataSource({required this.id, required this.name, required this.code,
    required this.type, this.createdAt});
  @override
  final String id;
  final String name, code, type;
  final DateTime? createdAt;
}

class PageRequest {
  PageRequest({required this.page, required this.limit, this.search,
    this.sortBy = 'created_at', this.sortDir = 'desc', this.active}) {
    if (page < 1 || limit < 1 || !{'asc', 'desc'}.contains(sortDir)) {
      throw ArgumentError('Invalid page request.');
    }
  }
  final int page, limit;
  final String? search;
  final String sortBy, sortDir;
  final bool? active;

  Map<String, Object> toQuery({required Set<String> sortFields, required bool supportsActive}) {
    if (!sortFields.contains(sortBy) || (!supportsActive && active != null)) {
      throw ArgumentError('Unsupported query parameter.');
    }
    return {
      'page': page, 'limit': limit, 'sort_by': sortBy, 'sort_dir': sortDir,
      if (search != null && search!.trim().isNotEmpty) 'search': search!.trim(),
      if (active != null) 'active': active!,
    };
  }
}

class MasterPage<T extends MasterRecord> {
  MasterPage({required Iterable<T> items, required this.total,
    required this.page, required this.limit, required this.metadataFromServer})
    : items = List.unmodifiable(items);
  final List<T> items;
  final int total, page, limit;
  /// False for root-total endpoints where page/limit are request context only.
  final bool metadataFromServer;
}

abstract interface class MasterDataRemote {
  Future<MasterPage<Organization>> organizations(PageRequest query);
  Future<Organization> organization(String id);
  Future<MasterPage<VehicleModel>> vehicleModels(PageRequest query);
  Future<MasterPage<VehicleType>> vehicleTypes(PageRequest query);
  Future<MasterPage<DataSource>> dataSources(PageRequest query);
  Future<DataSource> dataSource(String id);
}

/// Cache identity is a partition key, NOT authorization to read a tenant.
/// Real implementation must bind it to validated session and backend scope.
class MasterScope {
  MasterScope({required this.origin, required this.accountId, required this.scopeKey}) {
    if ([origin, accountId, scopeKey].any((v) => v.trim().isEmpty)) {
      throw ArgumentError('Scope must be explicit.');
    }
  }
  final String origin, accountId, scopeKey;
  bool matches(MasterScope other) => origin == other.origin &&
    accountId == other.accountId && scopeKey == other.scopeKey;
}

class MasterSnapshot {
  MasterSnapshot({required this.scope, required this.downloadedAt,
    required Iterable<Organization> organizations, required Iterable<VehicleModel> vehicleModels,
    required Iterable<VehicleType> vehicleTypes, required Iterable<DataSource> dataSources})
    : organizations = List.unmodifiable(organizations),
      vehicleModels = List.unmodifiable(vehicleModels), vehicleTypes = List.unmodifiable(vehicleTypes),
      dataSources = List.unmodifiable(dataSources);
  final MasterScope scope;
  final DateTime downloadedAt;
  final List<Organization> organizations;
  final List<VehicleModel> vehicleModels;
  final List<VehicleType> vehicleTypes;
  final List<DataSource> dataSources;
}

/// The store replaces all four datasets atomically. No partial publish.
abstract interface class MasterSnapshotStore {
  Future<MasterSnapshot?> read(MasterScope scope);
  Future<void> replace(MasterSnapshot snapshot);
}
