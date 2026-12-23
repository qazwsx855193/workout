import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/protocol.dart';
import '../service/workout_controller.dart';
import '../workout/blocks.dart';
import '../workout/templates.dart';
import '../workout/workout_plan.dart';
import 'controls.dart';
import 'editor_sheets.dart';
import 'name_dialog.dart';
import 'palette.dart';
import 'start_feedback.dart';
import 'swipe_action.dart';

/// Edits one saved workout. Every change is saved immediately.
class WorkoutEditorScreen extends StatelessWidget {
  const WorkoutEditorScreen({
    super.key,
    required this.controller,
    required this.workoutId,
  });

  final WorkoutController controller;
  final String workoutId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final w = controller.workoutById(workoutId);
        if (w == null) return const Scaffold();
        return _Editor(
          controller: controller,
          workout: w,
          onSave: controller.updateWorkout,
          latest: () => controller.workoutById(workoutId),
        );
      },
    );
  }
}

/// Edits a template as an unsaved copy: it can be adjusted and run as is, and
/// is only kept when saved as a workout.
class TemplateEditorScreen extends StatefulWidget {
  const TemplateEditorScreen({
    super.key,
    required this.controller,
    required this.template,
  });

  final WorkoutController controller;
  final WorkoutTemplate template;

  @override
  State<TemplateEditorScreen> createState() => _TemplateEditorScreenState();
}

class _TemplateEditorScreenState extends State<TemplateEditorScreen> {
  late CustomWorkout _draft = widget.template.build();

  Future<void> _keep() async {
    final controller = widget.controller;
    final name = await askWorkoutName(
      context,
      title: '存成課表',
      initial: controller.freeWorkoutName(_draft.name),
      taken: controller.workoutNames(),
    );
    if (name == null || !mounted) return;
    final saved = controller.saveDraftAsWorkout(_draft, name: name);
    final messenger = ScaffoldMessenger.of(context);
    // Further edits go to the saved workout.
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutEditorScreen(
          controller: widget.controller,
          workoutId: saved.id,
        ),
      ),
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
          content: Text('已存成「${saved.name}」'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _Editor(
        controller: widget.controller,
        workout: _draft,
        onSave: (next) => setState(() => _draft = next),
        latest: () => _draft,
        onSaveAsWorkout: _keep,
      ),
    );
  }
}

/// Edits the workout that is running. Nothing changes until it is applied,
/// and the run keeps going meanwhile; saved workouts are left as they are.
class LiveEditorScreen extends StatefulWidget {
  const LiveEditorScreen({
    super.key,
    required this.controller,
    required this.live,
  });

  final WorkoutController controller;
  final LiveWorkout live;

  @override
  State<LiveEditorScreen> createState() => _LiveEditorScreenState();
}

class _LiveEditorScreenState extends State<LiveEditorScreen> {
  late CustomWorkout _draft = CustomWorkout(
    id: 'live',
    name: widget.live.program.name,
    prepSec: widget.live.program.prepSec,
    blocks: widget.live.blocks,
    distanceCue: widget.live.program.distanceCue,
    trackDistance: widget.live.program.trackDistance,
  );

  void _apply() {
    final problem = widget.live.problemWith(_draft.blocks);
    if (problem != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
            content: Text(switch (problem) {
              LiveEditProblem.tooLong => '超過 ${Limits.maxSteps} 段上限',
              LiveEditProblem.empty => '至少要有一段',
              LiveEditProblem.needsGps => '這次沒開 GPS，不能加距離段',
            }),
          ),
        );
      return;
    }
    widget.controller.editRunning(_draft.blocks);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        // The run ended meanwhile: there is nothing left to edit.
        if (widget.controller.mode != AppMode.running) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).maybePop();
          });
        }
        return _Editor(
          controller: widget.controller,
          workout: _draft,
          onSave: (next) => setState(() => _draft = next),
          latest: () => _draft,
          live: widget.live,
          onApply: _apply,
        );
      },
    );
  }
}

class _Editor extends StatelessWidget {
  const _Editor({
    required this.controller,
    required this.workout,
    required this.onSave,
    required this.latest,
    this.onSaveAsWorkout,
    this.live,
    this.onApply,
  });

