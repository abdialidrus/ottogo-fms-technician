import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../domain/document_models.dart';

final class DocumentListState {
  DocumentListState({Iterable<BastSummary> records = const [],
    this.loaded = false, this.loading = false, this.failure,
    this.category = BastCategory.active, this.query = ''})
    : records = List.unmodifiable(records);
  final List<BastSummary> records;
  final bool loaded;
  final bool loading;
  final Failure? failure;
  final BastCategory category;
  final String query;

  List<BastSummary> get visible {
    final search = query.trim().toLowerCase();
    return List.unmodifiable(records.where((row) => row.category == category &&
      [row.number, row.client, row.site].any((s) => s.toLowerCase().contains(search))));
  }

  int count(BastCategory value) => records.where((r) => r.category == value).length;
}

final class DocumentListCubit extends Cubit<DocumentListState> {
  DocumentListCubit(this._load) : super(DocumentListState());
  final UseCase<List<BastSummary>, NoParams> _load;

  Future<void> refresh() async {
    if (isClosed || state.loading) return;
    emit(DocumentListState(loading: true, category: state.category, query: state.query));
    try {
      final result = await _load(const NoParams());
      if (isClosed) return;
      switch (result) {
        case Ok<List<BastSummary>>(:final value):
          emit(DocumentListState(records: value, loaded: true,
            category: state.category, query: state.query));
        case Err<List<BastSummary>>(:final failure):
          emit(DocumentListState(failure: failure, category: state.category, query: state.query));
      }
    } on Object {
      if (!isClosed) emit(DocumentListState(category: state.category, query: state.query));
      rethrow;
    }
  }

  void filter({BastCategory? category, String? query}) {
    if (isClosed) return;
    emit(DocumentListState(records: state.records, loaded: state.loaded,
      loading: state.loading, failure: state.failure,
      category: category ?? state.category, query: query ?? state.query));
  }

  bool mayOpen(BastSummary row) => !isClosed && state.loaded && !state.loading &&
      state.failure == null && state.visible.any((candidate) => identical(candidate, row));
}
