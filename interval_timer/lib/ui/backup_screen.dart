import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/cloud_backup.dart';
import '../service/workout_controller.dart';
import '../workout/backup.dart';
import '../workout/run_record.dart';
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
    this.cloud,
    this.files = const SystemBackupFiles(),
  });

  final WorkoutController controller;

  /// Google Drive backup; the section is left out without one.
  final CloudBackup? cloud;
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

  /// Asks before merging [backup] in.
  Future<bool> _confirm(String title, String action, AppBackup backup) async {
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.surface,
        title: Text(title),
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
            child: Text(action, style: const TextStyle(color: Palette.work)),
          ),
        ],
      ),
    );
    return ok == true;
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
    if (!await _confirm('匯入這個備份？', '匯入', backup)) return;
    final merge = widget.controller.importBackup(backup);
    _say(importSummary(merge));
  });

  Future<void> _signIn(CloudBackup cloud) => _run(() async {
    final AppBackup? existing;
    try {
      existing = await cloud.signIn();
    } on CloudCancelled {
      return;
    } on CloudSignInError catch (e) {
      debugPrint('Backup: sign-in failed: $e');
      _say('無法登入 Google');
      return;
    } catch (e) {
      debugPrint('Backup: cloud unreachable: $e');
      _say('無法連線到雲端');
      return;
    }
    if (existing == null) {
      _say(cloud.status == CloudStatus.idle ? '已備份' : '備份失敗');
      return;
    }
    if (!await _confirm('雲端有備份，加進這支手機？', '加進來', existing)) {
      await cloud.cancelSignIn();
      return;
    }
    _say(importSummary(await cloud.linkWithRestore(existing)));
  });

  Future<void> _backUpNow(CloudBackup cloud) => _run(() async {
    try {
      final ok = await cloud.backUp(interactive: true);
      _say(ok ? '已備份' : '備份失敗');
    } on CloudCancelled {
      return;
    }
  });

  Future<void> _restoreFromCloud(CloudBackup cloud) => _run(() async {
    final AppBackup? backup;
    try {
      backup = await cloud.fetch(interactive: true);
    } on CloudCancelled {
      return;
    } catch (e) {
      debugPrint('Backup: cloud unreachable: $e');
      _say('無法連線到雲端');
      return;
    }
    if (backup == null) {
      _say('雲端還沒有備份');
      return;
    }
    if (!await _confirm('從雲端還原？', '還原', backup)) return;
    _say(importSummary(cloud.restore(backup)));
  });

  Future<void> _signOut(CloudBackup cloud) => _run(() async {
    await cloud.signOut();
    _say('已登出，雲端的備份會保留');
  });

  Widget _cloudCard(CloudBackup cloud) {
    if (!cloud.signedIn) {
      return AppCard(
        child: _ActionRow(
          key: const Key('cloudSignIn'),
          icon: Icons.cloud_outlined,
          title: '用 Google 帳號備份',
          subtitle: '自動備份到你的 Google 雲端硬碟',
          onTap: _busy ? null : () => _signIn(cloud),
        ),
      );
    }
    final last = cloud.lastBackupMs;
    final status = switch (cloud.status) {
      CloudStatus.working => '備份中…',
      CloudStatus.needsSignIn => '需要重新登入',
      CloudStatus.failed => '備份失敗，有變更時會再試',
      CloudStatus.idle => last == null ? '尚未備份' : '上次備份 ${formatRunDate(last)}',
    };
    final needsSignIn = cloud.status == CloudStatus.needsSignIn;
    return AppCard(
      child: Column(
        children: [
          _ActionRow(
            key: const Key('cloudAccount'),
            icon: needsSignIn
                ? Icons.cloud_off_outlined
                : Icons.cloud_done_outlined,
            title: cloud.email!,
            subtitle: status,
            subtitleColor: needsSignIn || cloud.status == CloudStatus.failed
                ? Palette.work
                : null,
            onTap: null,
          ),
          const RowDivider(),
          _ActionRow(
            key: const Key('cloudBackUpNow'),
            icon: needsSignIn ? Icons.login : Icons.cloud_upload_outlined,
            title: needsSignIn ? '重新登入' : '立即備份',
            onTap: _busy ? null : () => _backUpNow(cloud),
          ),
          const RowDivider(),
          _ActionRow(
            key: const Key('cloudRestore'),
            icon: Icons.cloud_download_outlined,
            title: '從雲端還原',
            onTap: _busy ? null : () => _restoreFromCloud(cloud),
          ),
          const RowDivider(),
          _ActionRow(
            key: const Key('cloudSignOut'),
            icon: Icons.logout,
            title: '登出',
            onTap: _busy ? null : () => _signOut(cloud),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cloud = widget.cloud;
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
            if (cloud != null) ...[
              ListenableBuilder(
                listenable: cloud,
                builder: (context, _) => _cloudCard(cloud),
              ),
              const SizedBox(height: 16),
            ],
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
    this.subtitle,
    this.subtitleColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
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
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 13,
                        color: subtitleColor ?? Palette.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
