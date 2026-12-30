import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/chime_config.dart';
import '../services/chime_schedule_calculator.dart';
import '../state/chime_controller.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
  });

  final ChimeController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const List<int> _presetIntervals = [1, 5, 10, 15, 30, 60];

  Timer? _clockTimer;
  late DateTime _now;

  ChimeController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _now = controller.now;
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = controller.now;
      });
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleToggle() async {
    unawaited(HapticFeedback.mediumImpact());
    await controller.toggleEnabled();
    if (mounted) {
      setState(() {
        _now = controller.now;
      });
    }
  }

  Future<void> _handleTestChime() async {
    unawaited(HapticFeedback.lightImpact());
    final played = await controller.playTestChime();
    if (!mounted) return;
    if (!played) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('この環境ではテスト再生できません（Android/iOS実機でお試しください）'),
        ),
      );
    }
  }

  Future<void> _showCustomIntervalSheet() async {
    var draft = controller.config.intervalMinutes;
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final theme = Theme.of(context);
            final preview = ChimeScheduleCalculator.upcomingFireTimes(_now, draft, count: 3)
                .map(ChimeScheduleCalculator.formatClockTime)
                .join(' → ');
            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 8,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'カスタム間隔',
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '1〜180分の範囲で設定できます（時計の区切りに自動で合わせます）',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        key: const Key('custom_interval_minus'),
                        onPressed: draft > 1 ? () => setModalState(() => draft -= 1) : null,
                        icon: const Icon(Icons.remove),
                      ),
                      const SizedBox(width: 20),
                      Text(
                        '$draft分',
                        key: const Key('custom_interval_value'),
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 20),
                      IconButton.filledTonal(
                        key: const Key('custom_interval_plus'),
                        onPressed: draft < 180 ? () => setModalState(() => draft += 1) : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    key: const Key('custom_interval_slider'),
                    min: 1,
                    max: 180,
                    divisions: 179,
                    value: draft.toDouble(),
                    label: '$draft分',
                    onChanged: (value) {
                      setModalState(() => draft = value.round());
                    },
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '予定: $preview',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('custom_interval_apply'),
                    onPressed: () => Navigator.of(context).pop(draft),
                    child: const Text('この間隔で設定'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (selected != null) {
      await controller.setIntervalMinutes(selected);
    }
  }

  Future<void> _pickQuietTime({required bool isStart}) async {
    final currentMinute =
        isStart ? controller.config.quietStartMinute : controller.config.quietEndMinute;
    final initialTime = TimeOfDay(
      hour: currentMinute ~/ 60,
      minute: currentMinute % 60,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: isStart ? 'おやすみ開始時刻' : 'おやすみ終了時刻',
    );
    if (picked == null) return;
    final minuteOfDay = picked.hour * 60 + picked.minute;
    if (isStart) {
      await controller.setQuietHours(startMinute: minuteOfDay);
    } else {
      await controller.setQuietHours(endMinute: minuteOfDay);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final config = controller.config;
        final isRunning = controller.isRunning;
        final showPermissions = controller.isAndroidPlatform &&
            (!controller.permissions.notificationsGranted ||
                !controller.permissions.exactAlarmGranted);

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'CheckTimer',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: _StatusBadge(isRunning: isRunning),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                _HeroCard(
                  now: _now,
                  isRunning: isRunning,
                  isBusy: controller.isBusy,
                  config: config,
                  nextFire: controller.nextFireDateTime,
                  onToggle: _handleToggle,
                ),
                if (showPermissions) ...[
                  const SizedBox(height: 12),
                  _PermissionBanner(
                    permissions: controller.permissions,
                    onRequestNotifications: controller.requestNotificationPermission,
                    onOpenExactAlarmSettings: controller.openExactAlarmSettings,
                  ),
                ],
                const SizedBox(height: 14),
                _IntervalCard(
                  now: _now,
                  intervalMinutes: config.intervalMinutes,
                  presetIntervals: _presetIntervals,
                  onSelectInterval: controller.setIntervalMinutes,
                  onOpenCustom: _showCustomIntervalSheet,
                ),
                const SizedBox(height: 14),
                _SoundAndDuckingCard(
                  config: config,
                  isTesting: controller.isTesting,
                  onSoundModeChanged: controller.setSoundMode,
                  onPresetChanged: controller.setChimePreset,
                  onVolumeChanged: controller.previewVolume,
                  onVolumeChangeEnd: controller.commitVolume,
                  onDuckAudioChanged: controller.setDuckAudio,
                  onPlayTest: _handleTestChime,
                ),
                const SizedBox(height: 14),
                _QuietHoursCard(
                  config: config,
                  onEnabledChanged: (enabled) => controller.setQuietHours(enabled: enabled),
                  onPickStart: () => _pickQuietTime(isStart: true),
                  onPickEnd: () => _pickQuietTime(isStart: false),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '動作について',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '・Androidではバックグラウンド稼働中、常駐通知の「停止」ボタンからいつでもオフにできます。\n'
                        '・iOSではバックグラウンド音声セッションを使用して待機し、再生中の音楽音量を自動で下げて時報を鳴らします。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.isRunning});

  final bool isRunning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isRunning ? scheme.primaryContainer : scheme.surfaceContainer;
    final fg = isRunning ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    final dotColor = isRunning ? scheme.primary : scheme.outline;

    return Container(
      key: const Key('status_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            isRunning ? '稼働中' : '停止中',
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.now,
    required this.isRunning,
    required this.isBusy,
    required this.config,
    required this.nextFire,
    required this.onToggle,
  });

  final DateTime now;
  final bool isRunning;
  final bool isBusy;
  final ChimeConfig config;
  final DateTime? nextFire;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final resolvedNext = nextFire ?? ChimeScheduleCalculator.nextFireTime(now, config.intervalMinutes);
    final countdown = ChimeScheduleCalculator.formatCountdown(resolvedNext.difference(now));
    final nextInQuietHours = ChimeScheduleCalculator.isInQuietHours(
      resolvedNext,
      enabled: config.quietHoursEnabled,
      startMinute: config.quietStartMinute,
      endMinute: config.quietEndMinute,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          children: [
            Text(
              ChimeScheduleCalculator.formatClockTime(now, includeSeconds: true),
              style: theme.textTheme.displayMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -1.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 20),
            GestureDetector(
              key: const Key('power_toggle_button'),
              onTap: isBusy ? null : onToggle,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: 132,
                height: 132,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isRunning ? scheme.primary : scheme.surfaceContainer,
                  boxShadow: isRunning
                      ? [
                          BoxShadow(
                            color: scheme.primary.withValues(alpha: 0.32),
                            blurRadius: 24,
                            spreadRadius: 2,
                            offset: const Offset(0, 8),
                          ),
                        ]
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.power_settings_new_rounded,
                      size: 46,
                      color: isRunning ? scheme.onPrimary : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isRunning ? 'ON' : 'OFF',
                      style: TextStyle(
                        color: isRunning ? scheme.onPrimary : scheme.onSurfaceVariant,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (isRunning) ...[
              Text(
                '次の時報 ${ChimeScheduleCalculator.formatClockTime(resolvedNext)}（$countdown）',
                key: const Key('next_fire_label'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (nextInQuietHours) ...[
                const SizedBox(height: 6),
                Text(
                  '※ 次の時報はおやすみ時間中のため鳴りません',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ] else ...[
              Text(
                'タップして時報をオン',
                key: const Key('next_fire_label'),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              '毎時 ${config.intervalMinutes}分おき（時計基準）',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({
    required this.permissions,
    required this.onRequestNotifications,
    required this.onOpenExactAlarmSettings,
  });

  final ChimePermissions permissions;
  final VoidCallback onRequestNotifications;
  final VoidCallback onOpenExactAlarmSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('permission_banner'),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.notifications_active_outlined, color: scheme.onSecondaryContainer),
                const SizedBox(width: 8),
                Text(
                  '安定動作のため権限を許可してください',
                  style: TextStyle(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!permissions.notificationsGranted)
                  FilledButton.tonalIcon(
                    key: const Key('grant_notification_button'),
                    onPressed: onRequestNotifications,
                    icon: const Icon(Icons.notifications_outlined, size: 18),
                    label: const Text('通知を許可'),
                  ),
                if (!permissions.exactAlarmGranted)
                  FilledButton.tonalIcon(
                    key: const Key('grant_exact_alarm_button'),
                    onPressed: onOpenExactAlarmSettings,
                    icon: const Icon(Icons.alarm_outlined, size: 18),
                    label: const Text('正確なアラームを許可'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _IntervalCard extends StatelessWidget {
  const _IntervalCard({
    required this.now,
    required this.intervalMinutes,
    required this.presetIntervals,
    required this.onSelectInterval,
    required this.onOpenCustom,
  });

  final DateTime now;
  final int intervalMinutes;
  final List<int> presetIntervals;
  final ValueChanged<int> onSelectInterval;
  final VoidCallback onOpenCustom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCustom = !presetIntervals.contains(intervalMinutes);
    final preview = ChimeScheduleCalculator.upcomingFireTimes(now, intervalMinutes, count: 3)
        .map(ChimeScheduleCalculator.formatClockTime)
        .join(' → ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.schedule_rounded, size: 20),
                const SizedBox(width: 8),
                Text(
                  '間隔設定',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  '$intervalMinutes分おき',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final minutes in presetIntervals)
                  ChoiceChip(
                    key: Key('interval_chip_$minutes'),
                    label: Text('$minutes分'),
                    selected: intervalMinutes == minutes,
                    onSelected: (_) => onSelectInterval(minutes),
                  ),
                ChoiceChip(
                  key: const Key('interval_chip_custom'),
                  label: Text(isCustom ? 'カスタム ($intervalMinutes分)' : 'カスタム'),
                  selected: isCustom,
                  onSelected: (_) => onOpenCustom(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '予定: $preview',
              key: const Key('interval_preview'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SoundAndDuckingCard extends StatelessWidget {
  const _SoundAndDuckingCard({
    required this.config,
    required this.isTesting,
    required this.onSoundModeChanged,
    required this.onPresetChanged,
    required this.onVolumeChanged,
    required this.onVolumeChangeEnd,
    required this.onDuckAudioChanged,
    required this.onPlayTest,
  });

  final ChimeConfig config;
  final bool isTesting;
  final ValueChanged<SoundMode> onSoundModeChanged;
  final ValueChanged<ChimePreset> onPresetChanged;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<double> onVolumeChangeEnd;
  final ValueChanged<bool> onDuckAudioChanged;
  final VoidCallback onPlayTest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showChimePresets = config.soundMode != SoundMode.speechOnly;
    final volumePercent = (config.volume * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.volume_up_rounded, size: 20),
                const SizedBox(width: 8),
                Text(
                  'サウンド・音量低下',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<SoundMode>(
                key: const Key('sound_mode_selector'),
                segments: [
                  for (final mode in SoundMode.values)
                    ButtonSegment<SoundMode>(
                      value: mode,
                      label: Text(mode.label),
                    ),
                ],
                selected: {config.soundMode},
                onSelectionChanged: (selection) => onSoundModeChanged(selection.first),
              ),
            ),
            if (showChimePresets) ...[
              const SizedBox(height: 14),
              Text(
                'チャイム音色',
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in ChimePreset.values)
                    ChoiceChip(
                      key: Key('preset_chip_${preset.wireValue}'),
                      label: Text(preset.label),
                      selected: config.chimePreset == preset,
                      onSelected: (_) => onPresetChanged(preset),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  '時報の音量',
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '$volumePercent%',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Slider(
              key: const Key('volume_slider'),
              min: 0.1,
              max: 1.0,
              divisions: 18,
              value: config.volume,
              label: '$volumePercent%',
              onChanged: onVolumeChanged,
              onChangeEnd: onVolumeChangeEnd,
            ),
            const Divider(height: 16),
            SwitchListTile(
              key: const Key('duck_audio_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                '音楽の音量を一時的に下げる',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('再生中の音楽・動画の音量を小さくして時報を鳴らします'),
              value: config.duckAudio,
              onChanged: onDuckAudioChanged,
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('test_chime_button'),
                onPressed: isTesting ? null : onPlayTest,
                icon: Icon(isTesting ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded),
                label: Text(isTesting ? '再生中...' : 'テスト再生（音量低下の確認）'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuietHoursCard extends StatelessWidget {
  const _QuietHoursCard({
    required this.config,
    required this.onEnabledChanged,
    required this.onPickStart,
    required this.onPickEnd,
  });

  final ChimeConfig config;
  final ValueChanged<bool> onEnabledChanged;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final startLabel = ChimeScheduleCalculator.formatMinutesOfDay(config.quietStartMinute);
    final endLabel = ChimeScheduleCalculator.formatMinutesOfDay(config.quietEndMinute);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const Key('quiet_hours_switch'),
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.bedtime_outlined),
              title: const Text(
                'おやすみ時間',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('指定した時間帯は時報を鳴らしません'),
              value: config.quietHoursEnabled,
              onChanged: onEnabledChanged,
            ),
            if (config.quietHoursEnabled) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('quiet_start_button'),
                      onPressed: onPickStart,
                      child: Column(
                        children: [
                          Text(
                            '開始',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            startLabel,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('〜'),
                  ),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('quiet_end_button'),
                      onPressed: onPickEnd,
                      child: Column(
                        children: [
                          Text(
                            '終了',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            endLabel,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
