import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_updates.dart';
import 'cli.dart';
import 'jobs.dart';
import 'releases.dart';

enum UpdatePhase { idle, checking, available, downloading, current, error }

class Studio extends ChangeNotifier {
  Studio(this.arguments, {this.supportDirectory, this.releaseClient});
  static const minScale = 70;
  static const defaultScale = 100;
  static const maxScale = 150;
  static const scaleStep = 10;

  final List<String> arguments;
  final Directory? supportDirectory;
  final Releases Function(Directory)? releaseClient;
  late final Directory support;
  late final Releases _releases;
  AppUpdates? appUpdates;
  late final jobs = StudioJobs(_listJobs);
  CliSession? _session;
  Release? _candidate;
  bool _closed = false;
  bool _editing = false;
  int _interfaceScale = defaultScale;
  Future<void> _pendingSave = Future.value();
  bool initialized = false;
  String games = '';
  String fallback = '';
  String _preferred = '';
  String engine = 'omnivoice';
  String device = '';
  int generation = 0;
  String? cliError;
  String? latest;
  String? updateError;
  UpdatePhase update = UpdatePhase.idle;

  bool get connected => _session != null;
  bool get canSaveDubText => _session?.supportsTool('save_dub_text') ?? false;
  String? get version => _session?.version;
  String? get executable => _session?.path;
  bool get busy =>
      update == UpdatePhase.checking || update == UpdatePhase.downloading;
  bool get canInstall => _candidate != null && !busy;
  int get interfaceScale => _interfaceScale;
  File get _settings => File(p.join(support.path, 'settings.json'));

  Future<void> start() async {
    try {
      support = supportDirectory ?? await getApplicationSupportDirectory();
      await support.create(recursive: true);
      final updates = AppUpdates(
        Directory(p.join(support.path, 'app-updates')),
      );
      appUpdates = updates..addListener(_notify);
      unawaited(updates.start());
      final cliDirectory = Directory(p.join(support.path, 'cli'));
      _releases = releaseClient?.call(cliDirectory) ?? Releases(cliDirectory);
      final prefs = await _readSettings();
      games = p.absolute(
        _argument('--games') ??
            prefs['games'] as String? ??
            p.join(support.path, 'Games'),
      );
      fallback = _argument('--cli') ?? prefs['cli'] as String? ?? '';
      if (fallback.isNotEmpty) fallback = p.absolute(fallback);
      _preferred = _argument('--cli') == null
          ? prefs['preferred_cli'] as String? ?? ''
          : fallback;
      engine = prefs['engine'] as String? ?? engine;
      device = prefs['device'] as String? ?? device;
      final scale = prefs['interface_scale'];
      if (scale is int) _interfaceScale = scale.clamp(minScale, maxScale);
      _notify();
      await _save();
      await _connectInitial();
    } catch (error) {
      cliError = '$error';
    } finally {
      initialized = true;
      _notify();
    }
    if (games.isNotEmpty) unawaited(checkUpdates(automatic: true));
  }

  String? _argument(String name) {
    for (var i = 0; i < arguments.length; i++) {
      final item = arguments[i];
      if (item.startsWith('$name=')) return item.substring(name.length + 1);
      if (item == name && i + 1 < arguments.length) return arguments[i + 1];
    }
    return null;
  }

  Future<Json> _readSettings() async {
    if (!await _settings.exists()) return {};
    return jsonDecode(await _settings.readAsString()) as Json;
  }

  Future<void> _save() {
    final next = _pendingSave.then((_) => _writeSettings());
    _pendingSave = next.catchError((Object _) {});
    return next;
  }

