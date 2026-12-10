import {
  $, $$, call, count, escapeHTML as esc, icon, empty, showError, engineOptions,
  engineLabel, options, deviceOptions, dialog, busy, toast,
} from "./core.js";

const stages = [
  ["build", "Полная сборка"], ["characters", "Подготовить голоса"], ["lora", "Обучить LoRA"],
  ["lora-upgrade", "Улучшить готовую LoRA"], ["text", "Подготовить переводы"],
  ["adapt", "Подготовить текст дубля"], ["stress", "Расставить ударения"],
  ["render_missing", "Озвучить недостающие реплики"], ["render_folders", "Озвучить директории"],
  ["redub_folder", "Переозвучить директории"], ["pack", "Собрать архив"], ["subtitles", "Извлечь субтитры"],
];
const names = Object.fromEntries([...stages, ["compare", "Запись проб"]]);
export const activeJob = (job) => ["starting", "running", "stopping"].includes(job?.state);
export const jobState = (state) => ({
  starting: "Подготовка", running: "В работе", stopping: "Остановка", completed: "Завершено",
  stopped: "Остановлено", canceled: "Остановлено", interrupted: "Прервано", failed: "Ошибка",
})[state] ?? state;
export function jobProgress(job) {
  const ratio = job.total ? Math.min(100, 100 * job.done / job.total) : 0;
  const item = job.item || "";
  return `${job.total ? `<div class="progress-track" role="progressbar" aria-label="Ход задания" aria-valuenow="${Math.round(ratio)}"><i style="width:${ratio}%"></i></div>` : ""}
    ${job.stage || item || job.total ? `<p class="hint">${esc(names[job.stage] || job.stage || "")} ${job.total ? `· ${count(job.done)} / ${count(job.total)}` : ""} ${item ? `<code>${esc(item)}</code>` : ""}</p>` : ""}`;
}

