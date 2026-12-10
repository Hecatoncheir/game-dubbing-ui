import {
  $, $$, call, count, escapeHTML as esc, icon, paintIcons, empty, showError, engineOptions,
  engineLabel, options, engines, deviceOptions, dialog, busy, toast, storage, save,
} from "./core.js";
import { audioCard, wireAudio, stopAudio, previewAudio } from "./audio.js";
import { toolPage, buildDialog, activeJob, jobState, jobProgress } from "./tools.js";

const navigation = {
  library: ["Реплики", "rows"], review: ["Проверка", "review"], jobs: ["Задания", "activity"],
  engines: ["Окружение", "cpu"], steam: ["Импорт Steam", "download"], wav: ["Один WAV", "waveform"],
};
const states = {
  ready: ["Озвучено", "ready", "check"], pending_source: ["Нет оригинала", "", ""],
  pending_translation: ["Нет перевода", "", ""], pending_adaptation: ["Нет текста", "", ""],
  pending_dub: ["Ждёт озвучки", "", ""], blocked: ["Есть ошибка", "bad", "alert"],
};
const pageSize = 10;
const state = {
  view: "library", game: "", games: [], profile: null, target: "", offset: 0, rows: [],
  engine: storage("engine", "omnivoice"), device: storage("device"), line: null,
  drafts: new Map(), jobs: new Map(), generation: new Map(), pendingPreviews: new Set(),
};
if (!engines.some(([id]) => id === state.engine)) state.engine = "omnivoice";
if (!["", "cosy-auto", "hybrid", "cpu", "gpu"].includes(state.device)) state.device = "";

function stamp(key) {
  state.generation.get(key)?.abort();
  const controller = new AbortController();
  state.generation.set(key, controller);
  return controller.signal;
}

$("#navigation").innerHTML = Object.entries(navigation).map(([id, [label, glyph]]) =>
  `<button type="button" class="nav-button" data-view="${id}" title="${label}">${icon(glyph)}<span>${label}</span></button>`).join("");
$("#refresh-games").innerHTML = icon("refresh");
paintIcons();

function connected(success) {
  $("#connection-dot").className = success ? "online" : "failed";
  $("#connection-label").textContent = success ? "CLI подключён" : "Нет связи с CLI";
}

function chooseSelect(el, pairs) {
  const previous = el.value;
  el.innerHTML = options(pairs, previous);
  if (!pairs.some(([id]) => id === previous)) el.value = "";
  el.disabled = pairs.length < 2;
}

function renderGames() {
  $("#game-list").innerHTML = state.games.map((game) => {
    const title = game.title || game.game;
    const mark = [...title][0]?.toUpperCase() ?? "И";
    return `<button type="button" class="nav-button game-button${game.game === state.game ? " current" : ""}" data-game="${esc(game.game)}" title="${esc(game.error || title)}" aria-label="${esc(title)}">
      <span class="game-symbol">${esc(mark)}</span><span>${esc(title)}</span><span class="trailing">${icon("chevron-right")}</span></button>`;
  }).join("");
  $("#crumb-game").textContent = selectedGame()?.title || state.game || "Игры";
  $("#open-build").disabled = !state.game && state.games.length === 0;
}

function selectedGame() {
  return state.games.find(({game}) => game === state.game);
}

async function refreshGames(preferred, force = false) {
  const signal = stamp("games");
  try {
    const info = await call("list_games", {}, signal);
    state.games = info.games ?? [];
    const select = [preferred, state.game, storage("game")].find((item) =>
      state.games.some(({game}) => game === item)) ?? state.games[0]?.game ?? "";
    connected(true);
    if (select !== state.game || force) selectGame(select);
    else {
      renderGames();
      if (select) refreshProfile();
      else refreshCurrentView();
    }
  } catch (error) {
    if (signal.aborted) return;
    connected(false);
    if (!state.game) showError($("#line-list"), error);
    else toast(error.message, true);
    $("#listbox").setAttribute("aria-busy", "false");
  }
}

