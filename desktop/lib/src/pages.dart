import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'app_updates.dart';
import 'audio.dart';
import 'cli.dart';
import 'home.dart' show StudioView, characterLabel;
import 'jobs.dart';
import 'recording.dart';
import 'studio.dart';
import 'theme.dart';

Future<void> showCliSettings(BuildContext context, Studio studio) => showDialog(
  context: context,
  builder: (context) => ListenableBuilder(
    listenable: studio,
    builder: (context, _) => AlertDialog(
      title: const Text('Версии и обновления'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (studio.appUpdates case final updates?) ...[
                _StudioUpdates(updates),
                const Divider(height: 25),
              ],
              const Text('Game Dubbing CLI'),
              if (studio.connected)
                Text(
                  'Подключён · ${studio.version ?? 'локальная сборка'}',
                  style: const TextStyle(color: aqua),
                )
              else
                Text(
                  studio.cliError ?? 'Подключение CLI…',
                  style: const TextStyle(color: muted),
                ),
              if (studio.executable != null) mono(studio.executable!, size: 11),
              const SizedBox(height: 13),
              const Text('Директория профилей'),
              mono(studio.games, size: 11),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  OutlinedButton(
                    onPressed: studio.initialized && !studio.busy
                        ? () async {
                            final dir = await getDirectoryPath(
                              initialDirectory: studio.games,
                              confirmButtonText: 'Выбрать',
                            );
                            if (dir == null || !context.mounted) return;
                            await _guard(context, () => studio.useGames(dir));
                          }
                        : null,
                    child: const Text('Выбрать директорию'),
                  ),
                  OutlinedButton(
                    onPressed: studio.initialized && !studio.busy
                        ? () async {
                            final result = await openFile(
                              confirmButtonText: 'Подключить',
                            );
                            if (result == null || !context.mounted) return;
                            await _guard(
                              context,
                              () => studio.useCli(result.path),
                            );
                          }
                        : null,
                    child: const Text('Выбрать CLI'),
                  ),
                ],
              ),
              const Divider(height: 25),
              Text(
                studio.latest == null
                    ? 'Стабильный релиз на GitHub'
                    : 'Стабильный релиз на GitHub · ${studio.latest}',
              ),
              if (studio.busy) ...[
                const SizedBox(height: 9),
                const LinearProgressIndicator(),
                Text(
                  studio.update == UpdatePhase.downloading
                      ? 'Загрузка и проверка совместимости…'
                      : 'Проверяем релизы…',
                  style: const TextStyle(color: muted),
                ),
              ],
              if (studio.update == UpdatePhase.current)
                const Text(
                  'Установлена актуальная версия',
                  style: TextStyle(color: aqua),
                ),
              if (studio.update == UpdatePhase.available)
                const Text(
                  'Релиз можно скачать и проверить',
                  style: TextStyle(color: orange),
                ),
              if (studio.updateError != null)
                Text(studio.updateError!, style: const TextStyle(color: red)),
              const SizedBox(height: 9),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  OutlinedButton(
                    onPressed: studio.initialized && !studio.busy
                        ? () => studio.checkUpdates()
                        : null,
                    child: const Text('Проверить обновления'),
                  ),
                  if (studio.canInstall)
                    FilledButton(
                      onPressed: studio.installUpdate,
                      child: const Text('Скачать и подключить'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  ),
);

class _StudioUpdates extends StatelessWidget {
  const _StudioUpdates(this.updates);
  final AppUpdates updates;

  @override
  Widget build(BuildContext context) {
    final status = switch (updates.phase) {
      AppUpdatePhase.unavailable =>
        studioVersion.isEmpty
            ? 'Автообновление доступно в установщиках с GitHub'
            : 'Автообновление недоступно для этого места установки или архитектуры',
      AppUpdatePhase.idle => 'Студия проверяет релизы автоматически',
      AppUpdatePhase.checking => 'Проверяем релизы студии…',
      AppUpdatePhase.current => 'Установлена актуальная версия студии',
      AppUpdatePhase.downloading =>
        'Скачиваем и проверяем ${updates.nextVersion}…',
      AppUpdatePhase.ready =>
        'Версия ${updates.nextVersion} установится после закрытия студии',
      AppUpdatePhase.error =>
        updates.error ?? 'Не удалось проверить релизы студии',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Студия озвучки · ${studioVersion.isEmpty ? 'локальная сборка' : studioVersion}',
        ),
        const SizedBox(height: 4),
        Text(
          status,
          style: TextStyle(
            color: switch (updates.phase) {
              AppUpdatePhase.error => red,
              AppUpdatePhase.current => aqua,
              AppUpdatePhase.ready => orange,
              _ => muted,
            },
          ),
        ),
        if (updates.installError case final error?)
          Text(error, style: const TextStyle(color: red)),
        if (updates.busy) ...[
          const SizedBox(height: 9),
          const LinearProgressIndicator(),
        ],
        if (updates.phase != AppUpdatePhase.unavailable &&
            updates.phase != AppUpdatePhase.ready) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: updates.canCheck ? updates.check : null,
            child: const Text('Проверить обновления студии'),
          ),
        ],
      ],
    );
  }
}

