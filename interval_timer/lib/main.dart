import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'service/workout_controller.dart';
import 'ui/palette.dart';
import 'ui/run_screen.dart';
import 'ui/setup_screen.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.syncWithService();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '間歇跑',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => switch (_controller.mode) {
          AppMode.setup => SetupScreen(controller: _controller),
          AppMode.running => RunScreen(controller: _controller),
          AppMode.done => DoneScreen(controller: _controller),
        },
      ),
    );
  }
}