function selectGame(game) {
  state.game = game;
  state.profile = null;
  save("game", game);
  resetFilters();
  clearLine();
  renderGames();
  renderProfile();
  refreshProfile();
  refreshCurrentView();
}

async function refreshProfile() {
  const signal = stamp("profile");
  if (!state.game) return;
  try {
    state.profile = await call("get_profile_status", {game: state.game}, signal);
    renderProfile();
  } catch (error) {
    if (!signal.aborted) toast(error.message, true);
  }
}

function renderProfile() {
  const game = state.profile ?? selectedGame();
  const percent = game?.total ? Math.min(100, Math.round(game.dubbed / game.total * 100)) : 0;
  $("#project-progress").innerHTML = game?.total ? `<div class="progress-caption"><span>Озвучено</span><b title="${count(game.dubbed)} из ${count(game.total)}">${percent}%</b></div><div class="progress-track"><i style="width:${percent}%"></i></div>` : "";
  chooseSelect($("#episode"), [["", "Все эпизоды"], ...Object.keys(state.profile?.folders ?? {}).sort(Intl.Collator("ru", {numeric: true}).compare).map((id) => {
    const match = /^episode[-_ ]?0*(\d+)$/i.exec(id);
    return [id, match ? `Эпизод ${match[1]}` : id];
  })]);
  chooseSelect($("#character"), [["", "Все персонажи"], ...(state.profile?.characters ?? []).map((id) => [id, characterLabel(id)])]);
}

function characterLabel(id) {
  return id ? id.replace(/[_-]/g, " ").replace(/\b[a-z]/g, (letter) => letter.toUpperCase()) : "Без персонажа";
}

function readView() {
  const requested = location.hash.slice(1);
  return Object.hasOwn(navigation, requested) ? requested : "library";
}

function applyView() {
  clearTimeout(searchTimer);
  stamp("tool");
  stamp("lines");
  state.view = readView();
  document.documentElement.dataset.view = state.view;
  for (const button of $$("[data-view]")) {
    if (button === document.documentElement) continue;
    const active = button.dataset.view === state.view;
    button.classList.toggle("active", active);
    if (active) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  }
  $("#crumb-view").textContent = navigation[state.view][0];
  const lines = state.view === "library" || state.view === "review";
  $("#workspace").hidden = !lines;
  $("#tool-view").hidden = lines;
  $("#library-title").textContent = state.view === "review" ? "Проверка дублей" : "Реплики";
  $("#library-description").textContent = state.view === "review" ?
    "Реплики с замечаниями к темпу, дикции или звучанию." :
    "Найдите реплику, прослушайте и отредактируйте дубль.";
  $("#searchbar").hidden = state.view === "review";
  $("#character-filter").hidden = state.view === "review";
  $("#status-filter").hidden = state.view === "review";
  state.offset = 0;
  $("#workspace").classList.remove("show-detail");
  stamp("editor");
  stopAudio();
  refreshCurrentView();
  if (lines && state.line) renderLine();
}

function setView(view) {
  if (location.hash === "#" + view || !location.hash && view === "library") {
    applyView();
    return;
  }
  location.hash = view;
}

function refreshCurrentView() {
  const lines = state.view === "library" || state.view === "review";
  if (lines) return loadLines();
  const signal = stamp("tool");
  return toolPage(state.view, $("#tool-view"), context(), signal);
}

function context() {
  return {
    game: state.game, games: state.games, profile: state.profile, engine: state.engine, device: state.device,
    switchGame: (game) => { selectGame(game); setView("library"); },
    refreshGames, refresh: refreshCurrentView, openJobs: () => setView("jobs"),
    preferences: (engine, device) => {
      state.engine = engine;
      state.device = device;
      save("engine", engine);
      save("device", device);
    },
  };
}

function resetFilters() {
  $("#query").value = "";
  $("#search-scope").value = "all";
  $("#episode").value = "";
  $("#character").value = "";
  $("#line-status").value = "";
  state.offset = 0;
}

