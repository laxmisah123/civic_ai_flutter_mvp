import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:civic_ai/main.dart';

void main() {
  testWidgets('Citizen access registration page renders', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CitizenRegistrationPage(onRegistered: (_) {}),
      ),
    );

    expect(find.text('Citizen access'), findsOneWidget);
    expect(find.text('Full name / username'), findsOneWidget);
  });
}
