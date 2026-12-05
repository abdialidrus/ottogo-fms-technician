import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../../../core/domain/usecase/usecase.dart';
import '../../domain/document_models.dart';

final class DocumentDetailState {
  const DocumentDetailState({this.loading = false, this.detail, this.failure});
  final bool loading;
  final BastDetail? detail;
  final Failure? failure;
}

final class DocumentDetailCubit extends Cubit<DocumentDetailState> {
  DocumentDetailCubit(this._load, this.id) : super(const DocumentDetailState());
  final UseCase<BastDetail, String> _load;
  final String id;

  Future<void> refresh() async {
    if (isClosed || state.loading) return;
    emit(const DocumentDetailState(loading: true));
    try {
      final result = await _load(id);
      if (isClosed) return;
      switch (result) {
        case Ok<BastDetail>(:final value):
          emit(DocumentDetailState(detail: value));
        case Err<BastDetail>(:final failure):
          emit(DocumentDetailState(failure: failure));
      }
    } on Object {
      if (!isClosed) emit(const DocumentDetailState());
      rethrow;
    }
  }
}
