import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/features/shell/instant_select_double_tap.dart';

void main() {
  testWidgets(
    'selection fires immediately on pointer down; double tap triggers action',
    (tester) async {
      var selected = 0;
      var played = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: InstantSelectDoubleTap(
                onSelect: () => selected++,
                onDoubleTap: () => played++,
                child: const SizedBox(
                  width: 160,
                  height: 40,
                  child: Center(child: Text('item')),
                ),
              ),
            ),
          ),
        ),
      );

      // 按下即选中，不等双击超时。
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('item')),
      );
      expect(selected, 1);
      expect(played, 0);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(played, 0);

      // 双击触发播放/跳转。
      await tester.tap(find.text('item'));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.text('item'));
      await tester.pumpAndSettle();
      expect(played, 1);
    },
  );
}