  Future<void> _writeSettings() async {
    final temporary = await support.createTemp('.settings-');
    final next = File(p.join(temporary.path, 'settings.json'));
    try {
      await next.writeAsString(
        jsonEncode({
          'games': games,
          'cli': fallback,
          'preferred_cli': _preferred,
          'engine': engine,
          'device': device,
          'interface_scale': interfaceScale,
        }),
        flush: true,
      );
      await next.rename(_settings.path);
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  Future<void> _connectInitial() async {
    final defaultPath = p.join(
      p.dirname(Platform.resolvedExecutable),
      executableName,
    );
    final systemPaths = (Platform.environment['PATH'] ?? '').split(
      Platform.isWindows ? ';' : ':',
    );
    for (final path in {
      if (_preferred.isNotEmpty) _preferred,
      ...await _releases.installed(),
      if (fallback.isNotEmpty) fallback,
      defaultPath,
      for (final dir in systemPaths)
        if (dir.isNotEmpty) p.join(dir, executableName),
    }) {
      if (!await File(path).exists()) continue;
      try {
        _replace(await CliSession.connect(path, games));
        return;
      } catch (error) {
        cliError = '$error';
      }
    }
    cliError ??= 'Укажите путь к CLI или установите его из GitHub';
  }

  void _replace(CliSession next) {
    if (_closed) {
      unawaited(next.close());
      return;
    }
    final previous = _session;
    _session = next;
    cliError = null;
    generation++;
    if (previous != null) unawaited(previous.close(drain: true));
    _notify();
  }

  Future<void> useCli(String path) async {
    if (_editing || busy) {
      throw const CliError('Дождитесь завершения проверки CLI');
    }
    _editing = true;
    try {
      final next = await CliSession.connect(path, games);
      fallback = path;
      _preferred = path;
      _replace(next);
      await _save();
      _candidate = null;
      update = UpdatePhase.idle;
    } finally {
      _editing = false;
      _notify();
    }
    unawaited(checkUpdates(automatic: true));
  }

  Future<void> useGames(String directory) async {
    if (_editing || busy) {
      throw const CliError('Дождитесь завершения проверки CLI');
    }
    _editing = true;
    try {
      final active = _session;
      final next = active == null
          ? null
          : await CliSession.connect(active.path, directory);
      games = directory;
      if (next != null) _replace(next);
      await _save();
    } finally {
      _editing = false;
      _notify();
    }
  }

  Future<void> preferences(String nextEngine, String nextDevice) async {
    engine = nextEngine;
    device = nextDevice;
    _notify();
    await _save();
  }

  Future<void> setInterfaceScale(int percent) async {
    final next = percent.clamp(minScale, maxScale);
    if (!initialized || _closed || next == interfaceScale) return;
    _interfaceScale = next;
    _notify();
    await _save();
  }

  Future<Json> call(String name, [Json arguments = const {}]) async {
    final active = _session;
    if (active == null) {
      throw CliError(cliError ?? 'CLI подключается');
    }
    final label = switch (name) {
      'install_environment' => 'Подготовка окружения',
      'prepare_game' => 'Подготовка профиля',
      'prepare_steam_episode' when arguments['apply'] == true =>
        'Импорт реплик Steam',
      _ => null,
    };
    final result = await (label == null
        ? active.call(name, arguments)
        : jobs.track(label, () => active.call(name, arguments)));
    if (const {'start_job', 'compare_takes', 'stop_job'}.contains(name)) {
      unawaited(jobs.refresh());
    }
    return result;
  }

  Future<List<Json>> _listJobs(String game) async {
    final active = _session;
    if (active == null) throw const CliError('CLI подключается');
    final result = await active.call('list_jobs', {
      'game': game,
    }, const Duration(seconds: 5));
    return rows(result['jobs']);
  }

  Future<void> checkUpdates({bool automatic = false}) async {
    if (busy || _editing || !initialized || games.isEmpty) return;
    update = UpdatePhase.checking;
    updateError = null;
    _candidate = null;
    _notify();
    try {
      final release = await _releases.latest();
      if (_closed) return;
      latest = release.tag;
      final current = version;
      if (current != null &&
          compareVersions(release.tag, current.split('-').first) <= 0) {
        update = UpdatePhase.current;
      } else {
        _candidate = release;
        update = UpdatePhase.available;
        if (automatic && (current != null || !connected)) {
          await installUpdate();
        }
      }
    } catch (error) {
      updateError = '$error';
      update = UpdatePhase.error;
    }
    _notify();
  }

  Future<void> installUpdate() async {
    final release = _candidate;
    if (release == null || busy || _editing) return;
    update = UpdatePhase.downloading;
    updateError = null;
    _notify();
    Directory? staged;
    try {
      final directory = Directory(p.join(_releases.root.path, release.tag));
      final installed = p.join(directory.path, executableName);
      if (!await File(installed).exists()) {
        staged = await _releases.download(release);
        final probe = await CliSession.connect(
          p.join(staged.path, executableName),
          games,
        );
        final reported = probe.version;
        await probe.close();
        if (reported != release.tag) {
          throw CliError('CLI из релиза ${release.tag} сообщает другую версию');
        }
        try {
          await staged.rename(directory.path);
          staged = null;
        } on FileSystemException {
          if (!await File(installed).exists()) rethrow;
        }
      }
      if (_closed) return;
      final next = await CliSession.connect(installed, games);
      if (next.version != release.tag) {
        await next.close();
        throw CliError('CLI из релиза ${release.tag} сообщает другую версию');
      }
      _preferred = next.path;
      _replace(next);
      _candidate = null;
      update = UpdatePhase.current;
      await _save();
    } catch (error) {
      updateError = 'Не удалось подключить ${release.tag}. $error';
      update = UpdatePhase.error;
    } finally {
      if (staged != null && await staged.exists()) {
        await staged.delete(recursive: true);
      }
      _notify();
    }
  }

  Future<void> renderWav({
    required String input,
    required String output,
    required String text,
    required String engine,
    required String device,
    String english = '',
    String? previous,
    String intonation = '',
    String piperVoice = '',
  }) async {
    final active = _session;
    if (active == null) throw const CliError('Подключите CLI');
    final result = await jobs.track(
      'Озвучка отдельного WAV',
      () => Process.run(active.path, [
        '--tts=$engine',
        if (device.isNotEmpty) '--device=$device',
        input,
        output,
        '--text=$text',
        if (english.isNotEmpty) '--english=$english',
        if (previous != null) '--previous=$previous',
        if (engine == 'piper' && piperVoice.isNotEmpty)
          '--piper-voice=$piperVoice',
        if (intonation.isNotEmpty) '--$intonation',
      ], workingDirectory: p.dirname(active.path)),
    );
    if (result.exitCode != 0) {
      final message = (result.stderr as String).trim();
      throw CliError(
        message.isEmpty ? 'Ошибка обработки WAV (${result.exitCode})' : message,
      );
    }
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> shutdown() async {
    _closed = true;
    appUpdates?.stop();
    jobs.stop();
    await _session?.close();
    await _pendingSave;
  }
}