function filterArgs() {
  const args = {game: state.game, limit: pageSize, offset: state.offset};
  if ($("#episode").value) args.folder = $("#episode").value;
  if (state.view === "library") {
    args.query = $("#query").value.trim();
    args.dub_text_only = $("#search-scope").value === "dub";
    args.character = $("#character").value;
    args.dubbed = $("#line-status").value === "dubbed";
  }
  $("#reset-filters").hidden = !(args.folder || args.query || args.dub_text_only || args.character || args.dubbed);
  for (const filter of $$(".filter")) filter.classList.toggle("filtered", Boolean($("select", filter).value));
  return args;
}

async function loadLines(selectFirst = true) {
  const signal = stamp("lines");
  const list = $("#line-list");
  const review = state.view === "review";
  $("#pagination").innerHTML = "";
  const args = filterArgs();
  if (!args.game) {
    state.rows = [];
    list.innerHTML = empty("Выберите игру", "Добавьте установленную игру из Steam или откройте директорию с профилями.", "box");
    $("#list-count").textContent = "РЕПЛИКИ";
    $("#listbox").setAttribute("aria-busy", "false");
    return;
  }
  $("#listbox").setAttribute("aria-busy", "true");
  if (!state.rows.length) list.innerHTML = empty("Загружаем реплики", "", "rows");
  try {
    const result = await call(review ? "list_review" : "search_lines", args, signal);
    if (signal.aborted) return;
    state.rows = result.lines ?? [];
    $("#list-count").textContent = `${count(result.total)} · ${review ? "К ПРОВЕРКЕ" : "РЕПЛИКИ"}`;
    list.innerHTML = state.rows.length ? state.rows.map(lineRow).join("") :
      empty(review ? "Нет реплик на проверку" : "Реплики не найдены", "Попробуйте другие фильтры.", "search");
    list.onclick = (event) => {
      const row = event.target.closest("[data-line]");
      if (row) loadLine(row.dataset.line, {open: true});
    };
    renderPagination(result.total);
    if (selectFirst && !state.rows.some(({id}) => id === state.target)) {
      if (state.rows.length > 0) loadLine(state.rows[0].id);
      else clearLine();
    }
  } catch (error) {
    if (!signal.aborted) showError(list, error);
  } finally {
    if (!signal.aborted) $("#listbox").setAttribute("aria-busy", "false");
  }
}

function lineRow(item) {
  const t = item.texts ?? {};
  const text = t.prepared || t.translation || t.official_subtitle || t.source || item.reason || item.id;
  const [label, css, glyph] = item.reason ? ["К проверке", "warning", "alert"] : states[item.saved_state] ?? ["В очереди", "", ""];
  const selected = item.id === state.target;
  return `<button class="line-row${selected ? " selected" : ""}" type="button" data-line="${esc(item.id)}" aria-current="${selected}" title="${esc(text)}">
    <span class="line-copy"><span class="line-text">${esc(text)}</span>
    <span class="line-meta"><span>${esc(characterLabel(item.character))}</span><span class="separator">·</span><span class="mono">${esc(item.id)}</span></span></span>
    <span class="pill ${css}">${glyph ? icon(glyph) : ""}${label}</span></button>`;
}

function renderPagination(total) {
  if (total <= pageSize) return;
  const element = $("#pagination");
  element.innerHTML = `<span>${count(state.offset + 1)}–${count(Math.min(total, state.offset + pageSize))} из ${count(total)}</span>
    <div class="inline"><button class="icon-button" id="prev" aria-label="Предыдущая страница" type="button" ${state.offset ? "" : "disabled"}>${icon("chevron-left")}</button>
    <button class="icon-button" id="next" aria-label="Следующая страница" type="button" ${state.offset + pageSize < total ? "" : "disabled"}>${icon("chevron-right")}</button></div>`;
  $("#prev").onclick = () => { state.offset -= pageSize; loadLines(); };
  $("#next").onclick = () => { state.offset += pageSize; loadLines(); };
}

function lineArgs() { return {game: state.game, id: state.target}; }
function lineKey() { return state.game + "/" + state.target; }

