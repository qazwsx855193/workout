import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/protocol.dart';
import '../service/cloud_backup.dart';
import '../service/workout_controller.dart';
import '../workout/blocks.dart';
import '../workout/run_record.dart';
import '../workout/templates.dart';
import '../workout/workout_plan.dart';
import 'backup_screen.dart';
import 'controls.dart';
import 'editor_screen.dart';
import 'name_dialog.dart';
import 'palette.dart';
import 'run_summary.dart';
import 'start_feedback.dart';
import 'swipe_action.dart';

/// Home: the basic interval on the first page, saved workouts one swipe to
/// the right.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.controller, this.cloud});

  final WorkoutController controller;
  final CloudBackup? cloud;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late int _page = widget.controller.homePage;
  late final PageController _pages = PageController(initialPage: _page);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _goTo(int page) => _pages.animateToPage(
    page,
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
  );

  Future<void> _saveAsWorkout() async {
    final controller = widget.controller;
    final name = await askWorkoutName(
      context,
      title: '存成課表',
      initial: controller.suggestedConfigName,
      taken: controller.workoutNames(),
    );
    if (name == null || !mounted) return;
    final workout = controller.saveConfigAsWorkout(name: name);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
          content: Text('已存成「${workout.name}」'),
          persist: false,
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: '查看',
            onPressed: () {
              if (mounted) _goTo(1);
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PageTabs(
                page: _page,
                onTap: _goTo,
                onBackup: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BackupScreen(
                      controller: widget.controller,
                      cloud: widget.cloud,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (page) {
                    setState(() => _page = page);
                    widget.controller.homePage = page;
                  },
                  children: [
                    _BasicPage(
                      controller: widget.controller,
                      onSaveAsWorkout: _saveAsWorkout,
                    ),
                    _WorkoutsPage(controller: widget.controller),
                    _HistoryPage(controller: widget.controller),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageTabs extends StatelessWidget {
  const _PageTabs({
    required this.page,
    required this.onTap,
    required this.onBackup,
  });

  static const _titles = [basicIntervalName, '我的課表', '紀錄'];
  static const _keys = [Key('tabBasic'), Key('tabWorkouts'), Key('tabHistory')];

  final int page;
  final ValueChanged<int> onTap;
  final VoidCallback onBackup;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          for (var i = 0; i < _titles.length; i++)
            InkWell(
              key: _keys[i],
              borderRadius: BorderRadius.circular(12),
              onTap: () => onTap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: i == page ? Palette.text : Palette.muted,
                      ),
                      child: Text(_titles[i]),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 3,
                      width: i == page ? 28 : 0,
                      decoration: BoxDecoration(
                        color: Palette.work,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Spacer(),
          IconButton(
            key: const Key('openBackup'),
            tooltip: '資料備份',
            onPressed: onBackup,
            icon: const Icon(Icons.backup_outlined, color: Palette.muted),
          ),
        ],
      ),
    );
  }
}

/// Large pinned button at the bottom of each home page.
class _BottomButton extends StatelessWidget {
  const _BottomButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: primary ? Palette.work : Palette.surfaceHigh,
          foregroundColor: primary ? Palette.onPhase : Palette.text,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          textStyle: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}

class _BasicPage extends StatelessWidget {
  const _BasicPage({required this.controller, required this.onSaveAsWorkout});

  final WorkoutController controller;
  final VoidCallback onSaveAsWorkout;

  @override
  Widget build(BuildContext context) {
    final c = controller.config;
    void update(WorkoutConfig next) => controller.updateConfig(next);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                          onChanged: (v) => update(c.copyWith(prepSec: v)),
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
                          onChanged: (v) => update(c.copyWith(workSec: v)),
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
                          onChanged: (v) => update(c.copyWith(restSec: v)),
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
                  const SizedBox(height: 12),
                  AppCard(
                    child: TrackDistanceRow(
                      value: c.trackDistance,
                      onChanged: (v) => update(c.copyWith(trackDistance: v)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextButton.icon(
                      key: const Key('saveAsWorkout'),
                      onPressed: controller.canAddWorkout
                          ? onSaveAsWorkout
                          : null,
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: const Text('存成課表'),
                      style: TextButton.styleFrom(
                        foregroundColor: Palette.text,
                        minimumSize: const Size(0, 52),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _BottomButton(
            label: '開始',
            onPressed: controller.starting
                ? null
                : () => startWithFeedback(
                    ScaffoldMessenger.of(context),
                    controller,
                    controller.start,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Saved custom workouts: tap to edit, play to start.
class _WorkoutsPage extends StatelessWidget {
  const _WorkoutsPage({required this.controller});

  final WorkoutController controller;

  void _open(BuildContext context, String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WorkoutEditorScreen(controller: controller, workoutId: id),
      ),
    );
  }

  void _delete(BuildContext context, CustomWorkout workout, int index) {
    controller.deleteWorkout(workout.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // Float above the pinned bottom button.
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
          content: Text('已刪除「${workout.name}」'),
          persist: false,
          duration: undoDuration,
          action: SnackBarAction(
            label: '復原',
            onPressed: () => controller.restoreWorkout(workout, index),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final workouts = controller.workouts;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                _TemplatesSection(controller: controller),
                const SizedBox(height: 12),
                if (workouts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      '還沒有課表',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: Palette.muted),
                    ),
                  ),
                // Long press and drag to reorder.
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorder: controller.moveWorkout,
                  proxyDecorator: (child, _, _) => Material(
                    color: Colors.transparent,
                    elevation: 6,
                    borderRadius: BorderRadius.circular(20),
                    child: child,
                  ),
                  children: [
                    for (var i = 0; i < workouts.length; i++)
                      ReorderableDelayedDragStartListener(
                        key: ValueKey(workouts[i].id),
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SwipeToDelete(
                            onDelete: () => _delete(context, workouts[i], i),
                            child: _WorkoutTile(
                              workout: workouts[i],
                              canStart: !controller.starting,
                              onOpen: () => _open(context, workouts[i].id),
                              onStart: () => startWorkoutWithFeedback(
                                ScaffoldMessenger.of(context),
                                controller,
                                workouts[i],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _BottomButton(
            key: const Key('addWorkout'),
            label: '新增課表',
            primary: false,
            onPressed: controller.canAddWorkout
                ? () => _open(context, controller.addWorkout().id)
                : null,
          ),
        ],
      ),
    );
  }
}

class _WorkoutTile extends StatelessWidget {
  const _WorkoutTile({
    required this.workout,
    required this.canStart,
    required this.onOpen,
    required this.onStart,
  });

  final CustomWorkout workout;
  final bool canStart;
  final VoidCallback onOpen;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final w = workout;
    return Material(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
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
                      w.canRun ? '${w.totalText}・${w.stepCount} 段' : '尚未完成',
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
                onPressed: w.canRun && canStart ? onStart : null,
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
    );
  }
}

/// Switch row styled like [SettingRow].
class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    super.key,
    required this.label,
    required this.color,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Switch(
              value: value,
              activeTrackColor: Palette.work,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// Run and rest metronomes, each with its own switch and tempo, sharing
/// one volume.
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
            _ToggleRow(
              key: const Key('metronomeSwitch'),
              label: '跑步節拍器',
              color: Palette.work,
              value: c.metronomeOn,
              onChanged: (v) => update(c.copyWith(metronomeOn: v)),
            ),
            if (c.metronomeOn)
              SettingRow(
                key: const Key('runBpm'),
                label: 'BPM',
                value: c.bpm,
                isTime: false,
                min: WorkoutConfig.minBpm,
                max: WorkoutConfig.maxBpm,
                step: Limits.bpmStep,
                byDigit: true,
                onChanged: (v) => update(c.copyWith(bpm: v)),
              ),
            const RowDivider(),
            _ToggleRow(
              key: const Key('restMetronomeSwitch'),
              label: '休息節拍器',
              color: Palette.rest,
              value: c.restMetronomeOn,
              onChanged: (v) => update(c.copyWith(restMetronomeOn: v)),
            ),
            if (c.restMetronomeOn)
              SettingRow(
                key: const Key('restBpm'),
                label: 'BPM',
                value: c.restBpm,
                isTime: false,
                min: WorkoutConfig.minBpm,
                max: WorkoutConfig.maxBpm,
                step: Limits.bpmStep,
                byDigit: true,
                onChanged: (v) => update(c.copyWith(restBpm: v)),
              ),
            if (c.metronomeOn || c.restMetronomeOn) ...[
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

/// Kept runs, newest first. Tap for the details, swipe left to delete.
class _HistoryPage extends StatelessWidget {
  const _HistoryPage({required this.controller});

  final WorkoutController controller;

  void _open(BuildContext context, RunRecord record) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => RecordScreen(record: record)),
    );
  }

  Future<void> _rename(BuildContext context, RunRecord record) async {
    final name = await askWorkoutName(
      context,
      title: '紀錄名稱',
      initial: record.name.isEmpty ? '訓練' : record.name,
    );
    if (name != null) controller.renameRecord(record.id, name);
  }

  void _delete(BuildContext context, RunRecord record, int index) {
    controller.deleteRecord(record.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          content: const Text('已刪除紀錄'),
          persist: false,
          duration: undoDuration,
          action: SnackBarAction(
            label: '復原',
            onPressed: () => controller.restoreRecord(record, index),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final history = controller.history;
    if (history.isEmpty) {
      return const Center(
        child: Text(
          '跑完的訓練會記在這裡',
          style: TextStyle(fontSize: 16, color: Palette.muted),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      itemCount: history.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) => SwipeToDelete(
        key: ValueKey(history[i].id),
        onDelete: () => _delete(context, history[i], i),
        child: _RecordTile(
          record: history[i],
          onOpen: () => _open(context, history[i]),
          onRename: () => _rename(context, history[i]),
        ),
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.record,
    required this.onOpen,
    required this.onRename,
  });

  final RunRecord record;
  final VoidCallback onOpen;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final time = formatDuration(r.durationMs ~/ 1000);
    return Material(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        onLongPress: onRename,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.name.isEmpty ? '訓練' : r.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        formatRunDate(r.startedAtMs),
                        if (!r.finished) '提前結束',
                      ].join('・'),
                      style: const TextStyle(
                        fontSize: 14,
                        color: Palette.muted,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    r.hasDistance ? formatDistance(r.distanceM!) : time,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabular,
                    ),
                  ),
                  if (r.hasDistance)
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Palette.muted,
                        fontFeatures: tabular,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Built-in workouts, pinned above the saved ones and folded by default.
class _TemplatesSection extends StatefulWidget {
  const _TemplatesSection({required this.controller});

  final WorkoutController controller;

  @override
  State<_TemplatesSection> createState() => _TemplatesSectionState();
}

class _TemplatesSectionState extends State<_TemplatesSection> {
  bool _open = false;

  void _openTemplate(WorkoutTemplate template) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplateEditorScreen(
          controller: widget.controller,
          template: template,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          children: [
            InkWell(
              key: const Key('templatesHeader'),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
                child: Row(
                  children: [
                    const Icon(
                      Icons.library_books_outlined,
                      size: 22,
                      color: Palette.muted,
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      '預設課表',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(
                        Icons.expand_more,
                        color: Palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_open)
              for (final t in workoutTemplates) ...[
                const RowDivider(),
                _TemplateTile(template: t, onOpen: () => _openTemplate(t)),
              ],
          ],
        ),
      ),
    );
  }
}

class _TemplateTile extends StatelessWidget {
  const _TemplateTile({required this.template, required this.onOpen});

  final WorkoutTemplate template;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    template.name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    template.summary,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Palette.muted,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              template.build().totalText,
              style: const TextStyle(
                fontSize: 14,
                color: Palette.muted,
                fontFeatures: tabular,
              ),
            ),
            const Icon(Icons.chevron_right, color: Palette.muted),
          ],
        ),
      ),
    );
  }
}
