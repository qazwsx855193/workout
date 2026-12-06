import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/protocol.dart';
import '../service/workout_controller.dart';
import '../workout/workout_plan.dart';
import 'palette.dart';

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key, required this.controller});

  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller.config;
    void update(WorkoutConfig next) => controller.updateConfig(next);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            '間歇跑',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _Card(
                          child: Column(
                            children: [
                              _SettingRow(
                                label: phaseLabel(Phase.prep),
                                color: Palette.prep,
                                value: c.prepSec,
                                isTime: true,
                                min: 0,
                                max: WorkoutConfig.maxPrepSec,
                                step: 5,
                                onChanged: (v) =>
                                    update(c.copyWith(prepSec: v)),
                              ),
                              const _RowDivider(),
                              _SettingRow(
                                label: phaseLabel(Phase.work),
                                color: Palette.work,
                                value: c.workSec,
                                isTime: true,
                                min: WorkoutConfig.minWorkSec,
                                max: WorkoutConfig.maxPhaseSec,
                                step: 5,
                                onChanged: (v) =>
                                    update(c.copyWith(workSec: v)),
                              ),
                              const _RowDivider(),
                              _SettingRow(
                                label: phaseLabel(Phase.rest),
                                color: Palette.rest,
                                value: c.restSec,
                                isTime: true,
                                min: 0,
                                max: WorkoutConfig.maxPhaseSec,
                                step: 5,
                                onChanged: (v) =>
                                    update(c.copyWith(restSec: v)),
                              ),
                              const _RowDivider(),
                              _SettingRow(
                                label: '組數',
                                value: c.sets,
                                isTime: false,
                                min: WorkoutConfig.minSets,
                                max: WorkoutConfig.maxSets,
                                step: 1,
                                onChanged: (v) => update(c.copyWith(sets: v)),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: _TotalSummary(config: c),
                        ),
                        _MetronomeCard(controller: controller),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 64,
                  child: FilledButton(
                    onPressed: controller.starting ? null : controller.start,
                    style: FilledButton.styleFrom(
                      backgroundColor: Palette.work,
                      foregroundColor: Palette.onPhase,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 4,
                      ),
                    ),
                    child: const Text('開始'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

class _MetronomeCard extends StatelessWidget {
  const _MetronomeCard({required this.controller});

  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller.config;
    final previewing = controller.previewing;
    void update(WorkoutConfig next) => controller.updateConfig(next);

    return _Card(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.music_note, size: 20, color: Palette.muted),
                  const SizedBox(width: 10),
                  const Text(
                    '節拍器',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Switch(
                    key: const Key('metronomeSwitch'),
                    value: c.metronomeOn,
                    activeTrackColor: Palette.work,
                    onChanged: (v) => update(c.copyWith(metronomeOn: v)),
                  ),
                ],
              ),
            ),
            if (c.metronomeOn) ...[
              const _RowDivider(),
              _SettingRow(
                label: 'BPM',
                value: c.bpm,
                isTime: false,
                min: WorkoutConfig.minBpm,
                max: WorkoutConfig.maxBpm,
                step: 1,
                onChanged: (v) => update(c.copyWith(bpm: v)),
              ),
              const _RowDivider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
                child: Row(
                  children: [
                    const Icon(Icons.volume_down, color: Palette.muted),
                    Expanded(
                      child: Slider(
                        key: const Key('metronomeVolume'),
                        value: c.metronomeVolume.toDouble(),
                        min: 0,
                        max: 100,
                        divisions: 20,
                        activeColor: Palette.text,
                        inactiveColor: Palette.surfaceHigh,
                        onChanged: (v) =>
                            update(c.copyWith(metronomeVolume: v.round())),
                      ),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      key: const Key('metronomePreview'),
                      onPressed: controller.togglePreview,
                      icon: Icon(previewing ? Icons.stop : Icons.play_arrow),
                      label: Text(previewing ? '停止' : '試聽'),
                      style: FilledButton.styleFrom(
                        backgroundColor: previewing
                            ? Palette.work
                            : Palette.surfaceHigh,
                        foregroundColor: previewing
                            ? Palette.onPhase
                            : Palette.text,
                        minimumSize: const Size(96, 48),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => const Divider(
    height: 1,
    thickness: 1,
    indent: 20,
    endIndent: 20,
    color: Palette.divider,
  );
}

class _TotalSummary extends StatelessWidget {
  const _TotalSummary({required this.config});

  final WorkoutConfig config;

  @override
  Widget build(BuildContext context) {
    final c = config;
    final parts = <String>[
      if (c.prepSec > 0) '預備 ${formatDuration(c.prepSec)}',
      '跑步 ${formatDuration(c.workSec)} × ${c.sets}',
      if (c.restSec > 0 && c.sets > 1)
        '休息 ${formatDuration(c.restSec)} × ${c.sets - 1}',
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          '總時間',
          style: TextStyle(
            fontSize: 16,
            color: Palette.muted,
            fontWeight: FontWeight.w600,
            letterSpacing: 2,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatDuration(c.totalSec),
            key: const Key('total'),
            style: const TextStyle(
              fontSize: 76,
              fontWeight: FontWeight.w800,
              height: 1.1,
              fontFeatures: tabular,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          parts.join('  +  '),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            color: Palette.muted,
            fontFeatures: tabular,
          ),
        ),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    this.color,
    required this.value,
    required this.isTime,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final Color? color;
  final int value;
  final bool isTime;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  void _bump(int direction) =>
      onChanged((value + direction * step).clamp(min, max));

  Future<void> _pick(BuildContext context) async {
    final sheet = isTime
        ? _showTimePicker(context, label, value, min, max)
        : _showNumberPicker(context, label, value, min, max);
    final picked = await sheet;
    if (picked != null) onChanged(picked.clamp(min, max));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color ?? Palette.muted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          _RepeatButton(
            icon: Icons.remove,
            enabled: value > min,
            onStep: () => _bump(-1),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _pick(context),
            child: SizedBox(
              width: 96,
              height: 52,
              child: Center(
                child: Text(
                  isTime ? formatDuration(value) : '$value',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ),
          ),
          _RepeatButton(
            icon: Icons.add,
            enabled: value < max,
            onStep: () => _bump(1),
          ),
        ],
      ),
    );
  }
}

/// Round +/- button that repeats while held.
class _RepeatButton extends StatefulWidget {
  const _RepeatButton({
    required this.icon,
    required this.enabled,
    required this.onStep,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onStep;

  @override
  State<_RepeatButton> createState() => _RepeatButtonState();
}

class _RepeatButtonState extends State<_RepeatButton> {
  Timer? _timer;

  void _startRepeat() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (!widget.enabled) return _stopRepeat();
      widget.onStep();
    });
  }

  void _stopRepeat() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return GestureDetector(
      onLongPressStart: enabled ? (_) => _startRepeat() : null,
      onLongPressEnd: (_) => _stopRepeat(),
      onLongPressCancel: _stopRepeat,
      child: IconButton(
        onPressed: enabled ? widget.onStep : null,
        icon: Icon(widget.icon),
        iconSize: 24,
        style: IconButton.styleFrom(
          backgroundColor: Palette.surfaceHigh,
          foregroundColor: Palette.text,
          disabledBackgroundColor: Palette.surfaceHigh.withValues(alpha: 0.4),
          minimumSize: const Size(48, 48),
        ),
      ),
    );
  }
}

Future<int?> _showPickerSheet(
  BuildContext context,
  String title,
  Widget Function(ValueSetter<int> onChanged) builder,
  int initial,
) {
  var current = initial;
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            SizedBox(
              height: 216,
              child: CupertinoTheme(
                data: const CupertinoThemeData(
                  brightness: Brightness.dark,
                  textTheme: CupertinoTextThemeData(
                    pickerTextStyle: TextStyle(
                      fontSize: 24,
                      color: Palette.text,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
                child: builder((v) => current = v),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(current),
                style: FilledButton.styleFrom(
                  backgroundColor: Palette.surfaceHigh,
                  foregroundColor: Palette.text,
                  textStyle: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('完成'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<int?> _showTimePicker(
  BuildContext context,
  String title,
  int value,
  int min,
  int max,
) {
  return _showPickerSheet(
    context,
    title,
    (onChanged) => CupertinoTimerPicker(
      mode: CupertinoTimerPickerMode.ms,
      secondInterval: WorkoutConfig.secondStep,
      // The picker asserts the initial value sits on its interval grid.
      initialTimerDuration: Duration(
        seconds: value - value % WorkoutConfig.secondStep,
      ),
      onTimerDurationChanged: (d) => onChanged(d.inSeconds),
    ),
    value,
  );
}

Future<int?> _showNumberPicker(
  BuildContext context,
  String title,
  int value,
  int min,
  int max,
) {
  return _showPickerSheet(
    context,
    title,
    (onChanged) => CupertinoPicker(
      itemExtent: 40,
      scrollController: FixedExtentScrollController(initialItem: value - min),
      onSelectedItemChanged: (i) => onChanged(min + i),
      children: [for (var n = min; n <= max; n++) Center(child: Text('$n'))],
    ),
    value,
  );
}
