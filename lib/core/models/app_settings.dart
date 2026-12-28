import 'audio_effects.dart';
import 'playback.dart';

const int kSettingsSchemaVersion = 1;

enum ThemeModeSetting { system, light, dark }

enum StartPage { recent, audios, videos, images }

enum SidePanelTab { queue, playlists, history }

enum SortField { name, dateModified, size, duration, dateAdded }

enum ViewMode { list, grid }

enum DefaultAspect { fit, crop, ratio16x9, ratio4x3 }

enum ScreenshotFormat { png, jpeg }

enum SubtitleSize { small, medium, large }

enum SubtitleColor { white, yellow, green }

enum SlideshowTransition { none, fade }

const Object _s = Object();

T _enumValue<T extends Enum>(List<T> values, Object? raw, T fallback) {
  if (raw is String) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
  }
  return fallback;
}

Map<String, dynamic> _map(Object? v) {
  if (v is Map) {
    return <String, dynamic>{
      for (final e in v.entries)
        if (e.key is String) e.key as String: e.value,
    };
  }
  return <String, dynamic>{};
}

bool _bool(Object? v, bool fallback) => v is bool ? v : fallback;

int _int(Object? v, int fallback, int min, int max) {
  if (v is num && v.isFinite) {
    final rounded = v.round();
    return rounded < min ? min : (rounded > max ? max : rounded);
  }
  return fallback;
}

double _double(Object? v, double fallback, double min, double max) {
  if (v is num && v.isFinite) {
    final d = v.toDouble();
    return d < min ? min : (d > max ? max : d);
  }
  return fallback;
}

String _string(Object? v, String fallback) => v is String ? v : fallback;

int _choiceInt(Object? v, List<int> allowed, int fallback) {
  if (v is num && v.isFinite) {
    final i = v.round();
    if (allowed.contains(i)) return i;
  }
  return fallback;
}

double _choiceDouble(Object? v, List<double> allowed, double fallback) {
  if (v is num && v.isFinite) {
    for (final a in allowed) {
      if ((v.toDouble() - a).abs() < 1e-9) return a;
    }
  }
  return fallback;
}

String? _nullableString(Object? v) =>
    v is String && v.trim().isNotEmpty ? v : null;

Map<String, String?> _stringMap(Object? v) {
  final out = <String, String?>{};
  if (v is Map) {
    for (final e in v.entries) {
      if (e.key is! String) continue;
      final key = e.key as String;
      if (e.value == null) {
        out[key] = null;
      } else if (e.value is String) {
        out[key] = e.value as String;
      }
    }
  }
  return Map<String, String?>.unmodifiable(out);
}

class WindowBounds {
  const WindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.maximized = false,
  });

  final double x, y, width, height;
  final bool maximized;

  Map<String, dynamic> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'maximized': maximized,
  };

  static WindowBounds? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final x = raw['x'], y = raw['y'], w = raw['width'], h = raw['height'];
    if (x is! num || y is! num || w is! num || h is! num) return null;
    if (!x.isFinite || !y.isFinite || !w.isFinite || !h.isFinite) return null;
    if (w < 400 || h < 300) return null;
    return WindowBounds(
      x: x.toDouble(),
      y: y.toDouble(),
      width: w.toDouble(),
      height: h.toDouble(),
      maximized: _bool(raw['maximized'], false),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WindowBounds &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height &&
      other.maximized == maximized;

  @override
  int get hashCode => Object.hash(x, y, width, height, maximized);
}

class GeneralSettings {
  const GeneralSettings({
    this.themeMode = ThemeModeSetting.system,
    this.animations = true,
    this.startPage = StartPage.recent,
    this.rememberWindowBounds = true,
    this.sidePanelVisible = true,
    this.sidePanelWidth = 320,
    this.sidePanelTab = SidePanelTab.queue,
    this.trayEnabled = true,
    this.closeToTray = false,
    this.alwaysOnTop = false,
    this.restoreLastSession = true,
    this.clearHistoryOnExit = false,
    this.startupAutoPlay = false,
    this.windowBounds,
    this.language = 'zh-CN',
  });

