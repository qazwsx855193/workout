import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../workout/backup.dart';
import 'drive_store.dart';
import 'workout_controller.dart';

/// The Google sign-in, behind an interface so tests can fake it.
abstract class CloudAccount {
  Future<void> init();

  /// Interactive sign-in that also grants access to the backup folder.
  /// Returns the account's email; throws [CloudCancelled] if the user backs
  /// out, [CloudSignInError] for anything else.
  Future<String> signIn();

  /// An access token for [email], or null if getting one needs the user
  /// (only possible when [interactive] is false).
  Future<String?> accessToken(String email, {bool interactive = false});

  /// Drops a token the server refused, so the next request gets a new one.
  Future<void> clearToken(String token);

  Future<void> signOut();
}

class CloudCancelled implements Exception {
  const CloudCancelled();
}

class CloudSignInError implements Exception {
  const CloudSignInError(this.message);

  final String message;

  @override
  String toString() => 'CloudSignInError: $message';
}

/// The web client of the Google Cloud project, required by Android's
/// sign-in. Not a secret: Google also checks the app's package name and
/// signing key.
const _serverClientId =
    '13247077167-ulacb9b241vmqvpu33mfa5v10re1qonj.apps.googleusercontent.com';

/// Only the app's own hidden folder on Drive.
const _scopes = ['https://www.googleapis.com/auth/drive.appdata'];

class GoogleCloudAccount implements CloudAccount {
  Future<void>? _init;

  @override
  Future<void> init() => _init ??= GoogleSignIn.instance.initialize(
    serverClientId: _serverClientId,
  );

  @override
  Future<String> signIn() async {
    await init();
    try {
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: _scopes,
      );
      await account.authorizationClient.authorizeScopes(_scopes);
      return account.email;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        throw const CloudCancelled();
      }
      throw CloudSignInError('${e.code.name}: ${e.description}');
    }
  }

  @override
  Future<String?> accessToken(String email, {bool interactive = false}) async {
    await init();
    try {
      // The platform call, to name the account without signing in again.
      final tokens = await GoogleSignInPlatform.instance
          .clientAuthorizationTokensForScopes(
            ClientAuthorizationTokensForScopesParameters(
              request: AuthorizationRequestDetails(
                scopes: _scopes,
                userId: null,
                email: email,
                promptIfUnauthorized: interactive,
              ),
            ),
          );
      return tokens?.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        if (interactive) throw const CloudCancelled();
        return null;
      }
      throw CloudSignInError('${e.code.name}: ${e.description}');
    }
  }

  @override
  Future<void> clearToken(String token) async {
    await init();
    await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(
      accessToken: token,
    );
  }

  @override
  Future<void> signOut() async {
    await init();
    await GoogleSignIn.instance.signOut();
  }
}

enum CloudStatus {
  /// Nothing going on (signed out, or backed up).
  idle,
  working,

  /// Access lapsed: the user has to sign in again.
  needsSignIn,

  /// The last backup didn't go through; it is retried on the next change.
  failed,
}

/// Backs the app's data up to the user's Google Drive: automatically a
/// little after anything changes, and on request. The simplified scheme:
/// - the upload carries this phone's settings and workouts as they are,
///   and its runs joined with the runs already in the cloud;
/// - restoring merges the cloud copy in, like importing a file.
class CloudBackup extends ChangeNotifier {
  CloudBackup({
    required this.controller,
    CloudAccount? account,
    CloudStore Function(String accessToken)? storeFor,
    this.debounce = const Duration(seconds: 10),
  }) : _account = account ?? GoogleCloudAccount(),
       _storeFor = storeFor ?? DriveAppDataStore.new;

  static const _emailKey = 'cloud_email';
  static const _lastBackupKey = 'cloud_last_backup';
  static const _dirtyKey = 'cloud_dirty';

  final WorkoutController controller;
  final CloudAccount _account;
  final CloudStore Function(String) _storeFor;

  /// Wait after a change before uploading, so a burst of edits goes up once.
  final Duration debounce;

  SharedPreferences? _prefs;
  String? _email;
  String? _pendingEmail;
  int? _lastBackupMs;
  CloudStatus _status = CloudStatus.idle;
  bool _dirty = false;
  int _seenVersion = 0;
  Timer? _timer;
  Future<void>? _running;

