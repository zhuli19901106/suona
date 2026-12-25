import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/core/models/playback.dart';
import 'package:suona/playback/queue_controller.dart';
import 'package:suona/playback/resume_policy.dart';

List<QueueEntry> makeEntries(int n) {
  return List<QueueEntry>.generate(
    n,
    (i) => QueueEntry(
      item: MediaItem.fromSource(
        'D:/media/file${String.fromCharCode(65 + i)}.mp3',
      ),
    ),
  );
}

QueueController makeQueue(int n, {int seed = 7}) {
  final c = QueueController(random: Random(seed));
  c.replace(makeEntries(n), startIndex: 0);
  return c;
}

void main() {
  group('QueueController basic state', () {
    test('replace sets entries, index and source', () {
      final c = makeQueue(3);
      expect(c.state.length, 3);
      expect(c.state.currentIndex, 0);
      expect(c.state.sourceKind, isNull);
      c.replace(
        makeEntries(4),
        startIndex: 2,
        sourceKind: 'playlist',
        sourceId: 'p1',
      );
      expect(c.state.currentIndex, 2);
      expect(c.state.sourceKind, 'playlist');
      expect(c.state.sourceId, 'p1');
      expect(c.state.mode, PlayMode.sequentialLoop);
    });

    test('replace with out-of-range start clamps', () {
      final c = QueueController();
      c.replace(makeEntries(3), startIndex: 99);
      expect(c.state.currentIndex, 2);
    });

    test('empty replace clears current', () {
      final c = makeQueue(3);
      c.replace(const []);
      expect(c.state.isEmpty, isTrue);
      expect(c.state.currentIndex, -1);
      expect(c.state.current, isNull);
    });

    test('jumpTo validates index', () {
      final c = makeQueue(3);
      expect(c.jumpTo(2), isTrue);
      expect(c.state.currentIndex, 2);
      expect(c.jumpTo(3), isFalse);
      expect(c.jumpTo(-1), isFalse);
    });

    test('clear keeps mode but drops entries and shuffle state', () {
      final c = makeQueue(4);
      c.setMode(PlayMode.shuffle);
      c.clear();
      expect(c.state.isEmpty, isTrue);
      expect(c.state.currentIndex, -1);
      expect(c.state.mode, PlayMode.shuffle);
      expect(c.state.shuffleOrder, isNull);
      expect(c.state.shuffleCursor, isNull);
      expect(c.state.sourceId, isNull);
    });
  });

  group('QueueController nextIndex auto by mode', () {
    test('single stops after current when auto', () {
      final c = makeQueue(3);
      c.setMode(PlayMode.single);
      expect(c.nextIndex(auto: true), isNull);
      c.jumpTo(1);
      expect(c.nextIndex(auto: true), isNull);
    });

    test('singleLoop repeats current when auto', () {
      final c = makeQueue(3);
      c.setMode(PlayMode.singleLoop);
      c.jumpTo(1);
      expect(c.nextIndex(auto: true), 1);
    });

    test('sequential advances and stops at end', () {
      final c = makeQueue(3);
      c.setMode(PlayMode.sequential);
      expect(c.nextIndex(auto: true), 1);
      c.jumpTo(1);
      expect(c.nextIndex(auto: true), 2);
      c.jumpTo(2);
      expect(c.nextIndex(auto: true), isNull);
    });

    test('sequentialLoop wraps at end', () {
      final c = makeQueue(3);
      c.setMode(PlayMode.sequentialLoop);
      c.jumpTo(2);
      expect(c.nextIndex(auto: true), 0);
    });

    test('manual next ignores single stop but still respects linear end', () {
      final c = makeQueue(3);
      c.setMode(PlayMode.single);
      expect(c.nextIndex(auto: false), 1);
      c.jumpTo(2);
      expect(c.nextIndex(auto: false), isNull);

      c.setMode(PlayMode.singleLoop);
      expect(c.nextIndex(auto: false), 0);

      c.setMode(PlayMode.sequential);
      expect(c.nextIndex(auto: false), isNull);

      c.setMode(PlayMode.sequentialLoop);
      expect(c.nextIndex(auto: false), 0);
    });

    test('empty queue has no next', () {
      final c = QueueController();
      expect(c.nextIndex(), isNull);
      expect(c.previousIndex(), isNull);
    });
  });

  group('QueueController shuffle', () {
    test(
      'setMode(shuffle) keeps current first and makes a valid permutation',
      () {
        final c = makeQueue(6);
        c.jumpTo(3);
        c.setMode(PlayMode.shuffle);
        final s = c.state;
        expect(s.shuffleOrder, isNotNull);
        expect(s.shuffleOrder!.length, 6);
        expect(s.shuffleOrder!.toSet().length, 6);
        expect(s.shuffleOrder!.first, 3);
        expect(s.shuffleCursor, 0);
        expect(s.currentIndex, 3);
      },
    );

    test(
      'walking auto next over a full round yields each entry exactly once',
      () {
        final c = makeQueue(5, seed: 3);
        c.setMode(PlayMode.shuffle);
        // 用一份顺序驱动“service 切换 currentIndex 但不重排”的模拟：
        final order = c.state.shuffleOrder!;
        final expectedRound = <int>[
          for (var i = 0; i < order.length; i++) order[i],
        ];
        expect(order[0], 0);
        expect(order.toSet(), {0, 1, 2, 3, 4});
        expect(expectedRound.first, 0);

        // 直接验证 nextIndex 的游标前进与重新洗牌。
        final seen = <int>{c.state.currentIndex};
        var current = c.state.currentIndex;
        for (var i = 0; i < 4; i++) {
          final next = c.nextIndex(auto: true)!;
          expect(seen.add(next), isTrue, reason: '一轮内不应重复访问');
          expect(next, expectedRound[i + 1]);
          // 模拟 service 更新 currentIndex（不经过 jumpTo）
          c.restore(c.state.copyWith(currentIndex: next));
          current = next;
        }
        // 一轮结束：再 next 应重新洗牌，且首项不等于最后一项。
        final roundEndCurrent = current;
        final nextRoundFirst = c.nextIndex(auto: true)!;
        final newOrder = c.state.shuffleOrder!;
        expect(newOrder.toSet().length, 5);
        expect(c.state.shuffleCursor, 0);
        if (roundEndCurrent == newOrder.first) {
          fail('新一轮第一首不应与刚播完的相同');
        }
        expect(nextRoundFirst, newOrder.first);
      },
    );

    test('manual next follows shuffle order and reshuffles at end', () {
      final c = makeQueue(4, seed: 5);
      c.setMode(PlayMode.shuffle);
      final order = List<int>.of(c.state.shuffleOrder!);
      expect(order.length, 4);
      final next1 = c.nextIndex(auto: false)!;
      expect(next1, order[1]);
      c.restore(c.state.copyWith(currentIndex: next1));
      final next2 = c.nextIndex(auto: false)!;
      expect(next2, order[2]);
      c.restore(c.state.copyWith(currentIndex: next2));
      final next3 = c.nextIndex(auto: false)!;
      expect(next3, order[3]);
      c.restore(c.state.copyWith(currentIndex: next3));
      final wrapped = c.nextIndex(auto: false)!;
      final newOrder = c.state.shuffleOrder!;
      expect(newOrder.toSet(), {0, 1, 2, 3});
      expect(wrapped, newOrder[0]);
      expect(wrapped, isNot(order[3]));
    });

    test('previous walks back through shuffle order and stays on first', () {
      final c = makeQueue(5, seed: 9);
      c.setMode(PlayMode.shuffle);
      final order = List<int>.of(c.state.shuffleOrder!);
      final first = c.previousIndex();
      expect(first, order[0]);
      final n1 = c.nextIndex()!;
      c.restore(c.state.copyWith(currentIndex: n1));
      final n2 = c.nextIndex()!;
      c.restore(c.state.copyWith(currentIndex: n2));
      expect(c.previousIndex(), n1);
      // 模拟 service 把当前项切换到上一首 (不重排)。
      c.restore(c.state.copyWith(currentIndex: n1));
      expect(c.previousIndex(), order[0]);
      c.restore(c.state.copyWith(currentIndex: order[0]));
      expect(c.previousIndex(), order[0]);
      expect(c.state.shuffleCursor, 0);
    });

    test('leaving shuffle keeps current and drops shuffle state', () {
      final c = makeQueue(4, seed: 1);
      c.jumpTo(2);
      c.setMode(PlayMode.shuffle);
      final cur = c.state.currentIndex;
      c.setMode(PlayMode.sequential);
      expect(c.state.currentIndex, cur);
      expect(c.state.shuffleOrder, isNull);
      expect(c.state.shuffleCursor, isNull);
    });

    test('replace while shuffle starts at requested item', () {
      final c = QueueController(random: Random(2));
      c.setMode(PlayMode.shuffle);
      c.replace(makeEntries(5), startIndex: 4);
      expect(c.state.shuffleOrder!.first, 4);
      expect(c.state.shuffleOrder!.toSet(), {0, 1, 2, 3, 4});
      expect(c.state.shuffleCursor, 0);
      expect(c.state.currentIndex, 4);
    });

    test('jumping in shuffle rebinds order with target first', () {
      final c = makeQueue(5, seed: 2);
      c.setMode(PlayMode.shuffle);
      c.jumpTo(3);
      expect(c.state.shuffleOrder!.first, 3);
      expect(c.state.shuffleCursor, 0);
    });

    test('single item shuffle loops on itself', () {
      final c = makeQueue(1);
      c.setMode(PlayMode.shuffle);
      expect(c.nextIndex(auto: true), 0);
      expect(c.nextIndex(auto: false), 0);
    });
  });

  group('QueueController previousIndex linear', () {
    test('moves back and clamps or wraps by mode', () {
      final c = makeQueue(3);
      c.jumpTo(2);
      expect(c.previousIndex(), 1);
      c.jumpTo(0);
      expect(c.previousIndex(), 2); // sequentialLoop wraps

      c.setMode(PlayMode.sequential);
      expect(c.previousIndex(), 0);
      c.jumpTo(1);
      expect(c.previousIndex(), 0);

      c.setMode(PlayMode.single);
      c.jumpTo(2);
      expect(c.previousIndex(), 1);
    });
  });

  group('QueueController removeAt', () {
    test('removing before current decrements index', () {
      final c = makeQueue(4);
      c.jumpTo(2);
      final currentTitle = c.state.current!.title;
      expect(c.removeAt(0), isTrue);
      expect(c.state.length, 3);
      expect(c.state.currentIndex, 1);
      expect(c.state.current!.title, currentTitle);
    });

    test('removing current moves to next item at same index', () {
      final c = makeQueue(4);
      c.jumpTo(1);
      expect(c.removeAt(1), isTrue);
      expect(c.state.currentIndex, 1);
      expect(c.state.current!.title, 'fileC');
    });

    test('removing current last item clamps to new last', () {
      final c = makeQueue(3);
      c.jumpTo(2);
      expect(c.removeAt(2), isTrue);
      expect(c.state.currentIndex, 1);
      expect(c.state.current!.title, 'fileB');
    });

    test('removing after current keeps index', () {
      final c = makeQueue(4);
      c.jumpTo(1);
      expect(c.removeAt(3), isTrue);
      expect(c.state.currentIndex, 1);
      expect(c.state.current!.title, 'fileB');
    });

    test('removing last remaining item empties queue', () {
      final c = makeQueue(1);
      expect(c.removeAt(0), isTrue);
      expect(c.state.isEmpty, isTrue);
      expect(c.state.currentIndex, -1);
      expect(c.state.shuffleOrder, isNull);
    });

    test('invalid index returns false', () {
      final c = makeQueue(2);
      expect(c.removeAt(-1), isFalse);
      expect(c.removeAt(5), isFalse);
    });

    test('shuffle remove rebuilds order with new current first', () {
      final c = makeQueue(5, seed: 4);
      c.jumpTo(2);
      c.setMode(PlayMode.shuffle);
      c.removeAt(0);
      final s = c.state;
      expect(s.currentIndex, 1);
      expect(s.shuffleOrder!.first, 1);
      expect(s.shuffleOrder!.toSet(), {0, 1, 2, 3});
      expect(s.shuffleCursor, 0);
    });
  });

  group('QueueController move', () {
    QueueController abc() {
      final c = makeQueue(4);
      return c;
    }

    test('moving current carries current identity', () {
      final c = abc();
      c.jumpTo(1); // B
      expect(c.move(1, 3), isTrue);
      expect(c.state.currentIndex, 3);
      expect(c.state.current!.title, 'fileB');
      expect(c.state.entries.map((e) => e.item.title).toList(), [
        'fileA',
        'fileC',
        'fileD',
        'fileB',
      ]);
    });

    test('moving a later item before current shifts current down', () {
      final c = abc();
      c.jumpTo(1); // B
      expect(c.move(3, 0), isTrue);
      expect(c.state.entries.map((e) => e.item.title).toList(), [
        'fileD',
        'fileA',
        'fileB',
        'fileC',
      ]);
      expect(c.state.currentIndex, 2);
      expect(c.state.current!.title, 'fileB');
    });

    test('moving an earlier item after current shifts current up', () {
      final c = abc();
      c.jumpTo(2); // C
      expect(c.move(0, 3), isTrue);
      expect(c.state.entries.map((e) => e.item.title).toList(), [
        'fileB',
        'fileC',
        'fileD',
        'fileA',
      ]);
      expect(c.state.currentIndex, 1);
      expect(c.state.current!.title, 'fileC');
    });

    test('invalid moves are ignored', () {
      final c = abc();
      expect(c.move(0, 0), isFalse);
      expect(c.move(-1, 2), isFalse);
      expect(c.move(0, 9), isFalse);
    });
  });

  group('QueueController append', () {
    test('append to empty sets current to 0', () {
      final c = QueueController();
      c.append(makeEntries(2));
      expect(c.state.length, 2);
      expect(c.state.currentIndex, 0);
      expect(c.state.current!.title, 'fileA');
    });

    test('append keeps current', () {
      final c = makeQueue(2);
      c.jumpTo(1);
      c.append(makeEntries(3).sublist(0, 1));
      expect(c.state.length, 3);
      expect(c.state.currentIndex, 1);
      expect(c.state.current!.title, 'fileB');
    });

    test('append in shuffle rebuilds valid order', () {
      final c = makeQueue(3, seed: 3);
      c.setMode(PlayMode.shuffle);
      final cur = c.state.currentIndex;
      c.append(makeEntries(4).sublist(3));
      expect(c.state.length, 4);
      expect(c.state.currentIndex, cur);
      expect(c.state.shuffleOrder!.length, 4);
      expect(c.state.shuffleOrder!.first, cur);
      expect(c.state.shuffleOrder!.toSet(), {0, 1, 2, 3});
    });
  });

  group('QueueState JSON', () {
    test('round trip keeps data and shuffle state', () {
      final c = makeQueue(4, seed: 8);
      c.setMode(PlayMode.shuffle);
      c.nextIndex();
      final json = c.state.toJson();
      final restored = QueueState.fromJson(json);
      expect(restored.currentIndex, c.state.currentIndex);
      expect(restored.mode, PlayMode.shuffle);
      expect(restored.shuffleOrder, c.state.shuffleOrder);
      expect(restored.shuffleCursor, c.state.shuffleCursor);
      expect(
        restored.entries.map((e) => e.item.uri).toList(),
        c.state.entries.map((e) => e.item.uri).toList(),
      );
    });

    test('invalid shuffle order is regenerated', () {
      final c = makeQueue(3);
      final json = c.state.toJson();
      json['mode'] = 'shuffle';
      json['shuffleOrder'] = [0, 0, 1];
      json['shuffleCursor'] = 99;
      final restored = QueueState.fromJson(json);
      expect(restored.shuffleOrder!.toSet(), {0, 1, 2});
      expect(restored.shuffleOrder!.first, restored.currentIndex);
      expect(restored.shuffleCursor, 0);
    });

    test('empty restored queue has current -1', () {
      final restored = QueueState.fromJson({
        'entries': [],
        'currentIndex': 2,
        'mode': 'shuffle',
      });
      expect(restored.currentIndex, -1);
      expect(restored.shuffleOrder, isNull);
      expect(restored.shuffleCursor, isNull);
    });

    test('corrupt entry is skipped', () {
      final good = makeEntries(2).first.toJson();
      final restored = QueueState.fromJson({
        'entries': [
          good,
          {
            'item': {'uri': '', 'type': 'audio'},
          },
        ],
        'currentIndex': 1,
        'mode': 'sequentialLoop',
      });
      expect(restored.entries.length, 1);
      expect(restored.currentIndex, 0);
    });

    test('unknown mode falls back to sequentialLoop', () {
      expect(PlayModeX.fromStorageName('nonsense'), PlayMode.sequentialLoop);
      expect(PlayModeX.fromStorageName(null), PlayMode.sequentialLoop);
      final restored = QueueState.fromJson({
        'entries': [makeEntries(1).first.toJson()],
        'currentIndex': 0,
        'mode': 'nonsense',
      });
      expect(restored.mode, PlayMode.sequentialLoop);
    });
  });

  group('ResumePolicy', () {
    test('requires 5 seconds of progress', () {
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 4, milliseconds: 999),
          duration: const Duration(minutes: 10),
        ),
        isNull,
      );
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 5),
          duration: const Duration(minutes: 10),
        ),
        const Duration(seconds: 5),
      );
    });

    test('short media under 15s never resumes', () {
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 6),
          duration: const Duration(seconds: 14),
        ),
        isNull,
      );
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 6),
          duration: const Duration(seconds: 15),
        ),
        const Duration(seconds: 6),
      );
    });

    test('near-end positions are treated as finished', () {
      const d = Duration(seconds: 100);
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 97),
          duration: d,
        ),
        const Duration(seconds: 97),
      );
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 98),
          duration: d,
        ),
        isNull,
      );
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 99),
          duration: d,
        ),
        isNull,
      );
    });

    test('completed or disabled returns null', () {
      const saved = Duration(minutes: 2);
      const d = Duration(minutes: 10);
      expect(
        ResumePolicy.targetPosition(saved: saved, duration: d, completed: true),
        isNull,
      );
      expect(
        ResumePolicy.targetPosition(saved: saved, duration: d, enabled: false),
        isNull,
      );
    });

    test('unknown duration still resumes if progress >= 5s', () {
      expect(
        ResumePolicy.targetPosition(saved: const Duration(seconds: 6)),
        const Duration(seconds: 6),
      );
      expect(
        ResumePolicy.targetPosition(saved: const Duration(seconds: 2)),
        isNull,
      );
      expect(
        ResumePolicy.targetPosition(
          saved: const Duration(seconds: 20),
          duration: Duration.zero,
        ),
        const Duration(seconds: 20),
      );
    });

    test('null saved returns null', () {
      expect(
        ResumePolicy.targetPosition(
          saved: null,
          duration: const Duration(minutes: 5),
        ),
        isNull,
      );
    });

    test('isResumablePosition', () {
      expect(
        ResumePolicy.isResumablePosition(const Duration(seconds: 4)),
        isFalse,
      );
      expect(
        ResumePolicy.isResumablePosition(const Duration(seconds: 5)),
        isTrue,
      );
    });
  });
}
