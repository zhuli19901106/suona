import 'dart:math';

import '../core/models/playback.dart';

/// 队列与播放模式的纯逻辑控制器。
///
/// 不依赖 Flutter / 播放引擎；洗牌随机源可注入以便单测。
/// 每次操作后 [state] 都是新的不可变 [QueueState]。
class QueueController {
  QueueController({QueueState initialState = QueueState.empty, Random? random})
    : _random = random ?? Random(),
      _state = initialState {
    _normalizeState();
  }

  Random _random;
  QueueState _state;

  QueueState get state => _state;

  /// 测试可替换随机源。
  set random(Random value) => _random = value;

  void restore(QueueState state) {
    _state = state;
    _normalizeState();
  }

  void _normalizeState() {
    final s = _state;
    final n = s.entries.length;
    if (n == 0) {
      _state = s.copyWith(
        currentIndex: -1,
        shuffleOrder: null,
        shuffleCursor: null,
      );
      return;
    }
    var current = s.currentIndex.clamp(0, n - 1);
    if (s.mode == PlayMode.shuffle) {
      final order = s.shuffleOrder;
      final valid =
          order != null && order.length == n && _isValidPermutation(order, n);
      if (!valid) {
        _state = s.copyWith(
          currentIndex: current,
          shuffleOrder: _shuffleWithCurrentFirst(n, current),
          shuffleCursor: 0,
        );
      } else {
        final cursor = (s.shuffleCursor ?? 0).clamp(0, n - 1);
        _state = s.copyWith(currentIndex: current, shuffleCursor: cursor);
      }
    } else {
      _state = s.copyWith(
        currentIndex: current,
        shuffleOrder: null,
        shuffleCursor: null,
      );
    }
  }

  /// 以新的条目集合替换队列。
  void replace(
    List<QueueEntry> entries, {
    int startIndex = 0,
    PlayMode? mode,
    String? sourceKind,
    String? sourceId,
  }) {
    final list = List<QueueEntry>.unmodifiable(entries);
    final newMode = mode ?? _state.mode;
    if (list.isEmpty) {
      _state = _state.copyWith(
        entries: list,
        currentIndex: -1,
        mode: newMode,
        shuffleOrder: null,
        shuffleCursor: null,
        sourceKind: sourceKind,
        sourceId: sourceId,
      );
      return;
    }
    final index = startIndex.clamp(0, list.length - 1);
    List<int>? order;
    int? cursor;
    if (newMode == PlayMode.shuffle) {
      order = _shuffleWithCurrentFirst(list.length, index);
      cursor = 0;
    }
    _state = _state.copyWith(
      entries: list,
      currentIndex: index,
      mode: newMode,
      shuffleOrder: order,
      shuffleCursor: cursor,
      sourceKind: sourceKind,
      sourceId: sourceId,
    );
  }

  void clear() {
    _state = _state.copyWith(
      entries: const <QueueEntry>[],
      currentIndex: -1,
      shuffleOrder: null,
      shuffleCursor: null,
      sourceKind: null,
      sourceId: null,
    );
  }

  void setMode(PlayMode mode) {
    if (mode == _state.mode) return;
    final n = _state.entries.length;
    if (mode == PlayMode.shuffle) {
      final current = _state.currentIndex;
      final order = (n > 0 && current >= 0 && current < n)
          ? _shuffleWithCurrentFirst(n, current)
          : null;
      _state = _state.copyWith(
        mode: mode,
        shuffleOrder: order,
        shuffleCursor: order == null ? null : 0,
      );
    } else {
      _state = _state.copyWith(
        mode: mode,
        shuffleOrder: null,
        shuffleCursor: null,
      );
    }
  }

  /// 追加到队尾。空队列追加后默认指向第 0 项。
  void append(List<QueueEntry> entries) {
    if (entries.isEmpty) return;
    final old = _state;
    final merged = List<QueueEntry>.unmodifiable(<QueueEntry>[
      ...old.entries,
      ...entries,
    ]);
    var current = old.currentIndex;
    if (merged.length == entries.length && current < 0) current = 0;
    if (current < 0) current = 0;
    if (old.mode == PlayMode.shuffle) {
      _state = old.copyWith(
        entries: merged,
        currentIndex: current,
        shuffleOrder: _shuffleWithCurrentFirst(merged.length, current),
        shuffleCursor: 0,
      );
    } else {
      _state = old.copyWith(entries: merged, currentIndex: current);
    }
  }

  /// 移除一项。若移除的是当前项，则定位到“原位置的下一项/最后一项”（不自动播放）。
  bool removeAt(int index) {
    final s = _state;
    final n = s.entries.length;
    if (index < 0 || index >= n) return false;
    final list = List<QueueEntry>.of(s.entries)..removeAt(index);
    if (list.isEmpty) {
      _state = s.copyWith(
        entries: const <QueueEntry>[],
        currentIndex: -1,
        shuffleOrder: null,
        shuffleCursor: null,
      );
      return true;
    }
    final oldCurrent = s.currentIndex;
    var newCurrent = oldCurrent;
    if (oldCurrent >= 0) {
      if (index < oldCurrent) {
        newCurrent = oldCurrent - 1;
      } else if (index == oldCurrent) {
        newCurrent = index.clamp(0, list.length - 1);
      }
    }
    final frozen = List<QueueEntry>.unmodifiable(list);
    if (s.mode == PlayMode.shuffle) {
      _state = s.copyWith(
        entries: frozen,
        currentIndex: newCurrent,
        shuffleOrder: _shuffleWithCurrentFirst(frozen.length, newCurrent),
        shuffleCursor: 0,
      );
    } else {
      _state = s.copyWith(entries: frozen, currentIndex: newCurrent);
    }
    return true;
  }