  String? get email => _email;
  bool get signedIn => _email != null;
  int? get lastBackupMs => _lastBackupMs;
  CloudStatus get status => _status;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _email = _prefs!.getString(_emailKey);
    _lastBackupMs = _prefs!.getInt(_lastBackupKey);
    _dirty = _prefs!.getBool(_dirtyKey) ?? false;
    controller.addListener(_onControllerChanged);
    // Anything saved since launch, such as a run finished in the background.
    _seenVersion = 0;
    _onControllerChanged();
    notifyListeners();
    // A change that didn't get uploaded before the app was closed.
    if (signedIn && _dirty) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final v = controller.dataVersion;
    if (v == _seenVersion) return;
    _seenVersion = v;
    if (!signedIn) return;
    _setDirty(true);
    _schedule();
  }

  void _setDirty(bool value) {
    if (_dirty == value) return;
    _dirty = value;
    _prefs?.setBool(_dirtyKey, value);
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(backUp()));
  }

  void _setStatus(CloudStatus s) {
    if (_status == s) return;
    _status = s;
    notifyListeners();
  }

  /// Starts signing in. If the cloud already holds a backup with anything
  /// in it, returns it and leaves the account unlinked: the caller then
  /// calls [linkWithRestore] or [cancelSignIn], so this phone never uploads
  /// over a backup it hasn't merged. Otherwise the account is linked and
  /// this phone's data backed up right away. Nothing is linked if the
  /// cloud can't be read.
  Future<AppBackup?> signIn() async {
    final email = await _account.signIn();
    _pendingEmail = email;
    final AppBackup? existing;
    try {
      existing = await fetch(interactive: true);
    } catch (_) {
      await cancelSignIn();
      rethrow;
    }
    if (existing != null &&
        (existing.workouts.isNotEmpty || existing.history.isNotEmpty)) {
      return existing;
    }
    await _link(email);
    await backUp(interactive: true);
    return null;
  }

  /// Finishes [signIn] by merging the cloud backup into this phone.
  Future<BackupMerge> linkWithRestore(AppBackup backup) async {
    final email = _pendingEmail;
    if (email == null) throw StateError('no sign-in in progress');
    final merge = controller.importBackup(backup);
    await _link(email);
    unawaited(backUp());
    return merge;
  }

  /// Abandons [signIn] without linking the account.
  Future<void> cancelSignIn() async {
    _pendingEmail = null;
    try {
      await _account.signOut();
    } catch (_) {}
  }

  Future<void> _link(String email) async {
    _pendingEmail = null;
    _email = email;
    _seenVersion = controller.dataVersion;
    await _prefs?.setString(_emailKey, email);
    _setStatus(CloudStatus.idle);
    notifyListeners();
  }

  Future<void> signOut() async {
    _timer?.cancel();
    try {
      await _account.signOut();
    } catch (_) {
      // Forgetting the account locally is what matters.
    }
    _email = null;
    _pendingEmail = null;
    _lastBackupMs = null;
    await _prefs?.remove(_emailKey);
    await _prefs?.remove(_lastBackupKey);
    _setDirty(false);
    _status = CloudStatus.idle;
    notifyListeners();
  }

  /// The backup in the cloud, or null if there is none. Throws when the
  /// cloud can't be read.
  Future<AppBackup?> fetch({bool interactive = false}) async {
    final bytes = await _withStore(interactive, (store) => store.read());
    if (bytes == null) return null;
    final backup = controller.readBackup(bytes);
    if (backup == null) {
      throw const CloudStoreError('not a backup');
    }
    return backup;
  }

  /// Merges the cloud [backup] into this phone; the result is backed up
  /// shortly after, like any change.
  BackupMerge restore(AppBackup backup) => controller.importBackup(backup);

  /// Uploads now. Returns whether it went through; errors are reflected in
  /// [status] rather than thrown, except [CloudCancelled] when
  /// [interactive].
  Future<bool> backUp({bool interactive = false}) async {
    if (!signedIn) return false;
    _timer?.cancel();
    // One upload at a time; a change during one schedules another.
    while (_running != null) {
      await _running;
    }
    final done = Completer<void>();
    _running = done.future;
    _setStatus(CloudStatus.working);
    try {
      await _withStore(interactive, (store) async {
        final local = controller.exportBackup();
        Uint8List? cloud;
        try {
          cloud = await store.read();
        } on CloudStoreError {
          cloud = null;
        }
        final cloudBackup = cloud == null ? null : controller.readBackup(cloud);
        final upload = AppBackup(
          exportedAtMs: local.exportedAtMs,
          config: local.config,
          workouts: local.workouts,
          history: joinHistory(
            local.history,
            cloudBackup?.history ?? const [],
            WorkoutController.maxHistory,
          ),
        );
        await store.write(upload.encode());
      });
      _lastBackupMs = DateTime.now().millisecondsSinceEpoch;
      await _prefs?.setInt(_lastBackupKey, _lastBackupMs!);
      // Changes made while uploading are left for the next round.
      if (controller.dataVersion == _seenVersion) _setDirty(false);
      _setStatus(CloudStatus.idle);
      notifyListeners();
      return true;
    } on _NeedsSignIn {
      _setStatus(CloudStatus.needsSignIn);
      return false;
    } on CloudCancelled {
      _setStatus(CloudStatus.idle);
      if (interactive) rethrow;
      return false;
    } catch (e) {
      debugPrint('CloudBackup: backup failed: $e');
      _setStatus(CloudStatus.failed);
      return false;
    } finally {
      _running = null;
      done.complete();
    }
  }

  /// Runs [task] against the store with a valid token, getting a fresh one
  /// once if the first is refused.
  Future<T> _withStore<T>(
    bool interactive,
    Future<T> Function(CloudStore store) task,
  ) async {
    final email = _pendingEmail ?? _email;
    if (email == null) throw const _NeedsSignIn();
    for (var attempt = 0; ; attempt++) {
      final token = await _account.accessToken(email, interactive: interactive);
      if (token == null) throw const _NeedsSignIn();
      try {
        return await task(_storeFor(token));
      } on CloudAuthExpired {
        await _account.clearToken(token);
        if (attempt >= 1) throw const _NeedsSignIn();
      }
    }
  }
}

class _NeedsSignIn implements Exception {
  const _NeedsSignIn();
}
