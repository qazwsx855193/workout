import 'package:flutter/material.dart';

import '../workout/blocks.dart';
import 'palette.dart';

/// Asks for a workout name, starting from [initial] with all of it
/// selected so typing replaces it. Returns the trimmed name, or null if
/// cancelled. Names in [taken] can't be used.
Future<String?> askWorkoutName(
  BuildContext context, {
  required String title,
  required String initial,
  Set<String> taken = const {},
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(title: title, initial: initial, taken: taken),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.taken,
  });

  final String title;
  final String initial;
  final Set<String> taken;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _field =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initial.length,
        );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String get _name => _field.text.trim();
  bool get _isTaken => widget.taken.contains(_name);
  bool get _canSave => _name.isNotEmpty && !_isTaken;

  void _submit() {
    if (_canSave) Navigator.of(context).pop(_name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Palette.surface,
      title: Text(widget.title),
      content: TextField(
        key: const Key('workoutName'),
        controller: _field,
        autofocus: true,
        maxLength: CustomWorkout.maxNameLength,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(errorText: _isTaken ? '已經有同名的課表' : null),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消', style: TextStyle(color: Palette.muted)),
        ),
        TextButton(
          key: const Key('saveName'),
          onPressed: _canSave ? _submit : null,
          child: const Text('儲存'),
        ),
      ],
    );
  }
}
