import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'cli.dart';
import 'releases.dart';

const studioVersion = String.fromEnvironment('STUDIO_RELEASE_VERSION');
const studioRepository = 'Hecatoncheir/game-dubbing-ui';
final studioReleaseSource = Uri.https(
  'api.github.com',
  '/repos/$studioRepository/releases/latest',
);

enum AppUpdatePhase {
  unavailable,
  idle,
  checking,
  current,
  downloading,
  ready,
  error,
}

ReleaseAsset? studioUpdate(Json json, String version, Abi abi) {
  final tag = string(json['tag_name']);
  if (!isReleaseVersion(tag) ||
      json['draft'] == true ||
      json['prerelease'] == true) {
    throw const CliError('GitHub не вернул стабильный релиз студии');
  }
  if (compareVersions(tag, version) <= 0) return null;
  final suffix = switch (abi) {
    Abi.linuxX64 => 'linux-x86_64.run',
    Abi.macosArm64 => 'macos-arm64.dmg',
    Abi.windowsX64 => 'windows-x64.exe',
    _ => throw const CliError('Для этой архитектуры нет обновлений студии'),
  };
  final name = 'Game-Dubbing-Studio-$tag-$suffix';
  final asset = rows(json['assets'])
      .where((item) => item['name'] == name)
      .firstOrNull;
  if (asset == null) throw CliError('В релизе $tag нет установщика $name');
  return ReleaseAsset.fromJson(asset, tag, repository: studioRepository);
}

class AppUpdates extends ChangeNotifier {
  AppUpdates(this.root);
  final Directory root;

  Timer? _timer;
  bool _closed = false;
  (File, Directory)? _installation;
  AppUpdatePhase phase = AppUpdatePhase.unavailable;
  String? nextVersion;
  String? error;
  String? installError;

  bool get busy =>
      phase == AppUpdatePhase.checking || phase == AppUpdatePhase.downloading;
  bool get canCheck =>
      _installation != null && !busy && phase != AppUpdatePhase.ready;

  Future<void> start() async {
    if (!isReleaseVersion(studioVersion) || _closed) return;
    try {
      _installation = await _installedApp();
      if (_installation == null || _closed) return;
      phase = AppUpdatePhase.idle;
      await _readResult();
      if (_closed) return;
      _timer = Timer.periodic(
        const Duration(hours: 4),
        (_) => unawaited(check()),
      );
      await check();
    } catch (failure) {
      _set(AppUpdatePhase.error, '$failure');
    }
  }

  Future<void> check() async {
    final installation = _installation;
    if (!canCheck || installation == null || _closed) return;
    _set(AppUpdatePhase.checking);
    Directory? stage;
    try {
      final json = await fetchRelease(studioReleaseSource);
      if (_closed) return;
      final asset = studioUpdate(json, studioVersion, Abi.current());
      if (asset == null) {
        _set(AppUpdatePhase.current);
        return;
      }
      nextVersion = string(json['tag_name']);
      _set(AppUpdatePhase.downloading);
      await root.create(recursive: true);
      stage = await root.createTemp('update-');
      final archive = File(p.join(stage.path, asset.name));
      await downloadReleaseAsset(asset, archive);
      if (_closed) return;

      final (helper, target) = installation;
      final stagedHelper = await helper.copy(
        p.join(stage.path, p.basename(helper.path)),
      );
      if (!Platform.isWindows) {
        final chmod = await Process.run('/bin/chmod', [
          '700',
          stagedHelper.path,
        ]);
        if (chmod.exitCode != 0) {
          throw const CliError('Не удалось подготовить программу обновления');
        }
      }
      final plan = File(p.join(stage.path, 'plan.json'));
      await plan.writeAsString(
        jsonEncode({
          'pid': pid,
          'current': studioVersion,
          'version': nextVersion,
          'target': target.path,
          'archive': asset.name,
          'sha256': asset.digest,
          'size': asset.size,
        }),
        flush: true,
      );
      if (_closed) return;
      await Process.start(stagedHelper.path, [
        plan.path,
      ], mode: ProcessStartMode.detached);
      stage = null;
      installError = null;
      _set(AppUpdatePhase.ready);
    } catch (failure) {
      _set(AppUpdatePhase.error, '$failure');
    } finally {
      if (stage != null) await _delete(stage);
    }
  }

  Future<(File, Directory)?> _installedApp() async {
    final executable = File(Platform.resolvedExecutable);
    final directory = executable.parent;
    var target = directory;
    var helpers = directory;
    switch (Abi.current()) {
      case Abi.linuxX64:
        final data = Platform.environment['XDG_DATA_HOME'];
        final home = Platform.environment['HOME'];
        if ((data == null || data.isEmpty) && home == null) return null;
        final base = data == null || data.isEmpty
            ? p.join(home!, '.local', 'share')
            : data;
        target = Directory(p.join(base, 'game-dubbing-studio', 'current'))
            .absolute;
        if (!await target.exists() ||
            await target.resolveSymbolicLinks() !=
                await directory.resolveSymbolicLinks()) {
          return null;
        }
      case Abi.macosArm64:
        target = directory.parent.parent;
        if (!target.path.endsWith('.app') ||
            target.path.startsWith('/Volumes/') ||
            p.split(target.path).contains('AppTranslocation')) {
          return null;
        }
        helpers = Directory(p.join(target.path, 'Contents', 'Helpers'));
      case Abi.windowsX64:
        if (!await directory
            .list(followLinks: false)
            .any(
              (entry) =>
                  entry is File &&
                  RegExp(
                    r'^unins[0-9]+\.exe$',
                    caseSensitive: false,
                  ).hasMatch(p.basename(entry.path)),
            )) {
          return null;
        }
      default:
        return null;
    }
    final helper = File(
      p.join(
        helpers.path,
        Platform.isWindows ? 'studio-updater.exe' : 'studio-updater',
      ),
    );
    final marks = Platform.isMacOS
        ? p.join(target.path, 'Contents', 'Resources')
        : helpers.path;
    final marker = File(p.join(marks, 'studio-release.txt'));
    if (!await helper.exists() ||
        !await marker.exists() ||
        (await marker.readAsString()).trim() != studioVersion) {
      return null;
    }
    return (helper, target);
  }

  Future<void> _readResult() async {
    if (!await root.exists()) return;
    final result = File(p.join(root.path, 'result.json'));
    if (await result.exists()) {
      final record = jsonDecode(await result.readAsString()) as Json;
      if (string(record['current']) == studioVersion) {
        final message = string(record['error']);
        if (message.isNotEmpty) installError = message;
      }
    }
    await for (final entity in root.list(followLinks: false)) {
      if (entity is Directory &&
          p.basename(entity.path).startsWith('update-') &&
          await File(p.join(entity.path, 'finished')).exists()) {
        await _delete(entity);
      }
    }
  }

  Future<void> _delete(Directory directory) async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Windows удерживает исполняемый файл до завершения процесса.
    }
  }

  void _set(AppUpdatePhase value, [String? message]) {
    if (_closed) return;
    phase = value;
    error = message;
    notifyListeners();
  }

  void stop() {
    _closed = true;
    _timer?.cancel();
  }
}
