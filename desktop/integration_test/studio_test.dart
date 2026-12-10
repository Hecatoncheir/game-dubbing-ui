import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_dubbing_studio/main.dart';
import 'package:game_dubbing_studio/src/releases.dart';
import 'package:game_dubbing_studio/src/studio.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show DropdownMenuItem;
import 'package:path/path.dart' as p;

import 'dart:ui' show ImageByteFormat;

const cli = String.fromEnvironment('STUDIO_TEST_CLI');
const nextCli = String.fromEnvironment('STUDIO_TEST_NEXT_CLI');
const brokenCli = String.fromEnvironment('STUDIO_TEST_BROKEN_CLI');
const screenshot = String.fromEnvironment('STUDIO_TEST_SCREENSHOT');
const synthesisGames = String.fromEnvironment('STUDIO_TEST_SYNTHESIS_GAMES');

Future<void> waitFor(
  WidgetTester tester,
  Finder target, {
  int tries = 80,
}) async {
  for (var i = 0; i < tries; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (target.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(target, findsWidgets);
}

class TestRelease extends Releases {
  TestRelease(super.root, this.binary, this.tag);
  final String Function() binary, tag;

  @override
  Future<Release> latest() async {
    final file = File(binary());
    final digest = (await sha256.bind(file.openRead()).first).toString();
    return Release(
      tag(),
      ReleaseAsset(executableName, await file.length(), digest, releaseSource),
      const [],
    );
  }

  @override
  Future<Directory> download(Release release) async {
    await root.create(recursive: true);
    final stage = await root.createTemp('mock-download-');
    final target = File(p.join(stage.path, executableName));
    await writeVerifiedAsset(release.binary, File(binary()).openRead(), target);
    if (!Platform.isWindows) {
      final result = await Process.run('chmod', ['700', target.path]);
      expect(result.exitCode, 0);
    }
    return stage;
  }
}

Future<void> pick(WidgetTester tester, String title, String option) async {
  await tester.tap(find.text(title).hitTestable());
  await tester.pumpAndSettle();
  final choice = find.descendant(
    of: find.byType(DropdownMenuItem<String>),
    matching: find.text(option),
  );
  if (choice.hitTestable().evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      choice,
      60,
      scrollable: find.byType(Scrollable).hitTestable().last,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(choice.hitTestable().last);
  await tester.pumpAndSettle();
}

Future<void> fixture(Directory root) async {
  final game = p.join(root.path, 'Games', 'Example');
  Future<void> put(String name, List<int> data) async {
    final file = File(p.join(game, name));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data);
  }

  await Directory(game).create(recursive: true);
  await File(p.join(game, 'spec.yaml')).writeAsString('''version: 1
game: Проверка студии
source_language: en
lines:
  - {id: episode-01/one, character: robert}
  - {id: episode-02/two, character: ida}
package:
  archive: example.zip
  files:
    - {format: wav, target: Audio/one.wav, line: episode-01/one}
    - {format: wav, target: Audio/two.wav, line: episode-02/two}
''');
  final samples = 24000;
  final wav = ByteData(44 + samples * 2);
  void marker(int offset, String name) {
    for (final (i, code) in name.codeUnits.indexed) {
      wav.setUint8(offset + i, code);
    }
  }

  marker(0, 'RIFF');
  wav.setUint32(4, wav.lengthInBytes - 8, Endian.little);
  marker(8, 'WAVE');
  marker(12, 'fmt ');
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little);
  wav.setUint16(22, 1, Endian.little);
  wav.setUint32(24, 8000, Endian.little);
  wav.setUint32(28, 16000, Endian.little);
  wav.setUint16(32, 2, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  marker(36, 'data');
  wav.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    wav.setInt16(
      44 + i * 2,
      (1600 * math.sin(i * 2 * math.pi * 140 / 8000)).round(),
      Endian.little,
    );
  }
  for (final id in ['episode-01/one', 'episode-02/two']) {
    await put('original/$id.wav', wav.buffer.asUint8List());
    await put('translate/$id.wav', wav.buffer.asUint8List());
    final prepared = File(p.join(game, 'translate_text_for_dub', '$id.txt'));
    await prepared.parent.create(recursive: true);
    await prepared.writeAsString(
      id.startsWith('episode-01') ? 'Собер+итесь.' : 'Идём домой.',
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('сохранение текста обновляет совпадающую реплику персонажа', (
    tester,
  ) async {
    final temp = await Directory.systemTemp.createTemp('studio-linked-dubs-');
    final studio = Studio(
      ['--cli=$cli', '--games=${p.join(temp.path, 'Games')}'],
      supportDirectory: Directory(p.join(temp.path, 'settings')),
      releaseClient: (dir) => TestRelease(dir, () => cli, () => 'v0.39.2'),
    );
    addTearDown(() async {
      await studio.shutdown();
      await temp.delete(recursive: true);
    });
    await fixture(temp);
    final profile = p.join(temp.path, 'Games', 'Example');
    final spec = File(p.join(profile, 'spec.yaml'));
    await spec.writeAsString(
      (await spec.readAsString()).replaceFirst(
        'character: ida',
        'character: robert',
      ),
    );
    final duplicate = File(
      p.join(profile, 'translate_text_for_dub', 'episode-02', 'two.txt'),
    );
    await duplicate.writeAsString('Собер+итесь.');
    await studio.start();
    if (!studio.canSaveDubText) {
      markTestSkipped(
        'Для сохранения текста нужен CLI с методом save_dub_text',
      );
      return;
    }
    await tester.pumpWidget(StudioApp(studio: studio));
    await waitFor(tester, find.text('Текущий дубль'));
    await tester.enterText(find.byType(EditableText).last, 'Идём к маяку.');
    await tester.pump();
    await tester.tap(find.text('Сохранить текст').hitTestable());
    await waitFor(tester, find.text('Текст сохранён · обновлено реплик: 2'));
    expect(await duplicate.readAsString(), 'Идём к маяку.\n');
  }, skip: cli.isEmpty);

  testWidgets('у Piper можно выбрать русский голос для отдельного WAV', (
    tester,
  ) async {
    final temp = await Directory.systemTemp.createTemp('studio-piper-');
    final studio = Studio(
      ['--cli=$cli', '--games=${p.join(temp.path, 'Games')}'],
      supportDirectory: Directory(p.join(temp.path, 'settings')),
      releaseClient: (dir) => TestRelease(dir, () => cli, () => 'v0.39.2'),
    );
    addTearDown(() async {
      await studio.shutdown();
      await temp.delete(recursive: true);
    });
    await studio.start();
    await tester.pumpWidget(StudioApp(studio: studio));
    await waitFor(tester, find.text('Один WAV').hitTestable());
    await tester.tap(find.text('Один WAV').hitTestable().first);
    await tester.pumpAndSettle();
    await pick(tester, 'OmniVoice', 'Piper · русские голоса');
    await pick(tester, 'Дмитрий', 'Ирина');
    expect(find.text('Ирина').hitTestable(), findsOneWidget);
    await pick(tester, 'Piper · русские голоса', 'MMS-TTS · русский');
    expect(find.text('Ирина').hitTestable(), findsNothing);
  }, skip: cli.isEmpty);

  testWidgets('масштаб меняет компоновку, работает из меню и сохраняется', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = await Directory.systemTemp.createTemp('studio-scale-');
    final settings = Directory(p.join(temp.path, 'settings'));
    Studio open() => Studio(
      ['--cli=$cli', '--games=${p.join(temp.path, 'Games')}'],
      supportDirectory: settings,
      releaseClient: (dir) => TestRelease(dir, () => cli, () => 'v0.39.2'),
    );
    var studio = open();
    addTearDown(() async {
      await studio.shutdown();
      await temp.delete(recursive: true);
    });
    await fixture(temp);
    await studio.start();
    await tester.pumpWidget(StudioApp(studio: studio));
    await waitFor(tester, find.text('Собер+итесь.'));
    Finder scale(int percent) =>
        find.byTooltip('Масштаб интерфейса · $percent%');
    final original = tester.getRect(scale(100)).width;
    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    await shortcut(LogicalKeyboardKey.equal);
    expect(tester.getRect(scale(110)).width, closeTo(original * 1.1, 0.1));
    await tester.tap(scale(110).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вернуть 100%').hitTestable());
    await tester.pumpAndSettle();
    expect(scale(100), findsOneWidget);

    await shortcut(LogicalKeyboardKey.minus);
    expect(tester.getRect(scale(90)).width, closeTo(original * 0.9, 0.1));
    await tester.tap(scale(90).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Увеличить'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await shortcut(LogicalKeyboardKey.digit0);
    expect(scale(100), findsOneWidget);

    tester.view.physicalSize = const Size(700, 440);
    await studio.setInterfaceScale(200);
    await tester.pumpAndSettle();
    expect(scale(150).hitTestable(), findsOneWidget);
    await tester.tap(scale(150).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Уменьшить').hitTestable());
    await tester.pumpAndSettle();
    expect(scale(140).hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(1440, 900);
    await shortcut(LogicalKeyboardKey.digit0);
    await shortcut(LogicalKeyboardKey.minus);

    await tester.pumpWidget(const SizedBox.shrink());
    await studio.shutdown();
    studio = open();
    await studio.start();
    expect(studio.interfaceScale, 90);
  }, skip: cli.isEmpty);

  testWidgets(
    'прогресс CLI обновляется для другого профиля вне списка заданий',
    (tester) async {
      final temp = await Directory.systemTemp.createTemp('studio-jobs-');
      final studio = Studio(
        ['--cli=$cli', '--games=${p.join(temp.path, 'Games')}'],
        supportDirectory: Directory(p.join(temp.path, 'settings')),
        releaseClient: (dir) => TestRelease(dir, () => cli, () => 'v0.39.2'),
      );
      addTearDown(() async {
        await studio.shutdown();
        await temp.delete(recursive: true);
      });
      await fixture(temp);
      final games = p.join(temp.path, 'Games');
      final profile = p.join(games, 'Second');
      final job = '1' * 32;
      final status = File(
        p.join(profile, '.game-dubbing', 'jobs', job, 'status.json'),
      );
      await status.parent.create(recursive: true);
      final spec = await File(p.join(games, 'Example', 'spec.yaml'))
          .readAsString();
      await File(
        p.join(profile, 'spec.yaml'),
      ).writeAsString(spec.replaceFirst('Проверка студии', 'Второй профиль'));
      Future<void> progress(int done, String state) async {
        final pending = File('${status.path}.tmp');
        await pending.writeAsString(
          jsonEncode({
            'job': job,
            'game': 'Second',
            'state': state,
            'operation': 'render_missing',
            'stage': 'Озвучка',
            'done': done,
            'total': 4,
          }),
        );
        await pending.rename(status.path);
      }

      await progress(1, 'stopping');
      await studio.start();
      await tester.pumpWidget(StudioApp(studio: studio));
      await waitFor(tester, find.text('Собер+итесь.'));
      await waitFor(tester, find.textContaining('Второй профиль · Озвучить'));
      expect(find.textContaining('1 / 4 (25%)'), findsOneWidget);
      await progress(3, 'stopping');
      await waitFor(tester, find.textContaining('3 / 4 (75%)'));
      await tester.tap(find.byTooltip('Открыть задания').hitTestable());
      await waitFor(tester, find.text('Остановить'));
      expect(find.text('Озвучка · 3 / 4 (75%)'), findsOneWidget);
      await progress(4, 'completed');
      for (
        var attempt = 0;
        attempt < 30 && studio.jobs.active.isNotEmpty;
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      await tester.pump();
      expect(studio.jobs.active, isEmpty);
      expect(find.byTooltip('Открыть задания'), findsNothing);
    },
    skip: cli.isEmpty,
  );

  testWidgets('студия фильтрует TXT и воспроизводит WAV в настольном окне', (
    tester,
  ) async {
    final temp = await Directory.systemTemp.createTemp('studio-integration-');
    final studio = Studio(
      ['--cli=$cli', '--games=${p.join(temp.path, 'Games')}'],
      supportDirectory: Directory(p.join(temp.path, 'settings')),
      releaseClient: (dir) => TestRelease(dir, () => cli, () => 'v0.39.2'),
    );
    addTearDown(() async {
      await studio.shutdown();
      await temp.delete(recursive: true);
    });
    await fixture(temp);
    await studio.start();
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: StudioApp(studio: studio),
      ),
    );
    await waitFor(tester, find.text('Собер+итесь.'));
    expect(find.text('Идём домой.'), findsOneWidget);
    await pick(tester, 'Все эпизоды', 'Эпизод 1');
    await waitFor(tester, find.text('1 · РЕПЛИКИ'));
    await pick(tester, 'Все персонажи', 'Robert');
    await pick(tester, 'Все тексты', 'Текст дубля');
    await tester.enterText(find.byType(EditableText).first, 'домой');
    await waitFor(tester, find.text('0 · РЕПЛИКИ'));
    await tester.enterText(find.byType(EditableText).first, 'соберитесь');
    await waitFor(tester, find.text('1 · РЕПЛИКИ'));
    expect(find.text('Идём домой.'), findsNothing);
    await waitFor(tester, find.text('Текущий дубль'));
    await tester.tap(find.byTooltip('Слушать текущий дубль'));
    await waitFor(tester, find.byTooltip('Пауза'));
    if (screenshot.isNotEmpty) {
      await tester.pump();
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = (await image.toByteData(format: ImageByteFormat.png))!;
      await File(screenshot).writeAsBytes(png.buffer.asUint8List());
      image.dispose();
    }
  }, skip: cli.isEmpty);

  testWidgets('редактор записывает, прослушивает и принимает пробу OmniVoice', (
    tester,
  ) async {
    final settings = await Directory.systemTemp.createTemp('studio-synthesis-');
    final studio = Studio(
      ['--cli=$cli', '--games=$synthesisGames'],
      supportDirectory: settings,
      releaseClient: (dir) => TestRelease(dir, () => cli, () => 'v0.39.2'),
    );
    addTearDown(() async {
      await studio.shutdown();
      await settings.delete(recursive: true);
    });
    await studio.start();
    await tester.pumpWidget(StudioApp(studio: studio));
    await waitFor(tester, find.text('Записать пробу'));
    const replacement = 'Я снов+а гот+ов.';
    await tester.enterText(find.byType(EditableText).last, replacement);
    await tester.tap(find.text('Записать пробу'));
    await waitFor(tester, find.text('Принять'), tries: 500);
    await tester.tap(find.byTooltip('Слушать omnivoice'));
    await waitFor(tester, find.byTooltip('Пауза'));
    await tester.tap(find.text('Принять'));
    await waitFor(tester, find.text('Дубль сохранён'));
    final written = await File(
      p.join(
        synthesisGames,
        'dispatch-check',
        'translate_text_for_dub/episode-05/Ep105Barks/cf7b85.txt',
      ),
    ).readAsString();
    expect(written.trim(), replacement);
  }, skip: cli.isEmpty || synthesisGames.isEmpty);

  testWidgets(
    'обновление проверяет совместимость и сохраняет действующий CLI',
    (tester) async {
      final temp = await Directory.systemTemp.createTemp('studio-update-');
      final directory = Directory(p.join(temp.path, 'settings'));
      var binary = brokenCli;
      var tag = 'v0.39.3';
      final studio = Studio(
        ['--cli=$cli', '--games=${p.join(temp.path, 'Games')}'],
        supportDirectory: directory,
        releaseClient: (dir) => TestRelease(dir, () => binary, () => tag),
      );
      addTearDown(() async {
        await studio.shutdown();
        await temp.delete(recursive: true);
      });
      await studio.start();
      while (studio.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(studio.update, UpdatePhase.error);
      expect(studio.executable, cli);
      expect(studio.updateError, contains('Не удалось подключить'));
      binary = nextCli;
      tag = 'v0.39.4';
      await studio.checkUpdates(automatic: true);
      expect(studio.update, UpdatePhase.current, reason: studio.updateError);
      expect(studio.version, tag);
      expect(await studio.call('list_games'), {'games': []});
      expect(
        await File(p.join(directory.path, 'cli', tag, executableName)).exists(),
        isTrue,
      );
    },
    skip: cli.isEmpty || nextCli.isEmpty || brokenCli.isEmpty,
  );
}
