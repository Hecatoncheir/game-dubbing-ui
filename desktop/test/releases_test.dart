import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_dubbing_studio/src/cli.dart';
import 'package:game_dubbing_studio/src/releases.dart';
import 'package:path/path.dart' as p;

void main() {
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
