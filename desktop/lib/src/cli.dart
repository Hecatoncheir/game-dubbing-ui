import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

typedef Json = Map<String, dynamic>;

List<Json> rows(Object? value) => (value as List?)?.cast<Json>() ?? const [];
String string(Object? value) => value is String ? value : '';
int integer(Object? value) => value is num ? value.toInt() : 0;

const requiredTools = {
  'list_games',
  'get_profile_status',
  'search_lines',
  'get_line',
  'list_review',
  'compare_takes',
  'select_take',
  'get_audio',
  'list_dub_folders',
  'estimate_redub_folders',
  'start_job',
  'list_jobs',
  'get_job',
  'stop_job',
  'list_engines',
  'get_environment',
  'install_environment',
  'remove_engine',
  'list_preparations',
  'prepare_game',
  'list_steam_games',
  'inspect_steam_game',
  'prepare_steam_episode',
};

class CliError implements Exception {
  const CliError(this.message);
  final String message;
  @override
  String toString() => message;
}

class CliSession {
  CliSession._(this.path, this._process) {
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _receive,
          onError: _finish,
          onDone: () => _finish(const CliError('CLI завершил работу')),
        );
    _process.stderr.listen(stderr.add);
  }

  final String path;
  final Process _process;
  final _pending = <int, Completer<Json>>{};
  final _toolNames = <String>{};
  final _terminated = Completer<void>();
  int _next = 0;
  bool _closing = false;
  String? version;
  bool supportsTool(String name) => _toolNames.contains(name);

  static Future<CliSession> connect(String path, String games) async {
    final absolute = p.absolute(path);
    final process = await Process.start(absolute, [
      'mcp',
      '--games',
      games,
    ], workingDirectory: p.dirname(absolute));
    final session = CliSession._(absolute, process);
    try {
      final result = await session
          ._request('initialize', {
            'protocolVersion': '2025-11-25',
            'capabilities': <String, dynamic>{},
            'clientInfo': {'name': 'game-dubbing-studio', 'version': '0.1.0'},
          })
          .timeout(const Duration(seconds: 10));
      if ((result['serverInfo'] as Json)['name'] != 'game-dubbing') {
        throw const CliError('Программа не представилась как game-dubbing');
      }
      session._send({'method': 'notifications/initialized'});
      await session._checkTools().timeout(const Duration(seconds: 10));
      session.version = await cliVersion(absolute);
      return session;
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  Future<void> _checkTools() async {
    String? cursor;
    do {
      final page = await _request('tools/list', {'cursor': ?cursor});
      _toolNames.addAll(
        rows(page['tools']).map((item) => string(item['name'])),
      );
      cursor = page['nextCursor'] as String?;
    } while (cursor != null);
    final missing = requiredTools.difference(_toolNames);
    if (missing.isNotEmpty) {
      throw CliError(
        'CLI не поддерживает API студии (например, ${missing.first})',
      );
    }
  }

  Future<Json> call(
    String name, [
    Json arguments = const {},
    Duration? timeout,
  ]) async {
    final result = await _request('tools/call', {
      'name': name,
      'arguments': arguments,
    }, timeout: timeout);
    final content = rows(result['content']);
    final message = content.isNotEmpty ? string(content.first['text']) : '';
    if (result['isError'] == true) {
      throw CliError(
        message.isEmpty ? 'Операция CLI завершилась с ошибкой' : message,
      );
    }
    if (result['structuredContent'] case final Json data) return data;
    if (name == 'get_audio') return {'path': message};
    if (message.isNotEmpty) return jsonDecode(message) as Json;
    return {};
  }

  void _send(Json message) {
    _process.stdin.writeln(jsonEncode({'jsonrpc': '2.0', ...message}));
  }

  Future<Json> _request(String method, Json params, {Duration? timeout}) async {
    if (_closing || _terminated.isCompleted) {
      throw const CliError('Соединение с CLI закрыто');
    }
    final id = ++_next;
    final result = Completer<Json>();
    _pending[id] = result;
    final timer = timeout == null
        ? null
        : Timer(timeout, () {
            if (!result.isCompleted) {
              result.completeError(const CliError('CLI не ответил вовремя'));
            }
          });
    try {
      _send({'id': id, 'method': method, 'params': params});
      return await result.future;
    } finally {
      timer?.cancel();
      _pending.remove(id);
    }
  }

  void _receive(String line) {
    try {
      final response = jsonDecode(line) as Json;
      final id = response['id'];
      final pending = _pending[id];
      if (pending == null || pending.isCompleted) return;
      if (response['error'] case final Json error) {
        pending.completeError(CliError(string(error['message'])));
      } else {
        pending.complete(response['result'] as Json? ?? {});
      }
    } catch (error) {
      _finish(CliError('Некорректный ответ CLI: $error'));
      _process.kill();
    }
  }

  void _finish([Object error = const CliError('Соединение с CLI завершено')]) {
    if (_terminated.isCompleted) return;
    _terminated.complete();
    for (final request in _pending.values) {
      if (!request.isCompleted) request.completeError(error);
    }
  }

  Future<void> close({bool drain = false}) async {
    _closing = true;
    if (drain) {
      await Future.wait(
        _pending.values.map(
          (it) => it.future.then<void>((_) {}, onError: (Object _) {}),
        ),
      );
    }
    await _process.stdin.close();
    try {
      await _process.exitCode.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      _process.kill();
    }
    _finish();
  }
}

final _versionPattern = RegExp(r'^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$');
bool isReleaseVersion(String value) => _versionPattern.hasMatch(value);
int compareVersions(String a, String b) {
  final left = _versionPattern.firstMatch(a);
  final right = _versionPattern.firstMatch(b);
  if (left == null || right == null) {
    throw const FormatException('Ожидалась версия vX.Y.Z');
  }
  for (var i = 1; i <= 3; i++) {
    final order = BigInt.parse(left[i]!).compareTo(BigInt.parse(right[i]!));
    if (order != 0) return order;
  }
  return 0;
}

Future<String?> cliVersion(String path) async {
  final process = await Process.start(path, ['--version']);
  final output = process.stdout.transform(utf8.decoder).join();
  final error = process.stderr.drain<void>();
  try {
    final code = await process.exitCode.timeout(const Duration(seconds: 4));
    await error;
    final reply = (await output).trim();
    if (code != 0 || !reply.startsWith('game-dubbing ')) return null;
    final version = reply.substring('game-dubbing '.length);
    return isReleaseVersion(version) ||
            (version.endsWith('-dev') &&
                isReleaseVersion(version.split('-').first))
        ? version
        : null;
  } on TimeoutException {
    process.kill();
    return null;
  }
}