Future<void> _guard(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) notice(context, e);
  }
}

Future<bool?> showBuild(
  BuildContext context,
  Studio studio,
  String game,
  Json profile,
  bool multiple,
) => showDialog<bool>(
  context: context,
  builder: (_) => _BuildDialog(studio, game, profile, multiple),
);

class _BuildDialog extends StatefulWidget {
  const _BuildDialog(this.studio, this.game, this.profile, this.multiple);
  final Studio studio;
  final String game;
  final Json profile;
  final bool multiple;
  @override
  State<_BuildDialog> createState() => _BuildDialogState();
}

class _BuildDialogState extends State<_BuildDialog> {
  late String engine = widget.studio.engine, device = widget.studio.device;
  late String stage = widget.profile['tree_only'] == true ? 'pack' : 'build';
  String character = '', parent = '.';
  bool all = false, reuse = false, busy = false;
  final selected = <String>{};
  Future<Json>? listing;
  Json? estimate;

  bool get folders => stage == 'render_folders' || stage == 'redub_folder';
  Json get parameters => {
    'game': widget.game,
    'engine': engine,
    'device': device,
    if (folders) ...{
      'folders': selected.toList(),
      'missing': stage == 'render_folders',
      'force_synthesis': !reuse,
    },
  };

  void _browse(String next) {
    setState(() {
      parent = next;
      listing = widget.studio.call('list_dub_folders', {
        'game': widget.game,
        'parent': parent,
        'missing': stage == 'render_folders',
      });
    });
  }

  void _stage(String selectedStage) {
    setState(() {
      stage = selectedStage;
      reuse = stage == 'render_folders';
      estimate = null;
      selected.clear();
    });
    if (folders) _browse('.');
  }