  final ThemeModeSetting themeMode;
  final bool animations;
  final StartPage startPage;
  final bool rememberWindowBounds;
  final bool sidePanelVisible;
  final double sidePanelWidth;
  final SidePanelTab sidePanelTab;
  final bool trayEnabled;
  final bool closeToTray;
  final bool alwaysOnTop;
  final bool restoreLastSession;
  final bool clearHistoryOnExit;
  final bool startupAutoPlay;
  final WindowBounds? windowBounds;
  final String language;

  GeneralSettings copyWith({
    ThemeModeSetting? themeMode,
    bool? animations,
    StartPage? startPage,
    bool? rememberWindowBounds,
    bool? sidePanelVisible,
    double? sidePanelWidth,
    SidePanelTab? sidePanelTab,
    bool? trayEnabled,
    bool? closeToTray,
    bool? alwaysOnTop,
    bool? restoreLastSession,
    bool? clearHistoryOnExit,
    bool? startupAutoPlay,
    Object? windowBounds = _s,
    String? language,
  }) {
    return GeneralSettings(
      themeMode: themeMode ?? this.themeMode,
      animations: animations ?? this.animations,
      startPage: startPage ?? this.startPage,
      rememberWindowBounds: rememberWindowBounds ?? this.rememberWindowBounds,
      sidePanelVisible: sidePanelVisible ?? this.sidePanelVisible,
      sidePanelWidth: (sidePanelWidth ?? this.sidePanelWidth)
          .clamp(260.0, 420.0)
          .toDouble(),
      sidePanelTab: sidePanelTab ?? this.sidePanelTab,
      trayEnabled: trayEnabled ?? this.trayEnabled,
      closeToTray: closeToTray ?? this.closeToTray,
      alwaysOnTop: alwaysOnTop ?? this.alwaysOnTop,
      restoreLastSession: restoreLastSession ?? this.restoreLastSession,
      clearHistoryOnExit: clearHistoryOnExit ?? this.clearHistoryOnExit,
      startupAutoPlay: startupAutoPlay ?? this.startupAutoPlay,
      windowBounds: identical(windowBounds, _s)
          ? this.windowBounds
          : windowBounds as WindowBounds?,
      language: language ?? this.language,
    );
  }

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'animations': animations,
    'startPage': startPage.name,
    'rememberWindowBounds': rememberWindowBounds,
    'sidePanelVisible': sidePanelVisible,
    'sidePanelWidth': sidePanelWidth,
    'sidePanelTab': sidePanelTab.name,
    'trayEnabled': trayEnabled,
    'closeToTray': closeToTray,
    'alwaysOnTop': alwaysOnTop,
    'restoreLastSession': restoreLastSession,
    'clearHistoryOnExit': clearHistoryOnExit,
    'startupAutoPlay': startupAutoPlay,
    'windowBounds': windowBounds?.toJson(),
    'language': language,
  };

  factory GeneralSettings.fromJson(Object? raw, GeneralSettings defaults) {
    final j = _map(raw);
    return GeneralSettings(
      themeMode: _enumValue(
        ThemeModeSetting.values,
        j['themeMode'],
        defaults.themeMode,
      ),
      animations: _bool(j['animations'], defaults.animations),
      startPage: _enumValue(
        StartPage.values,
        j['startPage'],
        defaults.startPage,
      ),
      rememberWindowBounds: _bool(
        j['rememberWindowBounds'],
        defaults.rememberWindowBounds,
      ),
      sidePanelVisible: _bool(j['sidePanelVisible'], defaults.sidePanelVisible),
      sidePanelWidth: _double(
        j['sidePanelWidth'],
        defaults.sidePanelWidth,
        260,
        420,
      ),
      sidePanelTab: _enumValue(
        SidePanelTab.values,
        j['sidePanelTab'],
        defaults.sidePanelTab,
      ),
      trayEnabled: _bool(j['trayEnabled'], defaults.trayEnabled),
      closeToTray: _bool(j['closeToTray'], defaults.closeToTray),
      alwaysOnTop: _bool(j['alwaysOnTop'], defaults.alwaysOnTop),
      restoreLastSession: _bool(
        j['restoreLastSession'],
        defaults.restoreLastSession,
      ),
      clearHistoryOnExit: _bool(
        j['clearHistoryOnExit'],
        defaults.clearHistoryOnExit,
      ),
      startupAutoPlay: _bool(j['startupAutoPlay'], defaults.startupAutoPlay),
      windowBounds: WindowBounds.fromJson(j['windowBounds']),
      language: _string(j['language'], defaults.language),
    );
  }
}