function clearLine() {
  stamp("editor");
  state.line = null;
  state.target = "";
  stopAudio();
  for (const row of $$(".line-row.selected")) {
    row.classList.remove("selected");
    row.setAttribute("aria-current", "false");
  }
  $("#workspace").classList.remove("show-detail");
  $("#detail-body").innerHTML = empty("Выберите реплику", "Здесь появятся запись, текст и настройки синтеза.");
}

async function loadLine(id, {open = false, reload = false} = {}) {
  if (open) {
    $("#workspace").classList.add("show-detail");
    if (matchMedia("(max-width:720px)").matches) window.scrollTo(0, 0);
  }
  if (!reload && id === state.target && state.line) return;
  const signal = stamp("editor");
  stopAudio();
  state.target = id;
  state.line = null;
  for (const row of $$(".line-row")) {
    const selected = row.dataset.line === id;
    row.classList.toggle("selected", selected);
    row.setAttribute("aria-current", selected);
  }
  $("#detail-body").innerHTML = empty("Загружаем реплику");
  try {
    state.line = await call("get_line", {...lineArgs(), engine: state.engine}, signal);
    if (!signal.aborted) renderLine();
  } catch (error) {
    if (!signal.aborted) showError($("#detail-body"), error);
  }
}

function renderLine() {
  const line = state.line;
  const root = $("#detail-body");
  if (!line) return;
  const t = line.texts ?? {};
  const key = lineKey();
  const draft = state.drafts.get(key) ?? {text: t.prepared || t.translation || t.official_subtitle || "", engine: state.engine, whisper: false};
  const source = t.source || "Текст оригинала отсутствует.";
  const takes = (line.takes ?? []).map((take) => takeView(take)).join("");
  const folding = line.timelines?.length ? `<details class="hint"><summary>Фрагменты в кат-сценах</summary>${line.timelines.map((entry) =>
    `<div class="mono">${esc(entry.track)} · ${entry.start_seconds?.toFixed(2)}–${entry.end_seconds?.toFixed(2)} с</div>`).join("")}</details>` : "";
  root.innerHTML = `<div class="enter">
    <div class="detail-head"><div><h2>${esc(characterLabel(line.character))}</h2><p class="detail-id">${esc(line.id)}</p></div>
      <button class="icon-button" type="button" id="close-line" aria-label="Закрыть реплику" title="Закрыть реплику">${icon("close")}</button></div>
    ${line.problem ? `<p class="job-note error">${esc(line.problem)}</p>` : ""}
    <div class="detail-block"><div class="detail-label">Прослушивание <small>${line.duration_seconds?.toFixed(2) ?? "—"} с · WAV</small></div>
      <div class="audio-stack">${audioCard("Оригинал", "Исходная дорожка", "original", "original")}
      ${line.current_wav ? audioCard("Текущий дубль", line.used_original ? "Сохранён оригинал" : "Рабочая запись", "current", "current") : '<p class="hint">У этой реплики пока нет дубля.</p>'}</div></div>
    <div class="detail-block"><div class="detail-label">Исходный текст</div><div class="source-text">${esc(source)}</div></div>
    <div class="detail-block"><label class="detail-label" for="dub-text">Текст дубля <small id="draft-mark"></small></label>
      <textarea id="dub-text" spellcheck="true" rows="3" placeholder="Введите русскую реплику">${esc(draft.text)}</textarea>
      <div class="editor-actions"><select id="line-engine" aria-label="Движок для пробы">${engineOptions(draft.engine)}</select>
      <button class="button primary" id="record-take" type="button">${icon("spark")} Записать пробу</button></div>
      <div class="editor-extra"><label class="check"><input type="checkbox" id="whisper"${draft.whisper ? " checked" : ""}>Шёпот</label>
      <button type="button" class="button subtle" id="compare-engines">Сравнить движки</button></div>
      ${t.official_subtitle && t.official_subtitle !== t.prepared ? `<details class="hint"><summary>Официальный субтитр</summary><p>${esc(t.official_subtitle)}</p></details>` : ""}
      ${folding}
      <div id="line-job"></div></div>
    <div id="line-takes" class="takes" ${takes ? "" : "hidden"}><div class="detail-label">Пробные дубли</div>${takes}</div>
    ${state.view === "review" || line.current_wav ? `<div class="line-footer">
      <button type="button" class="button subtle" id="restore-original">${icon("refresh")} Вернуть оригинал</button>
      ${state.view === "review" && line.current_wav ? `<button class="button subtle" id="keep-current" type="button">${icon("check")} Оставить дубль</button>` : ""}</div>` : ""}
    </div>`;
  wireAudio(root, state.game, line.id, line.revision);
  root.onclick = (event) => {
    const choose = event.target.closest("[data-choose]");
    if (choose) busy(choose, () => acceptTake(choose.dataset.choose, choose.dataset.revision));
  };
  $("#close-line").onclick = clearLine;
  $("#dub-text").oninput = $("#line-engine").onchange = $("#whisper").onchange = () => updateDraft(key);
  $("#record-take").onclick = (event) => preview(event.currentTarget, [$("#line-engine").value]);
  $("#compare-engines").onclick = compareDialog;
  $("#restore-original")?.addEventListener("click", () => confirmOriginal(line.revision));
  $("#keep-current")?.addEventListener("click", (event) => busy(event.currentTarget, () => acceptTake("current", line.revision)));
  if (state.drafts.has(key)) $("#draft-mark").textContent = "Черновик";
  showLineJob(state.jobs.get(key));
}

