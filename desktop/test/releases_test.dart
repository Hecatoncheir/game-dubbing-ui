import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_dubbing_studio/src/app_updates.dart';
import 'package:game_dubbing_studio/src/cli.dart';
import 'package:game_dubbing_studio/src/releases.dart';
import 'package:path/path.dart' as p;

void main() {
  test('студия выбирает установщик только более свежего стабильного релиза', () {
    const tag = 'v0.10.0';
    const packages = {
      Abi.linuxX64: 'linux-x86_64.run',
      Abi.macosArm64: 'macos-arm64.dmg',
      Abi.windowsX64: 'windows-x64.exe',
    };
    final assets = [
      for (final suffix in packages.values)
        {
          'name': 'Game-Dubbing-Studio-$tag-$suffix',
          'size': 100,
          'digest': 'sha256:${'a' * 64}',
          'browser_download_url':
              'https://github.com/$studioRepository/releases/download/$tag/Game-Dubbing-Studio-$tag-$suffix',
        },
    ];
    final release = {'tag_name': tag, 'assets': assets};
    for (final entry in packages.entries) {
      expect(
        studioUpdate(release, 'v0.9.9', entry.key)?.name,
        'Game-Dubbing-Studio-$tag-${entry.value}',
      );
      expect(studioUpdate(release, tag, entry.key), isNull);
      expect(studioUpdate(release, 'v1.0.0', entry.key), isNull);
    }
    for (final update in [
      {...release, 'prerelease': true},
      {...release, 'assets': <Json>[]},
      {
        ...release,
        'assets': [
          {...assets.first, 'digest': null},
        ],
      },
    ]) {
      expect(
        () => studioUpdate(update, 'v0.9.9', Abi.linuxX64),
        throwsA(isA<CliError>()),
      );
    }
  });

  test('сравнивает версии по числовым частям', () {
    expect(compareVersions('v0.10.0', 'v0.9.9'), greaterThan(0));
    expect(compareVersions('v1.1.0', 'v1.1.0'), 0);
    expect(
      () => compareVersions('v2.0.0-beta', 'v2.0.0'),
      throwsFormatException,
    );
    expect(releaseAssetName(Abi.linuxX64), 'game-dubbing');
    expect(releaseAssetName(Abi.macosArm64), 'game-dubbing-macos-arm64');
    expect(releaseAssetName(Abi.windowsX64), 'game-dubbing-windows-x86_64.exe');
    expect(releaseAssetName(Abi.linuxArm64), isNull);
  });

  test('принимает только файл указанного размера и SHA-256', () async {
    final directory = await Directory.systemTemp.createTemp('studio-release-');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = utf8.encode('версия CLI');
    final asset = ReleaseAsset(
      'game-dubbing',
      bytes.length,
      sha256.convert(bytes).toString(),
      releaseSource,
    );
    final target = File(p.join(directory.path, 'cli'));
    await writeVerifiedAsset(asset, Stream.value(bytes), target);
    expect(await target.readAsBytes(), bytes);
    await expectLater(
      writeVerifiedAsset(
        asset,
        Stream.value(List.filled(bytes.length, 5)),
        target,
      ),
      throwsA(isA<CliError>()),
    );
    await expectLater(
      writeVerifiedAsset(asset, Stream.value([...bytes, 1]), target),
      throwsA(isA<CliError>()),
    );
  });

  test('отвергает посторонний URL и релиз без проверочной суммы', () {
    final valid = <String, dynamic>{
      'name': 'game-dubbing',
      'size': 100,
      'digest': 'sha256:${'a' * 64}',
      'browser_download_url': 'https://github.com/Hecatoncheir/game-dubbing/releases/download/v1.2.3/game-dubbing',
    };
    expect(ReleaseAsset.fromJson(valid, 'v1.2.3').digest.length, 64);
    expect(
      () => ReleaseAsset.fromJson({...valid, 'digest': null}, 'v1.2.3'),
      throwsA(isA<CliError>()),
    );
    expect(
      () => ReleaseAsset.fromJson({
        ...valid,
        'browser_download_url': 'https://example.com/cli',
      }, 'v1.2.3'),
      throwsA(isA<CliError>()),
    );
  });
}