class PlaybackSettings {
  const PlaybackSettings({
    this.defaultMode = PlayMode.sequentialLoop,
    this.seekStepSeconds = 10,
    this.resumeEnabled = true,
    this.skipInvalid = true,
    this.rememberSpeed = false,
    this.resumeToast = true,
    this.sleepTimerDefaultMinutes = 30,
  });

  final PlayMode defaultMode;
  final int seekStepSeconds;
  final bool resumeEnabled;
  final bool skipInvalid;
  final bool rememberSpeed;
  final bool resumeToast;
  final int sleepTimerDefaultMinutes;

  static const List<int> seekSteps = <int>[5, 10, 15, 30];

  PlaybackSettings copyWith({
    PlayMode? defaultMode,
    int? seekStepSeconds,
    bool? resumeEnabled,
    bool? skipInvalid,
    bool? rememberSpeed,
    bool? resumeToast,
    int? sleepTimerDefaultMinutes,
  }) {
    return PlaybackSettings(
      defaultMode: defaultMode ?? this.defaultMode,
      seekStepSeconds: seekStepSeconds ?? this.seekStepSeconds,
      resumeEnabled: resumeEnabled ?? this.resumeEnabled,
      skipInvalid: skipInvalid ?? this.skipInvalid,
      rememberSpeed: rememberSpeed ?? this.rememberSpeed,
      resumeToast: resumeToast ?? this.resumeToast,
      sleepTimerDefaultMinutes:
          sleepTimerDefaultMinutes ?? this.sleepTimerDefaultMinutes,
    );
  }

  Map<String, dynamic> toJson() => {
    'defaultMode': defaultMode.storageName,
    'seekStepSeconds': seekStepSeconds,
    'resumeEnabled': resumeEnabled,
    'skipInvalid': skipInvalid,
    'rememberSpeed': rememberSpeed,
    'resumeToast': resumeToast,
    'sleepTimerDefaultMinutes': sleepTimerDefaultMinutes,
  };

  factory PlaybackSettings.fromJson(Object? raw, PlaybackSettings defaults) {
    final j = _map(raw);
    return PlaybackSettings(
      defaultMode: PlayModeX.fromStorageName(
        j['defaultMode'] ?? defaults.defaultMode.storageName,
      ),
      seekStepSeconds: _choiceInt(
        j['seekStepSeconds'],
        seekSteps,
        defaults.seekStepSeconds,
      ),
      resumeEnabled: _bool(j['resumeEnabled'], defaults.resumeEnabled),
      skipInvalid: _bool(j['skipInvalid'], defaults.skipInvalid),
      rememberSpeed: _bool(j['rememberSpeed'], defaults.rememberSpeed),
      resumeToast: _bool(j['resumeToast'], defaults.resumeToast),
      sleepTimerDefaultMinutes: _int(
        j['sleepTimerDefaultMinutes'],
        defaults.sleepTimerDefaultMinutes,
        5,
        180,
      ),
    );
  }
}

class SortPref {
  const SortPref({this.by = SortField.name, this.asc = true});

  final SortField by;
  final bool asc;

  SortPref copyWith({SortField? by, bool? asc}) =>
      SortPref(by: by ?? this.by, asc: asc ?? this.asc);

  Map<String, dynamic> toJson() => {'by': by.name, 'asc': asc};

