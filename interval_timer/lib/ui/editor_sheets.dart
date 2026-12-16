import 'package:flutter/material.dart';

import '../service/protocol.dart';
import '../workout/blocks.dart';
import '../workout/workout_plan.dart';
import 'controls.dart';
import 'palette.dart';

const _editablePhases = [Phase.warmup, Phase.work, Phase.rest, Phase.cooldown];

Future<void> _showSheet(
  BuildContext context,
  Widget Function(BuildContext, StateSetter) builder,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: StatefulBuilder(builder: builder),
      ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
  );
}

/// Metronome switch plus a BPM row while it is on.
class _MetronomeRows extends StatelessWidget {
  const _MetronomeRows({required this.bpm, required this.onChanged});

  final int? bpm;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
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
                value: bpm != null,
                activeTrackColor: Palette.work,
                onChanged: (on) => onChanged(on ? Limits.defaultBpm : null),
              ),
            ],
          ),
        ),
        if (bpm != null) ...[
          const RowDivider(),
          SettingRow(
            label: 'BPM',
            value: bpm!,
            isTime: false,
            min: Limits.minBpm,
            max: Limits.maxBpm,
            step: Limits.bpmStep,
            byDigit: true,
            onChanged: onChanged,
          ),
        ],
      ],
    );
  }
}

/// Edits one step in place: every change is applied immediately through
/// [onChanged], so dismissing the sheet never loses edits.
Future<void> showStepSheet(
  BuildContext context, {
  required StepBlock step,
  required ValueChanged<StepBlock> onChanged,
  required VoidCallback onDelete,
}) {
  var current = step;
  return _showSheet(context, (context, setState) {
    void update(StepBlock next) {
      setState(() => current = next);
      onChanged(next);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SheetTitle('編輯單段'),
        SegmentedButton<Phase>(
          showSelectedIcon: false,
          segments: [
            for (final p in _editablePhases)
              ButtonSegment(value: p, label: Text(phaseLabel(p))),
          ],
          selected: {current.phase},
          style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? Palette.phase(current.phase)
                  : null,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? Palette.onPhase
                  : Palette.text,
            ),
          ),
          onSelectionChanged: (s) => update(current.copyWith(phase: s.first)),
        ),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          key: const Key('stepKind'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('時間')),
            ButtonSegment(value: true, label: Text('距離')),
          ],
          selected: {current.isDistance},
          onSelectionChanged: (s) => update(
            current.copyWith(
              meters: () =>
                  s.first ? StepBlock.defaultMetersFor(current.phase) : null,
            ),
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            children: [
              if (current.isDistance)
                SettingRow(
                  key: const Key('stepDistance'),
                  label: '距離',
                  color: Palette.phase(current.phase),
                  value: current.meters!,
                  isTime: false,
                  min: Limits.minDistanceM,
                  max: Limits.maxDistanceM,
                  step: Limits.distanceStepM,
                  format: formatDistance,
                  onChanged: (v) => update(current.copyWith(meters: () => v)),
                )
              else
                SettingRow(
                  key: const Key('stepTime'),
                  label: '時間',
                  color: Palette.phase(current.phase),
                  value: current.sec,
                  isTime: true,
                  min: Limits.minStepSec,
                  max: Limits.maxStepSec,
                  step: Limits.secondStep,
                  onChanged: (v) => update(current.copyWith(sec: v)),
                ),
              const RowDivider(),
              _MetronomeRows(
                bpm: current.bpm,
                onChanged: (v) => update(current.copyWith(bpm: () => v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                onDelete();
              },
              icon: const Icon(Icons.delete_outline),
              label: const Text('刪除'),
              style: TextButton.styleFrom(foregroundColor: Palette.work),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: Palette.surfaceHigh,
                foregroundColor: Palette.text,
                minimumSize: const Size(120, 48),
              ),
              child: const Text('完成'),
            ),
          ],
        ),
      ],
    );
  });
}

/// Pyramid generator. Calls [onInsert] with the generated steps.
Future<void> showPyramidSheet(
  BuildContext context, {
  required ValueChanged<List<StepBlock>> onInsert,
}) {
  var spec = PyramidSpec.defaults;
  PyramidSpec copy({
    int? start,
    int? peak,
    int? step,
    int? rest,
    int? Function()? bpm,
  }) => PyramidSpec(
    startSec: start ?? spec.startSec,
    peakSec: peak ?? spec.peakSec,
    stepSec: step ?? spec.stepSec,
    restSec: rest ?? spec.restSec,
    bpm: bpm != null ? bpm() : spec.bpm,
  );

  return _showSheet(context, (context, setState) {
    void update(PyramidSpec next) => setState(() => spec = next);
    final runs = spec.runDurations;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SheetTitle('金字塔'),
        AppCard(
          child: Column(
            children: [
              SettingRow(
                label: '起始',
                color: Palette.work,
                value: spec.startSec,
                isTime: true,
                min: Limits.minStepSec,
                max: Limits.maxStepSec,
                step: Limits.secondStep,
                onChanged: (v) => update(copy(start: v)),
              ),
              const RowDivider(),
              SettingRow(
                label: '最高',
                color: Palette.work,
                value: spec.peakSec,
                isTime: true,
                min: Limits.minStepSec,
                max: Limits.maxStepSec,
                step: Limits.secondStep,
                onChanged: (v) => update(copy(peak: v)),
              ),
              const RowDivider(),
              SettingRow(
                label: '每階',
                value: spec.stepSec,
                isTime: true,
                min: Limits.secondStep,
                max: Limits.maxStepSec,
                step: Limits.secondStep,
                onChanged: (v) => update(copy(step: v)),
              ),
              const RowDivider(),
              SettingRow(
                label: '休息',
                color: Palette.rest,
                value: spec.restSec,
                isTime: true,
                min: 0,
                max: Limits.maxStepSec,
                step: Limits.secondStep,
                onChanged: (v) => update(copy(rest: v)),
              ),
              const RowDivider(),
              _MetronomeRows(
                bpm: spec.bpm,
                onChanged: (v) => update(copy(bpm: () => v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          runs.map(formatDuration).join(' → '),
          key: const Key('pyramidPreview'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            fontFeatures: tabular,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '共 ${formatDuration(spec.totalSec)}',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            color: Palette.muted,
            fontFeatures: tabular,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              onInsert(spec.build());
            },
            style: FilledButton.styleFrom(
              backgroundColor: Palette.work,
              foregroundColor: Palette.onPhase,
              textStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('加入'),
          ),
        ),
      ],
    );
  });
}
