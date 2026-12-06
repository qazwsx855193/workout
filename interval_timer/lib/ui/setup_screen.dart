import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/protocol.dart';
import '../service/workout_controller.dart';
import '../workout/workout_plan.dart';
import '../workout/blocks.dart';
import 'controls.dart';
import 'editor_screen.dart';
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
                        const _SectionTitle(basicIntervalName),
                        AppCard(
                          child: Column(
                            children: [
                              SettingRow(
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
                              const RowDivider(),
                              SettingRow(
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
                              const RowDivider(),
                              SettingRow(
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
                              const RowDivider(),
                              SettingRow(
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
                        _MyWorkouts(controller: controller),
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

class _MetronomeCard extends StatelessWidget {
  const _MetronomeCard({required this.controller});

  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller.config;
    final previewing = controller.previewing;
    void update(WorkoutConfig next) => controller.updateConfig(next);

    return AppCard(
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
              const RowDivider(),
              SettingRow(
                label: 'BPM',
                value: c.bpm,
                isTime: false,
                min: WorkoutConfig.minBpm,
                max: WorkoutConfig.maxBpm,
                step: 1,
                onChanged: (v) => update(c.copyWith(bpm: v)),
              ),
              const RowDivider(),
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
    child: Row(
      children: [
        Text(
          text,
          style: const TextStyle(
            fontSize: 15,
            color: Palette.muted,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    ),
  );
}

/// Saved custom workouts: tap to edit, play to start.
class _MyWorkouts extends StatelessWidget {
  const _MyWorkouts({required this.controller});

  final WorkoutController controller;

  void _open(BuildContext context, String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WorkoutEditorScreen(controller: controller, workoutId: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workouts = controller.workouts;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(
            '我的課表',
            trailing: TextButton.icon(
              key: const Key('addWorkout'),
              onPressed: controller.canAddWorkout
                  ? () => _open(context, controller.addWorkout().id)
                  : null,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('新增'),
              style: TextButton.styleFrom(foregroundColor: Palette.text),
            ),
          ),
          if (workouts.isEmpty)
            const AppCard(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  '還沒有課表',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Palette.muted),
                ),
              ),
            ),
          for (final w in workouts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Palette.surface,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _open(context, w.id),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                w.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                w.canRun
                                    ? '${formatDuration(w.totalSec)}・${w.stepCount} 段'
                                    : '尚未完成',
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Palette.muted,
                                  fontFeatures: tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton.filled(
                          onPressed: w.canRun && !controller.starting
                              ? () => controller.startWorkout(w)
                              : null,
                          icon: const Icon(Icons.play_arrow),
                          iconSize: 28,
                          style: IconButton.styleFrom(
                            backgroundColor: Palette.work,
                            foregroundColor: Palette.onPhase,
                            disabledBackgroundColor: Palette.surfaceHigh,
                            minimumSize: const Size(52, 52),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
