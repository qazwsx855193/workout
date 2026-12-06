import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'service/cloud_backup.dart';
import 'service/workout_controller.dart';
import 'ui/palette.dart';
import 'ui/run_screen.dart';
import 'ui/setup_screen.dart';

const _zhTW = Locale.fromSubtags(
  languageCode: 'zh',
  scriptCode: 'Hant',
  countryCode: 'TW',
);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  runApp(const IntervalTimerApp());
}

class IntervalTimerApp extends StatefulWidget {
  const IntervalTimerApp({super.key});

  @override
  State<IntervalTimerApp> createState() => _IntervalTimerAppState();
}

class _IntervalTimerAppState extends State<IntervalTimerApp>
    with WidgetsBindingObserver {
  final WorkoutController _controller = WorkoutController();
  late final CloudBackup _cloud = CloudBackup(controller: _controller);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.init().then((_) => _cloud.init());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.syncWithService();
    // The settings preview shouldn't keep ticking once the app is left.
    if (state == AppLifecycleState.paused) _controller.stopPreview();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cloud.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '間歇跑',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // Traditional Chinese: localizes built-in widgets (e.g. the timer
      // picker's labels) and makes the engine pick a Traditional Chinese
      // sans-serif font instead of a fallback serif one.
      locale: _zhTW,
      supportedLocales: const [_zhTW],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => switch (_controller.mode) {
          AppMode.setup => SetupScreen(controller: _controller, cloud: _cloud),
          AppMode.running => RunScreen(controller: _controller),
          AppMode.done => DoneScreen(controller: _controller),
        },
      ),
    );
  }
}