export async function buildDialog(ctx) {
  if (!ctx.game) return;
  const profile = ctx.profile ?? {};
  const available = stages.filter(([id]) => id !== "subtitles" || profile.subtitles)
    .filter(([id]) => !profile.tree_only || id === "pack");
  const modal = dialog("Сборка и этапы", `
    <div class="fields">
    <label class="field">Профиль<select id="build-game"><option value="current">${esc(profile.game || ctx.game)}</option>${ctx.games.length > 1 ? '<option value="all">Все игры</option>' : ""}</select></label>
    <label class="field">Этап<select id="stage">${options(available, "build")}</select></label>
    <label class="field">Движок<select id="build-engine">${engineOptions(ctx.engine)}</select></label>
    <label class="field">Устройство<select id="build-device">${deviceOptions(ctx.device)}</select></label>
    </div>
    <label class="field" id="actor-label" hidden>Персонаж<select id="build-actor">${options([["", "Все персонажи"], ...(profile.characters ?? []).map((id) => [id, id])], "")}</select></label>
    <div id="folder-controls" hidden></div>
    <p id="build-hint" class="hint"></p>
    <div class="dialog-foot"><button class="button subtle" type="button" id="build-estimate" hidden>Рассчитать</button><button type="button" class="button primary" id="build-submit">${icon("play")} Запустить</button></div>`);
  const stage = $("#stage", modal);
  const scope = $("#build-game", modal);
  let picked = new Set();
  let folderRequest = 0;
  let parent = ".";
  const config = () => ({
    game: ctx.game, operation: stage.value, engine: $("#build-engine").value, device: $("#build-device").value,
  });
  const forFolders = () => ["render_folders", "redub_folder"].includes(stage.value);
  const folderArgs = () => ({folders: [...picked], missing: stage.value === "render_folders", force_synthesis: !$("#reuse").checked});

  async function folders() {
    const token = ++folderRequest;
    const listed = $("#folder-list", modal);
    const missing = stage.value === "render_folders";
    listed.innerHTML = empty("Загружаем директории", "", "folder");
    try {
      const result = await call("list_dub_folders", {game: ctx.game, parent, missing});
      if (token !== folderRequest || !modal.open) return;
      const all = parent === "." ? [{folder: ".", total: result.total}] : [];
      const rows = [...all, ...(result.folders ?? [])];
      listed.innerHTML = `${parent !== "." ? `<button class="button subtle" type="button" id="folder-up">${icon("chevron-left")} Выше</button> <small class="mono">${esc(parent)}</small>` : ""}`
        + rows.map((row) => `<div class="folder-row">
          <label class="check"><input type="checkbox" value="${esc(row.folder)}" ${picked.has(row.folder) ? "checked" : ""} ${row.total ? "" : "disabled"}>
          ${row.folder === "." ? "Все директории" : esc(row.folder.split("/").at(-1))}</label>
          <small title="${row.lines ? `Готовые WAV: ${count(row.dubbed)} из ${count(row.lines)}` : ""}">${count(row.total)}</small>
          ${row.has_children ? `<button class="icon-button" type="button" data-folder="${esc(row.folder)}" aria-label="Открыть ${esc(row.folder)}">${icon("chevron-right")}</button>` : ""}
          </div>`).join("");
      if (!rows.length) listed.insertAdjacentHTML("beforeend", empty("В этой директории нет реплик", "", "folder"));
      $("#folder-up", listed)?.addEventListener("click", () => {
        parent = parent.split("/").slice(0, -1).join("/") || ".";
        folders();
      });
      listed.onclick = (event) => {
        const child = event.target.closest("[data-folder]");
        if (child) {
          parent = child.dataset.folder;
          folders();
        }
      };
      listed.onchange = (event) => {
        if (event.target.checked) picked.add(event.target.value);
        else picked.delete(event.target.value);
        $("#folder-selection").textContent = `Выбрано директорий: ${picked.size}`;
        $("#build-hint").textContent = "";
      };
    } catch (error) {
      if (token === folderRequest) showError(listed, error);
    }
  }

  function showStage() {
    $("#actor-label").hidden = stage.value !== "lora-upgrade";
    $("#folder-controls").hidden = $("#build-estimate").hidden = !forFolders();
    $("#build-hint").textContent = stage.value === "pack" && profile.archive === "ready" ? "В профиле уже есть готовый архив." : "";
    folderRequest++;
    if (forFolders()) {
      picked = new Set();
      parent = ".";
      $("#folder-controls").innerHTML = `<label class="check"><input type="checkbox" id="reuse" ${stage.value === "render_folders" ? "checked" : ""}>Переиспользовать подходящие дубли</label>
        <p class="hint" id="folder-selection">Выбрано директорий: 0</p><div id="folder-list"></div>`;
      $("#reuse").onchange = () => { $("#build-hint").textContent = ""; };
      folders();
    }
  }

  stage.onchange = showStage;
  scope.onchange = () => {
    stage.innerHTML = options(scope.value === "all" ? stages.filter(([id]) => ["build", "stress"].includes(id)) : available, "build");
    showStage();
  };
  $("#build-estimate").onclick = (event) => busy(event.currentTarget, async () => {
    if (!picked.size) throw new Error("Выберите директории");
    const {operation, ...base} = config();
    const result = await call("estimate_redub_folders", {...base, ...folderArgs()});
    $("#build-hint").textContent = `Новый синтез: ${count(result.synthesize)} · Копирование: ${count(result.copy)} · Сохранение: ${count(result.keep)} · Уже готово: ${count(result.resumed)} · Требуют проверки: ${count(result.unavailable)}`;
  });
  $("#build-submit").onclick = (event) => busy(event.currentTarget, async () => {
    const args = config();
    if (scope.value === "all") args.all_games = true;
    if (stage.value === "lora-upgrade") args.character = $("#build-actor").value;
    if (forFolders()) {
      if (!picked.size) throw new Error("Выберите директории");
      Object.assign(args, folderArgs());
    }
    await call("start_job", args);
    modal.close();
    toast("Задание добавлено");
    ctx.openJobs();
  });
  showStage();
}

