import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../service/protocol.dart';
import '../service/screen_awake.dart';
import '../service/workout_controller.dart';
import '../workout/workout_plan.dart';
import 'editor_screen.dart';
import 'palette.dart';
import 'run_summary.dart';

/// Live distance and pace while running a timed step. Built but switched
/// off until the user asks for it.
const timedStepPaceEnabled = false;

class RunScreen extends StatelessWidget {
  const RunScreen({
    super.key,
    required this.controller,
    this.showTimedStepPace = timedStepPaceEnabled,
  });

  final WorkoutController controller;
  final bool showTimedStepPace;

  Future<void> _confirmStop(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.surface,
        title: const Text('結束這次訓練？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消', style: TextStyle(color: Palette.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('結束', style: TextStyle(color: Palette.work)),
          ),
        ],
      ),
    );
    if (ok == true) await controller.stop();
  }

  Future<void> _openLiveEdit(BuildContext context) async {
    final live = await controller.readLiveWorkout();
    if (!context.mounted) return;
    if (live == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('這次的課表無法調整')));
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LiveEditorScreen(controller: controller, live: live),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = controller.snapshot;
    if (s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final paused = s.status == RunStatus.paused;
    final waiting = s.status == RunStatus.waitingGps;
    // Paused and waiting for GPS both mean the clock is stopped.
    final dim = paused || waiting;
    final phaseColor = Palette.phase(s.phase);
    // While the screen is kept on, draw on black (OLED pixels off) and
    // require long presses so pocket touches can't pause or stop.
    final saver = controller.keepScreenOn;
    final bg = saver
        ? Colors.black
        : dim
        ? Palette.surface
        : phaseColor;
    final fg = saver
        ? (dim ? Palette.text : phaseColor)
        : dim
        ? Palette.text
        : Palette.onPhase;
    final faint = saver ? Palette.muted : fg.withValues(alpha: 0.6);
    final lightStatusBar = saver || dim;
    final VoidCallback mainAction = waiting
        ? controller.skipGps
        : paused
        ? controller.resume
        : controller.pause;

    return _ScreenAwake(
      enabled: saver,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          // Back keeps the workout running and just leaves the app.
          if (!didPop) FlutterForegroundTask.minimizeApp();
        },
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: lightStatusBar
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
            color: bg,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: fg,
                                fontFeatures: tabular,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            s.hasDistance
                                ? '${formatDuration(s.elapsedMs ~/ 1000)}・${formatDistance(s.distanceM)}'
                                : s.gps != GpsStatus.off
                                ? '全程剩 ${formatDuration(s.totalRemainingSec)}・${formatDistance(s.distanceM)}'
                                : '全程剩 ${formatDuration(s.totalRemainingSec)}',
                            key: const Key('runTotal'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: faint,
                              fontFeatures: tabular,
                            ),
                          ),
                          // Like the other buttons, long press only while the
                          // screen is kept on. No tooltip then: it would take
                          // the long press.
                          GestureDetector(
                            onLongPress: saver && s.status != RunStatus.finished
                                ? () => _openLiveEdit(context)
                                : null,
                            child: IconButton(
                              key: const Key('liveEdit'),
                              tooltip: saver ? null : '調整課表',
                              onPressed: s.status == RunStatus.finished
                                  ? null
                                  : saver
                                  ? _ignoreTap
                                  : () => _openLiveEdit(context),
                              icon: const Icon(Icons.tune),
                              color: faint,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          IconButton(
                            key: const Key('keepScreenOn'),
                            tooltip: '螢幕常亮',
                            onPressed: () => controller.setKeepScreenOn(!saver),
                            icon: Icon(
                              saver
                                  ? Icons.light_mode
                                  : Icons.light_mode_outlined,
                            ),
                            color: saver ? phaseColor : faint,
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _Bar(value: s.totalProgress, color: fg, height: 4),
                      // Any run recording distance, with or without distance steps.
                      if (s.gps != GpsStatus.off &&
                          s.gps != GpsStatus.ok &&
                          !waiting)
                        _GpsBadge(status: s.gps, color: faint),
                      const Spacer(flex: 2),
                      Text(
                        waiting
                            ? '等待 GPS'
                            : paused
                            ? '已暫停'
                            : phaseLabel(s.phase),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 6,
                          color: dim ? phaseColor : fg,
                        ),
                      ),
                      if (waiting)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Icon(
                            Icons.gps_not_fixed,
                            key: const Key('waitingGps'),
                            size: 120,
                            color: fg,
                          ),
                        )
                      else
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            segmentLeftText(s),
                            key: const Key('remaining'),
                            style: TextStyle(
                              fontSize: 150,
                              fontWeight: FontWeight.w900,
                              height: 1.05,
                              color: fg,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                      if (!waiting &&
                          (s.inDistanceStep ||
                              (showTimedStepPace &&
                                  s.phase == Phase.work &&
                                  s.segmentCoveredM != null))) ...[
                        Text(
                          [
                            s.inDistanceStep
                                ? formatDuration(s.segmentElapsedMs ~/ 1000)
                                : formatDistance(s.segmentCoveredM!),
                            paceText(s.paceSecPerKm),
                          ].join('   '),
                          key: const Key('distanceDetail'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: faint,
                            fontFeatures: tabular,
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      const SizedBox(height: 12),
                      _Bar(
                        value: waiting ? 0 : s.segmentProgress,
                        color: fg,
                        height: 10,
                      ),
                      if (lastRunText(s) case final lastRun?) ...[
                        const SizedBox(height: 20),
                        Text(
                          '上一段跑步  $lastRun',
                          key: const Key('lastRun'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: fg,
                            fontFeatures: tabular,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Text(
                        s.nextPhase == null
                            ? '最後一段'
                            : '接著${phaseLabel(s.nextPhase!)} ${s.nextDistanceM != null ? formatDistance(s.nextDistanceM!) : formatDuration(s.nextDurationMs ~/ 1000)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: faint,
                          fontFeatures: tabular,
                        ),
                      ),
                      if (s.bpm != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.music_note, size: 20, color: faint),
                            const SizedBox(width: 4),
                            Text(
                              '${s.bpm} BPM',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: faint,
                                fontFeatures: tabular,
                              ),
                            ),
                          ],
                        ),
                      ],
                      const Spacer(flex: 3),
                      if (saver)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            '長按按鈕操作',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14, color: faint),
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 64,
                              child: OutlinedButton(
                                key: const Key('stopButton'),
                                onPressed: saver
                                    ? _ignoreTap
                                    : () => _confirmStop(context),
                                onLongPress: saver
                                    ? () => _confirmStop(context)
                                    : null,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: fg,
                                  side: BorderSide(color: faint, width: 2),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                child: const Text('結束'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 64,
                              child: FilledButton.icon(
                                key: Key(
                                  waiting ? 'skipGpsButton' : 'pauseButton',
                                ),
                                onPressed: saver ? _ignoreTap : mainAction,
                                onLongPress: saver ? mainAction : null,
                                icon: Icon(
                                  dim ? Icons.play_arrow : Icons.pause,
                                  size: 30,
                                ),
                                label: Text(
                                  waiting
                                      ? '直接開始'
                                      : paused
                                      ? '繼續'
                                      : '暫停',
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: saver
                                      ? Palette.surface
                                      : dim
                                      ? phaseColor
                                      : Palette.onPhase,
                                  foregroundColor: saver || !dim
                                      ? phaseColor
                                      : Palette.onPhase,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap handler for buttons that act only on long press: keeps them looking
/// enabled.
void _ignoreTap() {}

/// Keeps the display on while [enabled] and this widget is shown.
class _ScreenAwake extends StatefulWidget {
  const _ScreenAwake({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_ScreenAwake> createState() => _ScreenAwakeState();
}

class _ScreenAwakeState extends State<_ScreenAwake> {
  @override
  void initState() {
    super.initState();
    if (widget.enabled) ScreenAwake.set(true);
  }

  @override
  void didUpdateWidget(_ScreenAwake old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) ScreenAwake.set(widget.enabled);
  }

  @override
  void dispose() {
    if (widget.enabled) ScreenAwake.set(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shown while a distance workout has no usable GPS fix.
class _GpsBadge extends StatelessWidget {
  const _GpsBadge({required this.status, required this.color});

  final GpsStatus status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final lost = status == GpsStatus.lost;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        key: const Key('gpsBadge'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            lost ? Icons.gps_off : Icons.gps_not_fixed,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            lost ? 'GPS 訊號中斷' : 'GPS 定位中',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color, required this.height});

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: value.clamp(0, 1),
        minHeight: height,
        color: color,
        backgroundColor: color.withValues(alpha: 0.18),
      ),
    );
  }
}

class DoneScreen extends StatelessWidget {
  const DoneScreen({super.key, required this.controller});

  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final record = controller.lastRecord;
    final s = controller.snapshot;
    final stoppedEarly = record != null && !record.finished;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(top: 48, bottom: 16),
                    children: [
                      Text(
                        stoppedEarly ? '已結束' : '完成',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.w900,
                          color: stoppedEarly ? Palette.text : Palette.work,
                          letterSpacing: 8,
                        ),
                      ),
                      if (record != null) ...[
                        if (record.name.isNotEmpty)
                          Text(
                            record.name,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              color: Palette.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        RunDateLine(record: record),
                        const SizedBox(height: 28),
                        RunSummaryView(record: record),
                      ] else if (s != null)
                        // The record is still on its way from the service.
                        Text(
                          [
                            if (controller.runningName.isNotEmpty)
                              controller.runningName,
                            if (s.hasDistance) ...[
                              formatDistance(s.distanceM),
                              formatDuration(s.elapsedMs ~/ 1000),
                            ] else
                              formatDuration(s.totalMs ~/ 1000),
                          ].join('・'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 24,
                            color: Palette.muted,
                            fontWeight: FontWeight.w600,
                            fontFeatures: tabular,
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 64,
                  child: FilledButton(
                    onPressed: controller.backToSetup,
                    style: FilledButton.styleFrom(
                      backgroundColor: Palette.surfaceHigh,
                      foregroundColor: Palette.text,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('返回'),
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
