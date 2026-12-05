import '../../../core/domain/result/result.dart';
import 'document_models.dart';

/// Scoped read port. No generic payload, transport, token or write method.
/// The composition owns scope; a caller cannot request another account/scope.
abstract interface class DocumentRepository {
  Future<Result<List<BastSummary>>> listBast();
  Future<Result<BastSnapshot>> readBast(String id);
  /// Must independently authorize both the requested BAST and related FAP.
  /// A BAST grant alone is never enough to return FAP data.
  Future<Result<TechnicalFap>> readRelatedTechnicalFap(String bastId);
}