export async function toolPage(view, root, ctx, signal) {
  root.innerHTML = empty("Загрузка");
  try {
    switch (view) {
    case "jobs": return await jobsPage(root, ctx, signal);
    case "engines": return await enginesPage(root, ctx, signal);
    case "steam": return await steamPage(root, ctx, signal);
    case "wav": return singlePage(root, ctx);
    }
  } catch (error) {
    if (!signal.aborted) showError(root, error);
  }
}

function heading(title, line, action = "") {
  return `<div class="tool-head"><div><h1>${title}</h1><p>${line}</p></div>${action}</div>`;
}

async function jobsPage(root, ctx, signal) {
  root.innerHTML = heading("Задания", "Ход работы, результаты и остановка фоновых операций.",
    `<button class="button" id="refresh-jobs" type="button">${icon("refresh")} Обновить</button>`)
    + '<div id="jobs-list"></div>';
  const list = $("#jobs-list", root);
  if (!ctx.game) {
    list.innerHTML = empty("Нет выбранной игры", "Откройте профиль игры в боковом меню.");
    return;
  }
  let timer = 0;
  let serial = 0;
  signal.addEventListener("abort", () => clearTimeout(timer), {once: true});
  async function refresh() {
    clearTimeout(timer);
    const token = ++serial;
    try {
      const {jobs} = await call("list_jobs", {game: ctx.game}, signal);
      if (signal.aborted || token !== serial) return;
      const expanded = new Set($$("details[open]", list).map((el) => el.dataset.job));
      list.innerHTML = jobs?.length ? jobs.map((job) => jobCard(job, expanded.has(job.job))).join("") :
        empty("Заданий пока нет", "Запустите этап сборки или запишите пробу.", "activity");
      if (jobs?.some(activeJob)) timer = setTimeout(refresh, 2000);
    } catch (error) {
      if (!signal.aborted && serial === token) showError(list, error);
    }
  }
  $("#refresh-jobs", root).onclick = refresh;
  list.onclick = (event) => {
    const button = event.target.closest("[data-stop], [data-resources]");
    if (!button) return;
    busy(button, async () => {
      if (button.dataset.stop) {
        await call("stop_job", {game: ctx.game, job: button.dataset.stop});
        toast("Запрошена остановка");
        await refresh();
      } else {
        const report = await call("get_job", {game: ctx.game, job: button.dataset.resources});
        const text = `ОЗУ: ${count(report.ram_used_mib)} МиБ занято · ${count(report.ram_available_mib)} МиБ доступно`;
        const vram = report.gpu ? `Видеопамять: ${count(report.vram_used_mib)} МиБ занято · ${count(report.vram_available_mib)} МиБ доступно` : "";
        dialog(report.gpu || "Память компьютера", `<p class="hint">${text}</p>${vram ? `<p class="hint">${vram}</p>` : ""}`);
      }
    });
  };
  await refresh();
}

function jobCard(job, expanded) {
  const detail = [job.line_id, ...(job.folders ?? (job.folder ? [job.folder] : []))].filter(Boolean).join(" · ");
  const date = job.updated ? new Date(job.updated).toLocaleString("ru-RU") : "";
  const type = job.state === "completed" ? "ready" : activeJob(job) ? "warning" : job.error ? "bad" : "";
  return `<article class="tool-card"><div class="row"><div><h3>${esc(names[job.operation] || job.operation)}</h3>
    <small class="mono">${esc(detail || date)}</small></div><div class="inline"><span class="pill ${type}">${esc(jobState(job.state))}</span>
    ${activeJob(job) ? `<button type="button" class="button subtle" data-stop="${esc(job.job)}">Остановить</button>` : ""}</div></div>
    ${jobProgress(job)}${job.error ? `<p class="hint error">${esc(job.error)}</p>` : ""}
    ${job.retries ? `<p class="hint">Повторы: ${count(job.retries)} · ${esc(job.last_retry || "")}</p>` : ""}
    ${job.recent?.length || job.journal ? `<details data-job="${esc(job.job)}" ${expanded ? "open" : ""}><summary>Последние действия</summary>
      <pre class="job-lines">${esc(job.recent?.join("\n") || "")}</pre><small class="mono">${esc(job.journal || "")}</small></details>` : ""}
    ${activeJob(job) ? `<div class="dialog-foot"><button class="button subtle" type="button" data-resources="${esc(job.job)}">Память</button></div>` : ""}</article>`;
}

