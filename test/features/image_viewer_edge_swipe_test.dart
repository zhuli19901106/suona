import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/features/image_viewer/image_viewer_page.dart';
import 'package:suona/features/image_viewer/viewer_transform.dart';

void main() {
  test('maxHorizontalOffset reflects available horizontal pan range', () {
    final ctrl = ViewerTransformController(
      viewport: const Size(1000, 800),
      imageSize: const Size(2000, 1000),
    );
    // fitScale = 0.5 => 适应屏幕时宽度刚好铺满，没有可平移空间
    expect(ctrl.maxHorizontalOffset, 0);
    ctrl.applyTransform(1.0, Offset.zero); // 2x 适应屏幕，宽 2000
    expect(ctrl.maxHorizontalOffset, closeTo(500, 0.001));
    ctrl.rotate(1); // 旋转后重新适应尺寸，宽高互换后宽度 1000
    expect(ctrl.maxHorizontalOffset, 0);
  });

  testWidgets(
    'mobile edge swipe at fit scale switches previous/next and stops at ends',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_edge_swipe_');
      final bytes = File('test_media/sample_photo.png').readAsBytesSync();
      final items = <MediaItem>[];
      for (final name in <String>['A', 'B', 'C']) {
        final f = File('${dir.path}/$name.png')..writeAsBytesSync(bytes);
        items.add(MediaItem.fromSource(f.path, type: MediaType.image, title: name));
      }
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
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

      Future<void> swipeSteps(double dx) async {
        final gesture = await tester.startGesture(const Offset(450, 300));
        for (var i = 0; i < 8; i++) {
          await gesture.moveBy(Offset(dx / 8, 0));
          await tester.pump();
        }
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 100));
        await letImageLoad();
      }

      await tester.pumpWidget(
        MaterialApp(
          home: ImageViewerPage(items: items, edgeSwipeNavigation: true),
        ),
      );
      await tester.pump();
      await letImageLoad();
      expect(find.textContaining('1 / 3'), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);

      // 适应屏幕时向左滑 => 下一张
      await swipeSteps(-160);
      expect(find.textContaining('2 / 3'), findsOneWidget);

      // 向右滑 => 上一张
      await swipeSteps(160);
      expect(find.textContaining('1 / 3'), findsOneWidget);

      // 已在第一张时继续向右滑不越界
      await swipeSteps(160);
      expect(find.textContaining('1 / 3'), findsOneWidget);

      // 连续向左滑到第三张，再继续向左滑不越界
      await swipeSteps(-160);
      await swipeSteps(-160);
      expect(find.textContaining('3 / 3'), findsOneWidget);
      await swipeSteps(-160);
      expect(find.textContaining('3 / 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'zoomed image pans first, then edge overswipe switches image',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_edge_zoom_');
      final bytes = File('test_media/sample_photo.png').readAsBytesSync();
      final items = <MediaItem>[];
      for (final name in <String>['A', 'B', 'C']) {
        final f = File('${dir.path}/$name.png')..writeAsBytesSync(bytes);
        items.add(MediaItem.fromSource(f.path, type: MediaType.image, title: name));
      }
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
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

      Future<void> dragSteps(double dx, {int steps = 10}) async {
        final gesture = await tester.startGesture(const Offset(450, 300));
        for (var i = 0; i < steps; i++) {
          await gesture.moveBy(Offset(dx / steps, 0));
          await tester.pump();
        }
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 100));
        await letImageLoad();
      }

      Future<void> doubleTapZoom() async {
        await tester.tapAt(const Offset(450, 300));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(const Offset(450, 300));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await tester.pumpWidget(
        MaterialApp(
          home: ImageViewerPage(items: items, edgeSwipeNavigation: true),
        ),
      );
      await tester.pump();
      await letImageLoad();

      // 双击放大到 200%
      await doubleTapZoom();
      expect(find.textContaining(RegExp(r'200%$')), findsOneWidget);

      // 在图片内部平移 50px：不应切图
      await dragSteps(-50, steps: 5);
      expect(find.textContaining('1 / 3'), findsOneWidget);

      // 继续向左平移并越过右边界 64px 以上：切到下一张
      await dragSteps(-600, steps: 20);
      expect(find.textContaining('2 / 3'), findsOneWidget);

      // 第二张重新放大，向右平移 50px 不切图
      await doubleTapZoom();
      expect(find.textContaining(RegExp(r'200%$')), findsOneWidget);
      await dragSteps(50, steps: 5);
      expect(find.textContaining('2 / 3'), findsOneWidget);

      // 继续向右并越过左边界：回到上一张
      await dragSteps(600, steps: 20);
      expect(find.textContaining('1 / 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('edge swipe navigation is disabled by default', (tester) async {
    final dir = Directory.systemTemp.createTempSync('suona_edge_off_');
    final bytes = File('test_media/sample_photo.png').readAsBytesSync();
    final items = <MediaItem>[];
    for (final name in <String>['A', 'B']) {
      final f = File('${dir.path}/$name.png')..writeAsBytesSync(bytes);
      items.add(MediaItem.fromSource(f.path, type: MediaType.image, title: name));
    }
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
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
        home: ImageViewerPage(items: items),
      ),
    );
    await tester.pump();
    await letImageLoad();
    final gesture = await tester.startGesture(const Offset(450, 300));
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 100));
    await letImageLoad();
    expect(find.textContaining('1 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
