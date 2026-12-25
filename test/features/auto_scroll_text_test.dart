import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/features/shell/auto_scroll_text.dart';

void main() {
  testWidgets('short text is static; overflowing text scrolls horizontally', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 140,
              child: AutoScrollText(
                'short',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('short'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AutoScrollText),
        matching: find.byType(Transform),
      ),
      findsNothing,
    );

    const longText = '这是一段非常非常长的标题文字，用来验证溢出后自动滚动效果';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              child: AutoScrollText(
                longText,
                style: const TextStyle(fontSize: 12),
                pause: const Duration(milliseconds: 100),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text(longText), findsNWidgets(2));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 600));
    final transform = tester.widget<Transform>(
      find
          .descendant(
            of: find.byType(AutoScrollText),
            matching: find.byType(Transform),
          )
          .first,
    );
    expect(transform.transform.getTranslation().x, lessThan(0));

    // 卸载以释放循环动画。
    await tester.pumpWidget(const SizedBox());
  });
}
