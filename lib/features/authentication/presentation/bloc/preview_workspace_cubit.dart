import 'package:bloc/bloc.dart';

import '../../../../domain/auth.dart';
import '../../domain/preview_workspace_context.dart';

/// Owns selection for exactly one visible authenticated profile snapshot.
/// The parent removes this owner during refresh, stale profile or logout.
final class PreviewWorkspaceCubit extends Cubit<PreviewWorkspaceContext?> {
  PreviewWorkspaceCubit(AccountProfile profile)
    : options = PreviewWorkspaceOptions(profile), super(null);

  final PreviewWorkspaceOptions options;

  void select(AccountGroup group) {
    if (isClosed) return;
    final selected = options.select(group);
    if (selected == null) return;
    emit(selected);
  }

  void clear() {
    if (!isClosed) emit(null);
  }
}