  Future<void> _perform(bool dryRun) async {
    if (folders && selected.isEmpty) {
      notice(context, 'Выберите директории');
      return;
    }
    setState(() => busy = true);
    await _guard(context, () async {
      if (dryRun) {
        final data = await widget.studio.call(
          'estimate_redub_folders',
          parameters,
        );
        if (mounted) setState(() => estimate = data);
      } else {
        await widget.studio.call('start_job', {
          ...parameters,
          'operation': stage,
          if (all) 'all_games': true,
          if (stage == 'lora-upgrade' && character.isNotEmpty)
            'character': character,
        });
        if (mounted) Navigator.pop(context, true);
      }
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Сборка и этапы'),
    content: SizedBox(
      width: 540,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.multiple)
              CheckboxListTile(
                value: all,
                dense: true,
                title: const Text('Все игры'),
                onChanged: busy
                    ? null
                    : (value) {
                        setState(() => all = value ?? false);
                        _stage('build');
                      },
              ),
            StudioSelect(
              label: 'Этап',
              value: stage,
              expand: true,
              values: {
                for (final item in stages.entries)
                  if (item.key != 'compare' &&
                      (supportsLoRA(engine) ||
                          (item.key != 'lora' && item.key != 'lora-upgrade')) &&
                      (item.key != 'subtitles' ||
                          widget.profile['subtitles'] == true) &&
                      (all
                          ? item.key == 'build' || item.key == 'stress'
                          : widget.profile['tree_only'] != true ||
                                item.key == 'pack'))
                    item.key: item.value,
              },
              changed: busy ? null : _stage,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: StudioSelect(
                    label: 'Движок',
                    value: engine,
                    values: engines,
                    expand: true,
                    changed: busy
                        ? null
                        : (value) => setState(() {
                            engine = value;
                            estimate = null;
                            if (!supportsLoRA(engine) &&
                                (stage == 'lora' || stage == 'lora-upgrade')) {
                              stage = 'build';
                              character = '';
                            }
                          }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StudioSelect(
                    label: 'Устройство',
                    value: device,
                    values: devices,
                    expand: true,
                    changed: busy
                        ? null
                        : (value) => setState(() {
                            device = value;
                            estimate = null;
                          }),
                  ),
                ),
              ],
            ),
            if (stage == 'lora-upgrade')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: StudioSelect(
                  label: 'Персонаж для LoRA',
                  value: character,
                  expand: true,
                  values: {
                    '': 'Все персонажи',
                    for (final id
                        in (widget.profile['characters'] as List? ?? [])
                            .cast<String>())
                      id: characterLabel(id),
                  },
                  changed: (value) => setState(() => character = value),
                ),
              ),
            if (folders) ...[
              CheckboxListTile(
                value: reuse,
                dense: true,
                title: const Text('Переиспользовать подходящие дубли'),
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        reuse = value ?? false;
                        estimate = null;
                      }),
              ),
              if (parent != '.')
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          final bits = parent.split('/')..removeLast();
                          _browse(bits.isEmpty ? '.' : bits.join('/'));
                        },
                  icon: const Icon(Icons.arrow_upward, size: 16),
                  label: Text(parent),
                ),
              FutureBuilder(
                future: listing,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Text(
                      '${snapshot.error}',
                      style: const TextStyle(color: red),
                    );
                  }
                  final result = snapshot.data;
                  if (result == null) return const LinearProgressIndicator();
                  final items = <Json>[
                    if (parent == '.')
                      {'folder': '.', 'total': result['total']},
                    ...rows(result['folders']),
                  ];
                  return Column(
                    children: [
                      for (final row in items)
                        Row(
                          children: [
                            Expanded(
                              child: CheckboxListTile(
                                value: selected.contains(row['folder']),
                                dense: true,
                                title: Text(
                                  row['folder'] == '.'
                                      ? 'Все директории'
                                      : string(row['folder']).split('/').last,
                                ),
                                subtitle: Text(
                                  '${row['total']} в очереди',
                                  style: const TextStyle(color: muted),
                                ),
                                onChanged: busy || integer(row['total']) == 0
                                    ? null
                                    : (value) => setState(() {
                                        final dir = string(row['folder']);
                                        if (value == true) {
                                          selected.add(dir);
                                        } else {
                                          selected.remove(dir);
                                        }
                                        estimate = null;
                                      }),
                              ),
                            ),
                            if (row['has_children'] == true)
                              IconButton(
                                tooltip: 'Открыть директорию',
                                onPressed: busy
                                    ? null
                                    : () => _browse(string(row['folder'])),
                                icon: const Icon(Icons.chevron_right),
                              ),
                          ],
                        ),
                    ],
                  );
                },
              ),
              Text(
                'Выбрано директорий: ${selected.length}',
                style: const TextStyle(color: muted),
              ),
              if (estimate case final data?)
                Text(
                  'Синтез: ${data['synthesize']} · Копирование: ${data['copy']} · '
                  'Сохранение: ${data['keep']} · Уже готово: ${data['resumed']} · Требуют проверки: ${data['unavailable']}',
                ),
            ],
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      if (folders)
        OutlinedButton(
          onPressed: busy ? null : () => _perform(true),
          child: const Text('Рассчитать'),
        ),
      FilledButton(
        onPressed: busy ? null : () => _perform(false),
        child: const Text('Запустить'),
      ),
    ],
  );
}

