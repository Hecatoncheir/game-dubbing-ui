import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'cli.dart';

const releaseRepository = 'Hecatoncheir/game-dubbing';
final releaseSource = Uri.https(
  'api.github.com',
  '/repos/$releaseRepository/releases/latest',
);

String? releaseAssetName(Abi abi) => switch (abi) {
  Abi.linuxX64 => 'game-dubbing',
  Abi.macosArm64 => 'game-dubbing-macos-arm64',
  Abi.windowsX64 => 'game-dubbing-windows-x86_64.exe',
  _ => null,
};
String get executableName =>
    Platform.isWindows ? 'game-dubbing.exe' : 'game-dubbing';

class ReleaseAsset {
  ReleaseAsset(this.name, this.size, this.digest, this.uri);
  final String name;
  final int size;
  final String digest;
  final Uri uri;

  static final _digestPattern = RegExp(r'^sha256:[0-9a-f]{64}$');

  factory ReleaseAsset.fromJson(
    Json json,
    String tag, {
    String repository = releaseRepository,
  }) {
    final name = string(json['name']);
    final uri = Uri.tryParse(string(json['browser_download_url']));
    final expected = [repository, 'releases', 'download', tag, name].join('/');
    final digest = string(json['digest']);
    final size = integer(json['size']);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.pathSegments.join('/') != expected ||
        !_digestPattern.hasMatch(digest) ||
        size <= 0 ||
        size > 200 << 20) {
      throw CliError('В релизе $tag неполные данные для проверки файла $name');
    }
    return ReleaseAsset(name, size, digest.substring(7), uri);
  }
}

class Release {
  Release(this.tag, this.binary, this.recipes);
  final String tag;
  final ReleaseAsset binary;
  final List<ReleaseAsset> recipes;

  factory Release.fromJson(Json json, String binary) {
    final tag = string(json['tag_name']);
    if (!isReleaseVersion(tag) ||
        json['draft'] == true ||
        json['prerelease'] == true) {
      throw const CliError('GitHub не вернул стабильный релиз CLI');
    }
    final assets = rows(json['assets']);
    final candidate = assets
        .where((item) => item['name'] == binary)
        .firstOrNull;
    if (candidate == null) {
      throw CliError('В релизе $tag нет CLI для этой платформы');
    }
    final recipe = RegExp(r'^[A-Za-z0-9_-]+\.json$');
    return Release(tag, ReleaseAsset.fromJson(candidate, tag), [
      for (final item in assets)
        if (recipe.hasMatch(string(item['name'])))
          ReleaseAsset.fromJson(item, tag),
    ]);
  }
}

class Releases {
  Releases(this.root);
  final Directory root;

  Future<Release> latest() async {
    final binary = releaseAssetName(Abi.current());
    if (binary == null) {
      throw const CliError('GitHub не публикует CLI для этой архитектуры');
    }
    return Release.fromJson(await fetchRelease(releaseSource), binary);
  }

  Future<Directory> download(Release release) async {
    await root.create(recursive: true);
    final stage = await root.createTemp('.download-');
    try {
      await downloadReleaseAsset(
        release.binary,
        File(p.join(stage.path, executableName)),
      );
      if (!Platform.isWindows) {
        final chmod = await Process.run('chmod', [
          '700',
          p.join(stage.path, executableName),
        ]);
        if (chmod.exitCode != 0) {
          throw const CliError('Не удалось сделать CLI исполняемым');
        }
      }
      if (release.recipes.isNotEmpty) {
        final prepare = await Directory(p.join(stage.path, 'prepare')).create();
        for (final recipe in release.recipes) {
          await downloadReleaseAsset(
            recipe,
            File(p.join(prepare.path, recipe.name)),
          );
        }
      }
      return stage;
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    }
  }

  Future<List<String>> installed() async {
    if (!await root.exists()) return [];
    final found = await root
        .list(followLinks: false)
        .where(
          (entity) =>
              entity is Directory && isReleaseVersion(p.basename(entity.path)),
        )
        .toList();
    found.sort(
      (a, b) => compareVersions(p.basename(b.path), p.basename(a.path)),
    );
    return found.map((dir) => p.join(dir.path, executableName)).toList();
  }
}

Future<Json> fetchRelease(Uri source) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(source);
    request.headers.set('Accept', 'application/vnd.github+json');
    request.headers.set('User-Agent', 'Game-Dubbing-Studio');
    final reply = await request.close().timeout(const Duration(seconds: 12));
    if (reply.statusCode != 200) {
      throw CliError('GitHub вернул HTTP ${reply.statusCode}');
    }
    final body = await reply
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 12));
    return jsonDecode(body) as Json;
  } finally {
    client.close(force: true);
  }
}

Future<void> downloadReleaseAsset(ReleaseAsset asset, File file) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    var uri = asset.uri;
    for (var i = 0; i < 5; i++) {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      if (response.statusCode == 200) {
        await writeVerifiedAsset(asset, response, file).timeout(
          const Duration(minutes: 4),
          onTimeout: () {
            client.close(force: true);
            throw CliError('Истекло время загрузки ${asset.name}');
          },
        );
        return;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (!response.isRedirect || location == null) {
        throw CliError(
          'Файл ${asset.name}: GitHub вернул HTTP ${response.statusCode}',
        );
      }
      await response.drain<void>().timeout(const Duration(seconds: 10));
      uri = uri.resolve(location);
      if (uri.scheme != 'https' ||
          uri.hasPort ||
          uri.userInfo.isNotEmpty ||
          !{
            'github.com',
            'release-assets.githubusercontent.com',
            'objects.githubusercontent.com',
          }.contains(uri.host)) {
        throw CliError('Неожиданный адрес загрузки ${asset.name}');
      }
    }
    throw CliError('Слишком много перенаправлений для ${asset.name}');
  } finally {
    client.close(force: true);
  }
}

Future<void> writeVerifiedAsset(
  ReleaseAsset asset,
  Stream<List<int>> body,
  File file,
) async {
  final output = await file.open(mode: FileMode.writeOnly);
  var size = 0;
  try {
    await for (final bytes in body) {
      size += bytes.length;
      if (size > asset.size) {
        throw CliError('Файл ${asset.name} больше указанного в релизе');
      }
      await output.writeFrom(bytes);
    }
    await output.flush();
  } finally {
    await output.close();
  }
  if (size != asset.size ||
      (await sha256.bind(file.openRead()).first).toString() != asset.digest) {
    throw CliError('Контрольная сумма SHA-256 файла ${asset.name} не совпала');
  }
}
