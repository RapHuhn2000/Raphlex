import 'package:flutter_test/flutter_test.dart';
import 'package:raphlex/app.dart';
import 'package:raphlex/core/constants/app_info.dart';

void main() {
  testWidgets('Startbildschirm zeigt App-Name und Copyright', (tester) async {
    await tester.pumpWidget(const RaphlexApp(home: StartScreen()));
    expect(find.text('Raphlex'), findsOneWidget);
    expect(find.text('${AppInfo.copyright} · MIT License'), findsOneWidget);
  });

  test('Update-URL zeigt auf das Raphlex-Repository', () {
    expect(
      AppInfo.latestReleaseApiUrl,
      'https://api.github.com/repos/RapHuhn2000/Raphlex/releases/latest',
    );
  });
}
