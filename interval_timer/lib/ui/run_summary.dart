import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/protocol.dart';
import '../service/workout_controller.dart';
import '../workout/run_record.dart';
import '../workout/workout_plan.dart';
import 'controls.dart';
import 'name_dialog.dart';
import 'palette.dart';

/// Totals and per-step results of one run. Not scrollable itself: place it
/// in a list.
class RunSummaryView extends StatelessWidget {
  const RunSummaryView({super.key, required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final runs = r.runs;
    // Without run steps there is nothing to single out: list everything.
    final main = runs.isEmpty ? r.splits : runs;
    final others = runs.isEmpty
        ? const <RunSplit>[]
        : [
            for (final s in r.splits)
              if (s.phase != Phase.work) s,
          ];
    final showSplits = r.hasDistance && r.splits.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Totals(record: r),
        if (showSplits) ...[
          const SizedBox(height: 20),
          const _SectionTitle('每段成績'),
          AppCard(
            child: _SplitList(splits: main, numberRuns: runs.isNotEmpty),
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Theme(
                // No divider lines around the expansion tile.
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const Key('otherSplits'),
                  title: Text(
                    '其他段落（${others.length}）',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  iconColor: Palette.muted,
                  collapsedIconColor: Palette.muted,
                  childrenPadding: EdgeInsets.zero,
                  children: [_SplitList(splits: others, numberRuns: false)],
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        color: Palette.muted,
        letterSpacing: 2,
      ),
    ),
  );
}

class _Totals extends StatelessWidget {
  const _Totals({required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final distance = r.distanceM;
    final pace = distance != null && distance >= 10 && r.durationMs > 0
        ? (r.durationMs / distance).round()
        : null;
    return Row(
      children: [
        if (distance != null)
          _Stat(label: '距離', value: formatDistance(distance)),
        _Stat(label: '時間', value: formatDuration(r.durationMs ~/ 1000)),
        if (distance != null)
          _Stat(label: '平均配速', value: pace == null ? '--' : formatPace(pace)),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 14, color: Palette.muted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              fontFeatures: tabular,
            ),
          ),
        ),
      ],
    ),
  );
}

class _SplitList extends StatelessWidget {
  const _SplitList({required this.splits, required this.numberRuns});

  final List<RunSplit> splits;

  /// Name rows "跑步 1", "跑步 2"... instead of by phase only.
  final bool numberRuns;

  @override
  Widget build(BuildContext context) {
    // The fastest completed step, worth pointing out from two on.
    final paced = [
      for (final s in splits)
        if (s.completed && s.paceSecPerKm != null) s,
    ];
    RunSplit? fastest;
    if (numberRuns && paced.length >= 2) {
      fastest = paced.reduce(
        (a, b) => a.paceSecPerKm! <= b.paceSecPerKm! ? a : b,
      );
    }
    // Average pace over the completed steps listed.
    final ms = paced.fold(0, (t, s) => t + s.durationMs);
    final m = paced.fold(0, (t, s) => t + s.distanceM!);
    final average = numberRuns && paced.length >= 2 && m >= 10
        ? (ms / m).round()
        : null;

    return Column(
      children: [
        for (var i = 0; i < splits.length; i++) ...[
          if (i > 0) const RowDivider(),
          _SplitRow(
            split: splits[i],
            title: numberRuns
                ? '${phaseLabel(splits[i].phase)} ${i + 1}'
                : phaseLabel(splits[i].phase),
            fastest: identical(splits[i], fastest),
          ),
        ],
        if (average != null) ...[
          const RowDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(
              children: [
                const Text(
                  '平均',
                  style: TextStyle(fontSize: 16, color: Palette.muted),
                ),
                const Spacer(),
                Text(
                  formatPace(average),
                  key: const Key('averagePace'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabular,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SplitRow extends StatelessWidget {
  const _SplitRow({
    required this.split,
    required this.title,
    required this.fastest,
  });

  final RunSplit split;
  final String title;
  final bool fastest;

  @override
  Widget build(BuildContext context) {
    final s = split;
    final target = s.isDistance
        ? formatDistance(s.targetM!)
        : formatDuration(s.targetSec ?? 0);
    // What varied: the time for distance steps, the distance for timed ones.
    final result = s.isDistance
        ? formatDuration((s.durationMs / 1000).round())
        : s.distanceM == null
        ? formatDuration(s.durationMs ~/ 1000)
        : formatDistance(s.distanceM!);
    final pace = s.paceSecPerKm;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 34,
            decoration: BoxDecoration(
              color: Palette.phase(s.phase),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  s.completed ? target : '$target・未完成',
                  style: TextStyle(
                    fontSize: 13,
                    color: s.completed ? Palette.muted : Palette.work,
                    fontFeatures: tabular,
                  ),
                ),
              ],
            ),
          ),
          Text(
            result,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              fontFeatures: tabular,
            ),
          ),
          SizedBox(
            width: 84,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  pace == null ? '--' : formatPace(pace),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: fastest ? Palette.work : Palette.muted,
                    fontFeatures: tabular,
                  ),
                ),
                if (fastest)
                  const Text(
                    '最快',
                    key: Key('fastest'),
                    style: TextStyle(fontSize: 12, color: Palette.work),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a new name for a run in the history.
Future<void> renameRecord(
  BuildContext context,
  WorkoutController controller,
  RunRecord record,
) async {
  final name = await askWorkoutName(
    context,
    title: '紀錄名稱',
    initial: record.name.isEmpty ? '訓練' : record.name,
  );
  if (name != null) controller.renameRecord(record.id, name);
}

/// One run from the history. Tap the name to rename it.
class RecordScreen extends StatelessWidget {
  const RecordScreen({
    super.key,
    required this.controller,
    required this.recordId,
  });

  final WorkoutController controller;
  final String recordId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final record = controller.recordById(recordId);
        if (record == null) return const Scaffold();
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: Palette.background,
              title: Text(formatRunDate(record.startedAtMs)),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                RecordHeading(
                  record: record,
                  onRename: () => renameRecord(context, controller, record),
                ),
                RunDateLine(record: record),
                const SizedBox(height: 16),
                RunSummaryView(record: record),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The run's full date in small print, so a screenshot says when it was.
class RunDateLine extends StatelessWidget {
  const RunDateLine({super.key, required this.record});

  final RunRecord record;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      formatRunDateFull(record.startedAtMs),
      key: const Key('runDate'),
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 13,
        color: Palette.muted,
        fontFeatures: tabular,
      ),
    ),
  );
}

/// Workout name, plus a note when the run was stopped early.
class RecordHeading extends StatelessWidget {
  const RecordHeading({super.key, required this.record, this.onRename});

  final RunRecord record;

  /// Set to make the heading a rename button.
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      [
        if (record.name.isNotEmpty) record.name,
        if (!record.finished) '提前結束',
      ].join('・'),
      key: const Key('recordHeading'),
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 20,
        color: Palette.muted,
        fontWeight: FontWeight.w600,
      ),
    );
    if (onRename == null) return text;
    return Center(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onRename,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              const SizedBox(width: 6),
              const Icon(Icons.edit, size: 18, color: Palette.muted),
            ],
          ),
        ),
      ),
    );
  }
}
