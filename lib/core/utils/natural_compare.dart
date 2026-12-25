/// 自然排序：数字段按数值比较，其余部分忽略大小写比较。
/// 用于文件名排序，保证 `第2课` 排在 `第10课` 前面。
int naturalCompare(String a, String b) {
  if (identical(a, b)) return 0;
  final lowerA = a.toLowerCase();
  final lowerB = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < lowerA.length && j < lowerB.length) {
    final ca = lowerA.codeUnitAt(i);
    final cb = lowerB.codeUnitAt(j);
    final aIsDigit = _isDigit(ca);
    final bIsDigit = _isDigit(cb);

    if (aIsDigit && bIsDigit) {
      // 跳过前导零后按数值长度比较，再按字典序比较。
      var iStart = i;
      while (i < lowerA.length && _isDigit(lowerA.codeUnitAt(i))) {
        i++;
      }
      var jStart = j;
      while (j < lowerB.length && _isDigit(lowerB.codeUnitAt(j))) {
        j++;
      }
      var iSig = iStart;
      while (iSig < i - 1 && lowerA.codeUnitAt(iSig) == 0x30) {
        iSig++;
      }
      var jSig = jStart;
      while (jSig < j - 1 && lowerB.codeUnitAt(jSig) == 0x30) {
        jSig++;
      }
      final lenA = i - iSig;
      final lenB = j - jSig;
      if (lenA != lenB) return lenA < lenB ? -1 : 1;
      for (var k = 0; k < lenA; k++) {
        final da = lowerA.codeUnitAt(iSig + k);
        final db = lowerB.codeUnitAt(jSig + k);
        if (da != db) return da < db ? -1 : 1;
      }
      continue;
    }

    if (ca != cb) return ca < cb ? -1 : 1;
    i++;
    j++;
  }
  // 用剩余字符数判断前缀长短（数字段的前导零会让原字符串长度不同，但内容等价）。
  final remainingA = lowerA.length - i;
  final remainingB = lowerB.length - j;
  if (remainingA != remainingB) {
    return remainingA < remainingB ? -1 : 1;
  }
  // 忽略大小写后相等时，保持稳定的原字符串顺序。
  return a.compareTo(b);
}

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

int compareByNaturalName(String a, String b, {bool ascending = true}) {
  final result = naturalCompare(a, b);
  return ascending ? result : -result;
}
