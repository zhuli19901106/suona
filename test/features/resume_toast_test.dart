import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/features/shell/resume_toast.dart';

void main() {
  testWidgets('resume toast auto-hides after a few seconds', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ResumeToast(
              resumedFrom: const Duration(minutes: 2),
              onRestart: () async {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('已从 02:00 继续播放'), findsOneWidget);
    expect(find.text('从头播放'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('已从 02:00 继续播放'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1, milliseconds: 100));
    expect(find.text('已从 02:00 继续播放'), findsNothing);
    expect(find.text('从头播放'), findsNothing);
  });

  testWidgets('restart button invokes callback and hides immediately', (
    tester,
  ) async {
    var restarts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ResumeToast(
              resumedFrom: const Duration(minutes: 2),
              onRestart: () async {
                restarts++;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('从头播放'));
    await tester.pump();
    expect(restarts, 1);
    expect(find.text('已从 02:00 继续播放'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('new resume point resets the auto-hide timer', (tester) async {
    Widget buildToast(String key, Duration from) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: ResumeToast(
            key: ValueKey<String>(key),
            resumedFrom: from,
            onRestart: () async {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildToast('a', const Duration(minutes: 2)));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('已从 02:00 继续播放'), findsOneWidget);

    await tester.pumpWidget(buildToast('b', const Duration(minutes: 3)));
    expect(find.text('已从 02:00 继续播放'), findsNothing);
    expect(find.text('已从 03:00 继续播放'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('已从 03:00 继续播放'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1, milliseconds: 100));
    expect(find.text('已从 03:00 继续播放'), findsNothing);
  });
}