function takeView(take) {
  const meta = take.speed > 1 ? `Ускорение ×${take.speed.toFixed(2)}` : "Без ускорения";
  return `<div class="take-row">${audioCard(engineLabel(take.engine), meta, take.take, "take")}
    <div class="take-bottom"><small>${esc(take.spoken || "")}</small>
    <button type="button" class="button" data-choose="${esc(take.take)}" data-revision="${esc(take.revision)}">${icon("check")} Принять</button></div></div>`;
}

function updateDraft(key) {
  state.drafts.set(key, {text: $("#dub-text").value, engine: $("#line-engine").value, whisper: $("#whisper").checked});
  $("#draft-mark").textContent = "Черновик";
}

async function preview(button, ids) {
  const {game, id} = lineArgs();
  const key = lineKey();
  const text = $("#dub-text").value.replace(/[\r\n]+/g, " ").trim();
  const whisper = $("#whisper").checked;
  if (!text) {
    toast("Введите текст дубля", true);
    $("#dub-text").focus();
    return;
  }
  if (activeJob(state.jobs.get(key)) || state.pendingPreviews.has(key)) return;
  state.pendingPreviews.add(key);
  await busy(button, async () => {
    const info = await call("compare_takes", {
      game, id, device: state.device, variants: ids.map((engine) => ({engine, text, whisper})),
    });
    $("#modal").close();
    const job = {job: info.job, game, id, state: "starting"};
    state.jobs.set(key, job);
    watchTake(key, job);
    toast("Запущена запись пробы");
  });
  state.pendingPreviews.delete(key);
  if (key === lineKey()) showLineJob(state.jobs.get(key));
}

function compareDialog() {
  const modal = dialog("Сравнить движки", `<p class="hint">Каждый выбранный движок озвучит этот текст. Можно выбрать до шести.</p>
    <div class="fields">${engines.map(([id, label]) => `<label class="check"><input type="checkbox" value="${id}" ${id === $("#line-engine").value ? "checked" : ""}>${esc(label)}</label>`).join("")}</div>
    <div class="dialog-foot"><button type="button" class="button primary" id="compare-submit">Записать пробы</button></div>`);
  $("#compare-submit", modal).onclick = (event) => {
    const ids = $$("input:checked", modal).map((input) => input.value);
    if (ids.length < 1 || ids.length > 6) return toast("Выберите от одного до шести движков", true);
    preview(event.currentTarget, ids);
  };
}

