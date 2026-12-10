import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_updates.dart';
import 'audio.dart';
import 'cli.dart';
import 'editor.dart';
import 'interface_scale.dart';
import 'jobs.dart';
import 'pages.dart';
import 'studio.dart';
import 'theme.dart';

enum StudioView {
  lines('Реплики', Icons.view_list_outlined),
  review('Проверка', Icons.headphones_outlined),
  jobs('Задания', Icons.monitor_heart_outlined),
  engines('Окружение', Icons.memory_outlined),
  steam('Импорт Steam', Icons.download_outlined),
  wav('Один WAV', Icons.graphic_eq_rounded);

  const StudioView(this.label, this.icon);
  final String label;
  final IconData icon;
}

class Home extends StatefulWidget {
  const Home({required this.studio, super.key});
  final Studio studio;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Studio get studio => widget.studio;
  final deck = AudioDeck();
  final query = TextEditingController();
  final searchFocus = FocusNode();
  final drafts = <String, Draft>{};
  final lineJobs = <String, Json>{};
  StudioView view = StudioView.lines;
  List<Json> games = [], lines = [];
  Json profile = {};
  String game = '', episode = '', character = '', selected = '';
  bool dubbed = false, dubText = false, loading = false;
  int total = 0, offset = 0, request = 0, profileRequest = 0, generation = -1;
  String? error;
  Timer? debounce;
  bool mobileDetail = false;
  static const page = 15;

  @override
  void initState() {
    super.initState();
    studio.addListener(_studioChanged);
    _studioChanged();
  }

  void _studioChanged() {
    if (!mounted) return;
    if (studio.connected && generation != studio.generation) {
      generation = studio.generation;
      unawaited(_loadGames());
    }
    setState(() {});
  }

  @override
  void dispose() {
    query.dispose();
    searchFocus.dispose();
    debounce?.cancel();
    studio.removeListener(_studioChanged);
    deck.dispose();
    super.dispose();
  }

  bool get isLibrary => view == StudioView.lines || view == StudioView.review;

  Future<void> _loadGames([String? prefer]) async {
    final connection = studio.generation;
    try {
      final result = await studio.call('list_games');
      if (!mounted || connection != studio.generation) return;
      final data = rows(result['games']);
      final wanted = prefer ?? game;
      final id = data.any((item) => item['game'] == wanted)
          ? wanted
          : string(data.firstOrNull?['game']);
      setState(() {
        games = data;
        error = null;
      });
      studio.jobs.watch({
        for (final item in data)
          if (item['game'] case final String id when id.isNotEmpty)
            id: string(item['title']).isEmpty ? id : string(item['title']),
      });
      if (id.isNotEmpty) {
        if (id == game) {
          unawaited(_loadProfile());
          if (isLibrary) unawaited(_loadLines());
        } else {
          _pickGame(id);
        }
      } else {
        request++;
        profileRequest++;
        setState(() {
          game = '';
          selected = '';
          lines = [];
          profile = {};
        });
      }
    } catch (e) {
      if (mounted && connection == studio.generation) {
        setState(() => error = '$e');
      }
    }
  }

  void _pickGame(String id) {
    deck.stop();
    setState(() {
      game = id;
      profile = {};
      view = StudioView.lines;
      selected = '';
      lines = [];
      mobileDetail = false;
      episode = '';
      character = '';
      offset = 0;
      query.clear();
      dubbed = false;
      dubText = false;
    });
    unawaited(_loadProfile());
    unawaited(_loadLines());
  }

  Future<void> _loadProfile() async {
    final token = ++profileRequest;
    final id = game;
    if (id.isEmpty) return;
    try {
      final info = await studio.call('get_profile_status', {'game': id});
      if (mounted && token == profileRequest) setState(() => profile = info);
    } catch (e) {
      if (mounted && token == profileRequest) notice(context, e);
    }
  }

