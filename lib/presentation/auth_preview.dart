import 'dart:async';
import 'package:flutter/material.dart';
import '../app/router/routed_app.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../features/authentication/domain/auth_repository.dart';
import '../features/authentication/presentation/auth_failure_message.dart';
import '../features/authentication/presentation/bloc/auth_bloc.dart';
import '../features/authentication/presentation/preview_workspace_panel.dart';
import '../core/design_system/components/app_action_button.dart';
import '../core/design_system/components/app_message.dart';
import '../core/design_system/components/app_section_header.dart';
import '../core/design_system/components/app_status_badge.dart';
import '../core/design_system/theme/app_semantic_colors.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/app_formats.dart';
import '../core/design_system/theme/app_theme.dart';

class AuthPreviewApp extends StatelessWidget {
  const AuthPreviewApp({super.key, required this.createBloc});
  final AuthBloc Function() createBloc;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final bloc = createBloc();
      unawaited(bloc.initialize());
      return bloc;
    },
    child: RoutedApp(
      title: 'FMS Technician — Auth Preview',
      localizedTitle: (strings) => strings.authPreviewTitle,
      theme: AppTheme.light, darkTheme: AppTheme.dark,
      home: const _AuthScreen(),
    ),
  );
}

class _AuthScreen extends StatefulWidget {
  const _AuthScreen();
  @override
  State<_AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<_AuthScreen> {
  final _email = TextEditingController(), _password = TextEditingController();
  bool _obscure = true;
  bool _missingCredentials = false;
  Timer? _timer;
  int _lastRemaining = 0;

  @override
  void initState() {
    super.initState();
    // Refresh the visible countdown only; the Bloc owns the actual gate.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final remaining = context.read<AuthBloc>().remainingSeconds;
      if (remaining != _lastRemaining) {
        setState(() => _lastRemaining = remaining);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final bloc = context.read<AuthBloc>();
    if (bloc.state.busy || !bloc.state.ready || bloc.coolingDown) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _missingCredentials = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _missingCredentials = false);
    _password.clear();
    await bloc.login(LoginParams(email: email, password: password));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final bloc = context.watch<AuthBloc>();
    final state = bloc.state;
    final profile = state.profile;
    final remaining = bloc.remainingSeconds;
    final message = _missingCredentials ? strings.authFailureRequired : (state.failure != null
        ? authFailureMessage(state.failure!, state.action, strings: strings)
        : state.loggedOut ? strings.authLocalClosed : null);
    final hasError = _missingCredentials || state.failure != null;
    return Scaffold(appBar: AppBar(title: Text(strings.appTitle)),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          AppSectionHeader(title: strings.authPreviewHeading),
          const SizedBox(height: 8),
          AppMessage(message: strings.authPreviewNotice, tone: AppTone.info, icon: Icons.lock_outline),
          const SizedBox(height: 16),
          if (message != null) Padding(padding: const EdgeInsets.only(bottom: 12),
            child: AppMessage(message: message, tone: hasError ? AppTone.danger : AppTone.info,
              icon: hasError ? Icons.error_outline : Icons.info_outline, announce: true)),
          if (state.busy) const LinearProgressIndicator(),
          if (!state.ready)
            AppActionButton(label: strings.authPrepare, loadingLabel: strings.authPreparing,
              loading: state.busy, onPressed: bloc.initialize)
          else if (profile == null) ...[
            AppSectionHeader(title: strings.authSignIn),
            const SizedBox(height: 16),
            AutofillGroup(child: Column(children: [
              TextField(controller: _email, enabled: !state.busy, keyboardType: TextInputType.emailAddress,
                autocorrect: false, autofillHints: const [AutofillHints.username],
                decoration: InputDecoration(labelText: strings.authEmail)),
              const SizedBox(height: 12),
              TextField(controller: _password, enabled: !state.busy, obscureText: _obscure,
                autocorrect: false, enableSuggestions: false,
                decoration: InputDecoration(labelText: strings.authPassword, suffixIcon: IconButton(
                  tooltip: _obscure ? strings.authShowPassword : strings.authHidePassword,
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
            ])),
            const SizedBox(height: 16),
            AppActionButton(label: state.retryBlocked ? strings.authBlocked : remaining > 0 ? strings.authWait(remaining) : strings.authSignIn,
              loadingLabel: strings.authSigningIn, loading: state.busy, onPressed: bloc.coolingDown ? null : _login),
          ] else ...[
            if (state.stale) AppMessage(message: strings.authStale, tone: AppTone.warning, icon: Icons.warning_amber),
            Text(profile.identity.fullName, style: Theme.of(context).textTheme.headlineSmall),
            Text(profile.identity.email),
            Text(profile.organizationName ?? strings.authNoOrganization),
            Text(strings.authRole(profile.identity.orgRole ?? strings.authUnavailable)),
            if (profile.identity.isFirstLogin)
              AppMessage(message: '${strings.authFirstLogin} — ${strings.authActivationNotice}', tone: AppTone.info, icon: Icons.info_outline),
            const SizedBox(height: 16),
            if (!state.busy && !state.stale && state.failure == null && !bloc.coolingDown)
              PreviewWorkspacePanel(profile: profile, key: ObjectKey(profile))
            else AppMessage(message: strings.workspaceSnapshotUnavailable,
              tone: AppTone.warning, icon: Icons.lock_outline),
            const SizedBox(height: 16),
            AppSectionHeader(title: strings.authAccessSnapshot),
            Text(strings.authCounts(AppFormats.count(profile.features.length, locale), AppFormats.count(profile.modules.length, locale), AppFormats.count(profile.groups.length, locale))),
            for (final m in profile.modules)
              ListTile(contentPadding: EdgeInsets.zero,
                leading: Icon(profile.allows(m.key) ? Icons.check_circle_outline : Icons.block),
                title: Text(m.key),
                subtitle: Align(alignment: AlignmentDirectional.centerStart, child: AppStatusBadge(
                  label: profile.allows(m.key) ? strings.authPermissionRecorded : strings.authPermissionAmbiguous,
                  tone: profile.allows(m.key) ? AppTone.info : AppTone.warning,
                  icon: profile.allows(m.key) ? Icons.info_outline : Icons.block))),
            OutlinedButton(onPressed: state.busy || bloc.coolingDown ? null : bloc.refresh,
              child: Text(state.retryBlocked ? strings.authBlocked : remaining > 0 ? strings.authWait(remaining) : strings.authRefresh)),
            AppActionButton(label: strings.authSignOut, loadingLabel: strings.authSigningOut,
              onPressed: state.busy ? null : bloc.logout),
          ],
        ]),
      ))));
  }
}