function showLineJob(job) {
  const root = $("#line-job");
  if (!root || !job) return;
  const running = activeJob(job);
  for (const selector of ["#record-take", "#compare-engines"]) $(selector).disabled = running;
  if (job.state === "completed") {
    root.innerHTML = "";
    return;
  }
  root.innerHTML = `<div class="job-note"><div class="inline"><b>${jobState(job.state)}</b>
    ${running ? '<button class="button subtle" type="button" id="stop-line-job">Остановить</button>' : ""}</div>
    ${jobProgress(job)}${job.error ? `<p class="error">${esc(job.error)}</p>` : ""}</div>`;
  $("#stop-line-job")?.addEventListener("click", (event) => busy(event.currentTarget, () =>
    call("stop_job", {game: job.game, job: job.job}).then(() => toast("Запрошена остановка"))));
}

async function watchTake(key, started) {
  try {
    for (;;) {
      await new Promise((resolve) => setTimeout(resolve, 1150));
      const {job} = await call("get_job", {game: started.game, job: started.job});
      state.jobs.set(key, {...job, id: started.id});
      if (state.line && key === lineKey()) showLineJob(job);
      if (!activeJob(job)) {
        const onLines = state.view === "library" || state.view === "review";
        if (key === lineKey() && onLines && (job.state === "completed" || job.takes?.length)) {
          await loadLine(started.id, {reload: true});
        }
        if (job.state === "completed") toast("Проба готова к прослушиванию");
        break;
      }
    }
  } catch (error) {
    state.jobs.delete(key);
    if (state.line && key === lineKey()) renderLine();
    toast(error.message, true);
  }
}

async function acceptTake(take, revision) {
  const args = lineArgs();
  const key = lineKey();
  await call("select_take", {...args, take, revision});
  state.drafts.delete(key);
  toast(take === "original" ? "Оригинал восстановлен" : "Дубль сохранён");
  if (state.game !== args.game || !["library", "review"].includes(state.view)) return;
  if (key === lineKey()) await loadLine(args.id, {reload: true});
  await Promise.all([loadLines(state.view === "review"), refreshProfile()]);
}

function confirmOriginal(revision) {
  const modal = dialog("Вернуть оригинал", `<p class="hint">Рабочий WAV этой реплики будет заменён исходной записью.</p>
    <div class="dialog-foot"><button class="button danger" type="button" id="yes-original">Вернуть оригинал</button></div>`);
  $("#yes-original", modal).onclick = (event) => busy(event.currentTarget, async () => {
    await acceptTake("original", revision);
    modal.close();
  });
}

let searchTimer;
function search() {
  clearTimeout(searchTimer);
  stamp("lines");
  searchTimer = setTimeout(() => { state.offset = 0; loadLines(); }, 230);
}

document.addEventListener("click", (event) => {
  const view = event.target.closest("button[data-view]");
  if (view) setView(view.dataset.view);
  const game = event.target.closest("button[data-game]");
  if (game) {
    if (state.game !== game.dataset.game) selectGame(game.dataset.game);
    if (state.view !== "library") setView("library");
  }
});
$("#refresh-games").onclick = () => refreshGames();
$("#open-build").onclick = () => buildDialog(context());
$("#query").oninput = search;
for (const el of $$("#filters select, #search-scope")) el.onchange = search;
$("#reset-filters").onclick = () => { resetFilters(); loadLines(); };
$("#shortcuts").onclick = () => dialog("Горячие клавиши", `<ul class="shortcut-list">
  <li>Поиск реплик <kbd>/</kbd></li><li>Воспроизвести или поставить на паузу <kbd>Пробел</kbd></li>
  <li>Записать пробу <kbd>Ctrl + Enter</kbd></li></ul>`);
document.addEventListener("keydown", (event) => {
  if ($("#modal").open || event.repeat || $("#workspace").hidden) return;
  if (event.ctrlKey && event.key === "Enter") {
    const button = $("#record-take");
    if (button && !button.disabled) {
      event.preventDefault();
      button.click();
    }
    return;
  }
  if (event.target.closest("input, textarea, select, button, a, [contenteditable]")) return;
  if (event.key === "/" && !$("#searchbar").hidden) {
    event.preventDefault();
    $("#query").focus();
  }
  if (event.key === " " && state.line) {
    event.preventDefault();
    previewAudio();
  }
});
window.addEventListener("hashchange", applyView);
clearLine();
applyView();
refreshGames();
