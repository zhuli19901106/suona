import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/app/theme/suona_theme.dart';

void main() {
  test('theme exposes brand tokens for light and dark', () {
    expect(SuonaColors.dark.accent, const Color(0xFF2BD483));
    expect(SuonaColors.light.accent, const Color(0xFF0E9A62));
    final dark = buildSuonaTheme(Brightness.dark);
    final light = buildSuonaTheme(Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.brightness, Brightness.light);
    expect(dark.colorScheme.primary, SuonaColors.dark.accent);
    expect(light.colorScheme.primary, SuonaColors.light.accent);
  });

  testWidgets('theme renders a simple Material app', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSuonaTheme(Brightness.dark),
        home: const Scaffold(body: Center(child: Text('Suona'))),
      ),
    );
    expect(find.text('Suona'), findsOneWidget);
  });
}
