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
    this.byDigit = false,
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

  /// Picks hundreds, tens and units on wheels of their own.
  final bool byDigit;

  String _text(int v) => format?.call(v) ?? (isTime ? formatDuration(v) : '$v');

  void _bump(int direction) =>
      onChanged((value + direction * step).clamp(min, max));

  Future<void> _pick(BuildContext context) async {
    final sheet = isTime
        ? showTimePickerSheet(context, label, value, min, max)
        : byDigit
        ? showDigitPickerSheet(context, label, value, min, max)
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
  int initial, {
  (int, int)? range,
}) {
  var current = initial;
  bool valid() => range == null || (current >= range.$1 && current <= range.$2);
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: StatefulBuilder(
          builder: (context, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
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
                  child: builder((v) => setState(() => current = v)),
                ),
              ),
              if (range != null)
                Text(
                  '${range.$1}–${range.$2}',
                  key: const Key('pickerRange'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: valid() ? Palette.muted : Palette.work,
                    fontFeatures: tabular,
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: valid()
                      ? () => Navigator.of(context).pop(current)
                      : null,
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

/// Picks a number up to 299 on a wheel per digit. Numbers outside
/// [min]..[max] can be dialled on the way but not confirmed.
Future<int?> showDigitPickerSheet(
  BuildContext context,
  String title,
  int value,
  int min,
  int max,
) => _showPickerSheet(
  context,
  title,
  (onChanged) => _DigitWheels(initial: value, onChanged: onChanged),
  value,
  range: (min, max),
);

class _DigitWheels extends StatefulWidget {
  const _DigitWheels({required this.initial, required this.onChanged});

  final int initial;
  final ValueChanged<int> onChanged;

  @override
  State<_DigitWheels> createState() => _DigitWheelsState();
}

class _DigitWheelsState extends State<_DigitWheels> {
  /// Digits on each wheel: hundreds go up to 2.
  static const _counts = [3, 10, 10];

  late final List<int> _digits = [
    widget.initial ~/ 100,
    widget.initial ~/ 10 % 10,
    widget.initial % 10,
  ];
  late final _wheels = [
    for (final d in _digits) FixedExtentScrollController(initialItem: d),
  ];

  @override
  void dispose() {
    for (final w in _wheels) {
      w.dispose();
    }
    super.dispose();
  }

  void _set(int place, int digit) {
    _digits[place] = digit;
    widget.onChanged(_digits[0] * 100 + _digits[1] * 10 + _digits[2]);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final (place, count) in _counts.indexed)
        SizedBox(
          width: 84,
          child: CupertinoPicker(
            key: Key('digit$place'),
            itemExtent: 48,
            scrollController: _wheels[place],
            // Tens and units go round, so 9 is one step from 0.
            looping: count == 10,
            selectionOverlay: CupertinoPickerDefaultSelectionOverlay(
              capStartEdge: place == 0,
              capEndEdge: place == _counts.length - 1,
            ),
            onSelectedItemChanged: (i) => _set(place, i),
            children: [
              for (var d = 0; d < count; d++)
                Center(child: Text('$d', style: const TextStyle(fontSize: 30))),
            ],
          ),
        ),
    ],
  );
}
