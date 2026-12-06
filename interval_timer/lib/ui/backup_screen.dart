import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/workout_controller.dart';
import '../workout/backup.dart';
import 'controls.dart';
import 'palette.dart';

/// Where backup files go to and come from. Replaced in tests.
abstract class BackupFiles {
  /// Lets the user save [bytes]; false if they cancelled.
  Future<bool> save(String fileName, Uint8List bytes);

  /// Lets the user pick a file: its bytes, or null if they cancelled.
  /// Throws [BackupTooLarge] for a file over [AppBackup.maxBytes].
  Future<Uint8List?> pick();
}

class BackupTooLarge implements Exception {
  const BackupTooLarge();
}

/// Uses the system's file dialogs, so the file can go to Downloads, Google
/// Drive or anywhere else the phone offers.
class SystemBackupFiles implements BackupFiles {
  const SystemBackupFiles();

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
    );
    return uri != null;
  }

  @override
  Future<Uint8List?> pick() async {
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    final length = await file.length();
    if (length != null && length > AppBackup.maxBytes) {
      throw const BackupTooLarge();
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > AppBackup.maxBytes) throw const BackupTooLarge();
    return bytes;
  }
}

/// "interval-timer-2026-12-06.json".
String backupFileName(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'interval-timer-${t.year}-${two(t.month)}-${two(t.day)}.json';
}

class BackupScreen extends StatefulWidget {
  const BackupScreen({
    super.key,
    required this.controller,
    this.files = const SystemBackupFiles(),
  });

  final WorkoutController controller;
  final BackupFiles files;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('backupMessage'),
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          content: Text(text),
        ),
      );
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run(() async {
    final backup = widget.controller.exportBackup();
    final bool saved;
    try {
      saved = await widget.files.save(
        backupFileName(DateTime.now()),
        backup.encode(),
      );
    } catch (_) {
      _say('匯出失敗');
      return;
    }
    if (saved) _say('已匯出');
  });

  Future<void> _import() => _run(() async {
    final Uint8List? bytes;
    try {
      bytes = await widget.files.pick();
    } on BackupTooLarge {
      _say('不是這個 App 的備份檔');
      return;
    } catch (_) {
      _say('無法讀取檔案');
      return;
    }
    if (bytes == null) return;
    final backup = widget.controller.readBackup(bytes);
    if (backup == null) {
      _say('不是這個 App 的備份檔');
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.surface,
        title: const Text('匯入這個備份？'),
        content: Text(
          '${backup.workouts.length} 份課表、${backup.history.length} 筆紀錄\n'
          '基本間歇的設定會換成備份裡的',
          style: const TextStyle(color: Palette.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消', style: TextStyle(color: Palette.muted)),
          ),
          TextButton(
            key: const Key('confirmImport'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('匯入', style: TextStyle(color: Palette.work)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final merge = widget.controller.importBackup(backup);
    _say(importSummary(merge));
  });

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Palette.background,
          title: const Text('資料備份'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            AppCard(
              child: Column(
                children: [
                  _ActionRow(
                    key: const Key('exportBackup'),
                    icon: Icons.file_upload_outlined,
                    title: '匯出到檔案',
                    subtitle: '課表、紀錄和基本間歇設定',
                    onTap: _busy ? null : _export,
                  ),
                  const RowDivider(),
                  _ActionRow(
                    key: const Key('importBackup'),
                    icon: Icons.file_download_outlined,
                    title: '從檔案匯入',
                    subtitle: '加進現有的課表和紀錄，不會刪除',
                    onTap: _busy ? null : _import,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "已匯入 2 份課表、15 筆紀錄" and the like.
String importSummary(BackupMerge m) {
  final workouts = m.workoutsAdded + m.workoutsUpdated;
  final parts = [
    if (workouts > 0) '$workouts 份課表',
    if (m.runsAdded > 0) '${m.runsAdded} 筆紀錄',
  ];
  final text = parts.isEmpty ? '沒有新的課表或紀錄' : '已匯入 ${parts.join('、')}';
  return m.workoutsSkipped > 0 ? '$text，課表已滿，略過 ${m.workoutsSkipped} 份' : text;
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        child: Row(
          children: [
            Icon(icon, color: Palette.muted),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 13, color: Palette.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