  /// 把 [from] 移到 [to]（两者都是最终列表中的 0 基索引）。
  bool move(int from, int to) {
    final s = _state;
    final n = s.entries.length;
    if (from < 0 || from >= n || to < 0 || to >= n || from == to) return false;
    final list = List<QueueEntry>.of(s.entries);
    final entry = list.removeAt(from);
    list.insert(to, entry);
    final oldCurrent = s.currentIndex;
    var newCurrent = oldCurrent;
    if (oldCurrent >= 0) {
      if (oldCurrent == from) {
        newCurrent = to;
      } else if (from < oldCurrent && to >= oldCurrent) {
        newCurrent = oldCurrent - 1;
      } else if (from > oldCurrent && to <= oldCurrent) {
        newCurrent = oldCurrent + 1;
      }
    }
    final frozen = List<QueueEntry>.unmodifiable(list);
    if (s.mode == PlayMode.shuffle) {
      _state = s.copyWith(
        entries: frozen,
        currentIndex: newCurrent,
        shuffleOrder: _shuffleWithCurrentFirst(frozen.length, newCurrent),
        shuffleCursor: 0,
      );
    } else {
      _state = s.copyWith(entries: frozen, currentIndex: newCurrent);
    }
    return true;
  }

  /// 直接跳到指定索引（必须存在）。
  bool jumpTo(int index) {
    final s = _state;
    final n = s.entries.length;
    if (index < 0 || index >= n) return false;
    if (s.mode == PlayMode.shuffle) {
      _state = s.copyWith(
        currentIndex: index,
        shuffleOrder: _shuffleWithCurrentFirst(n, index),
        shuffleCursor: 0,
      );
    } else {
      _state = s.copyWith(currentIndex: index);
    }
    return true;
  }

  /// 手动/自动“下一首”的目标索引；null 表示没有可前进的项（单曲播放播完 / 顺序播放到末尾）。
  ///
  /// 手动 next 无视“单个播放”的停止语义：`single` 仍会前进到下一项；
  /// 循环类模式在末尾回绕；`sequential` 到末尾返回 null。
  int? nextIndex({bool auto = false}) {
    final s = _state;
    final n = s.entries.length;
    final current = s.currentIndex;
    if (n == 0 || current < 0 || current >= n) return null;

    switch (s.mode) {
      case PlayMode.single:
        if (auto) return null;
        return current + 1 < n ? current + 1 : null;
      case PlayMode.singleLoop:
        if (auto) return current;
        return current + 1 < n ? current + 1 : 0;
      case PlayMode.sequential:
        return current + 1 < n ? current + 1 : null;
      case PlayMode.sequentialLoop:
        return (current + 1) % n;
      case PlayMode.shuffle:
        return _nextShuffle(auto);
    }
  }

  int? _nextShuffle(bool auto) {
    final s = _state;
    final n = s.entries.length;
    final current = s.currentIndex;
    var order = s.shuffleOrder;
    var cursor = s.shuffleCursor ?? 0;
    if (order == null || order.length != n) {
      order = _shuffleWithCurrentFirst(n, current);
      cursor = 0;
      _state = s.copyWith(shuffleOrder: order, shuffleCursor: 0);
    }
    if (cursor + 1 < n) {
      cursor++;
      _state = _state.copyWith(shuffleCursor: cursor);
      return order[cursor];
    }
    // 一轮播完：重新洗牌。n>1 时新一轮第一首不能还是刚播完的这一首。
    final newOrder = _newShuffleRound(n, current);
    _state = _state.copyWith(shuffleOrder: newOrder, shuffleCursor: 0);
    return newOrder[0];
  }

  /// 手动“上一首”的目标索引；空队列返回 null。可能等于当前索引（已到随机顺序最前/列表最前）。
  int? previousIndex() {
    final s = _state;
    final n = s.entries.length;
    final current = s.currentIndex;
    if (n == 0 || current < 0 || current >= n) return null;

    if (s.mode == PlayMode.shuffle) {
      final order = s.shuffleOrder;
      final cursor = s.shuffleCursor ?? 0;
      if (order == null || order.length != n) {
        _state = s.copyWith(
          shuffleOrder: _shuffleWithCurrentFirst(n, current),
          shuffleCursor: 0,
        );
        return current;
      }
      if (cursor > 0) {
        final prev = cursor - 1;
        _state = s.copyWith(shuffleCursor: prev);
        return order[prev];
      }
      return current;
    }

    final loops =
        s.mode == PlayMode.singleLoop || s.mode == PlayMode.sequentialLoop;
    if (current > 0) return current - 1;
    return loops ? n - 1 : 0;
  }

  List<int> _shuffleWithCurrentFirst(int n, int current) {
    final rest = <int>[
      for (var i = 0; i < n; i++)
        if (i != current) i,
    ]..shuffle(_random);
    return List<int>.unmodifiable(<int>[current, ...rest]);
  }

  List<int> _newShuffleRound(int n, int current) {
    final order = <int>[for (var i = 0; i < n; i++) i]..shuffle(_random);
    if (n > 1 && order.first == current) {
      final tmp = order[0];
      order[0] = order[1];
      order[1] = tmp;
    }
    return List<int>.unmodifiable(order);
  }

  static bool _isValidPermutation(List<int> order, int n) {
    if (order.length != n) return false;
    final seen = List<bool>.filled(n, false);
    for (final value in order) {
      if (value < 0 || value >= n || seen[value]) return false;
      seen[value] = true;
    }
    return true;
  }
}
