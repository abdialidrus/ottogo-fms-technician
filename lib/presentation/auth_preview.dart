import 'dart:async';
import 'package:flutter/material.dart';
import '../app/router/routed_app.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../features/authentication/domain/auth_repository.dart';
import '../features/authentication/presentation/auth_failure_message.dart';
import '../features/authentication/presentation/bloc/auth_bloc.dart';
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
  String? _inputMessage;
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
      setState(() => _inputMessage = 'Email dan password wajib diisi.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _inputMessage = null);
    _password.clear();
    await bloc.login(LoginParams(email: email, password: password));
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<AuthBloc>();
    final state = bloc.state;
    final profile = state.profile;
    final remaining = bloc.remainingSeconds;
    final message = _inputMessage ?? (state.failure != null
        ? authFailureMessage(state.failure!, state.action)
        : state.loggedOut ? 'Sesi lokal ditutup.' : null);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(appBar: AppBar(title: const Text('FMS Technician')),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Card(child: ListTile(leading: Icon(Icons.lock_outline),
            title: Text('Authentication preview'),
            subtitle: Text('Akses operasional dan offline belum diaktifkan. Gunakan akun development yang diizinkan.'))),
          const SizedBox(height: 16),
          if (message != null) Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(liveRegion: true, child: Text(message, style: TextStyle(color: colors.onSurface)))),
          if (state.busy) const LinearProgressIndicator(),
          if (!state.ready)
            FilledButton(onPressed: state.busy ? null : bloc.initialize, child: const Text('Siapkan penyimpanan sesi'))
          else if (profile == null) ...[
            Text('Masuk', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            AutofillGroup(child: Column(children: [
              TextField(controller: _email, enabled: !state.busy, keyboardType: TextInputType.emailAddress,
                autocorrect: false, autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(labelText: 'Email')),
              const SizedBox(height: 12),
              TextField(controller: _password, enabled: !state.busy, obscureText: _obscure,
                autocorrect: false, enableSuggestions: false,
                decoration: InputDecoration(labelText: 'Password', suffixIcon: IconButton(
                  tooltip: _obscure ? 'Tampilkan password' : 'Sembunyikan password',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
            ])),
            const SizedBox(height: 16),
            FilledButton(onPressed: state.busy || bloc.coolingDown ? null : _login,
              child: Text(state.retryBlocked ? 'Percobaan diblokir' : remaining > 0 ? 'Tunggu $remaining detik' : 'Masuk')),
          ] else ...[
            if (state.stale) const Text('Profil terakhir belum terverifikasi ulang. Akses operasional tetap terkunci.'),
            Text(profile.identity.fullName, style: Theme.of(context).textTheme.headlineSmall),
            Text(profile.identity.email),
            Text(profile.organizationName ?? 'Organisasi belum tersedia'),
            Text('Role: ${profile.identity.orgRole ?? "Belum tersedia"}'),
            if (profile.identity.isFirstLogin)
              const Card(child: ListTile(leading: Icon(Icons.info_outline),
                title: Text('First login'),
                subtitle: Text('Aktivasi belum termasuk scope. Akses operasional tetap terkunci.'))),
            const SizedBox(height: 16),
            Text('Snapshot akses dari respons terakhir', style: Theme.of(context).textTheme.titleLarge),
            Text('${profile.features.length} fitur · ${profile.modules.length} modul · ${profile.groups.length} grup'),
            for (final m in profile.modules)
              ListTile(contentPadding: EdgeInsets.zero,
                leading: Icon(profile.allows(m.key) ? Icons.check_circle_outline : Icons.block),
                title: Text(m.key),
                subtitle: Text(profile.allows(m.key) ? 'Izin tercatat' : 'Tidak diizinkan / ambigu')),
            OutlinedButton(onPressed: state.busy || bloc.coolingDown ? null : bloc.refresh,
              child: Text(state.retryBlocked ? 'Percobaan diblokir' : remaining > 0 ? 'Tunggu $remaining detik' : 'Perbarui profil')),
            FilledButton(onPressed: state.busy ? null : bloc.logout, child: const Text('Keluar')),
          ],
        ]),
      ))));
  }
}
