/// 续播位置判定（纯函数，便于单测与全局复用）。
///
/// 规则（见 docs/modules/03-playback-core.md 2.6）：
/// - 续播点需 ≥ 5 秒；
/// - 媒体时长 < 15 秒不续播；
/// - 距结尾 ≤ 3 秒不续播（视为已看完）；
/// - 已完成/已关闭续播功能不续播；
/// - 时长未知时，只要续播点 ≥ 5 秒仍允许续播。
class ResumePolicy {
  const ResumePolicy._();

  static const Duration minResume = Duration(seconds: 5);
  static const Duration tailGuard = Duration(seconds: 3);
  static const Duration shortMedia = Duration(seconds: 15);

  static Duration? targetPosition({
    Duration? saved,
    Duration? duration,
    bool completed = false,
    bool enabled = true,
  }) {
    if (!enabled || completed || saved == null) return null;
    if (saved < minResume) return null;
    if (duration != null && duration > Duration.zero) {
      if (duration < shortMedia) return null;
      if (saved > duration - tailGuard) return null;
    }
    return saved;
  }

  /// 位置变化是否值得写入续播进度（其余情况仍会刷新播放时间与完成状态）。
  static bool isResumablePosition(Duration position) => position >= minResume;
}
