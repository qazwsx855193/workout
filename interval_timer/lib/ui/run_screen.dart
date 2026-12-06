import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../service/protocol.dart';
import '../service/workout_controller.dart';
import '../workout/workout_plan.dart';
import 'palette.dart';

class RunScreen extends StatelessWidget {
  const RunScreen({super.key, required this.controller});

  final WorkoutController controller;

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

  @override
  Widget build(BuildContext context) {
    final s = controller.snapshot;
    if (s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final paused = s.status == RunStatus.paused;
    final phaseColor = Palette.phase(s.phase);
    final bg = paused ? Palette.surface : phaseColor;
    final fg = paused ? Palette.text : Palette.onPhase;
    final faint = fg.withValues(alpha: 0.6);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        // Back keeps the workout running and just leaves the app.
        if (!didPop) FlutterForegroundTask.minimizeApp();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: paused ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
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
                          '全程剩 ${formatDuration(s.totalRemainingSec)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: faint,
                            fontFeatures: tabular,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _Bar(value: s.totalProgress, color: fg, height: 4),
                    const Spacer(flex: 2),
                    Text(
                      paused ? '已暫停' : phaseLabel(s.phase),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 6,
                        color: paused ? phaseColor : fg,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatDuration(s.segmentRemainingSec),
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
                    const SizedBox(height: 12),
                    _Bar(value: s.segmentProgress, color: fg, height: 10),
                    const SizedBox(height: 20),
                    Text(
                      s.nextPhase == null
                          ? '最後一段'
                          : '下一段  ${phaseLabel(s.nextPhase!)} ${formatDuration(s.nextDurationMs ~/ 1000)}',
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
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 64,
                            child: OutlinedButton(
                              onPressed: () => _confirmStop(context),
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
                              onPressed: paused
                                  ? controller.resume
                                  : controller.pause,
                              icon: Icon(
                                paused ? Icons.play_arrow : Icons.pause,
                                size: 30,
                              ),
                              label: Text(paused ? '繼續' : '暫停'),
                              style: FilledButton.styleFrom(
                                backgroundColor: paused
                                    ? phaseColor
                                    : Palette.onPhase,
                                foregroundColor: paused
                                    ? Palette.onPhase
                                    : phaseColor,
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
    final s = controller.snapshot;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                const Text(
                  '完成',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 72,
                    fontWeight: FontWeight.w900,
                    color: Palette.work,
                    letterSpacing: 8,
                  ),
                ),
                if (s != null)
                  Text(
                    [
                      if (controller.runningName.isNotEmpty)
                        controller.runningName,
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
                const Spacer(),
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
