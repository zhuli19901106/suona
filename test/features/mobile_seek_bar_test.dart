import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/features/mobile/mobile_seek_bar.dart';

void main() {
  testWidgets('tap and drag seek to matching positions', (tester) async {
    final seeks = <Duration>[];
    var parentTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => parentTaps++,
              child: SizedBox(
                width: 200,
                child: MobileSeekBar(
                  position: Duration.zero,
                  duration: const Duration(seconds: 100),
                  color: Colors.green,
                  trackColor: Colors.grey,
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byType(MobileSeekBar));
    // 点击 50% 位置：只 seek，不触发外层播放卡片的点击打开播放页
    await tester.tapAt(Offset(rect.left + 100, rect.center.dy));
    await tester.pump();
    expect(seeks, hasLength(1));
    expect(seeks.last.inMilliseconds, closeTo(50000, 1500));
    expect(parentTaps, 0);

    // 从 20% 拖到 80%，松手后 seek 一次
    final gesture = await tester.startGesture(
      Offset(rect.left + 40, rect.center.dy),
    );
    await tester.pump();
    await gesture.moveTo(Offset(rect.left + 160, rect.center.dy));
    await tester.pump();
    expect(seeks, hasLength(1)); // 拖动中不触发高频 seek
    await gesture.up();
    await tester.pump();
    expect(seeks, hasLength(2));
    expect(seeks.last.inMilliseconds, closeTo(80000, 1500));
    expect(parentTaps, 0);
  });
}
