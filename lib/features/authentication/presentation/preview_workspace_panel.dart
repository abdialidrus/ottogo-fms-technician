import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/design_system/components/app_message.dart';
import '../../../core/design_system/components/app_section_header.dart';
import '../../../core/design_system/theme/app_semantic_colors.dart';
import '../../../domain/auth.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/preview_workspace_context.dart';
import 'bloc/preview_workspace_cubit.dart';

/// Review context from auth/me only. No additional network call or storage.
final class PreviewWorkspacePanel extends StatelessWidget {
  const PreviewWorkspacePanel({required this.profile, super.key});
  final AccountProfile profile;

  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ObjectKey(profile),
    create: (_) => PreviewWorkspaceCubit(profile),
    child: const _WorkspaceBody(),
  );
}

class _WorkspaceBody extends StatelessWidget {
  const _WorkspaceBody();

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final owner = context.watch<PreviewWorkspaceCubit>();
    final options = owner.options;
    final profile = options.profile;
    final selection = owner.state;
    final block = options.block;
    final groups = options.groups;
    String blockLabel(PreviewWorkspaceBlock value) => switch (value) {
      PreviewWorkspaceBlock.inactiveAccount => s.workspaceInactiveAccount,
      PreviewWorkspaceBlock.firstLogin => s.authActivationNotice,
      PreviewWorkspaceBlock.organizationUnconfirmed => s.workspaceOrgUnconfirmed,
      PreviewWorkspaceBlock.organizationMismatch => s.workspaceOrgMismatch,
      PreviewWorkspaceBlock.organizationInactive => s.workspaceOrgInactive,
      PreviewWorkspaceBlock.noMatchingGroup => s.workspaceNoGroup,
    };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppSectionHeader(title: s.workspacePreviewTitle),
      const SizedBox(height: 8),
      AppMessage(message: s.workspacePreviewNotice, tone: AppTone.info,
        icon: Icons.lock_outline),
      const SizedBox(height: 8),
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.workspaceOrganization, style: Theme.of(context).textTheme.labelLarge),
          Text(profile.organizationName ?? s.authNoOrganization),
          if (block == null) ...[
            const SizedBox(height: 8),
            Text(s.workspaceGroup),
            Text(s.workspaceChooseGroup),
            for (final group in groups)
              Semantics(selected: identical(selection?.group, group),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(identical(selection?.group, group)
                    ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                  title: Text(group.name),
                  subtitle: Text(group.code),
                  onTap: () => owner.select(group))),
            if (selection != null) ...[
              const SizedBox(height: 8),
              Text(s.workspaceSelectionRecorded),
              TextButton(onPressed: owner.clear, child: Text(s.workspaceClear)),
            ],
          ] else AppMessage(message: blockLabel(block), tone: AppTone.warning,
            icon: Icons.warning_amber),
        ]))),
      const SizedBox(height: 8),
      Text(s.workspaceAccessBlocked),
    ]);
  }
}
