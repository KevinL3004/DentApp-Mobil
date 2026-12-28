import 'package:dentapp_mobile/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('con sesión guardada abre en la agenda', (tester) async {
    final env = Entorno()..sesionGuardada();
    env.adapter.rutas['POST /auth/refresh'] = (o) => sinRed(o);
    await tester.pumpWidget(
        ProviderScope(overrides: env.overrides, child: const DentApp()));
    await tester.pumpAndSettle();
    expect(find.text('Agenda'), findsOneWidget);
  });
}
