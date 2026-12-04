import 'dart:async';
import 'package:flutter/material.dart';
import '../app/router/routed_app.dart';
import '../domain/auth.dart';
import '../domain/auth_session.dart';
import 'app.dart' show technicianTheme;

class AuthPreviewApp extends StatelessWidget {
  const AuthPreviewApp({super.key, required this.session});
  final AuthSession session;
  @override
  Widget build(BuildContext context) => RoutedApp(
    title: 'FMS Technician — Auth Preview', theme: technicianTheme(),
    home: _AuthScreen(session: session),
  );
}

class _AuthScreen extends StatefulWidget {
  const _AuthScreen({required this.session});
  final AuthSession session;
  @override
  State<_AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<_AuthScreen> {
  final _email = TextEditingController(), _password = TextEditingController();
  bool _ready = false, _busy = false, _obscure = true;
  String? _message;
  Timer? _timer;
  DateTime? _retryAt;
  int get _remaining {
    final deadline = _retryAt;
    if (deadline == null) return 0;
    final milliseconds = deadline.difference(DateTime.now()).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose(); _password.dispose();
    super.dispose();
  }

  void _error(Object error) {
    final failure = error is AuthFailure ? error : const AuthFailure(AuthFailureKind.unexpected);
    _message = switch (failure.kind) {
      AuthFailureKind.invalidCredentials => 'Login ditolak. Periksa email dan password.',
      AuthFailureKind.inactive => 'Akun atau organisasi tidak aktif.',
      AuthFailureKind.forbidden => 'Akses ditolak.',
      AuthFailureKind.rateLimited => 'Terlalu banyak request. Tunggu sebelum mencoba kembali.',
      AuthFailureKind.unauthorized => 'Sesi tidak berlaku. Silakan login kembali.',
      AuthFailureKind.network => 'Koneksi gagal. Periksa jaringan dan coba kembali.',
      AuthFailureKind.server => 'Server belum dapat melayani request.',
      AuthFailureKind.invalidResponse => 'Respons tidak sesuai kontrak. Akses tidak dapat diverifikasi.',
      AuthFailureKind.storage => 'Penyimpanan credential gagal. Periksa konfigurasi perangkat.',
      AuthFailureKind.unexpected => 'Request gagal. Coba kembali.',
    };
    if (failure.kind == AuthFailureKind.rateLimited) {
      final seconds = failure.retryAfterSeconds ?? 10;
      _retryAt = DateTime.now().add(Duration(seconds: seconds));
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) { timer.cancel(); return; }
        setState(() {});
        if (_remaining == 0) timer.cancel();
      });
    }
  }

  Future<void> _initialize() async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      await widget.session.initialize();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (!_ready || _busy || _remaining > 0) return;
    final email = _email.text.trim(), password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _message = 'Email dan password wajib diisi.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() { _busy = true; _message = null; });
    _password.clear();
    try {
      await widget.session.login(email, password);
    } catch (e) {
      if (mounted) setState(() => _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    if (_busy || _remaining > 0) return;
    setState(() { _busy = true; _message = null; });
    try { await widget.session.refresh(); }
    catch (e) {
      if (mounted) setState(() => _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      await widget.session.logout();
      if (mounted) setState(() => _message = 'Sesi lokal ditutup.');
    } catch (_) {
      if (mounted) setState(() => _message =
        'Sesi lokal ditutup, tetapi logout server atau penghapusan credential belum dapat dikonfirmasi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.session.profile;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(appBar: AppBar(title: const Text('FMS Technician')),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Card(child: ListTile(leading: Icon(Icons.lock_outline),
            title: Text('Authentication preview'),
            subtitle: Text('Akses operasional dan offline belum diaktifkan. Gunakan akun development yang diizinkan.'))),
          const SizedBox(height: 16),
          if (_message != null) Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(liveRegion: true, child: Text(_message!, style: TextStyle(color: colors.onSurface)))),
          if (_busy) const LinearProgressIndicator(),
          if (!_ready)
            FilledButton(onPressed: _busy ? null : _initialize, child: const Text('Siapkan penyimpanan sesi'))
          else if (profile == null) ...[
            Text('Masuk', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            AutofillGroup(child: Column(children: [
              TextField(controller: _email, enabled: !_busy, keyboardType: TextInputType.emailAddress,
                autocorrect: false, autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(labelText: 'Email')),
              const SizedBox(height: 12),
              TextField(controller: _password, enabled: !_busy, obscureText: _obscure,
                autocorrect: false, enableSuggestions: false,
                decoration: InputDecoration(labelText: 'Password', suffixIcon: IconButton(
                  tooltip: _obscure ? 'Tampilkan password' : 'Sembunyikan password',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
            ])),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy || _remaining > 0 ? null : _login,
              child: Text(_remaining > 0 ? 'Tunggu $_remaining detik' : 'Masuk')),
          ] else ...[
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
            OutlinedButton(onPressed: _busy || _remaining > 0 ? null : _refresh,
              child: Text(_remaining > 0 ? 'Tunggu $_remaining detik' : 'Perbarui profil')),
            FilledButton(onPressed: _busy ? null : _logout, child: const Text('Keluar')),
          ],
        ]),
      ))));
  }
}
