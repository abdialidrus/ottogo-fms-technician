import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Only the composed home is routable at this stage. No route parameters,
/// deep-link dispatch, session redirects or operational routes are registered.
/// The owner constructs this once and disposes it when unmounted.
GoRouter createAppRouter({required WidgetBuilder home}) => GoRouter(
  initialLocation: '/',
  overridePlatformDefaultLocation: true,
  debugLogDiagnostics: false,
  routes: [
    GoRoute(path: '/', builder: (context, state) => home(context)),
  ],
  errorBuilder: (context, state) => const _UnavailableRoute(),
);

class _UnavailableRoute extends StatelessWidget {
  const _UnavailableRoute();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('FMS Technician')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Halaman tidak tersedia.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/'),
                child: const Text('Kembali ke beranda'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
