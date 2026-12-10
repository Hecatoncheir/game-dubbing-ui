import { $, $$, icon, escapeHTML, toast } from "./core.js";

const audio = new Audio();
const recordings = new Map();
let playing = null;
let generation = 0;
let speechContext;
let frame = 0;

export function audioCard(label, note, key, className = "") {
  return `<div class="audio-card ${className}" data-recording="${escapeHTML(key)}">
    <button class="icon-button play" type="button" aria-label="Слушать: ${escapeHTML(label)}">${icon("play")}</button>
    <div class="audio-title"><b>${escapeHTML(label)}</b><small>${escapeHTML(note)}</small></div>
    <label class="wave"><canvas aria-hidden="true"></canvas><input type="range" min="0" max="1000" value="0" aria-label="Позиция: ${escapeHTML(label)}"></label>
    <span class="audio-time">—</span>
  </div>`;
}

function duration(seconds) {
  if (seconds < 10) return `${seconds.toFixed(2)} с`;
  return `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;
}
function sourceURL(game, id, take, revision) {
  return "/api/audio?" + new URLSearchParams({game, id, take, revision});
}

async function peaks(buffer) {
  speechContext ??= new AudioContext();
  const signal = await speechContext.decodeAudioData(buffer);
  const channel = signal.getChannelData(0);
  const bars = 85;
  const values = Array.from({length: bars}, (_, index) => {
    const start = Math.floor(index * channel.length / bars);
    const end = Math.floor((index + 1) * channel.length / bars);
    let value = 0;
    for (let cursor = start; cursor < end; cursor += Math.max(1, Math.floor((end - start) / 128))) {
      value = Math.max(value, Math.abs(channel[cursor]));
    }
    return value;
  });
  const max = Math.max(.02, ...values);
  return {values: values.map((value) => Math.pow(value / max, .74)), duration: signal.duration};
}

function recording(url) {
  if (recordings.has(url)) {
    const entry = recordings.get(url);
    recordings.delete(url);
    recordings.set(url, entry);
    return entry;
  }
  const entry = {url};
  recordings.set(url, entry);
  while (recordings.size > 12) {
    const old = recordings.keys().next().value;
    recordings.get(old).controller?.abort();
    recordings.delete(old);
  }
  return entry;
}

async function loadPeaks(entry) {
  if (entry.promise) return entry.promise;
  entry.controller = new AbortController();
  entry.promise = (async () => {
    const response = await fetch(entry.url, {signal: entry.controller.signal});
    if (!response.ok) return;
    Object.assign(entry, await peaks(await response.arrayBuffer()));
  })().catch(() => { /* Системный проигрыватель может поддерживать WAV без декодирования формы. */ });
  return entry.promise;
}

let cards = [];
export function wireAudio(root, game, id, revision = "") {
  cards = $$("[data-recording]", root).map((element) => {
    const entry = recording(sourceURL(game, id, element.dataset.recording, revision));
    const button = $("button", element);
    const position = $("input", element);
    const card = {entry, button, position, time: $(".audio-time", element), canvas: $("canvas", element)};
    button.onclick = () => play(card);
    position.oninput = () => {
      if (playing !== entry) {
        play(card, position.value / 1000);
      } else if (Number.isFinite(audio.duration)) {
        audio.currentTime = audio.duration * position.value / 1000;
      }
    };
    loadPeaks(entry).then(draw);
    return card;
  });
  draw();
}

async function play(card, seek = 0) {
  const {entry} = card;
  if (playing === entry && !audio.paused) {
    audio.pause();
    return;
  }
  if (playing !== entry || audio.ended) {
    playing = entry;
    generation++;
    const token = generation;
    audio.src = entry.url;
    if (seek) audio.onloadedmetadata = () => {
      if (token === generation) audio.currentTime = audio.duration * seek;
    };
    else audio.onloadedmetadata = null;
  }
  try {
    await audio.play();
  } catch (error) {
    if (error.name !== "AbortError") toast("Не удалось воспроизвести WAV", true);
  } finally {
    draw();
  }
}

export function previewAudio() {
  const card = cards.find(({entry}) => entry === playing) ?? cards.find(({button}) => button.closest(".current")) ?? cards[0];
  if (card) play(card);
}

export function stopAudio() {
  generation++;
  audio.pause();
  audio.removeAttribute("src");
  audio.load();
  playing = null;
  cards = [];
  for (const entry of recordings.values()) {
    if (!entry.values) {
      entry.controller?.abort();
      recordings.delete(entry.url);
    }
  }
}

function paintWave(canvas, values, progress, active) {
  if (!canvas.isConnected) return;
  const width = Math.round(canvas.clientWidth * devicePixelRatio);
  const height = Math.round(canvas.clientHeight * devicePixelRatio);
  if (!width || !height) return;
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
  }
  const ctx = canvas.getContext("2d");
  ctx.clearRect(0, 0, width, height);
  const bars = Math.max(6, Math.floor(canvas.clientWidth / 3.5));
  const step = width / bars;
  for (let i = 0; i < bars; i++) {
    const amplitude = values?.[Math.floor(i / bars * values.length)] ?? .02;
    const h = Math.max(height * .08, height * .78 * amplitude);
    ctx.fillStyle = i / bars < progress ? "#fe9b60" : active ? "#a88668" : "#877962";
    ctx.fillRect(i * step, (height - h) / 2, Math.max(1, step * .53), h);
  }
}

function draw() {
  if (frame) cancelAnimationFrame(frame);
  frame = 0;
  for (const {entry, button, position, time, canvas} of cards) {
    const active = playing === entry;
    const paused = audio.paused || !active;
    const total = (active && Number.isFinite(audio.duration) && audio.duration) || entry.duration || 0;
    const progress = active && total ? audio.currentTime / total : 0;
    const glyph = paused ? "play" : "pause";
    if (button.dataset.glyph !== glyph) {
      button.innerHTML = icon(glyph);
      button.dataset.glyph = glyph;
      const title = $(".audio-title b", button.closest(".audio-card")).textContent;
      button.setAttribute("aria-label", `${paused ? "Слушать" : "Приостановить"}: ${title}`);
    }
    button.closest(".audio-card").classList.toggle("playing", !paused);
    button.setAttribute("aria-pressed", String(!paused));
    position.value = String(Math.round(progress * 1000));
    time.textContent = total ? duration(active && !paused ? audio.currentTime : total) : "—";
    paintWave(canvas, entry.values, progress, active);
  }
  if (playing && !audio.paused) frame = requestAnimationFrame(draw);
}

for (const event of ["play", "pause", "ended", "seeked", "loadedmetadata"]) audio.addEventListener(event, draw);
window.addEventListener("resize", draw);