async function enginesPage(root, ctx, signal) {
  root.innerHTML = heading("Движки и окружение", "Выберите движок по умолчанию и проверьте доступность моделей.")
    + `<div class="tool-card"><div class="fields"><label class="field">Движок по умолчанию<select id="preferred-engine">${engineOptions(ctx.engine)}</select></label>
    <label class="field">Устройство<select id="preferred-device">${deviceOptions(ctx.device)}</select></label></div>
    <div class="row"><button class="button primary" id="check-env" type="button">${icon("refresh")} Проверить окружение</button></div><div id="environment"></div></div>
    <div class="tool-grid" id="engine-grid"></div>`;
  const engine = $("#preferred-engine", root);
  const device = $("#preferred-device", root);
  const grid = $("#engine-grid", root);
  const env = $("#environment", root);
  let version = 0;
  async function inventory() {
    const serial = ++version;
    grid.innerHTML = empty("Проверяем модели", "", "cpu");
    try {
      const result = await call("list_engines", {device: device.value}, signal);
      if (serial !== version || signal.aborted) return;
      grid.innerHTML = (result.engines ?? []).map((item) => `<article class="tool-card">
        <div class="row"><h3>${esc(item.name)}</h3><span class="pill ${item.ready ? "ready" : "warning"}">${item.ready ? "Готов" : "Нужна подготовка"}</span></div>
        <p class="hint">LoRA: ${count(item.lora)}</p>${item.error ? `<p class="hint error">${esc(item.error)}</p>` : ""}
        <div class="dialog-foot"><button class="button subtle" type="button" data-engine="${esc(item.id)}">Проверить</button>
        ${item.files || item.lora ? `<button class="button danger" type="button" data-remove-engine="${esc(item.id)}">Удалить данные</button>` : ""}</div></article>`).join("");
    } catch (error) {
      if (!signal.aborted && serial === version) showError(grid, error);
    }
  }
  function preferences() {
    ctx.preferences(engine.value, device.value);
    inventory();
    env.innerHTML = "";
  }
  engine.onchange = device.onchange = preferences;
  $("#check-env", root).onclick = (event) => busy(event.currentTarget, () => check(engine.value));
  grid.onclick = (event) => {
    const button = event.target.closest("[data-engine], [data-remove-engine]");
    if (!button) return;
    if (button.dataset.engine) busy(button, () => check(button.dataset.engine));
    else remove(button.dataset.removeEngine);
  };
  async function check(id) {
    const args = {engine: id, device: device.value};
    env.innerHTML = empty("Проверяем окружение", engineLabel(id), "cpu");
    let report;
    try {
      report = await call("get_environment", args, signal);
    } catch (error) {
      if (!signal.aborted) showError(env, error);
      return;
    }
    if (signal.aborted || device.value !== args.device) return;
    env.innerHTML = `<details open><summary>${esc(engineLabel(id))} · ${esc(report.device)}</summary>
      <div class="fields">${report.requirements.map((item) => `<div class="row"><small>${esc(item.name)}</small><span class="pill ${item.ready ? "ready" : "warning"}">${item.ready ? "Готово" : "Нужно установить"}</span></div>`).join("")}</div>
      ${report.plan_error ? `<p class="hint error">${esc(report.plan_error)}</p>` : ""}
      ${report.plan?.length ? `<button class="button primary" type="button" id="show-install">Показать план установки</button>` : ""}</details>`;
    $("#show-install", env)?.addEventListener("click", () => {
      const modal = dialog("План установки", `<p class="hint">${esc(engineLabel(id))}</p><ol>${report.plan.map((step) => `<li>${esc(step)}</li>`).join("")}</ol>
        <div class="dialog-foot"><button class="button primary" type="button" id="install">Установить</button></div>`);
      $("#install", modal).onclick = (event) => busy(event.currentTarget, async () => {
        await call("install_environment", {...args, plan: report.plan});
        modal.close();
        toast("Окружение подготовлено");
        if (!signal.aborted) await Promise.all([inventory(), check(id)]);
      });
    });
  }
  function remove(id) {
    const modal = dialog("Удалить данные движка", `<p class="hint">${esc(engineLabel(id))}</p>
      <div class="fields"><label class="check"><input type="checkbox" id="delete-files">Веса и окружения</label>
      <label class="check"><input type="checkbox" id="delete-lora">LoRA во всех профилях</label></div>
      <div class="dialog-foot"><button class="button danger" type="button" id="remove-data">Удалить выбранное</button></div>`);
    $("#remove-data", modal).onclick = (event) => busy(event.currentTarget, async () => {
      const files = $("#delete-files").checked;
      const adapters = $("#delete-lora").checked;
      if (!files && !adapters) throw new Error("Выберите данные для удаления");
      await call("remove_engine", {engine: id, files, adapters, confirm: true});
      modal.close();
      toast("Выбранные данные удалены");
      if (!signal.aborted) await inventory();
    });
  }
  await inventory();
}

