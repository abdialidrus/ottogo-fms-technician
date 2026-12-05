import 'dart:typed_data';

import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import 'document_models.dart';

enum DemoPdfKind { bast, technicalFap }

/// A request binds the selected BAST revision and independently authorized
/// FAP projection. These are demo identities, not production asset URLs.
final class DemoPdfRequest {
  const DemoPdfRequest({required this.detail, required this.kind});
  final BastDetail detail;
  final DemoPdfKind kind;
}

/// Defensive bytes; no file path or official verification claim.
final class DemoPdf {
  DemoPdf({required this.kind, required this.number, required this.revision,
    required Uint8List bytes}) : _bytes = Uint8List.fromList(bytes);
  final DemoPdfKind kind;
  final String number;
  final String revision;
  final Uint8List _bytes;
  Uint8List copyBytes() => Uint8List.fromList(_bytes);
  int get byteCount => _bytes.lengthInBytes;
}

abstract interface class DemoPdfRepository {
  Future<Result<DemoPdf>> load(DemoPdfRequest request);
}

final class LoadDemoPdf implements UseCase<DemoPdf, DemoPdfRequest> {
  const LoadDemoPdf(this.repository);
  final DemoPdfRepository repository;
  @override
  Future<Result<DemoPdf>> call(DemoPdfRequest params) => repository.load(params);
}

final class DemoPdfPageImage {
  DemoPdfPageImage({required this.page, required this.totalPages,
    required Uint8List bytes}) : _bytes = Uint8List.fromList(bytes);
  final int page;
  final int totalPages;
  final Uint8List _bytes;
  Uint8List copyBytes() => Uint8List.fromList(_bytes);
}

abstract interface class DemoPdfRenderer {
  Future<Result<DemoPdfPageImage>> render(DemoPdf pdf, int page);
}
