import 'package:bloc/bloc.dart';

import '../../../../core/domain/failure/failure.dart';
import '../../../../core/domain/result/result.dart';
import '../../domain/demo_pdf.dart';
import '../../domain/document_models.dart';

final class DemoPdfState {
  DemoPdfState({Map<DemoPdfKind, DemoPdf> cached = const {},
    this.loading, this.failure}) : cached = Map.unmodifiable(cached);
  final Map<DemoPdfKind, DemoPdf> cached;
  final DemoPdfKind? loading;
  final Failure? failure;
}

/// Detail-route memory only. Refresh/replacement disposes this owner.
final class DemoPdfCubit extends Cubit<DemoPdfState> {
  DemoPdfCubit(this._load, this._detail) : super(DemoPdfState());
  final LoadDemoPdf _load;
  final BastDetail _detail;

  Future<void> cache(DemoPdfKind kind) async {
    if (isClosed || state.loading != null || state.cached.containsKey(kind)) return;
    if (kind == DemoPdfKind.technicalFap && _detail.technicalFap == null) return;
    emit(DemoPdfState(cached: state.cached, loading: kind));
    try {
      final result = await _load(DemoPdfRequest(detail: _detail, kind: kind));
      if (isClosed) return;
      switch (result) {
        case Ok<DemoPdf>(:final value):
          final fap = _detail.technicalFap;
          final number = kind == DemoPdfKind.bast ? _detail.bast.number : fap?.number;
          final revision = kind == DemoPdfKind.bast ? _detail.bast.revision : fap?.revision;
          if (value.kind != kind || value.number != number || value.revision != revision ||
              value.byteCount < 1 || value.byteCount > 512 * 1024) {
            emit(DemoPdfState(cached: state.cached, failure: const InvalidResponseFailure()));
            return;
          }
          emit(DemoPdfState(cached: {...state.cached, kind: value}));
        case Err<DemoPdf>(:final failure):
          // A failed read invalidates all cached samples in this owner.
          emit(DemoPdfState(failure: failure));
      }
    } on Object {
      if (!isClosed) emit(DemoPdfState());
      rethrow;
    }
  }

  void clear() {
    if (!isClosed && state.loading == null) emit(DemoPdfState());
  }
}

final class DemoPdfViewerState {
  const DemoPdfViewerState({this.loading = false, this.image, this.failure});
  final bool loading;
  final DemoPdfPageImage? image;
  final Failure? failure;
}

final class DemoPdfViewerCubit extends Cubit<DemoPdfViewerState> {
  DemoPdfViewerCubit(this._renderer, this._pdf) : super(const DemoPdfViewerState());
  final DemoPdfRenderer _renderer;
  final DemoPdf _pdf;

  Future<void> showPage(int page) async {
    if (isClosed || state.loading || page < 1 ||
        (state.image != null && page > state.image!.totalPages)) return;
    emit(const DemoPdfViewerState(loading: true));
    try {
      final result = await _renderer.render(_pdf, page);
      if (isClosed) return;
      switch (result) {
        case Ok<DemoPdfPageImage>(:final value):
          if (value.page != page || value.totalPages < page || value.totalPages > 2) {
            emit(const DemoPdfViewerState(failure: InvalidResponseFailure()));
            return;
          }
          emit(DemoPdfViewerState(image: value));
        case Err<DemoPdfPageImage>(:final failure):
          emit(DemoPdfViewerState(failure: failure));
      }
    } on Object {
      if (!isClosed) emit(const DemoPdfViewerState());
      rethrow;
    }
  }
}
