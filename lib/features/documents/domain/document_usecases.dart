import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../../../core/domain/usecase/usecase.dart';
import 'document_models.dart';
import 'document_repository.dart';

final class ListBast implements UseCase<List<BastSummary>, NoParams> {
  const ListBast(this.repository);
  final DocumentRepository repository;
  @override
  Future<Result<List<BastSummary>>> call(NoParams params) async {
    final result = await repository.listBast();
    if (result case Ok<List<BastSummary>>(:final value)) {
      if (value.any((row) => row.id.trim().isEmpty || row.unitCount < 1) ||
          value.map((row) => row.id).toSet().length != value.length) {
        return const Result.error(InvalidResponseFailure());
      }
      return Result.ok(List.unmodifiable(value));
    }
    return result;
  }
}

final class GetBastDetail implements UseCase<BastDetail, String> {
  const GetBastDetail(this.repository);
  final DocumentRepository repository;

  @override
  Future<Result<BastDetail>> call(String id) async {
    if (id.trim().isEmpty) return const Result.error(InvalidOperationFailure());
    final result = await repository.readBast(id);
    switch (result) {
      case Err<BastSnapshot>(:final failure):
        return Result.error(failure);
      case Ok<BastSnapshot>(:final value):
        if (value.id != id) return const Result.error(InvalidResponseFailure());
        final related = await repository.readRelatedTechnicalFap(id);
        return switch (related) {
          Ok<TechnicalFap>(value: final fap) =>
            Result.ok(BastDetail(bast: value, technicalFap: fap)),
          Err<TechnicalFap>(failure: AuthorizationFailure() || NotFoundFailure()) =>
            Result.ok(BastDetail(bast: value)),
          Err<TechnicalFap>(:final failure) => Result.error(failure),
        };
    }
  }
}