class ToolPage extends StatefulWidget {
  const ToolPage({
    required this.studio,
    required this.view,
    required this.game,
    required this.onImport,
    required this.deck,
    super.key,
  });
  final Studio studio;
  final StudioView view;
  final String game;
  final Future<void> Function(String) onImport;
  final AudioDeck deck;
  @override
  State<ToolPage> createState() => _ToolPageState();
}

class _ToolPageState extends State<ToolPage> {
  @override
  Widget build(BuildContext context) {
    final (description, child) = switch (widget.view) {
      StudioView.jobs => (
        'Ход работы, результаты и остановка фоновых операций.',
        _Jobs(widget.studio, widget.game),
      ),
      StudioView.engines => (
        'Движок по умолчанию, готовность моделей и LoRA.',
        _Engines(widget.studio),
      ),
      StudioView.steam => (
        'Готовые инструкции и импорт отдельных WAV.',
        _Steam(widget.studio, widget.onImport),
      ),
      StudioView.wav => (
        'Озвучьте отдельную запись и сохраните WAV.',
        _SingleWav(widget.studio, widget.deck),
      ),
      _ => ('', const SizedBox.shrink()),
    };
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        Text(
          widget.view.label,
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        Text(description, style: const TextStyle(color: muted)),
        const SizedBox(height: 20),
        child,
      ],
    );
  }
}

class _Jobs extends StatelessWidget {
  const _Jobs(this.studio, this.game);
  final Studio studio;
  final String game;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: studio.jobs,
    builder: (context, _) {
      final monitor = studio.jobs;
      final active = monitor.active;
      final local = monitor.local;
      final history = monitor.history(game).where((job) => !activeJob(job));
      final error = monitor.error(game);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: studio.connected ? monitor.refresh : null,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Обновить'),
            ),
          ),
          const SizedBox(height: 9),
          if (active.isNotEmpty || local.isNotEmpty) ...[
            Text('В работе', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final (game: profile, :status) in active)
              _JobCard(studio, profile, status, showProfile: true),
            for (final label in local)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 5),
                      const LinearProgressIndicator(
                        semanticsLabel: 'Ход операции',
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (error != null) Text(error, style: const TextStyle(color: red)),
          if (active.isEmpty &&
              local.isEmpty &&
              history.isEmpty &&
              error == null)
            Text(
              game.isEmpty ? 'Выберите игру' : 'Заданий пока нет',
              style: const TextStyle(color: muted),
            ),
          if (history.isNotEmpty) ...[
            Text(
              'История · ${monitor.title(game)}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            for (final job in history) _JobCard(studio, game, job),
          ],
        ],
      );
    },
  );
}

class _JobCard extends StatelessWidget {
  const _JobCard(this.studio, this.game, this.job, {this.showProfile = false});
  final Studio studio;
  final String game;
  final Json job;
  final bool showProfile;