async function steamPage(root, ctx, signal) {
  root.innerHTML = heading("Импорт Steam", "Подготовьте целую игру по инструкции или добавьте отдельные аудиофайлы.",
    `<button class="button" id="steam-refresh" type="button">${icon("refresh")} Обновить</button>`) + '<div id="steam-content"></div>';
  $("#steam-refresh", root).onclick = ctx.refresh;
  const destination = $("#steam-content", root);
  destination.innerHTML = empty("Ищем установленные игры", "", "download");
  const [recipeResult, steamResult] = await Promise.allSettled([
    call("list_preparations", {}, signal), call("list_steam_games", {}, signal),
  ]);
  if (signal.aborted) return;
  const recipes = recipeResult.value?.games ?? [];
  const installed = steamResult.value?.games ?? [];
  destination.innerHTML = `<article class="tool-card"><h2>Готовые инструкции</h2>
    ${recipes.length ? recipes.map((game) => `<div class="folder-row"><div class="check"><b>${esc(game.name)}</b><code>${esc(game.app_id)}</code></div>
      <button class="button" type="button" data-prepare="${esc(game.app_id)}" data-profile="${esc(game.profile)}">${ctx.games.some((item) => item.game === game.profile) ? "Открыть профиль" : "Подготовить"}</button></div>`).join("") :
      `<p class="hint">${esc(recipeResult.reason?.message || "Подходящих установленных игр пока нет.")}</p>`}
    ${recipeResult.value?.notes?.length ? `<details><summary>Подробности поиска</summary><p class="hint">${recipeResult.value.notes.map(esc).join("<br>")}</p></details>` : ""}</article>
    <article class="tool-card"><h2>Отдельные WAV</h2>
      ${installed.length ? `<div class="fields"><label class="field">Игра<select id="steam-game">${options(installed.map((item) => [item.app_id, item.name]), installed[0]?.app_id)}</select></label>
      <label class="field">Язык оригинала<input id="source-language" placeholder="en" aria-label="Код языка оригинала"></label>
      <label class="field">Директория для осмотра<input id="steam-path" placeholder="Audio"></label></div>
      <button class="button" type="button" id="steam-inspect">${icon("search")} Найти звуковые файлы</button><div id="inspection"></div>
      <div class="fields" id="import-fields"></div><button class="button subtle" type="button" id="add-source">${icon("plus")} Добавить путь</button>
      <div class="dialog-foot"><button class="button primary" id="check-import" type="button">Проверить набор</button></div>` :
      `<p class="hint">${esc(steamResult.reason?.message || "Steam не сообщил об установленных играх.")}</p>`}</article>`;
  for (const button of $$("[data-prepare]", root)) {
    button.onclick = () => {
      if (ctx.games.some((item) => item.game === button.dataset.profile)) return ctx.switchGame(button.dataset.profile);
      busy(button, async () => {
        const result = await call("prepare_game", {app_id: button.dataset.prepare});
        await ctx.refreshGames(result.game, true);
        ctx.switchGame(result.game);
        toast("Профиль готов");
      });
    };
  }
  if (!installed.length) return;
  const row = () => `<div class="inline source-fields"><label class="field">WAV или директория<input class="source-path" placeholder="Audio/Episode-01"></label>
    <label class="field">Персонаж<input class="source-character" placeholder="robert"></label></div>`;
  $("#import-fields").innerHTML = row();
  $("#add-source").onclick = () => $("#import-fields").insertAdjacentHTML("beforeend", row());
  $("#steam-inspect").onclick = (event) => busy(event.currentTarget, async () => {
    const result = await call("inspect_steam_game", {app_id: $("#steam-game").value, path: $("#steam-path").value.trim()}, signal);
    $("#inspection").innerHTML = `<p class="hint">${Object.entries(result.formats ?? {}).map(([type, total]) => `${esc(type)} · ${count(total)}`).join(" / ") || "Звуковые форматы не найдены."}</p>
      ${Object.entries(result.examples ?? {}).map(([type, items]) => `<details><summary>${esc(type)}</summary><pre class="job-lines">${esc(items.join("\n"))}</pre></details>`).join("")}`;
  });
  $("#check-import").onclick = (event) => busy(event.currentTarget, async () => {
    const sources = $$(".source-fields").map((el) => ({path: $(".source-path", el).value.trim(), character: $(".source-character", el).value.trim()}));
    if (sources.some(({path, character}) => !path || !character)) throw new Error("Заполните путь и персонажа для каждой строки");
    const args = {app_id: $("#steam-game").value, source_language: $("#source-language").value.trim(), sources};
    const report = await call("prepare_steam_episode", args, signal);
    const modal = dialog("Подтвердить импорт", `<p class="hint">Реплик в наборе: ${count(report.selected)} · Будет добавлено: ${count(report.added)} · Пар субтитров: ${count(report.paired_subtitles)}</p>
      <div class="dialog-foot"><button class="button primary" id="apply-import" type="button">Импортировать</button></div>`);
    $("#apply-import", modal).onclick = (click) => busy(click.currentTarget, async () => {
      const result = await call("prepare_steam_episode", {...args, apply: true});
      modal.close();
      await ctx.refreshGames(result.game, true);
      ctx.switchGame(result.game);
      toast("Реплики импортированы");
    });
  });
}