  final WorkoutController controller;
  final CustomWorkout workout;
  final ValueChanged<CustomWorkout> onSave;

  /// The current version, which may be newer than [workout].
  final CustomWorkout? Function() latest;

  /// Set when editing an unsaved template: offers to keep it instead of
  /// deleting it.
  final VoidCallback? onSaveAsWorkout;

  /// Set when editing the running workout: shows its progress, and
  /// [onApply] takes the place of starting it.
  final LiveWorkout? live;
  final VoidCallback? onApply;

  void _save(CustomWorkout next) => onSave(next);

  /// Applies [edit] to the latest saved blocks, not this build's copy, so
  /// edits from a sheet opened earlier never overwrite newer changes.
  void _editBlocks(List<Block> Function(List<Block>) edit) {
    final current = latest();
    if (current == null) return;
    _save(current.copyWith(blocks: edit(current.blocks)));
  }

  Future<void> _rename(BuildContext context) async {
    final name = await askWorkoutName(
      context,
      title: '課表名稱',
      initial: workout.name,
      taken: controller.workoutNames(exceptId: workout.id),
    );
    if (name != null && name != workout.name) {
      _save(workout.copyWith(name: name));
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.surface,
        title: Text('刪除「${workout.name}」？'),
        content: const Text('刪除後無法復原。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消', style: TextStyle(color: Palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('刪除', style: TextStyle(color: Palette.work)),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    Navigator.of(context).pop();
    controller.deleteWorkout(workout.id);
  }

  Future<void> _start(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final started = await startWorkoutWithFeedback(
      messenger,
      controller,
      workout,
    );
    // The run screen replaces the home route underneath; leave the editor.
    if (started) navigator.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final withinLimit = isWithinStepLimit(workout.blocks);
    final canRun = workout.canRun;
    final actions = _BlockActions(
      context: context,
      editBlocks: _editBlocks,
      live: live,
    );
    final isLive = live != null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Palette.background,
          surfaceTintColor: Colors.transparent,
          title: isLive
              ? const Text(
                  '調整課表',
                  style: TextStyle(fontWeight: FontWeight.w700),
                )
              : InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _rename(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            workout.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit, size: 18, color: Palette.muted),
                      ],
                    ),
                  ),
                ),
          actions: [
            if (isLive)
              const SizedBox.shrink()
            else if (onSaveAsWorkout != null)
              TextButton(
                key: const Key('saveTemplate'),
                onPressed: controller.canAddWorkout ? onSaveAsWorkout : null,
                child: const Text('存成課表'),
              )
            else
              PopupMenuButton<String>(
                key: const Key('workoutMenu'),
                onSelected: (v) {
                  if (v == 'delete') _delete(context);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('刪除課表')),
                ],
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      AppCard(
                        child: Column(
                          children: [
                            // Prep is over by the time anything is applied.
                            if (!isLive) ...[
                              SettingRow(
                                label: phaseLabel(Phase.prep),
                                color: Palette.prep,
                                value: workout.prepSec,
                                isTime: true,
                                min: 0,
                                max: Limits.maxPrepSec,
                                step: Limits.secondStep,
                                onChanged: (v) =>
                                    _save(workout.copyWith(prepSec: v)),
                              ),
                              const RowDivider(),
                            ],
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: withinLimit
                                  ? Column(
                                      children: [
                                        Text(
                                          workout.hasDistance ? '總量' : '總時間',
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: Palette.muted,
                                            letterSpacing: 2,
                                          ),
                                        ),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            workout.totalText,
                                            key: const Key('editorTotal'),
                                            style: const TextStyle(
                                              fontSize: 48,
                                              fontWeight: FontWeight.w800,
                                              fontFeatures: tabular,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${workout.stepCount} 段',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            color: Palette.muted,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      '超過 ${Limits.maxSteps} 段上限',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        color: Palette.work,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                            // Fixed for a run in progress.
                            if (isLive)
                              const SizedBox.shrink()
                            else if (workout.hasDistance) ...[
                              const RowDivider(),
                              _DistanceCueRow(
                                value: workout.distanceCue,
                                onChanged: (v) =>
                                    _save(workout.copyWith(distanceCue: v)),
                              ),
                            ] else ...[
                              const RowDivider(),
                              TrackDistanceRow(
                                value: workout.trackDistance,
                                onChanged: (v) =>
                                    _save(workout.copyWith(trackDistance: v)),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (workout.blocks.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            '加入一段開始編排',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Palette.muted),
                          ),
                        )
                      else
                        _BlockList(
                          blocks: workout.blocks,
                          parentPath: const [],
                          depth: 0,
                          actions: actions,
                        ),
                      _AddBar(parentPath: const [], depth: 0, actions: actions),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 64,
                  child: FilledButton(
                    key: Key(isLive ? 'editorApply' : 'editorStart'),
                    onPressed: isLive
                        ? (withinLimit ? onApply : null)
                        : canRun && !controller.starting
                        ? () => _start(context)
                        : null,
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
                    child: Text(isLive ? '套用' : '開始'),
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

/// Tree operations shared by every row of the editor.
class _BlockActions {
  _BlockActions({required this.context, required this.editBlocks, this.live});

  final BuildContext context;
  final void Function(List<Block> Function(List<Block>)) editBlocks;

  /// The running workout, when editing it mid-run.
  final LiveWorkout? live;

  late final String _currentKey = live?.currentKey ?? '';
  late final Set<String> _doneKeys = live?.doneKeys ?? const {};

  /// Where the run is relative to [block]. Only top-level blocks are marked
  /// done: inside repeats, one block runs in many rounds.
  _Progress progressOf(Block block, {required bool topLevel}) {
    if (_currentKey.isNotEmpty && isStepOf(_currentKey, block.id)) {
      return _Progress.current;
    }
    if (topLevel && _doneKeys.any((k) => isStepOf(k, block.id))) {
      return _Progress.done;
    }
    return _Progress.none;
  }

  /// A repeat in progress can't go below the round being run.
  int minCount(RepeatBlock repeat) =>
      roundOf(_currentKey, repeat.id) ?? minRepeatCount;

  /// The round of [repeat] being run, if it is in progress.
  int? roundOfRepeat(RepeatBlock repeat) => roundOf(_currentKey, repeat.id);

  void addStep(List<int> parentPath) {
    final step = StepBlock.create(Phase.work, 90, bpm: Limits.defaultBpm);
    editBlocks((b) => appendBlock(b, parentPath, step));
  }

  void addRepeat(List<int> parentPath) {
    editBlocks(
      (b) => appendBlock(
        b,
        parentPath,
        RepeatBlock.create(
          count: 4,
          children: [
            StepBlock.create(Phase.work, 90, bpm: Limits.defaultBpm),
            StepBlock.create(Phase.rest, 60),
          ],
        ),
      ),
    );
  }

  void addPyramid(List<int> parentPath) {
    showPyramidSheet(
      context,
      onInsert: (steps) =>
          editBlocks((b) => appendBlocks(b, parentPath, steps)),
    );
  }

  void editStep(List<int> path, StepBlock step) {
    showStepSheet(
      context,
      step: step,
      onChanged: (next) => editBlocks((b) => replaceBlock(b, path, next)),
      onDelete: () => remove(path),
    );
  }

  void replace(List<int> path, Block block) =>
      editBlocks((b) => replaceBlock(b, path, block));

  /// Removes a block and offers to undo it.
  void remove(List<int> path) {
    List<Block>? before;
    editBlocks((b) {
      before = b;
      return removeBlock(b, path);
    });
    final snapshot = before;
    if (snapshot == null) return;
    final removed = childrenAt(
      snapshot,
      path.sublist(0, path.length - 1),
    )[path.last];
    final name = switch (removed) {
      StepBlock() => phaseLabel(removed.phase),
      RepeatBlock() => '重複 × ${removed.count}',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // Float above the pinned start button.
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 100),
          content: Text('已刪除「$name」'),
          persist: false,
          duration: undoDuration,
          action: SnackBarAction(
            label: '復原',
            onPressed: () => editBlocks((_) => snapshot),
          ),
        ),
      );
  }

  void duplicate(List<int> path) => editBlocks((b) => duplicateBlock(b, path));

  void reorder(List<int> parentPath, int oldIndex, int newIndex) =>
      editBlocks((b) => reorderBlock(b, parentPath, oldIndex, newIndex));
}

enum _Progress { none, current, done }

/// Fades blocks the run has finished; they can still be edited, but only
/// their labels change.
class _ProgressShade extends StatelessWidget {
  const _ProgressShade({required this.progress, required this.child});

  final _Progress progress;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      progress == _Progress.done ? Opacity(opacity: 0.45, child: child) : child;
}

/// Small tag for the step or repeat the run is in.
class _NowTag extends StatelessWidget {
  const _NowTag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 8),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: Palette.work.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        color: Palette.work,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _BlockList extends StatelessWidget {
  const _BlockList({
    required this.blocks,
    required this.parentPath,
    required this.depth,
    required this.actions,
  });

  final List<Block> blocks;
  final List<int> parentPath;
  final int depth;
  final _BlockActions actions;

  @override
  Widget build(BuildContext context) {
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorder: (o, n) => actions.reorder(parentPath, o, n),
      proxyDecorator: (child, _, _) => Material(
        color: Colors.transparent,
        elevation: 6,
        borderRadius: BorderRadius.circular(14),
        child: child,
      ),
      children: [
        for (var i = 0; i < blocks.length; i++)
          Padding(
            key: ValueKey(blocks[i].id),
            padding: const EdgeInsets.only(bottom: 8),
            child: SwipeToDelete(
              borderRadius: blocks[i] is RepeatBlock ? 18 : 14,
              onDelete: () => actions.remove([...parentPath, i]),
              child: _ProgressShade(
                progress: actions.progressOf(blocks[i], topLevel: depth == 0),
                child: switch (blocks[i]) {
                  final StepBlock s => _StepTile(
                    step: s,
                    index: i,
                    path: [...parentPath, i],
                    actions: actions,
                    current:
                        actions.progressOf(s, topLevel: depth == 0) ==
                        _Progress.current,
                  ),
                  final RepeatBlock r => _RepeatTile(
                    repeat: r,
                    index: i,
                    path: [...parentPath, i],
                    depth: depth,
                    actions: actions,
                  ),
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Icon(Icons.drag_handle, color: Palette.muted),
    ),
  );
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.step,
    required this.index,
    required this.path,
    required this.actions,
    this.current = false,
  });

  final StepBlock step;
  final int index;
  final List<int> path;
  final _BlockActions actions;

  /// The run is in this step now.
  final bool current;

  @override
  Widget build(BuildContext context) {
    final color = Palette.phase(step.phase);
    return Material(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => actions.editStep(path, step),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                phaseLabel(step.phase),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (current) const _NowTag('進行中'),
              const Spacer(),
              if (step.bpm != null) ...[
                const Icon(Icons.music_note, size: 16, color: Palette.muted),
                Text(
                  '${step.bpm}',
                  style: const TextStyle(
                    fontSize: 14,
                    color: Palette.muted,
                    fontFeatures: tabular,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Text(
                step.isDistance
                    ? formatDistance(step.meters!)
                    : formatDuration(step.sec),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Palette.muted),
                onSelected: (v) => switch (v) {
                  'duplicate' => actions.duplicate(path),
                  'delete' => actions.remove(path),
                  _ => null,
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'duplicate', child: Text('複製')),
                  PopupMenuItem(value: 'delete', child: Text('刪除')),
                ],
              ),
              _DragHandle(index: index),
            ],
          ),
        ),
      ),
    );
  }
}

class _RepeatTile extends StatelessWidget {
  const _RepeatTile({
    required this.repeat,
    required this.index,
    required this.path,
    required this.depth,
    required this.actions,
  });

  final RepeatBlock repeat;
  final int index;
  final List<int> path;
  final int depth;
  final _BlockActions actions;

  Future<void> _pickCount(BuildContext context) async {
    final n = await showNumberPickerSheet(
      context,
      '重複次數',
      repeat.count,
      actions.minCount(repeat),
      maxRepeatCount,
    );
    if (n != null) actions.replace(path, repeat.copyWith(count: n));
  }

  @override
  Widget build(BuildContext context) {
    final round = actions.roundOfRepeat(repeat);
    return Container(
      decoration: BoxDecoration(
        // Opaque, so the swipe-to-delete background never shows through.
        color: Color.alphaBlend(
          Palette.surface.withValues(alpha: 0.45),
          Palette.background,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Palette.divider, width: 1.5),
      ),
      padding: const EdgeInsets.fromLTRB(10, 4, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.repeat, color: Palette.muted, size: 20),
              const SizedBox(width: 6),
              const Text(
                '重複',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              if (round != null)
                Flexible(
                  flex: 4,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: _NowTag('第 $round ${repeatNoun(repeat)}'),
                  ),
                ),
              const Spacer(),
              RepeatButton(
                icon: Icons.remove,
                enabled: repeat.count > actions.minCount(repeat),
                onStep: () => actions.replace(
                  path,
                  repeat.copyWith(count: repeat.count - 1),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _pickCount(context),
                child: SizedBox(
                  width: 56,
                  height: 44,
                  child: Center(
                    child: Text(
                      '× ${repeat.count}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        fontFeatures: tabular,
                      ),
                    ),
                  ),
                ),
              ),
              RepeatButton(
                icon: Icons.add,
                enabled: repeat.count < maxRepeatCount,
                onStep: () => actions.replace(
                  path,
                  repeat.copyWith(count: repeat.count + 1),
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Palette.muted),
                onSelected: (v) => switch (v) {
                  'skip' => actions.replace(
                    path,
                    repeat.copyWith(skipLastRest: !repeat.skipLastRest),
                  ),
                  'duplicate' => actions.duplicate(path),
                  'delete' => actions.remove(path),
                  _ => null,
                },
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: 'skip',
                    checked: repeat.skipLastRest,
                    child: const Text('結束前不休息'),
                  ),
                  const PopupMenuItem(value: 'duplicate', child: Text('複製')),
                  const PopupMenuItem(value: 'delete', child: Text('刪除')),
                ],
              ),
              _DragHandle(index: index),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: repeat.children.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '還沒有內容',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Palette.muted),
                    ),
                  )
                : _BlockList(
                    blocks: repeat.children,
                    parentPath: path,
                    depth: depth + 1,
                    actions: actions,
                  ),
          ),
          _AddBar(parentPath: path, depth: depth + 1, actions: actions),
        ],
      ),
    );
  }
}

