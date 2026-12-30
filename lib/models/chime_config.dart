import 'package:flutter/foundation.dart';

enum SoundMode {
  chimeOnly('chimeOnly', 'チャイム'),
  speechOnly('speechOnly', '音声'),
  chimeAndSpeech('chimeAndSpeech', '両方');

  const SoundMode(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static SoundMode fromWire(Object? value) {
    for (final mode in SoundMode.values) {
      if (mode.wireValue == value) return mode;
    }
    return SoundMode.chimeAndSpeech;
  }
}

enum ChimePreset {
  timeSignal('timeSignal', '時報ビープ'),
  softBell('softBell', 'ソフトベル'),
  twoTone('twoTone', 'ツートーン');

  const ChimePreset(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ChimePreset fromWire(Object? value) {
    for (final preset in ChimePreset.values) {
      if (preset.wireValue == value) return preset;
    }
    return ChimePreset.timeSignal;
  }
}

@immutable
class ChimeConfig {
  const ChimeConfig({
    this.intervalMinutes = 15,
    this.soundMode = SoundMode.chimeAndSpeech,
    this.chimePreset = ChimePreset.timeSignal,
    this.volume = 0.85,
    this.duckAudio = true,
    this.quietHoursEnabled = false,
    this.quietStartMinute = 23 * 60,
    this.quietEndMinute = 7 * 60,
  });

  final int intervalMinutes;
  final SoundMode soundMode;
  final ChimePreset chimePreset;
  final double volume;
  final bool duckAudio;
  final bool quietHoursEnabled;
  final int quietStartMinute;
  final int quietEndMinute;

  ChimeConfig normalized() {
    return ChimeConfig(
      intervalMinutes: intervalMinutes.clamp(1, 180),
      soundMode: soundMode,
      chimePreset: chimePreset,
      volume: volume.clamp(0.1, 1.0),
      duckAudio: duckAudio,
      quietHoursEnabled: quietHoursEnabled,
      quietStartMinute: quietStartMinute.clamp(0, 1439),
      quietEndMinute: quietEndMinute.clamp(0, 1439),
    );
  }

  ChimeConfig copyWith({
    int? intervalMinutes,
    SoundMode? soundMode,
    ChimePreset? chimePreset,
    double? volume,
    bool? duckAudio,
    bool? quietHoursEnabled,
    int? quietStartMinute,
    int? quietEndMinute,
  }) {
    return ChimeConfig(
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      soundMode: soundMode ?? this.soundMode,
      chimePreset: chimePreset ?? this.chimePreset,
      volume: volume ?? this.volume,
      duckAudio: duckAudio ?? this.duckAudio,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartMinute: quietStartMinute ?? this.quietStartMinute,
      quietEndMinute: quietEndMinute ?? this.quietEndMinute,
    ).normalized();
  }

  Map<String, Object> toMap() {
    final safe = normalized();
    return {
      'intervalMinutes': safe.intervalMinutes,
      'soundMode': safe.soundMode.wireValue,
      'chimePreset': safe.chimePreset.wireValue,
      'volume': safe.volume,
      'duckAudio': safe.duckAudio,
      'quietHoursEnabled': safe.quietHoursEnabled,
      'quietStartMinute': safe.quietStartMinute,
      'quietEndMinute': safe.quietEndMinute,
    };
  }

