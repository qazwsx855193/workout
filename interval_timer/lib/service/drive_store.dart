import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Where the cloud backup is kept. Replaced in tests.
abstract class CloudStore {
  /// The saved backup, or null when there is none yet.
  Future<Uint8List?> read();

  Future<void> write(Uint8List bytes);
}

/// The access token was refused: get a new one and try again.
class CloudAuthExpired implements Exception {
  const CloudAuthExpired();
}

/// Drive answered with an error, or couldn't be reached.
class CloudStoreError implements Exception {
  const CloudStoreError(this.message);

  final String message;

  @override
  String toString() => 'CloudStoreError: $message';
}

/// One file in the app's hidden folder on the user's Google Drive
/// (the drive.appdata scope): only this app can see it.
class DriveAppDataStore implements CloudStore {
  DriveAppDataStore(this._accessToken, {http.Client? client})
    : _client = client ?? http.Client();

  static const fileName = 'interval-timer-backup.json';
  static const _timeout = Duration(seconds: 30);

  final String _accessToken;
  final http.Client _client;

  Map<String, String> get _auth => {'Authorization': 'Bearer $_accessToken'};

  Future<http.Response> _send(Future<http.Response> request) async {
    final http.Response res;
    try {
      res = await request.timeout(_timeout);
    } catch (e) {
      throw CloudStoreError('$e');
    }
    if (res.statusCode == 401) throw const CloudAuthExpired();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw CloudStoreError('HTTP ${res.statusCode}');
    }
    return res;
  }

  /// The id of the backup file, the newest if there are several.
  Future<String?> _findId() async {
    final res = await _send(
      _client.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'spaces': 'appDataFolder',
          'q': "name = '$fileName' and trashed = false",
          'orderBy': 'modifiedTime desc',
          'fields': 'files(id)',
          'pageSize': '1',
        }),
        headers: _auth,
      ),
    );
    final Object? json;
    try {
      json = jsonDecode(res.body);
    } on FormatException {
      throw const CloudStoreError('bad list response');
    }
    if (json is! Map) throw const CloudStoreError('bad list response');
    final files = json['files'];
    if (files is! List || files.isEmpty) return null;
    final first = files.first;
    final id = first is Map ? first['id'] : null;
    return id is String && id.isNotEmpty ? id : null;
  }

  @override
  Future<Uint8List?> read() async {
    final id = await _findId();
    if (id == null) return null;
    final res = await _send(
      _client.get(
        Uri.https('www.googleapis.com', '/drive/v3/files/$id', {
          'alt': 'media',
        }),
        headers: _auth,
      ),
    );
    return res.bodyBytes;
  }

  @override
  Future<void> write(Uint8List bytes) async {
    final id = await _findId();
    if (id != null) {
      await _send(
        _client.patch(
          Uri.https('www.googleapis.com', '/upload/drive/v3/files/$id', {
            'uploadType': 'media',
          }),
          headers: {..._auth, 'Content-Type': 'application/json'},
          body: bytes,
        ),
      );
      return;
    }
    // Random, so it can't occur inside the backup itself.
    final random = Random.secure();
    final boundary = [
      for (var i = 0; i < 24; i++) random.nextInt(16).toRadixString(16),
    ].join();
    final metadata = jsonEncode({
      'name': fileName,
      'parents': ['appDataFolder'],
    });
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$metadata\r\n'
          '--$boundary\r\n'
          'Content-Type: application/json\r\n\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    await _send(
      _client.post(
        Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
          'uploadType': 'multipart',
        }),
        headers: {
          ..._auth,
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
        body: body.takeBytes(),
      ),
    );
  }
}
