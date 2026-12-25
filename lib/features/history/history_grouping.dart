class HistoryGroup<T> {
  const HistoryGroup({required this.label, required this.entries});

  final String label;
  final List<T> entries;
}

/// 把已按时间倒序排列的记录分成“今天 / 更早”两组。
/// 同组内保持输入顺序；本地时区按 [playedAtOf] 返回的本地时间判断同一天。
List<HistoryGroup<T>> groupHistoryByDay<T>(
  List<T> items,
  DateTime Function(T item) playedAtOf, {
  required DateTime now,
  String todayLabel = '今天',
  String earlierLabel = '更早',
}) {
  final localNow = now.toLocal();
  final today = <T>[];
  final earlier = <T>[];
  for (final item in items) {
    final played = playedAtOf(item).toLocal();
    final sameDay =
        played.year == localNow.year &&
        played.month == localNow.month &&
        played.day == localNow.day;
    (sameDay ? today : earlier).add(item);
  }
  return <HistoryGroup<T>>[
    if (today.isNotEmpty)
      HistoryGroup<T>(label: todayLabel, entries: List<T>.unmodifiable(today)),
    if (earlier.isNotEmpty)
      HistoryGroup<T>(
        label: earlierLabel,
        entries: List<T>.unmodifiable(earlier),
      ),
  ];
}
