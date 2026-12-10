import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'cli.dart';
import 'theme.dart';

typedef ProfileJob = ({String game, Json status});

const stages = {
  'build': 'Полная сборка',
  'characters': 'Подготовить голоса',
  'lora': 'Обучить LoRA',
  'lora-upgrade': 'Улучшить готовую LoRA',
  'text': 'Подготовить переводы',
  'adapt': 'Подготовить текст дубля',
  'stress': 'Расставить ударения',
  'render_missing': 'Озвучить недостающие реплики',
  'render_folders': 'Озвучить директории',
  'redub_folder': 'Переозвучить директории',
  'pack': 'Собрать архив',
  'subtitles': 'Извлечь субтитры',
  'compare': 'Запись проб',
};

bool activeJob(Json? job) =>
    const {'starting', 'running', 'stopping'}.contains(job?['state']);

String jobState(Object? state) => switch (state) {
  'starting' => 'Подготовка',
  'running' => 'В работе',
  'stopping' => 'Остановка',
  'completed' => 'Завершено',
  'stopped' || 'canceled' => 'Остановлено',
  'interrupted' => 'Прервано',
  'failed' => 'Ошибка',
  _ => string(state),
};

String jobTitle(Json job) =>
    stages[job['operation']] ?? string(job['operation']);
double? jobProgress(Json job) {
  final total = integer(job['total']);
  return total > 0 ? (integer(job['done']) / total).clamp(0, 1) : null;
}

String jobProgressText(Json job) {
  final stage = string(job['stage']);
  final progress = jobProgress(job);
  final item = string(job['item']);
  return [
    if (stage.isNotEmpty) stage,
    if (progress != null)
      "${integer(job['done'])} / ${integer(job['total'])} (${(progress * 100).round()}%)",
    if (item.isNotEmpty) item,
  ].join(' · ');
}

class JobProgress extends StatelessWidget {
  const JobProgress(this.job, {super.key});
  final Json job;

  @override
  Widget build(BuildContext context) {
    final progress = jobProgress(job);
    final detail = jobProgressText(job);
    if (progress == null && !activeJob(job) && detail.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (progress != null || activeJob(job))
            LinearProgressIndicator(
              value: progress,
              semanticsLabel: 'Ход задания',
            ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(detail, style: const TextStyle(color: muted)),
          ],
        ],
      ),
    );
  }
}

class StudioJobs extends ChangeNotifier {
  StudioJobs(this._list);
  final Future<List<Json>> Function(String game) _list;
  Map<String, String> _profiles = {};
  final _jobs = <String, List<Json>>{};
  final _errors = <String, String>{};
  final _local = <Object, String>{};
  Timer? _timer;
  bool _closed = false;
  bool _polling = false;
  bool _refreshAgain = false;

  String title(String game) => _profiles[game] ?? game;
  List<Json> history(String game) => _jobs[game] ?? const [];
  String? error(String game) => _errors[game];
  Iterable<String> get local => _local.values;

  List<ProfileJob> get active => [
    for (final entry in _jobs.entries)
      for (final job in entry.value)
        if (activeJob(job)) (game: entry.key, status: job),
  ];

  void watch(Map<String, String> profiles) {
    if (_closed) return;
    if (!mapEquals(_profiles, profiles)) {
      _profiles = profiles;
      _jobs.removeWhere((game, _) => !profiles.containsKey(game));
      _errors.removeWhere((game, _) => !profiles.containsKey(game));
      notifyListeners();
    }
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (_closed || _profiles.isEmpty) return;
    if (_polling) {
      _refreshAgain = true;
      return;
    }
    _timer?.cancel();
    _polling = true;
    final profiles = _profiles;
    try {
      final results = await Future.wait(profiles.keys.map(_read));
      if (_closed || !identical(profiles, _profiles)) return;
      for (final (game, jobs, error) in results) {
        if (jobs != null) _jobs[game] = jobs;
        if (error == null) {
          _errors.remove(game);
        } else {
          _errors[game] = error;
        }
      }
      notifyListeners();
    } finally {
      _polling = false;
      if (!_closed && _profiles.isNotEmpty) {
        final delay = _refreshAgain
            ? Duration.zero
            : Duration(seconds: active.isEmpty ? 8 : 1);
        _refreshAgain = false;
        _timer = Timer(delay, refresh);
      }
    }
  }

  Future<(String, List<Json>?, String?)> _read(String game) async {
    try {
      return (game, await _list(game), null);
    } catch (error) {
      return (game, null, '$error');
    }
  }

  Future<T> track<T>(String label, Future<T> Function() run) async {
    if (_closed) return run();
    final key = Object();
    _local[key] = label;
    notifyListeners();
    try {
      return await run();
    } finally {
      _local.remove(key);
      if (!_closed) notifyListeners();
    }
  }

  void stop() {
    _closed = true;
    _timer?.cancel();
  }
}