  Future<void> _loadLines({bool pickFirst = true}) async {
    final token = ++request;
    if (game.isEmpty || !isLibrary) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final review = view == StudioView.review;
      final result = await studio.call(
        review ? 'list_review' : 'search_lines',
        {
          'game': game,
          if (episode.isNotEmpty) 'folder': episode,
          'offset': offset,
          'limit': page,
          if (!review) ...{
            'query': query.text.trim(),
            'character': character,
            'dub_text_only': dubText,
            'dubbed': dubbed,
          },
        },
      );
      if (!mounted || token != request) return;
      final data = rows(result['lines']);
      final old = selected;
      setState(() {
        lines = data;
        total = integer(result['total']);
        if (pickFirst && !lines.any((line) => line['id'] == selected)) {
          selected = string(lines.firstOrNull?['id']);
        }
        loading = false;
      });
      if (selected != old) deck.stop();
    } catch (e) {
      if (mounted && token == request) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  void _filter([bool delayed = false]) {
    offset = 0;
    request++;
    debounce?.cancel();
    if (delayed) {
      debounce = Timer(const Duration(milliseconds: 220), _loadLines);
    } else {
      unawaited(_loadLines());
    }
  }

  void _navigate(StudioView next) {
    request++;
    debounce?.cancel();
    deck.stop();
    setState(() {
      view = next;
      offset = 0;
      mobileDetail = false;
    });
    if (isLibrary) unawaited(_loadLines());
  }

  void _pickLine(String id) {
    if (selected != id) deck.stop();
    setState(() {
      selected = id;
      mobileDetail = true;
    });
  }

  void _closeLine() {
    deck.stop();
    setState(() {
      selected = '';
      mobileDetail = false;
    });
  }

  String get gameTitle {
    final selection = games.where((item) => item['game'] == game).firstOrNull;
    final title = string(selection?['title']);
    return title.isNotEmpty ? title : game;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          if (isLibrary) searchFocus.requestFocus();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, region) {
                final rail = region.maxWidth < 1040;
                final narrow = region.maxWidth < 810;
                final body = isLibrary
                    ? _libraryWorkspace(narrow)
                    : _toolPage();
                return Row(
                  children: [
                    SizedBox(width: rail ? 60 : 216, child: _navigation(rail)),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Column(
                        children: [
                          _topbar(narrow),
                          _activeJobs(),
                          const Divider(height: 1),
                          Expanded(child: body),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _navigation(bool rail) => ColoredBox(
    color: sidebar,
    child: Padding(
      padding: EdgeInsets.all(rail ? 7 : 12),
      child: LayoutBuilder(
        builder: (context, region) =>
            _navigationContent(rail, compact: region.maxHeight < 380),
      ),
    ),
  );

  Widget _navigationContent(bool rail, {required bool compact}) {
    final sections = <Widget>[
      const SizedBox(height: 6),
      Row(
        children: [
          Container(
            width: 35,
            height: 35,
            decoration: BoxDecoration(
              color: raised,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              color: orange,
              size: 23,
            ),
          ),
          if (!rail) ...[
            const SizedBox(width: 8),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Студия озвучки',
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    'Game Dubbing',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: 26),
      for (final section in StudioView.values)
        _navButton(
          section.label,
          section.icon,
          rail,
          view == section,
          () => _navigate(section),
        ),
      const SizedBox(height: 16),
      if (!rail)
        Row(
          children: [
            const Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: 7),
                child: Text(
                  'ИГРЫ',
                  style: TextStyle(
                    color: muted,
                    fontSize: 10,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Обновить игры',
              onPressed: studio.connected ? _loadGames : null,
              icon: const Icon(Icons.refresh, size: 16),
            ),
          ],
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact) ...sections,
        Expanded(
          child: ListView(
            children: [
              if (compact) ...sections,
              for (final item in games)
                _navButton(
                  string(item['title']).isEmpty
                      ? string(item['game'])
                      : string(item['title']),
                  Icons.inventory_2_outlined,
                  rail,
                  item['game'] == game,
                  () => _pickGame(string(item['game'])),
                ),
              _navButton(
                'Добавить игру',
                Icons.add_rounded,
                rail,
                false,
                () => _navigate(StudioView.steam),
              ),
            ],
          ),
        ),
        const Divider(height: 14),
        _navButton(
          studio.connected ? 'CLI подключён' : 'Подключение CLI',
          studio.connected
              ? Icons.check_circle_outline
              : Icons.settings_outlined,
          rail,
          false,
          () => showCliSettings(context, studio),
        ),
      ],
    );
  }

  Widget _navButton(
    String label,
    IconData icon,
    bool rail,
    bool selected,
    VoidCallback action,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Tooltip(
      message: rail ? label : '',
      child: Material(
        color: selected ? raised : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: rail ? 8 : 10,
              vertical: 9,
            ),
            child: Row(
              children: [
                Icon(icon, size: 17, color: selected ? orange : muted),
                if (!rail) ...[
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? orange : ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _topbar(bool narrow) => SizedBox(
    height: 62,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 22),
      child: Row(
        children: [
          const Icon(Icons.inventory_2_outlined, size: 16, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              gameTitle.isEmpty ? view.label : '$gameTitle  ›  ${view.label}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InterfaceScaleMenu(studio),
          IconButton(
            tooltip: 'Версии и обновления',
            onPressed: () => showCliSettings(context, studio),
            icon: Badge(
              isLabelVisible:
                  studio.canInstall ||
                  studio.appUpdates?.phase == AppUpdatePhase.ready,
              smallSize: 7,
              child: const Icon(Icons.system_update_alt, size: 19),
            ),
          ),
          const SizedBox(width: 6),
          if (narrow)
            IconButton(
              tooltip: 'Сборка и этапы',
              onPressed: game.isEmpty ? null : _openBuild,
              icon: const Icon(Icons.layers_outlined),
            )
          else
            FilledButton.icon(
              onPressed: game.isEmpty ? null : _openBuild,
              icon: const Icon(Icons.layers_outlined, size: 18),
              label: const Text('Сборка и этапы'),
            ),
        ],
      ),
    ),
  );

  Future<void> _openBuild() async {
    final started = await showBuild(
      context,
      studio,
      game,
      profile,
      games.length > 1,
    );
    if (mounted && started == true) _navigate(StudioView.jobs);
  }

  Widget _activeJobs() => ListenableBuilder(
    listenable: studio.jobs,
    builder: (context, _) {
      final active = studio.jobs.active;
      final local = studio.jobs.local;
      if (active.isEmpty && local.isEmpty) return const SizedBox.shrink();
      final current = active.firstOrNull;
      final status = current?.status;
      final other = active.length + local.length - 1;
      final title = current == null
          ? local.first
          : '${studio.jobs.title(current.game)} · ${jobTitle(current.status)}';
      final detail = current == null ? 'В работе' : _jobDescription(current);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Material(
          color: panel,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: () => _navigate(StudioView.jobs),
            borderRadius: BorderRadius.circular(8),
            child: Tooltip(
              message: 'Открыть задания',
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.monitor_heart_outlined,
                          size: 15,
                          color: orange,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            '$title · $detail',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (other > 0) Tag('Ещё $other'),
                        const Icon(Icons.chevron_right, size: 17),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: status == null ? null : jobProgress(status),
                      semanticsLabel: 'Ход задания',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  String _jobDescription(ProfileJob job) {
    if (studio.jobs.error(job.game) != null) {
      return 'Статус временно недоступен';
    }
    final description = jobProgressText(job.status);
    return description.isEmpty ? jobState(job.status['state']) : description;
  }

  Widget _libraryWorkspace(bool narrow) {
    if (narrow && mobileDetail && selected.isNotEmpty) return _editor();
    if (narrow) return _library();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _library()),
        const VerticalDivider(width: 1),
        SizedBox(
          width: MediaQuery.sizeOf(context).width > 1280 ? 420 : 346,
          child: _editor(),
        ),
      ],
    );
  }

  Widget _editor() {
    if (selected.isEmpty) {
      return const ColoredBox(
        color: detail,
        child: Center(
          child: Text('Выберите реплику', style: TextStyle(color: muted)),
        ),
      );
    }
    final key = '$game/$selected';
    return LineEditor(
      key: ValueKey(key),
      studio: studio,
      deck: deck,
      game: game,
      id: selected,
      review: view == StudioView.review,
      draft: drafts[key],
      saveDraft: (value) =>
          value == null ? drafts.remove(key) : drafts[key] = value,
      pendingJob: lineJobs[key],
      onJob: (value) {
        if (value == null) {
          lineJobs.remove(key);
        } else {
          lineJobs[key] = value;
        }
      },
      close: _closeLine,
      changed: () {
        unawaited(_loadProfile());
        unawaited(_loadLines(pickFirst: view == StudioView.review));
      },
    );
  }

  Widget _library() => LayoutBuilder(
    builder: (context, region) => SingleChildScrollView(
      primary: false,
      child: SizedBox(
        height: region.maxHeight < 420 ? 420 : region.maxHeight,
        child: _libraryContent(),
      ),
    ),
  );

  Widget _libraryContent() {
    final review = view == StudioView.review;
    final sections = (profile['folders'] as Json? ?? {}).keys.toList()..sort();
    final actors = (profile['characters'] as List? ?? []).cast<String>();
    final all = integer(profile['total']);
    final ready = integer(profile['dubbed']);
    final ratio = all > 0 ? (ready / all).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(19, 20, 19, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      review ? 'Проверка дублей' : 'Реплики',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    Text(
                      review
                          ? 'Реплики с замечаниями к звучанию.'
                          : 'Прослушивайте оригинал и дубли в одном месте.',
                      style: const TextStyle(color: muted),
                    ),
                  ],
                ),
              ),
              if (all > 0 && MediaQuery.sizeOf(context).width > 720)
                SizedBox(
                  width: 108,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Озвучено ${(ratio * 100).round()}%',
                        style: const TextStyle(color: aqua, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: ratio,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          if (!review)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: query,
                    focusNode: searchFocus,
                    onChanged: (_) => _filter(true),
                    decoration: const InputDecoration(
                      hintText: 'Поиск по тексту или ID',
                      prefixIcon: Icon(Icons.search, size: 19),
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                StudioSelect(
                  label: 'Область поиска',
                  value: dubText ? 'dub' : '',
                  values: const {'': 'Все тексты', 'dub': 'Текст дубля'},
                  changed: (value) {
                    setState(() => dubText = value == 'dub');
                    _filter();
                  },
                ),
              ],
            ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 7,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StudioSelect(
                label: 'Эпизод',
                icon: Icons.folder_open_outlined,
                value: episode,
                values: {
                  '': 'Все эпизоды',
                  for (final id in sections) id: episodeLabel(id),
                },
                changed: (value) {
                  setState(() => episode = value);
                  _filter();
                },
              ),
              if (!review) ...[
                StudioSelect(
                  label: 'Персонаж',
                  icon: Icons.person_outline,
                  value: character,
                  values: {
                    '': 'Все персонажи',
                    for (final id in actors) id: characterLabel(id),
                  },
                  changed: (value) {
                    setState(() => character = value);
                    _filter();
                  },
                ),
                StudioSelect(
                  label: 'Состояние',
                  icon: Icons.filter_list,
                  value: dubbed ? 'dubbed' : '',
                  values: const {'': 'Любой статус', 'dubbed': 'Озвученные'},
                  changed: (value) {
                    setState(() => dubbed = value.isNotEmpty);
                    _filter();
                  },
                ),
              ],
              if (episode.isNotEmpty ||
                  character.isNotEmpty ||
                  dubbed ||
                  dubText ||
                  query.text.isNotEmpty)
                IconButton(
                  tooltip: 'Сбросить фильтры',
                  onPressed: () {
                    setState(() {
                      episode = '';
                      character = '';
                      dubbed = false;
                      dubText = false;
                      query.clear();
                    });
                    _filter();
                  },
                  icon: const Icon(Icons.close, size: 16),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$total · ${review ? 'К ПРОВЕРКЕ' : 'РЕПЛИКИ'}',
                            style: const TextStyle(
                              color: muted,
                              fontSize: 10,
                              letterSpacing: .7,
                            ),
                          ),
                        ),
                        const Text(
                          'СОСТОЯНИЕ',
                          style: TextStyle(
                            color: muted,
                            fontSize: 10,
                            letterSpacing: .7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (loading)
                    const LinearProgressIndicator(minHeight: 1)
                  else
                    const Divider(height: 1),
                  Expanded(child: _list()),
                  if (total > page) ...[
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.only(left: 12, right: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: mono(
                              '${offset + 1}–${(offset + page).clamp(0, total)} из $total',
                            ),
                          ),
                          IconButton(
                            tooltip: 'Предыдущая страница',
                            onPressed: offset > 0
                                ? () {
                                    offset -= page;
                                    _loadLines();
                                  }
                                : null,
                            icon: const Icon(Icons.chevron_left, size: 17),
                          ),
                          IconButton(
                            tooltip: 'Следующая страница',
                            onPressed: offset + page < total
                                ? () {
                                    offset += page;
                                    _loadLines();
                                  }
                                : null,
                            icon: const Icon(Icons.chevron_right, size: 17),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list() {
    if (!studio.connected) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                studio.initialized
                    ? studio.cliError ?? 'Подключите CLI'
                    : 'Подключаем CLI…',
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted),
              ),
              if (studio.initialized)
                TextButton(
                  onPressed: () => showCliSettings(context, studio),
                  child: const Text('Настройки CLI'),
                ),
            ],
          ),
        ),
      );
    }
    if (error != null) {
      return Center(
        child: Text(error!, style: const TextStyle(color: red)),
      );
    }
    if (lines.isEmpty) {
      return Center(
        child: Text(
          loading
              ? 'Загружаем реплики…'
              : game.isEmpty
              ? 'Добавьте профиль игры'
              : 'Реплики не найдены',
          style: const TextStyle(color: muted),
        ),
      );
    }
    return ListView.separated(
      itemCount: lines.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final line = lines[index];
        final t = line['texts'] as Json? ?? {};
        final id = string(line['id']);
        final shown = [
          t['prepared'],
          t['translation'],
          t['official_subtitle'],
          t['source'],
          line['reason'],
          id,
        ].map(string).firstWhere((value) => value.isNotEmpty);
        final active = selected == id;
        final isReady = line['saved_state'] == 'ready';
        return Material(
          color: active ? raised : panel,
          child: InkWell(
            onTap: () => _pickLine(id),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color: active ? orange : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shown,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        mono(
                          '${characterLabel(string(line['character']))} · $id',
                          lines: 1,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (line['reason'] != null)
                    const Tag('К проверке', color: orange)
                  else
                    Tag(
                      isReady ? 'Озвучено' : 'В очереди',
                      color: isReady ? green : muted,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _toolPage() => ToolPage(
    key: ValueKey((view, game, generation)),
    studio: studio,
    view: view,
    game: game,
    onImport: (id) async {
      await _loadGames(id);
      if (mounted && game == id) _navigate(StudioView.lines);
    },
    deck: deck,
  );
}

String characterLabel(String value) => value.isEmpty
    ? 'Без персонажа'
    : value
          .split(RegExp('[-_]'))
          .where((word) => word.isNotEmpty)
          .map((word) => word[0].toUpperCase() + word.substring(1))
          .join(' ');
String episodeLabel(String value) {
  final id = RegExp(
    r'^episode[-_ ]?0*(\d+)$',
    caseSensitive: false,
  ).firstMatch(value);
  return id == null ? value : 'Эпизод ${id[1]}';
}