  factory ChimeConfig.fromMap(
    Map<Object?, Object?>? map, {
    ChimeConfig fallback = const ChimeConfig(),
  }) {
    if (map == null) return fallback.normalized();
    final interval = (map['intervalMinutes'] as num?)?.toInt() ?? fallback.intervalMinutes;
    final soundMode = SoundMode.fromWire(map['soundMode'] ?? fallback.soundMode.wireValue);
    final chimePreset = ChimePreset.fromWire(map['chimePreset'] ?? fallback.chimePreset.wireValue);
    final volume = (map['volume'] as num?)?.toDouble() ?? fallback.volume;
    final duckAudio = map['duckAudio'] as bool? ?? fallback.duckAudio;
    final quietHoursEnabled = map['quietHoursEnabled'] as bool? ?? fallback.quietHoursEnabled;
    final quietStart = (map['quietStartMinute'] as num?)?.toInt() ?? fallback.quietStartMinute;
    final quietEnd = (map['quietEndMinute'] as num?)?.toInt() ?? fallback.quietEndMinute;

    return ChimeConfig(
      intervalMinutes: interval,
      soundMode: soundMode,
      chimePreset: chimePreset,
      volume: volume,
      duckAudio: duckAudio,
      quietHoursEnabled: quietHoursEnabled,
      quietStartMinute: quietStart,
      quietEndMinute: quietEnd,
    ).normalized();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChimeConfig &&
        other.intervalMinutes == intervalMinutes &&
        other.soundMode == soundMode &&
        other.chimePreset == chimePreset &&
        (other.volume - volume).abs() < 0.0001 &&
        other.duckAudio == duckAudio &&
        other.quietHoursEnabled == quietHoursEnabled &&
        other.quietStartMinute == quietStartMinute &&
        other.quietEndMinute == quietEndMinute;
  }

  @override
  int get hashCode => Object.hash(
        intervalMinutes,
        soundMode,
        chimePreset,
        (volume * 1000).round(),
        duckAudio,
        quietHoursEnabled,
        quietStartMinute,
        quietEndMinute,
      );
}

@immutable
class ChimePermissions {
  const ChimePermissions({
    this.notificationsGranted = true,
    this.exactAlarmGranted = true,
  });

  final bool notificationsGranted;
  final bool exactAlarmGranted;

  ChimePermissions copyWith({
    bool? notificationsGranted,
    bool? exactAlarmGranted,
  }) {
    return ChimePermissions(
      notificationsGranted: notificationsGranted ?? this.notificationsGranted,
      exactAlarmGranted: exactAlarmGranted ?? this.exactAlarmGranted,
    );
  }

  factory ChimePermissions.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const ChimePermissions();
    return ChimePermissions(
      notificationsGranted: map['notificationsGranted'] as bool? ?? true,
      exactAlarmGranted: map['exactAlarmGranted'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChimePermissions &&
        other.notificationsGranted == notificationsGranted &&
        other.exactAlarmGranted == exactAlarmGranted;
  }

  @override
  int get hashCode => Object.hash(notificationsGranted, exactAlarmGranted);
}

@immutable
class ChimeEngineState {
  const ChimeEngineState({
    this.isRunning = false,
    this.nextFireEpochMs,
    this.lastFiredEpochMs,
    this.settings = const ChimeConfig(),
    this.permissions = const ChimePermissions(),
  });

  final bool isRunning;
  final int? nextFireEpochMs;
  final int? lastFiredEpochMs;
  final ChimeConfig settings;
  final ChimePermissions permissions;

  ChimeEngineState copyWith({
    bool? isRunning,
    int? nextFireEpochMs,
    bool clearNextFire = false,
    int? lastFiredEpochMs,
    ChimeConfig? settings,
    ChimePermissions? permissions,
  }) {
    return ChimeEngineState(
      isRunning: isRunning ?? this.isRunning,
      nextFireEpochMs: clearNextFire ? null : (nextFireEpochMs ?? this.nextFireEpochMs),
      lastFiredEpochMs: lastFiredEpochMs ?? this.lastFiredEpochMs,
      settings: settings ?? this.settings,
      permissions: permissions ?? this.permissions,
    );
  }

  factory ChimeEngineState.fromMap(
    Map<Object?, Object?>? map, {
    ChimeEngineState fallback = const ChimeEngineState(),
  }) {
    if (map == null) return fallback;
    final isRunning = map['isRunning'] as bool? ?? fallback.isRunning;
    final nextFire = (map['nextFireEpochMs'] as num?)?.toInt();
    final lastFired = (map['lastFiredEpochMs'] as num?)?.toInt();
    final settingsMap = map['settings'] as Map<Object?, Object?>?;
    final permissionsMap = map['permissions'] as Map<Object?, Object?>?;

    return ChimeEngineState(
      isRunning: isRunning,
      nextFireEpochMs: isRunning ? nextFire : null,
      lastFiredEpochMs: lastFired,
      settings: ChimeConfig.fromMap(settingsMap, fallback: fallback.settings),
      permissions: ChimePermissions.fromMap(permissionsMap),
    );
  }
}