  Future<void> _showMemory(BuildContext context) => _guard(context, () async {
    final status = await studio.call('get_job', {
      'game': game,
      'job': job['job'],
    });
    if (!context.mounted) return;
    final memory =
        'ОЗУ: ${status['ram_used_mib']} МиБ занято · ${status['ram_available_mib']} МиБ доступно';
    final video = status['gpu'] == null
        ? ''
        : '\n${status['gpu']}: ${status['vram_used_mib']} МиБ занято · ${status['vram_available_mib']} МиБ доступно';
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Память компьютера'),
        content: Text('$memory$video'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  jobTitle(job),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Tag(
                jobState(job['state']),
                color: switch (job['state']) {
                  'completed' => aqua,
                  'failed' || 'interrupted' => red,
                  _ => activeJob(job) ? orange : muted,
                },
              ),
              if (activeJob(job))
                TextButton(
                  onPressed: () => _guard(context, () async {
                    await studio.call('stop_job', {
                      'game': game,
                      'job': job['job'],
                    });
                  }),
                  child: const Text('Остановить'),
                ),
            ],
          ),
          if (showProfile)
            Text(studio.jobs.title(game), style: const TextStyle(color: muted)),
          if (job['line_id'] != null) mono(string(job['line_id'])),
          if (job['folders'] case final List folders) mono(folders.join(' · ')),
          JobProgress(job),
          if (studio.jobs.error(game) case final String error when showProfile)
            Text(error, style: const TextStyle(color: red)),
          if (job['error'] != null)
            Text(string(job['error']), style: const TextStyle(color: red)),
          if (job['retries'] case final int retries when retries > 0)
            Text('Повторы: $retries · ${job['last_retry'] ?? ''}'),
          if (job['recent'] case final List recent)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Последние действия'),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: mono(recent.join('\n'), size: 11),
                ),
              ],
            ),
          if (activeJob(job))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _showMemory(context),
                child: const Text('Память'),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Engines extends StatefulWidget {
  const _Engines(this.studio);
  final Studio studio;
  @override
  State<_Engines> createState() => _EnginesState();
}

class _EnginesState extends State<_Engines> {
  late Future<Json> inventory;
  Future<Json>? environment;
  String? checkedEngine;
  @override
  void initState() {
    super.initState();
    inventory = _inventory();
  }

  Future<Json> _inventory() =>
      widget.studio.call('list_engines', {'device': widget.studio.device});

  void _settings(String engine, String device) async {
    await _guard(context, () => widget.studio.preferences(engine, device));
    if (mounted) {
      setState(() {
        inventory = _inventory();
        environment = null;
      });
    }
  }

  void _check(String engine) => setState(() {
    checkedEngine = engine;
    environment = widget.studio.call('get_environment', {
      'engine': engine,
      'device': widget.studio.device,
    });
  });