class _AddBar extends StatelessWidget {
  const _AddBar({
    required this.parentPath,
    required this.depth,
    required this.actions,
  });

  final List<int> parentPath;
  final int depth;
  final _BlockActions actions;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      foregroundColor: Palette.text,
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      children: [
        TextButton.icon(
          onPressed: () => actions.addStep(parentPath),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('單段'),
          style: style,
        ),
        if (depth < maxRepeatDepth)
          TextButton.icon(
            onPressed: () => actions.addRepeat(parentPath),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('重複'),
            style: style,
          ),
        TextButton.icon(
          onPressed: () => actions.addPyramid(parentPath),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('金字塔'),
          style: style,
        ),
      ],
    );
  }
}

/// How distance steps count down: predicted last seconds or fixed metres.
class _DistanceCueRow extends StatelessWidget {
  const _DistanceCueRow({required this.value, required this.onChanged});

  final DistanceCue value;
  final ValueChanged<DistanceCue> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              '距離段倒數',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          SegmentedButton<DistanceCue>(
            key: const Key('distanceCue'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: DistanceCue.seconds, label: Text('最後 3 秒')),
              ButtonSegment(
                value: DistanceCue.meters,
                label: Text('30/20/10 m'),
              ),
            ],
            selected: {value},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        ],
      ),
    );
  }
}

/// Records distance with GPS in a workout without distance steps.
class TrackDistanceRow extends StatelessWidget {
  const TrackDistanceRow({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('trackDistance'),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
        child: Row(
          children: [
            const Icon(Icons.place_outlined, size: 20, color: Palette.muted),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '記錄距離',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '用 GPS 記下每段跑了多遠',
                    style: TextStyle(fontSize: 13, color: Palette.muted),
                  ),
                ],
              ),
            ),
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
