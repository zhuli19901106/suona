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
      expect(
        find.byKey(const ValueKey<String>('slideshow-controls')),
        findsNothing,
      );

      // F5 开始放映：出现底部居中调节栏
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('slideshow-controls')),
        findsOneWidget,
      );

      // 1 秒后切到下一张（淡入淡出）
      await tester.pump(const Duration(milliseconds: 1100));
      await letImageLoad();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('2 / 2  ·'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 再 1 秒后循环回第一张；4 秒无操作后底部调节栏自动隐藏
      await tester.pump(const Duration(milliseconds: 500));
      await letImageLoad();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(
        find.byKey(const ValueKey<String>('slideshow-controls')),
        findsNothing,
      );

      // Esc 停止幻灯片并停留在当前图片，不关闭查看器
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('slideshow-controls')),
        findsNothing,
      );
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);

      // 重新开始后，单击画面停止并停留在当前图片
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('slideshow-controls')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(450, 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('slideshow-controls')),
        findsNothing,
      );
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.textContaining('1 / 2  ·'), findsOneWidget);
    },
  );

  testWidgets('mobile slideshow hides top HUD until tap stops playback', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('suona_mobile_slideshow_');
    final bytes = File('test_media/sample_photo.png').readAsBytesSync();
    final f1 = File('${dir.path}/a.png')..writeAsBytesSync(bytes);
    final f2 = File('${dir.path}/b.png')..writeAsBytesSync(bytes);
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var interval = 3;
    var transition = SlideshowTransition.fade;
    await tester.pumpWidget(
      MaterialApp(
        home: ImageViewerPage(
          items: <MediaItem>[
            MediaItem.fromSource(f1.path, type: MediaType.image, title: 'A'),
            MediaItem.fromSource(f2.path, type: MediaType.image, title: 'B'),
          ],
          autoHideHudInSlideshow: true,
          onSlideshowSettingsChanged: (seconds, t) {
            interval = seconds;
            transition = t;
          },
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();
    }
    expect(find.byTooltip('关闭'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pump();
    // 自动播放期间顶部工具栏隐藏，底部调节栏显示
    expect(find.byTooltip('关闭'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('slideshow-controls')),
      findsOneWidget,
    );
    expect(find.text('3 秒'), findsOneWidget);
    await tester.tap(find.byTooltip('增加幻灯片间隔'));
    await tester.pump();
    expect(find.text('4 秒'), findsOneWidget);
    expect(interval, 4);
    await tester.tap(find.text('无'));
    await tester.pump();
    expect(transition, SlideshowTransition.none);
    await tester.tapAt(const Offset(450, 300));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    // 单击停止后恢复普通查看，工具栏重新出现，调节栏隐藏
    expect(find.byTooltip('关闭'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('slideshow-controls')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('F11 and Alt+Enter toggle fullscreen in image viewer', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('suona_viewer_fs_');
    final f1 = File('${dir.path}/a.png')
      ..writeAsBytesSync(File('test_media/sample_photo.png').readAsBytesSync());
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    var toggles = 0;
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ImageViewerPage(
          items: <MediaItem>[
            MediaItem.fromSource(f1.path, type: MediaType.image, title: 'A'),
          ],
          onToggleFullscreen: () => toggles++,
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(toggles, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(toggles, 2);
    // 全屏下 Esc 退出全屏而不是关闭查看器
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ImageViewerPage(
          items: <MediaItem>[
            MediaItem.fromSource(f1.path, type: MediaType.image, title: 'A'),
          ],
          isFullscreen: true,
          onToggleFullscreen: () => toggles++,
          onClose: () => closed++,
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(toggles, 3);
    expect(closed, 0);
    expect(tester.takeException(), isNull);
  });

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