function singlePage(root, ctx) {
  root.innerHTML = heading("Один WAV", "Озвучьте отдельную запись и скачайте результат.")
    + `<form class="tool-card" id="wav-form">
    <div class="fields">
    <label class="field">Оригинальный WAV<input type="file" name="original" accept=".wav,audio/wav" required></label>
    <label class="field">Прежний дубль, если есть<input type="file" name="previous" accept=".wav,audio/wav"></label>
    <label class="field">Движок<select name="tts">${engineOptions(ctx.engine)}</select></label>
    <label class="field">Устройство<select name="device">${deviceOptions(ctx.device)}</select></label>
    <label class="field">Интонация<select name="intonation">${options([["", "По умолчанию"],["no-intonation", "Только подгонка времени"],["transfer-pitch", "Мелодика оригинала"],["whisper", "Шёпот"]], "")}</select></label>
    <label class="field">Исходная фраза<input name="english" placeholder="Необязательно"></label></div>
    <label class="field">Текст дубля<textarea name="text" required></textarea></label>
    <button class="button primary" type="submit">${icon("spark")} Озвучить WAV</button><div id="wav-result"></div></form>`;
  const form = $("#wav-form", root);
  let url;
  form.onsubmit = (event) => {
    event.preventDefault();
    busy($("button[type=submit]", form), async () => {
      const result = $("#wav-result", form);
      if (url) URL.revokeObjectURL(url);
      result.textContent = "";
      const response = await fetch("/api/wav", {method: "POST", body: new FormData(form)});
      if (!response.ok) throw new Error((await response.json()).error);
      url = URL.createObjectURL(await response.blob());
      result.innerHTML = `<div class="row"><audio controls src="${esc(url)}"></audio><a class="button" href="${esc(url)}" download="dub.wav">${icon("download")} Скачать WAV</a></div>`;
    });
  };
}
