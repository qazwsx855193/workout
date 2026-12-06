import 'package:flutter/material.dart';

import '../workout/workout_plan.dart';

abstract final class Palette {
  static const background = Color(0xFF0E0F11);
  static const surface = Color(0xFF1A1C20);
  static const surfaceHigh = Color(0xFF25282D);
  static const divider = Color(0xFF2C2F35);
  static const text = Color(0xFFF2F3F5);
  static const muted = Color(0xFF8B9099);
  static const onPhase = Color(0xFF111214);

  static const prep = Color(0xFFFFC53D);
  static const warmup = Color(0xFFFFA928);
  static const work = Color(0xFFFF5B3A);
  static const rest = Color(0xFF3DA9FC);
  static const cooldown = Color(0xFF3DD68C);

  static Color phase(Phase p) => switch (p) {
    Phase.prep => prep,
    Phase.warmup => warmup,
    Phase.work => work,
    Phase.rest => rest,
    Phase.cooldown => cooldown,
  };
}

const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Palette.work,
      brightness: Brightness.dark,
      surface: Palette.background,
      primary: Palette.work,
    ),
    scaffoldBackgroundColor: Palette.background,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: Palette.text,
      displayColor: Palette.text,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.surfaceHigh,
      contentTextStyle: const TextStyle(fontSize: 16, color: Palette.text),
      actionTextColor: Palette.work,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
