import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/features/image_viewer/image_viewer_page.dart';

void main() {
  testWidgets(
    'slideshow: F5 starts, advances/loops with fade, Esc stops, tap stops and stays',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_slideshow_');
      final bytes = File('test_media/sample_photo.png').readAsBytesSync();
      final f1 = File('${dir.path}/a.png')..writeAsBytesSync(bytes);
      final f2 = File('${dir.path}/b.png')..writeAsBytesSync(bytes);
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final items = <MediaItem>[
        MediaItem.fromSource(f1.path, type: MediaType.image, title: 'A'),
        MediaItem.fromSource(f2.path, type: MediaType.image, title: 'B'),
      ];
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> letImageLoad() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 80)),
          );
          await tester.pump();
        }
      }

      await tester.pumpWidget(
        MaterialApp(
          home: ImageViewerPage(
            items: items,
            slideshowIntervalSeconds: 1,
            slideshowTransition: SlideshowTransition.fade,
          ),
        ),
      );
      await letImageLoad();
      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(find.textContaining('幻灯片放映中'), findsNothing);

      // F5 开始放映
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(find.textContaining('幻灯片放映中'), findsOneWidget);

      // 1 秒后切到下一张（淡入淡出）
      await tester.pump(const Duration(milliseconds: 1100));
      await letImageLoad();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('幻灯片放映中 · 2 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 再 1 秒后循环回第一张
      await tester.pump(const Duration(milliseconds: 500));
      await letImageLoad();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('幻灯片放映中 · 1 / 2'), findsOneWidget);

      // Esc 停止幻灯片并停留在当前图片，不关闭查看器
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.textContaining('幻灯片放映中'), findsNothing);
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);

      // 重新开始后，单击画面停止并停留在当前图片
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(find.textContaining('幻灯片放映中'), findsOneWidget);
      await tester.tapAt(const Offset(450, 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.textContaining('幻灯片放映中'), findsNothing);
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
    },
  );

  testWidgets('stale image load result is discarded after switching images', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('suona_viewer_race_');
    final first = File('${dir.path}/portrait.jpg')
      ..writeAsBytesSync(
        File('test_media/sample_portrait.jpg').readAsBytesSync(),
      );
    final second = File('${dir.path}/photo.png')
      ..writeAsBytesSync(File('test_media/sample_photo.png').readAsBytesSync());
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final c1 = Completer<String?>();
    final c2 = Completer<String?>();
    final items = <MediaItem>[
      MediaItem.fromSource(
        'content://suona/1',
        type: MediaType.image,
        fileName: '1.jpg',
        title: 'First',
      ),
      MediaItem.fromSource(
        'content://suona/2',
        type: MediaType.image,
        fileName: '2.png',
        title: 'Second',
      ),
    ];
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> settleImages() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: ImageViewerPage(
          items: items,
          imageResolver: (item) =>
              item.id == items[0].id ? c1.future : c2.future,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('下一张'));
    await tester.pump();
    expect(find.textContaining('2 / 2  ·'), findsOneWidget);

    c2.complete(second.path);
    await settleImages();
    var raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(raw.image!.width, 1600);

    // 较早的加载此时才返回，不应覆盖当前图片。
    c1.complete(first.path);
    await settleImages();
    raw = tester.widget<RawImage>(find.byType(RawImage));
    expect(raw.image!.width, 1600);
    expect(find.textContaining('2 / 2  ·'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
