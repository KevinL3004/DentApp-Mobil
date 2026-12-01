import 'package:dentapp_mobile/app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('abre en la agenda', (tester) async {
    await tester.pumpWidget(const DentApp());
    await tester.pumpAndSettle();
    expect(find.text('Agenda'), findsOneWidget);
  });
}
