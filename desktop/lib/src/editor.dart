import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'audio.dart';
import 'cli.dart';
import 'jobs.dart';
import 'home.dart' show characterLabel;
import 'recording.dart';
import 'studio.dart';
import 'theme.dart';

typedef Draft = ({String text, String engine, bool whisper});

class LineEditor extends StatefulWidget {
  const LineEditor({
    required this.studio,
    required this.deck,
    required this.game,
    required this.id,
    required this.review,
    required this.draft,
    required this.saveDraft,
    required this.pendingJob,
    required this.onJob,
    required this.changed,
    required this.close,
    super.key,
  });
  final Studio studio;
  final AudioDeck deck;
  final String game;
  final String id;
  final bool review;
  final Draft? draft;
  final ValueChanged<Draft?> saveDraft;
  final Json? pendingJob;
  final ValueChanged<Json?> onJob;
  final VoidCallback changed;
  final VoidCallback close;
  @override
  State<LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<LineEditor> {
  final text = TextEditingController();
  late String engine;
  bool whisper = false, loading = true, busy = false, dirty = false;
  Json? line, job;
  String? error;
  Timer? timer;
  int loadedGeneration = -1;

  Json get args => {'game': widget.game, 'id': widget.id};

  @override
  void initState() {
    super.initState();
    engine = widget.draft?.engine ?? widget.studio.engine;
    whisper = widget.draft?.whisper ?? false;
    dirty = widget.draft != null;
    job = widget.pendingJob;
    unawaited(_load());
    if (job != null && activeJob(job)) _watch(job!);
  }

  @override
  void didUpdateWidget(LineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (loadedGeneration != widget.studio.generation && !loading) _load();
  }

  @override
  void dispose() {
    text.dispose();
    timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool resetDraft = false}) async {
    loadedGeneration = widget.studio.generation;
    try {
      final result = await widget.studio.call('get_line', {
        ...args,
        'engine': engine,
      });
      if (!mounted) return;
      final texts = result['texts'] as Json? ?? {};
      final initial = [
        texts['prepared'],
        texts['translation'],
        texts['official_subtitle'],
      ].map(string).firstWhere((value) => value.isNotEmpty, orElse: () => '');
      if (resetDraft || !dirty) {
        text.text = initial;
      } else if (line == null) {
        text.text = widget.draft!.text;
      }
      setState(() {
        line = result;
        error = null;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  void _edit() {
    dirty = true;
    widget.saveDraft((text: text.text, engine: engine, whisper: whisper));
    setState(() {});
  }

  Future<void> _record(List<String> choices) async {
    final value = _editedText;
    if (value.isEmpty) {
      notice(context, 'Введите текст дубля');
      return;
    }
    if (busy || activeJob(job)) return;
    setState(() => busy = true);
    try {
      final result = await widget.studio.call('compare_takes', {
        ...args,
        'device': widget.studio.device,
        'variants': [
          for (final choice in choices)
            {'engine': choice, 'text': value, 'whisper': whisper},
        ],
      });
      if (!mounted) return;
      final started = {'job': result['job'], 'state': 'starting'};
      widget.onJob(started);
      setState(() => job = started);
      _watch(started);
    } catch (e) {
      if (mounted) notice(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _watch(Json started) {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 1150), () async {
      try {
        final response = await widget.studio.call('get_job', {
          'game': widget.game,
          'job': started['job'],
        });
        if (!mounted) return;
        final status = response['job'] as Json;
        widget.onJob(status);
        setState(() => job = status);
        if (activeJob(status)) {
          _watch(started);
        } else if (status['state'] == 'completed' ||
            rows(status['takes']).isNotEmpty) {
          await _load();
        }
      } catch (e) {
        if (mounted) {
          widget.onJob(null);
          setState(() => job = null);
          notice(context, e);
        }
      }
    });
  }

  Future<void> _compare() async {
    final choices = <String>{engine};
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Сравнить движки'),
          content: SizedBox(
            width: 350,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Выберите до шести движков для текущего текста.',
                    style: TextStyle(color: muted),
                  ),
                  for (final item in engines.entries)
                    CheckboxListTile(
                      value: choices.contains(item.key),
                      title: Text(item.value),
                      dense: true,
                      onChanged: (value) => setDialog(() {
                        if (value == true) {
                          choices.add(item.key);
                        } else {
                          choices.remove(item.key);
                        }
                      }),
                    ),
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
              onPressed: choices.isEmpty || choices.length > 6
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Записать пробы'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true && mounted) await _record(choices.toList());
  }

  Future<void> _choose(String take, String revision) async {
    final propagate =
        widget.studio.canSaveDubText && take != 'original' && take != 'current';
    await _saveLine('select_take', {
      ...args,
      'take': take,
      'revision': revision,
      if (propagate) 'propagate': true,
    }, take == 'original' ? 'Оригинал восстановлен' : 'Дубль сохранён');
  }

  String get _editedText =>
      text.text.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  Future<void> _saveText() => _saveLine('save_dub_text', {
    ...args,
    'text': _editedText,
    'revision': string(line?['revision']),
  }, 'Текст сохранён');

  Future<void> _saveLine(String method, Json parameters, String message) async {
    if (busy || activeJob(job)) return;
    setState(() => busy = true);
    try {
      final result = await widget.studio.call(method, parameters);
      if (!mounted) return;
      widget.deck.stop();
      widget.saveDraft(null);
      widget.onJob(null);
      dirty = false;
      job = null;
      await _load(resetDraft: true);
      if (!mounted) return;
      widget.changed();
      final updated = (result['updated_ids'] as List?)?.length ?? 0;
      notice(
        context,
        updated > 1 ? '$message · обновлено реплик: $updated' : message,
      );
    } catch (e) {
      if (mounted) notice(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restore() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Вернуть оригинал'),
        content: const Text('Текущий WAV будет заменён исходным.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Вернуть оригинал'),
          ),
        ],
      ),
    );
    if (result == true && mounted) {
      _choose('original', string(line?['revision']));
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: detail,
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
            _record([engine]),
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          child: _body(),
        ),
      ),
    ),
  );

  Widget _body() {
    final data = line;
    final texts = data?['texts'] as Json? ?? {};
    final takes = rows(data?['takes']);
    final nowBusy = busy || activeJob(job);
    final current = string(data?['current_wav']);
    final original = string(data?['original_wav']);
    final revision = string(data?['revision']);
    final official = string(texts['official_subtitle']);
    return Column(
      key: ValueKey(data?['id'] ?? 'loading'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data == null
                        ? 'Реплика'
                        : characterLabel(string(data['character'])),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  mono(widget.id),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Закрыть реплику',
              onPressed: widget.close,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 17),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!, style: const TextStyle(color: red)),
        if (data != null) ...[
          if (data['problem'] != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Text(
                string(data['problem']),
                style: const TextStyle(color: red),
              ),
            ),
          _label('Прослушивание'),
          if (original.isNotEmpty)
            Recording(
              key: ValueKey(('original', revision)),
              deck: widget.deck,
              path: original,
              title: 'Оригинал',
              subtitle: 'Исходная дорожка',
            ),
          const SizedBox(height: 6),
          if (current.isNotEmpty)
            Recording(
              key: ValueKey(('current', revision)),
              deck: widget.deck,
              path: current,
              title: 'Текущий дубль',
              subtitle: data['used_original'] == true
                  ? 'Сохранён оригинал'
                  : 'Рабочая запись',
              highlighted: true,
            )
          else
            const Text(
              'У реплики пока нет дубля.',
              style: TextStyle(color: muted),
            ),
          const SizedBox(height: 16),
          _label('Исходный текст'),
          Panel(
            child: SelectableText(
              string(texts['source']).isEmpty
                  ? 'Текст оригинала отсутствует'
                  : string(texts['source']),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _label('Текст дубля')),
              if (dirty) mono('Черновик'),
            ],
          ),
          TextField(
            controller: text,
            minLines: 3,
            maxLines: 6,
            onChanged: (_) => _edit(),
            decoration: const InputDecoration(
              hintText: 'Введите текст озвучки',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StudioSelect(
                label: 'Движок для пробы',
                value: engine,
                values: engines,
                changed: nowBusy
                    ? null
                    : (value) {
                        engine = value;
                        _edit();
                      },
              ),
              FilledButton.icon(
                onPressed: nowBusy ? null : () => _record([engine]),
                icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                label: const Text('Записать пробу'),
              ),
            ],
          ),
          Wrap(
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: whisper,
                    onChanged: nowBusy
                        ? null
                        : (value) {
                            whisper = value ?? false;
                            _edit();
                          },
                  ),
                  const Text(
                    'Шёпот',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
              OutlinedButton(
                onPressed: nowBusy ? null : _compare,
                child: const Text('Сравнить движки'),
              ),
              if (widget.studio.canSaveDubText &&
                  dirty &&
                  _editedText != string(texts['prepared']))
                OutlinedButton(
                  onPressed: nowBusy || _editedText.isEmpty ? null : _saveText,
                  child: const Text('Сохранить текст'),
                ),
            ],
          ),
          if (official.isNotEmpty && official != texts['prepared'])
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Официальный субтитр',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SelectableText(official),
                ),
              ],
            ),
          if (rows(data['timelines']).isNotEmpty)
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Фрагменты в кат-сценах',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              children: rows(data['timelines'])
                  .map(
                    (item) => Align(
                      alignment: Alignment.centerLeft,
                      child: mono(
                        '${item['track']} · ${item['start_seconds']}–${item['end_seconds']} с',
                      ),
                    ),
                  )
                  .toList(),
            ),
          if (job != null && job!['state'] != 'completed') _job(job!),
          if (takes.isNotEmpty) ...[
            const SizedBox(height: 9),
            _label('Пробные дубли'),
            for (final take in takes) ...[
              Recording(
                key: ValueKey(take['take']),
                deck: widget.deck,
                path: string(take['wav']),
                title: engines[take['engine']] ?? string(take['engine']),
                subtitle: (take['speed'] as num? ?? 1) > 1
                    ? 'Ускорение ×${(take['speed'] as num).toStringAsFixed(2)}'
                    : 'Пробный дубль',
                highlighted: true,
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      string(take['spoken']),
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: nowBusy
                        ? null
                        : () => _choose(
                            string(take['take']),
                            string(take['revision']),
                          ),
                    child: const Text('Принять'),
                  ),
                ],
              ),
            ],
          ],
          if (current.isNotEmpty || widget.review)
            Wrap(
              spacing: 7,
              children: [
                TextButton(
                  onPressed: nowBusy ? null : _restore,
                  child: const Text('Вернуть оригинал'),
                ),
                if (widget.review && current.isNotEmpty)
                  TextButton(
                    onPressed: nowBusy
                        ? null
                        : () => _choose('current', revision),
                    child: const Text('Оставить дубль'),
                  ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: muted,
        fontSize: 10,
        letterSpacing: .8,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Widget _job(Json value) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(jobState(value['state']))),
            if (activeJob(value))
              TextButton(
                onPressed: () async {
                  try {
                    await widget.studio.call('stop_job', {
                      'game': widget.game,
                      'job': value['job'],
                    });
                  } catch (e) {
                    if (mounted) notice(context, e);
                  }
                },
                child: const Text('Остановить'),
              ),
          ],
        ),
        JobProgress(value),
        if (value['error'] != null)
          Text(string(value['error']), style: const TextStyle(color: red)),
      ],
    ),
  );
}
