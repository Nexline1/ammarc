// Talks to the same Ammarc server as the website. On the web (iPhone home-screen app) it is served by that
// server, so it uses its own origin and the browser keeps the sign-in cookie; on Android it keeps the cookie itself.
import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

final _rand = Random();
const _baked = String.fromEnvironment('AMMARC_URL', defaultValue: 'https://ammarc-d68t.onrender.com');

class AuthError implements Exception {
  @override
  String toString() => 'Sign in first';
}

class ApiError implements Exception {
  ApiError(this.message);
  final String message;
  @override
  String toString() => message;
}

class Api {
  Api._();
  static final Api i = Api._();

  final String base = kIsWeb ? Uri.base.origin : _baked;
  final _http = http.Client();
  String? _cookie;
  VoidCallback? onAuth;

  Future<void> init() async {
    if (!kIsWeb) _cookie = (await SharedPreferences.getInstance()).getString('cookie');
  }

  Uri u(String path) => Uri.parse('$base$path');
  String fileUrl(String file) => '$base/files/$file';
  String abs(String url) => url.startsWith('http') ? url : '$base$url';
  Map<String, String> get cookie => _cookie == null ? {} : {'Cookie': _cookie!};
  /// For pictures: null on the web (the browser sends the cookie itself, and with no headers Flutter lets the
  /// browser load and cache the picture), the cookie on Android.
  Map<String, String>? get imageHeaders => _cookie == null ? null : cookie;
  Map<String, String> _headers({bool json = true}) => {if (json) 'Content-Type': 'application/json', ...cookie};

  dynamic _parse(int status, Uint8List bytes) {
    if (status == 401) {
      onAuth?.call();
      throw AuthError();
    }
    dynamic data;
    try {
      data = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
    } catch (_) {}
    if (status >= 400) throw ApiError((data is Map ? data['error'] as String? : null) ?? 'Request failed ($status)');
    return data;
  }

  Future<dynamic> _send(String method, String path, [Object? body]) async {
    final req = http.Request(method, u(path))..headers.addAll(_headers(json: body != null));
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await _http.send(req));
    return _parse(res.statusCode, res.bodyBytes);
  }

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, Object body) => _send('POST', path, body);
  Future<dynamic> put(String path, Object body) => _send('PUT', path, body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<Uint8List> bytes(String url) async {
    final res = await _http.get(Uri.parse(abs(url)), headers: cookie);
    if (res.statusCode == 401) {
      onAuth?.call();
      throw AuthError();
    }
    if (res.statusCode >= 400) throw ApiError('Image failed to load (${res.statusCode})');
    return res.bodyBytes;
  }

  Future<bool> login(String password) async {
    final res = await _http.post(u('/api/login'), headers: _headers(), body: jsonEncode({'password': password}));
    if (res.statusCode == 429) throw ApiError(jsonDecode(res.body)['error'] as String);
    if (res.statusCode != 200) return false;
    final m = RegExp(r'arm=([a-f0-9]{64})').firstMatch(res.headers['set-cookie'] ?? '');
    if (!kIsWeb && m != null) {
      _cookie = 'arm=${m[1]}';
      await (await SharedPreferences.getInstance()).setString('cookie', _cookie!);
    }
    return true;
  }

  /// Sign out: the server forgets the cookie on this browser; the phone app drops the one it kept.
  Future<void> logout() async {
    await _http.post(u('/api/logout'), headers: _headers()).catchError((_) => http.Response('', 0));
    _cookie = null;
    await (await SharedPreferences.getInstance()).remove('cookie');
  }

  /// A long call the phone may walk away from: start a job on the server, then poll it. Switching apps, a call or a
  /// dropped connection only pauses the polling; the work carries on on the server and is picked up on return.
  Future<dynamic> job(String kind, Map<String, dynamic> body, {String? id, void Function(String b64)? onPartial}) async {
    id ??= newJobId();
    await _retry(() => post('/api/jobs/$kind', {'id': id, 'body': body}));
    try {
      return await poll(id, onPartial: onPartial);
    } on ApiError catch (e) {
      // The server restarted mid-job (a deploy, a crash) and forgot it: start it again once, instead of
      // telling him "interrupted, send it again".
      if (e.message != 'gone') rethrow;
      final again = newJobId();
      await _retry(() => post('/api/jobs/$kind', {'id': again, 'body': body}));
      return poll(again, onPartial: onPartial);
    }
  }

  String newJobId() => 'j${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 30).toRadixString(36)}';

  Future<dynamic> poll(String id, {void Function(String b64)? onPartial}) async {
    var seen = -1;
    final until = DateTime.now().add(const Duration(minutes: 20));
    while (true) {
      final j = await _retry(() => get('/api/jobs/$id?seen=$seen'), until: until) as Map;
      if (j['partial'] is String) onPartial?.call(j['partial'] as String);
      seen = (j['n'] as num).toInt();
      if (j['state'] == 'done') return j['result'];
      if (j['state'] == 'error') throw ApiError(j['error'] as String? ?? 'failed');
      await Future.delayed(const Duration(milliseconds: 1200));
    }
  }

  /// Retries what failed only because the connection did (the app was in the background, no signal);
  /// a real answer from the server, like a 400 or a spend cap, is passed on at once.
  Future<dynamic> _retry(Future<dynamic> Function() f, {DateTime? until}) async {
    until ??= DateTime.now().add(const Duration(minutes: 3));
    for (var wait = 1;; wait = wait >= 8 ? 8 : wait * 2) {
      try {
        return await f();
      } on ApiError {
        rethrow;
      } on AuthError {
        rethrow;
      } catch (_) {
        if (DateTime.now().isAfter(until)) throw ApiError('offline');
        await Future.delayed(Duration(seconds: wait));
      }
    }
  }

  Future<String> upload(Uint8List png) async => (await _retry(() => post('/api/files', {'dataUrl': 'data:image/png;base64,${base64Encode(png)}'})))['file'] as String;

  /// /api/render sends server-sent events: partial previews, then the final image.
  Stream<Map<String, dynamic>> render(Map<String, dynamic> body) async* {
    final req = http.Request('POST', u('/api/render'))
      ..headers.addAll(_headers())
      ..body = jsonEncode(body);
    final res = await _http.send(req);
    if (res.statusCode >= 400) _parse(res.statusCode, await res.stream.toBytes());
    var buf = '';
    await for (final chunk in res.stream.transform(utf8.decoder)) {
      buf += chunk;
      int cut;
      while ((cut = buf.indexOf('\n\n')) >= 0) {
        final line = buf.substring(0, cut).trim();
        buf = buf.substring(cut + 2);
        if (line.startsWith('data: ')) yield jsonDecode(line.substring(6)) as Map<String, dynamic>;
      }
    }
  }

  Future<String> transcribe(Uint8List audio, String mime, String lang) async {
    final res = await _http.post(u('/api/transcribe?lang=$lang'), headers: {'Content-Type': mime, ...cookie}, body: audio);
    return (_parse(res.statusCode, res.bodyBytes) as Map)['text'] as String;
  }
}