  factory SortPref.fromJson(Object? raw, SortPref defaults) {
    final j = _map(raw);
    return SortPref(
      by: _enumValue(SortField.values, j['by'], defaults.by),
      asc: _bool(j['asc'], defaults.asc),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SortPref && other.by == by && other.asc == asc;

  @override
  int get hashCode => Object.hash(by, asc);
}

class ListSettings {
  const ListSettings({
    this.showExtensions = false,
    this.recursiveFolderOpen = true,
    this.includeHidden = false,
    this.audioViewMode = ViewMode.list,
    this.videoViewMode = ViewMode.list,
    this.imageViewMode = ViewMode.grid,
    this.audioSort = const SortPref(),
    this.videoSort = const SortPref(),
    this.imageSort = const SortPref(),
    this.rememberSort = true,
    this.showFolderCounts = true,
    this.imageViewerSwipe = true,
    this.slideshowIntervalSeconds = 3,
    this.slideshowTransition = SlideshowTransition.fade,
  });

  final bool showExtensions;
  final bool recursiveFolderOpen;
  final bool includeHidden;
  final ViewMode audioViewMode, videoViewMode, imageViewMode;
  final SortPref audioSort, videoSort, imageSort;
  final bool rememberSort;
  final bool showFolderCounts;
  final bool imageViewerSwipe;

  /// 幻灯片切换间隔（1–10 秒）与切换动画效果。
  final int slideshowIntervalSeconds;
  final SlideshowTransition slideshowTransition;

  ListSettings copyWith({
    bool? showExtensions,
    bool? recursiveFolderOpen,
    bool? includeHidden,
    ViewMode? audioViewMode,
    ViewMode? videoViewMode,
    ViewMode? imageViewMode,
    SortPref? audioSort,
    SortPref? videoSort,
    SortPref? imageSort,
    bool? rememberSort,
    bool? showFolderCounts,
    bool? imageViewerSwipe,
    int? slideshowIntervalSeconds,
    SlideshowTransition? slideshowTransition,
  }) {
    return ListSettings(
      showExtensions: showExtensions ?? this.showExtensions,
      recursiveFolderOpen: recursiveFolderOpen ?? this.recursiveFolderOpen,
      includeHidden: includeHidden ?? this.includeHidden,
      audioViewMode: audioViewMode ?? this.audioViewMode,
      videoViewMode: videoViewMode ?? this.videoViewMode,
      imageViewMode: imageViewMode ?? this.imageViewMode,
      audioSort: audioSort ?? this.audioSort,
      videoSort: videoSort ?? this.videoSort,
      imageSort: imageSort ?? this.imageSort,
      rememberSort: rememberSort ?? this.rememberSort,
      showFolderCounts: showFolderCounts ?? this.showFolderCounts,
      imageViewerSwipe: imageViewerSwipe ?? this.imageViewerSwipe,
      slideshowIntervalSeconds:
          (slideshowIntervalSeconds ?? this.slideshowIntervalSeconds).clamp(
            1,
            10,
          ),
      slideshowTransition: slideshowTransition ?? this.slideshowTransition,
    );
  }

  Map<String, dynamic> toJson() => {
    'showExtensions': showExtensions,
    'recursiveFolderOpen': recursiveFolderOpen,
    'includeHidden': includeHidden,
    'defaultViewMode': {
      'audio': audioViewMode.name,
      'video': videoViewMode.name,
      'image': imageViewMode.name,
    },
    'sort': {
      'audio': audioSort.toJson(),
      'video': videoSort.toJson(),
      'image': imageSort.toJson(),
    },
    'rememberSort': rememberSort,
    'showFolderCounts': showFolderCounts,
    'imageViewerSwipe': imageViewerSwipe,
    'slideshowIntervalSeconds': slideshowIntervalSeconds,
    'slideshowTransition': slideshowTransition.name,
  };

  factory ListSettings.fromJson(Object? raw, ListSettings defaults) {
    final j = _map(raw);
    final vm = _map(j['defaultViewMode']);
    final sort = _map(j['sort']);
    return ListSettings(
      showExtensions: _bool(j['showExtensions'], defaults.showExtensions),
      recursiveFolderOpen: _bool(
        j['recursiveFolderOpen'],
        defaults.recursiveFolderOpen,
      ),
      includeHidden: _bool(j['includeHidden'], defaults.includeHidden),
      audioViewMode: _enumValue(
        ViewMode.values,
        vm['audio'],
        defaults.audioViewMode,
      ),
      videoViewMode: _enumValue(
        ViewMode.values,
        vm['video'],
        defaults.videoViewMode,
      ),
      imageViewMode: _enumValue(
        ViewMode.values,
        vm['image'],
        defaults.imageViewMode,
      ),
      audioSort: SortPref.fromJson(sort['audio'], defaults.audioSort),
      videoSort: SortPref.fromJson(sort['video'], defaults.videoSort),
      imageSort: SortPref.fromJson(sort['image'], defaults.imageSort),
      rememberSort: _bool(j['rememberSort'], defaults.rememberSort),
      showFolderCounts: _bool(j['showFolderCounts'], defaults.showFolderCounts),
      imageViewerSwipe: _bool(j['imageViewerSwipe'], defaults.imageViewerSwipe),
      slideshowIntervalSeconds: _int(
        j['slideshowIntervalSeconds'],
        defaults.slideshowIntervalSeconds,
        1,
        10,
      ),
      slideshowTransition: _enumValue(
        SlideshowTransition.values,
        j['slideshowTransition'],
        defaults.slideshowTransition,
      ),
    );
  }
}

class VideoSettings {
  const VideoSettings({
    this.hwAccel = true,
    this.autoLandscape = true,
    this.overlayAutoHideSeconds = 3,
    this.mouseWheelVolume = true,
    this.defaultAspect = DefaultAspect.fit,
    this.screenshotFormat = ScreenshotFormat.png,
    this.screenshotDir,
    this.autoLoadSiblingSubtitles = true,
  });

  final bool hwAccel;
  final bool autoLandscape;
  final int overlayAutoHideSeconds;
  final bool mouseWheelVolume;
  final DefaultAspect defaultAspect;
  final ScreenshotFormat screenshotFormat;
  final String? screenshotDir;
  final bool autoLoadSiblingSubtitles;

  VideoSettings copyWith({
    bool? hwAccel,
    bool? autoLandscape,
    int? overlayAutoHideSeconds,
    bool? mouseWheelVolume,
    DefaultAspect? defaultAspect,
    ScreenshotFormat? screenshotFormat,
    Object? screenshotDir = _s,
    bool? autoLoadSiblingSubtitles,
  }) {
    return VideoSettings(
      hwAccel: hwAccel ?? this.hwAccel,
      autoLandscape: autoLandscape ?? this.autoLandscape,
      overlayAutoHideSeconds:
          (overlayAutoHideSeconds ?? this.overlayAutoHideSeconds).clamp(2, 10),
      mouseWheelVolume: mouseWheelVolume ?? this.mouseWheelVolume,
      defaultAspect: defaultAspect ?? this.defaultAspect,
      screenshotFormat: screenshotFormat ?? this.screenshotFormat,
      screenshotDir: identical(screenshotDir, _s)
          ? this.screenshotDir
          : _nullableString(screenshotDir),
      autoLoadSiblingSubtitles:
          autoLoadSiblingSubtitles ?? this.autoLoadSiblingSubtitles,
    );
  }

  Map<String, dynamic> toJson() => {
    'hwAccel': hwAccel,
    'autoLandscape': autoLandscape,
    'overlayAutoHideSeconds': overlayAutoHideSeconds,
    'mouseWheelVolume': mouseWheelVolume,
    'defaultAspect': defaultAspect.name,
    'screenshotFormat': screenshotFormat.name,
    'screenshotDir': screenshotDir,
    'autoLoadSiblingSubtitles': autoLoadSiblingSubtitles,
  };

  factory VideoSettings.fromJson(Object? raw, VideoSettings defaults) {
    final j = _map(raw);
    return VideoSettings(
      hwAccel: _bool(j['hwAccel'], defaults.hwAccel),
      autoLandscape: _bool(j['autoLandscape'], defaults.autoLandscape),
      overlayAutoHideSeconds: _int(
        j['overlayAutoHideSeconds'],
        defaults.overlayAutoHideSeconds,
        2,
        10,
      ),
      mouseWheelVolume: _bool(j['mouseWheelVolume'], defaults.mouseWheelVolume),
      defaultAspect: _enumValue(
        DefaultAspect.values,
        j['defaultAspect'],
        defaults.defaultAspect,
      ),
      screenshotFormat: _enumValue(
        ScreenshotFormat.values,
        j['screenshotFormat'],
        defaults.screenshotFormat,
      ),
      screenshotDir: _nullableString(j['screenshotDir']),
      autoLoadSiblingSubtitles: _bool(
        j['autoLoadSiblingSubtitles'],
        defaults.autoLoadSiblingSubtitles,
      ),
    );
  }
}

class SubtitleSettings {
  const SubtitleSettings({
    this.size = SubtitleSize.medium,
    this.color = SubtitleColor.white,
    this.outline = true,
    this.background = true,
    this.delayStep = 0.1,
    this.lyricsEnabled = true,
    this.lyricsAutoScroll = true,
  });

  final SubtitleSize size;
  final SubtitleColor color;
  final bool outline;
  final bool background;
  final double delayStep;
  final bool lyricsEnabled;
  final bool lyricsAutoScroll;

  SubtitleSettings copyWith({
    SubtitleSize? size,
    SubtitleColor? color,
    bool? outline,
    bool? background,
    double? delayStep,
    bool? lyricsEnabled,
    bool? lyricsAutoScroll,
  }) {
    return SubtitleSettings(
      size: size ?? this.size,
      color: color ?? this.color,
      outline: outline ?? this.outline,
      background: background ?? this.background,
      delayStep: delayStep ?? this.delayStep,
      lyricsEnabled: lyricsEnabled ?? this.lyricsEnabled,
      lyricsAutoScroll: lyricsAutoScroll ?? this.lyricsAutoScroll,
    );
  }

  Map<String, dynamic> toJson() => {
    'size': size.name,
    'color': color.name,
    'outline': outline,
    'background': background,
    'delayStep': delayStep,
    'lyricsEnabled': lyricsEnabled,
    'lyricsAutoScroll': lyricsAutoScroll,
  };

  factory SubtitleSettings.fromJson(Object? raw, SubtitleSettings defaults) {
    final j = _map(raw);
    return SubtitleSettings(
      size: _enumValue(SubtitleSize.values, j['size'], defaults.size),
      color: _enumValue(SubtitleColor.values, j['color'], defaults.color),
      outline: _bool(j['outline'], defaults.outline),
      background: _bool(j['background'], defaults.background),
      delayStep: _choiceDouble(j['delayStep'], const [
        0.1,
        0.5,
      ], defaults.delayStep),
      lyricsEnabled: _bool(j['lyricsEnabled'], defaults.lyricsEnabled),
      lyricsAutoScroll: _bool(j['lyricsAutoScroll'], defaults.lyricsAutoScroll),
    );
  }
}

class AudioSettings {
  const AudioSettings({
    this.volume = 80,
    this.gainPercent = kDefaultGainPercent,
    this.muted = false,
    this.pauseOnHeadphoneUnplug = true,
    this.resumeOnInterruption = true,
    this.audioFocusDuck = true,
    this.equalizerPreset = EqualizerPreset.off,
    this.reverbPreset = ReverbPreset.off,
  });

  final double volume;

  /// 全局增益百分比（10%–500%），默认 100%。
  final int gainPercent;
  final bool muted;
  final bool pauseOnHeadphoneUnplug;
  final bool resumeOnInterruption;
  final bool audioFocusDuck;
  final EqualizerPreset equalizerPreset;
  final ReverbPreset reverbPreset;

  AudioSettings copyWith({
    double? volume,
    int? gainPercent,
    bool? muted,
    bool? pauseOnHeadphoneUnplug,
    bool? resumeOnInterruption,
    bool? audioFocusDuck,
    EqualizerPreset? equalizerPreset,
    ReverbPreset? reverbPreset,
  }) {
    return AudioSettings(
      volume: (volume ?? this.volume).clamp(0.0, 100.0).toDouble(),
      gainPercent: clampGainPercent(gainPercent ?? this.gainPercent),
      muted: muted ?? this.muted,
      pauseOnHeadphoneUnplug:
          pauseOnHeadphoneUnplug ?? this.pauseOnHeadphoneUnplug,
      resumeOnInterruption: resumeOnInterruption ?? this.resumeOnInterruption,
      audioFocusDuck: audioFocusDuck ?? this.audioFocusDuck,
      equalizerPreset: equalizerPreset ?? this.equalizerPreset,
      reverbPreset: reverbPreset ?? this.reverbPreset,
    );
  }

  Map<String, dynamic> toJson() => {
    'volume': volume,
    'gainPercent': gainPercent,
    'muted': muted,
    'pauseOnHeadphoneUnplug': pauseOnHeadphoneUnplug,
    'resumeOnInterruption': resumeOnInterruption,
    'audioFocusDuck': audioFocusDuck,
    'equalizerPreset': equalizerPreset.name,
    'reverbPreset': reverbPreset.name,
  };

  factory AudioSettings.fromJson(Object? raw, AudioSettings defaults) {
    final j = _map(raw);
    return AudioSettings(
      volume: _double(j['volume'], defaults.volume, 0, 100),
      gainPercent: clampGainPercent(
        _int(
          j['gainPercent'],
          defaults.gainPercent,
          kMinGainPercent,
          kMaxGainPercent,
        ),
      ),
      muted: _bool(j['muted'], defaults.muted),
      pauseOnHeadphoneUnplug: _bool(
        j['pauseOnHeadphoneUnplug'],
        defaults.pauseOnHeadphoneUnplug,
      ),
      resumeOnInterruption: _bool(
        j['resumeOnInterruption'],
        defaults.resumeOnInterruption,
      ),
      audioFocusDuck: _bool(j['audioFocusDuck'], defaults.audioFocusDuck),
      equalizerPreset: _enumValue(
        EqualizerPreset.values,
        j['equalizerPreset'],
        defaults.equalizerPreset,
      ),
      reverbPreset: _enumValue(
        ReverbPreset.values,
        j['reverbPreset'],
        defaults.reverbPreset,
      ),
    );
  }
}

class HotkeySettings {
  const HotkeySettings({
    this.bindings = const <String, String?>{},
    this.globalEnabled = false,
    this.globalBindings = const <String, String?>{},
  });

  /// 动作名 → 键字符串；无条目表示用默认，null 表示清空。
  final Map<String, String?> bindings;
  final bool globalEnabled;
  final Map<String, String?> globalBindings;

  HotkeySettings copyWith({
    Map<String, String?>? bindings,
    bool? globalEnabled,
    Map<String, String?>? globalBindings,
  }) {
    return HotkeySettings(
      bindings: Map<String, String?>.unmodifiable(bindings ?? this.bindings),
      globalEnabled: globalEnabled ?? this.globalEnabled,
      globalBindings: Map<String, String?>.unmodifiable(
        globalBindings ?? this.globalBindings,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'bindings': bindings,
    'globalEnabled': globalEnabled,
    'globalBindings': globalBindings,
  };

  factory HotkeySettings.fromJson(Object? raw, HotkeySettings defaults) {
    final j = _map(raw);
    return HotkeySettings(
      bindings: j.containsKey('bindings')
          ? _stringMap(j['bindings'])
          : defaults.bindings,
      globalEnabled: _bool(j['globalEnabled'], defaults.globalEnabled),
      globalBindings: j.containsKey('globalBindings')
          ? _stringMap(j['globalBindings'])
          : defaults.globalBindings,
    );
  }
}

class AppSettings {
  const AppSettings({
    required this.general,
    required this.playback,
    required this.list,
    required this.video,
    required this.subtitle,
    required this.audio,
    required this.hotkeys,
  });

  final GeneralSettings general;
  final PlaybackSettings playback;
  final ListSettings list;
  final VideoSettings video;
  final SubtitleSettings subtitle;
  final AudioSettings audio;
  final HotkeySettings hotkeys;

  /// 平台默认：Windows 主题为深色，其余跟随系统。
  factory AppSettings.defaults({bool isWindows = true}) {
    return AppSettings(
      general: GeneralSettings(
        themeMode: isWindows ? ThemeModeSetting.dark : ThemeModeSetting.system,
      ),
      playback: const PlaybackSettings(),
      list: const ListSettings(),
      video: const VideoSettings(),
      subtitle: const SubtitleSettings(),
      audio: const AudioSettings(),
      hotkeys: const HotkeySettings(),
    );
  }

  AppSettings copyWith({
    GeneralSettings? general,
    PlaybackSettings? playback,
    ListSettings? list,
    VideoSettings? video,
    SubtitleSettings? subtitle,
    AudioSettings? audio,
    HotkeySettings? hotkeys,
  }) {
    return AppSettings(
      general: general ?? this.general,
      playback: playback ?? this.playback,
      list: list ?? this.list,
      video: video ?? this.video,
      subtitle: subtitle ?? this.subtitle,
      audio: audio ?? this.audio,
      hotkeys: hotkeys ?? this.hotkeys,
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': kSettingsSchemaVersion,
    'general': general.toJson(),
    'playback': playback.toJson(),
    'list': list.toJson(),
    'video': video.toJson(),
    'subtitle': subtitle.toJson(),
    'audio': audio.toJson(),
    'hotkeys': hotkeys.toJson(),
  };

  /// 健壮解析：任何字段缺失/类型错误都回落到默认值；数值越界会被 clamp/回落。
  factory AppSettings.fromJson(
    Map<String, dynamic> json, {
    bool isWindows = true,
  }) {
    final defaults = AppSettings.defaults(isWindows: isWindows);
    return AppSettings(
      general: GeneralSettings.fromJson(json['general'], defaults.general),
      playback: PlaybackSettings.fromJson(json['playback'], defaults.playback),
      list: ListSettings.fromJson(json['list'], defaults.list),
      video: VideoSettings.fromJson(json['video'], defaults.video),
      subtitle: SubtitleSettings.fromJson(json['subtitle'], defaults.subtitle),
      audio: AudioSettings.fromJson(json['audio'], defaults.audio),
      hotkeys: HotkeySettings.fromJson(json['hotkeys'], defaults.hotkeys),
    );
  }

  /// 恢复某个分区的默认值（其他分区保持不变）。
  AppSettings resetSection(String section, {bool isWindows = true}) {
    final d = AppSettings.defaults(isWindows: isWindows);
    return switch (section) {
      'general' => copyWith(general: d.general),
      'playback' => copyWith(playback: d.playback),
      'list' => copyWith(list: d.list),
      'video' => copyWith(video: d.video),
      'subtitle' => copyWith(subtitle: d.subtitle),
      'audio' => copyWith(audio: d.audio),
      'hotkeys' => copyWith(hotkeys: d.hotkeys),
      _ => this,
    };
  }
}

/// 设置迁移：把旧版本 JSON 迁移到当前版本。
/// 当前只有 v1；保留结构以便以后逐版本链式迁移。
Map<String, dynamic> migrateSettingsJson(Map<String, dynamic> json) {
  var version = json['schemaVersion'];
  var current = Map<String, dynamic>.from(json);
  if (version is! int) version = 0; // 没有版本号的早期文件按 0 处理
  if (version < 1) {
    current['schemaVersion'] = 1;
    version = 1;
  }
  // 未来：while (version < kSettingsSchemaVersion) { current = _migrateX(current); version++; }
  return current;
}