  Future<void> _install(List<String> steps) async {
    final engine = checkedEngine;
    final device = widget.studio.device;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('План установки'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, step) in steps.indexed)
                  Text('${index + 1}. $step'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Установить'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await _guard(context, () async {
      if (mounted) notice(context, 'Устанавливаем окружение');
      await widget.studio.call('install_environment', {
        'engine': engine,
        'device': device,
        'plan': steps,
      });
      if (mounted) {
        setState(() => inventory = _inventory());
        _check(engine ?? widget.studio.engine);
        notice(context, 'Окружение подготовлено');
      }
    });
  }

  Future<void> _remove(String id) async {
    var files = false, adapters = false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Удалить данные ${engines[id] ?? id}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  value: files,
                  onChanged: (value) => update(() => files = value ?? false),
                  title: const Text('Веса и окружения'),
                ),
                if (supportsLoRA(id))
                  CheckboxListTile(
                    value: adapters,
                    onChanged: (value) =>
                        update(() => adapters = value ?? false),
                    title: const Text('LoRA во всех профилях'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: files || adapters
                  ? () => Navigator.pop(context, true)
                  : null,
              child: const Text('Удалить выбранное'),
            ),
          ],
        ),
      ),
    );
    if (approved != true || !mounted) return;
    await _guard(context, () async {
      await widget.studio.call('remove_engine', {
        'engine': id,
        'files': files,
        'adapters': adapters,
        'confirm': true,
      });
      if (mounted) {
        setState(() {
          inventory = _inventory();
          environment = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Panel(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StudioSelect(
              label: 'Движок по умолчанию',
              value: widget.studio.engine,
              values: engines,
              changed: (value) => _settings(value, widget.studio.device),
            ),
            StudioSelect(
              label: 'Устройство',
              value: widget.studio.device,
              values: devices,
              changed: (value) => _settings(widget.studio.engine, value),
            ),
            FilledButton.icon(
              onPressed: widget.studio.connected
                  ? () => _check(widget.studio.engine)
                  : null,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Проверить окружение'),
            ),
          ],
        ),
      ),
      if (environment != null) ...[
        const SizedBox(height: 8),
        FutureBuilder(
          future: environment,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(
                '${snapshot.error}',
                style: const TextStyle(color: red),
              );
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final result = snapshot.data ?? {};
            final plan = (result['plan'] as List? ?? []).cast<String>();
            return Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${engines[checkedEngine] ?? ''} · ${result['device'] ?? ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final item in rows(result['requirements']))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text(string(item['name']))),
                          Tag(
                            item['ready'] == true
                                ? 'Готово'
                                : 'Нужна подготовка',
                            color: item['ready'] == true ? aqua : orange,
                          ),
                        ],
                      ),
                    ),
                  if (result['plan_error'] != null)
                    Text(
                      string(result['plan_error']),
                      style: const TextStyle(color: red),
                    ),
                  if (plan.isNotEmpty)
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: () => _install(plan),
                        child: const Text('Показать план установки'),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
      const SizedBox(height: 9),
      FutureBuilder(
        future: inventory,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text(
              '${snapshot.error}',
              style: const TextStyle(color: red),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          return Column(
            children: [
              for (final item in rows(snapshot.data?['engines']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                string(item['name']),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (item['lora_supported'] != false &&
                                  supportsLoRA(string(item['id'])))
                                mono('LoRA: ${item['lora']}'),
                              if (item['error'] != null)
                                Text(
                                  string(item['error']),
                                  style: const TextStyle(color: red),
                                ),
                            ],
                          ),
                        ),
                        Tag(
                          item['ready'] == true ? 'Готов' : 'Нужна подготовка',
                          color: item['ready'] == true ? aqua : orange,
                        ),
                        TextButton(
                          onPressed: () => _check(string(item['id'])),
                          child: const Text('Проверить'),
                        ),
                        if (item['files'] == true || integer(item['lora']) > 0)
                          IconButton(
                            tooltip: 'Удалить данные движка',
                            onPressed: () => _remove(string(item['id'])),
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 19,
                              color: red,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _Steam extends StatefulWidget {
  const _Steam(this.studio, this.onImport);
  final Studio studio;
  final Future<void> Function(String) onImport;
  @override
  State<_Steam> createState() => _SteamState();
}

class _SteamState extends State<_Steam> {
  late Future<Json> recipes, installed;
  String app = '', inspectPath = '', language = '';
  Json? inspection;
  bool busy = false;
  final sources = <Map<String, String>>[
    {'path': '', 'character': ''},
  ];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    recipes = widget.studio.call('list_preparations');
    installed = widget.studio.call('list_steam_games');
  }

  Future<void> _action(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    await _guard(context, work);
    if (mounted) setState(() => busy = false);
  }

  Future<void> _import(String appId) => _action(() async {
    if (sources.any((row) => row.values.any((value) => value.trim().isEmpty))) {
      throw const CliError('Введите путь и персонажа для каждой строки');
    }
    final args = {
      'app_id': appId,
      'source_language': language.trim(),
      'sources': sources,
    };
    final report = await widget.studio.call('prepare_steam_episode', args);
    if (!mounted) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Подтвердить импорт'),
        content: Text(
          'Реплик в наборе: ${report['selected']}\nБудет добавлено: ${report['added']}\nПар субтитров: ${report['paired_subtitles']}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Импортировать'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final result = await widget.studio.call('prepare_steam_episode', {
      ...args,
      'apply': true,
    });
    if (mounted) await widget.onImport(string(result['game']));
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: busy ? null : () => setState(_refresh),
          icon: const Icon(Icons.refresh, size: 17),
          label: const Text('Обновить'),
        ),
      ),
      const SizedBox(height: 8),
      FutureBuilder(
        future: recipes,
        builder: (context, snapshot) => Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Готовые инструкции',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (snapshot.hasError)
                Text('${snapshot.error}', style: const TextStyle(color: red))
              else if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator()
              else ...[
                if (rows(snapshot.data?['games']).isEmpty)
                  const Text(
                    'Подходящих установленных игр пока нет.',
                    style: TextStyle(color: muted),
                  ),
                for (final game in rows(snapshot.data?['games']))
                  Row(
                    children: [
                      Expanded(
                        child: Text('${game['name']} · ${game['app_id']}'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => _action(() async {
                                final known = rows(
                                  (await widget.studio.call(
                                    'list_games',
                                  ))['games'],
                                );
                                if (known.any(
                                  (item) => item['game'] == game['profile'],
                                )) {
                                  if (mounted) {
                                    await widget.onImport(
                                      string(game['profile']),
                                    );
                                  }
                                  return;
                                }
                                final result = await widget.studio.call(
                                  'prepare_game',
                                  {'app_id': game['app_id']},
                                );
                                if (mounted) {
                                  await widget.onImport(string(result['game']));
                                }
                              }),
                        child: const Text('Открыть или подготовить'),
                      ),
                    ],
                  ),
                if (snapshot.data?['notes'] case final List notes
                    when notes.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Подробности поиска'),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: mono(notes.join('\n')),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      FutureBuilder(
        future: installed,
        builder: (context, snapshot) {
          final games = rows(snapshot.data?['games']);
          final selected = app.isEmpty
              ? string(games.firstOrNull?['app_id'])
              : app;
          return Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Отдельные WAV',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 7),
                if (snapshot.hasError)
                  Text('${snapshot.error}', style: const TextStyle(color: red))
                else if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator()
                else if (games.isEmpty)
                  const Text(
                    'Steam не сообщил об установленных играх.',
                    style: TextStyle(color: muted),
                  )
                else ...[
                  StudioSelect(
                    label: 'Игра Steam',
                    value: selected,
                    values: {
                      for (final item in games)
                        string(item['app_id']): string(item['name']),
                    },
                    expand: true,
                    changed: (value) => setState(() {
                      app = value;
                      inspection = null;
                    }),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Директория для осмотра',
                          ),
                          onChanged: (value) => inspectPath = value,
                        ),
                      ),
                      const SizedBox(width: 7),
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => _action(() async {
                                final data = await widget.studio.call(
                                  'inspect_steam_game',
                                  {
                                    'app_id': selected,
                                    'path': inspectPath.trim(),
                                  },
                                );
                                if (mounted) setState(() => inspection = data);
                              }),
                        child: const Text('Найти звуковые файлы'),
                      ),
                    ],
                  ),
                  if (inspection case final report?) ...[
                    mono(
                      (report['formats'] as Json? ?? {}).entries
                          .map((item) => '${item.key} · ${item.value}')
                          .join(' / '),
                    ),
                    for (final group
                        in (report['examples'] as Json? ?? {}).entries)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(group.key),
                        children: [
                          SelectableText((group.value as List).join('\n')),
                        ],
                      ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Язык оригинала, например en',
                    ),
                    onChanged: (value) => language = value,
                  ),
                  for (final source in sources)
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: 'WAV или директория',
                              ),
                              onChanged: (value) => source['path'] = value,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: 'Персонаж',
                              ),
                              onChanged: (value) => source['character'] = value,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 7,
                    children: [
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => setState(
                                () =>
                                    sources.add({'path': '', 'character': ''}),
                              ),
                        child: const Text('Добавить путь'),
                      ),
                      FilledButton(
                        onPressed: busy ? null : () => _import(selected),
                        child: const Text('Проверить набор'),
                      ),
                    ],
                  ),
                ],
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          );
        },
      ),
    ],
  );
}

