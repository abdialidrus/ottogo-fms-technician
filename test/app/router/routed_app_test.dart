import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ottogo_fms_technician/app/router/routed_app.dart';

Widget app({String title = 'FMS Technician'}) => RoutedApp(
  title: title,
  theme: ThemeData(useMaterial3: true),
  home: const Scaffold(body: Text('Synthetic home')),
);

void main() {
  testWidgets('unknown route does not display URI or raw exception', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('id', 'ID')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.text('Synthetic home')));
    router.go('/unregistered/synthetic-private-value?token=synthetic-secret');
    await tester.pumpAndSettle();
    expect(find.text('Halaman tidak tersedia.'), findsOneWidget);
    expect(find.textContaining('synthetic-private-value'), findsNothing);
    expect(find.textContaining('synthetic-secret'), findsNothing);
    await tester.tap(find.text('Kembali ke beranda'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ordinary rebuild preserves the same router instance', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.text('Synthetic home')));
    await tester.pumpWidget(app(title: 'Updated title'));
    await tester.pumpAndSettle();
    expect(GoRouter.of(tester.element(find.text('Synthetic home'))), same(router));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('new composition owns a distinct router', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final first = GoRouter.of(tester.element(find.text('Synthetic home')));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final second = GoRouter.of(tester.element(find.text('Synthetic home')));
    expect(second, isNot(same(first)));
    expect(tester.takeException(), isNull);
  });
}
