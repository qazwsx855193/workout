import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../workout/workout_plan.dart';
import 'palette.dart';

/// Shared building blocks for the settings and editor screens.

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child});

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

/// How long a message with an undo button stays up.
const undoDuration = Duration(seconds: 6);

class RowDivider extends StatelessWidget {
  const RowDivider({super.key});

  @override
  Widget build(BuildContext context) => const Divider(
    height: 1,
    thickness: 1,
    indent: 20,
    endIndent: 20,
    color: Palette.divider,
  );
}

class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    this.color,
    required this.value,
    required this.isTime,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    this.format,
  });

  final String label;
  final Color? color;
  final int value;
  final bool isTime;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  /// Custom display, e.g. distances; the picker then steps by [step].
  final String Function(int)? format;

  String _text(int v) => format?.call(v) ?? (isTime ? formatDuration(v) : '$v');

  void _bump(int direction) =>
      onChanged((value + direction * step).clamp(min, max));

  Future<void> _pick(BuildContext context) async {
    final sheet = isTime
        ? showTimePickerSheet(context, label, value, min, max)
        : showNumberPickerSheet(
            context,
            label,
            value,
            min,
            max,
            step: format == null ? 1 : step,
            format: format,
          );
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
          RepeatButton(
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
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _text(value),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
              ),
            ),
          ),
          RepeatButton(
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
class RepeatButton extends StatefulWidget {
  const RepeatButton({
    super.key,
    required this.icon,
    required this.enabled,
    required this.onStep,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onStep;

  @override
  State<RepeatButton> createState() => _RepeatButtonState();
}

class _RepeatButtonState extends State<RepeatButton> {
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

Future<int?> showTimePickerSheet(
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

Future<int?> showNumberPickerSheet(
  BuildContext context,
  String title,
  int value,
  int min,
  int max, {
  int step = 1,
  String Function(int)? format,
}) {
  final count = (max - min) ~/ step + 1;
  return _showPickerSheet(
    context,
    title,
    (onChanged) => CupertinoPicker.builder(
      itemExtent: 40,
      scrollController: FixedExtentScrollController(
        initialItem: ((value - min) ~/ step).clamp(0, count - 1),
      ),
      onSelectedItemChanged: (i) => onChanged(min + i * step),
      childCount: count,
      itemBuilder: (context, i) => Center(
        child: Text(format?.call(min + i * step) ?? '${min + i * step}'),
      ),
    ),
    value,
  );
}