class _SingleWav extends StatefulWidget {
  const _SingleWav(this.studio, this.deck);
  final Studio studio;
  final AudioDeck deck;
  @override
  State<_SingleWav> createState() => _SingleWavState();
}

class _SingleWavState extends State<_SingleWav> {
  String? input, previous, output;
  String text = '', english = '', intonation = '';
  String piperVoice = 'dmitri';
  late String engine = widget.studio.engine, device = widget.studio.device;
  bool busy = false;

  Future<void> _select(bool prior) async {
    const wav = XTypeGroup(
      label: 'WAV',
      extensions: ['wav'],
      uniformTypeIdentifiers: ['com.microsoft.waveform-audio'],
    );
    final file = await openFile(acceptedTypeGroups: [wav]);
    if (file != null && mounted) {
      setState(() {
        if (prior) {
          previous = file.path;
        } else {
          input = file.path;
        }
      });
    }
  }

  Future<void> _render() async {
    if (input == null || text.trim().isEmpty) {
      notice(context, 'Выберите WAV и введите текст');
      return;
    }
    final location = await getSaveLocation(
      suggestedName: 'dub.wav',
      confirmButtonText: 'Сохранить WAV',
    );
    if (!mounted || location == null) return;
    setState(() {
      busy = true;
      output = null;
    });
    await _guard(context, () async {
      await widget.studio.renderWav(
        input: input!,
        output: location.path,
        text: text.trim(),
        english: english.trim(),
        engine: engine,
        device: device,
        previous: previous,
        intonation: intonation,
        piperVoice: piperVoice,
      );
      if (mounted) setState(() => output = location.path);
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : () => _select(false),
              icon: const Icon(Icons.audio_file_outlined),
              label: const Text('Выбрать оригинал'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => _select(true),
              child: const Text('Выбрать прежний дубль'),
            ),
          ],
        ),
        if (input != null) mono(input!, size: 11),
        if (previous != null) mono(previous!, size: 11),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StudioSelect(
              label: 'Движок',
              value: engine,
              values: engines,
              changed: (value) => setState(() => engine = value),
            ),
            if (engine == 'piper')
              StudioSelect(
                label: 'Голос Piper',
                value: piperVoice,
                values: piperVoices,
                changed: busy
                    ? null
                    : (value) => setState(() => piperVoice = value),
              ),
            StudioSelect(
              label: 'Устройство',
              value: device,
              values: devices,
              changed: (value) => setState(() => device = value),
            ),
            StudioSelect(
              label: 'Интонация',
              value: intonation,
              values: const {
                '': 'Интонация по умолчанию',
                'no-intonation': 'Только подгонка времени',
                'transfer-pitch': 'Мелодика оригинала',
                'whisper': 'Шёпот',
              },
              changed: (value) => setState(() => intonation = value),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(
            hintText: 'Исходная фраза (необязательно)',
          ),
          onChanged: (value) => english = value,
        ),
        const SizedBox(height: 7),
        TextField(
          decoration: const InputDecoration(hintText: 'Текст дубля'),
          minLines: 3,
          maxLines: 6,
          onChanged: (value) => text = value,
        ),
        const SizedBox(height: 9),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: busy || !widget.studio.connected ? null : _render,
            icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: const Text('Озвучить WAV'),
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (output != null) ...[
          const SizedBox(height: 9),
          Recording(
            deck: widget.deck,
            path: output!,
            title: 'Готовый WAV',
            subtitle: 'Сохранён на диске',
            highlighted: true,
          ),
          mono(output!, size: 11),
        ],
      ],
    ),
  );
}
