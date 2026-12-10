export const $ = (selector, root = document) => root.querySelector(selector);
export const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
export const escapeHTML = (value) => String(value ?? "").replace(/[&<>"']/g, (c) =>
  ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"})[c]);
export const number = new Intl.NumberFormat("ru-RU");
export const count = (value) => number.format(value ?? 0);

const paths = {
  search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m16 16 4 4"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/>',
  user: '<circle cx="12" cy="8" r="3.5"/><path d="M4.5 20v-1a7.5 7.5 0 0 1 15 0v1"/>',
  filter: '<path d="M4 6h16M7 12h10M10 18h4"/>',
  activity: '<path d="M3 12h4l3-7 4 14 3-7h4"/>',
  rows: '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M4 9h16M4 14h16M9 9v11"/>',
  check: '<path d="m5 12 4 4L19 6"/>',
  review: '<path d="M3 14v-2a9 9 0 0 1 18 0v2"/><rect x="3" y="13" width="4" height="7" rx="2"/><rect x="17" y="13" width="4" height="7" rx="2"/>',
  layers: '<path d="m12 3 9 5-9 5-9-5 9-5ZM3 12l9 5 9-5M3 16l9 5 9-5"/>',
  cpu: '<rect x="5" y="5" width="14" height="14" rx="3"/><rect x="9" y="9" width="6" height="6" rx="1"/><path d="M9 2v3m6-3v3M9 19v3m6-3v3M2 9h3m-3 6h3m14-6h3m-3 6h3"/>',
  box: '<path d="m12 3 8 4.5v9L12 21l-8-4.5v-9L12 3Zm0 9 8-4.5M12 12 4 7.5m8 4.5v9"/>',
  download: '<path d="M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4"/>',
  waveform: '<path d="M3 10v4m4-8v12m5-15v18m5-15v12m4-8v4"/>',
  chevron: '<path d="m7 10 5 5 5-5"/>',
  "chevron-right": '<path d="m9 6 6 6-6 6"/>',
  "chevron-left": '<path d="m15 6-6 6 6 6"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  refresh: '<path d="M19 11a7 7 0 1 0-2 6M19 5v6h-6"/>',
  close: '<path d="m6 6 12 12M6 18 18 6"/>',
  keyboard: '<rect x="2" y="5" width="20" height="14" rx="2"/><path d="M6 9h.01m4 0h.01m4 0h.01m4 0h.01M6 13h.01m4 0h.01m4 0h.01m4 0h.01M9 16h6"/>',
  play: '<path d="m8 5 12 7-12 7z" fill="currentColor" stroke="none"/>',
  pause: '<path d="M9 5v14m6-14v14" stroke-width="2.5"/>',
  spark: '<path d="M12 2c1 6 4 9 10 10-6 1-9 4-10 10-1-6-4-9-10-10 6-1 9-4 10-10z"/>',
  alert: '<path d="M12 8v4m0 4h.01M10.3 4.5 3 18a1 1 0 0 0 .9 1.5h16.2A1 1 0 0 0 21 18L13.7 4.5a2 2 0 0 0-3.4 0Z"/>',
};
export function icon(name) {
  return `<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[name] ?? ""}</svg>`;
}
export function paintIcons(root = document) {
  for (const element of $$("[data-icon]", root)) {
    element.innerHTML = icon(element.dataset.icon);
  }
}
export function empty(title, text = "", name = "waveform") {
  return `<div class="empty">${icon(name)}<b>${escapeHTML(title)}</b>${text ? `<p>${escapeHTML(text)}</p>` : ""}</div>`;
}
export function showError(element, error) {
  element.innerHTML = `<div class="empty error">${icon("alert")}<p>${escapeHTML(error.message)}</p></div>`;
}

export async function call(name, args = {}, signal) {
  const response = await fetch(`/api/tool/${name}`, {
    method: "POST", headers: {"Content-Type": "application/json"},
    body: JSON.stringify(args), signal,
  });
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || "Операция завершилась с ошибкой");
  return result;
}

export const engines = [
  ["omnivoice", "OmniVoice"], ["fish-s2-pro", "Fish Audio S2 Pro"], ["spero-1", "Spero-1"],
  ["voxcpm2", "VoxCPM2"], ["cosyvoice3", "CosyVoice 3"], ["qwen3-tts", "Qwen3-TTS"],
  ["silero", "Silero + OpenVoice V2"], ["mms-tts-rus", "MMS-TTS · русский"], ["piper", "Piper · русские голоса"],
];
export const engineLabel = (id) => engines.find(([key]) => key === id)?.[1] ?? id;
export const engineOptions = (selected) => options(engines, selected);
export const deviceOptions = (selected) => options([
  ["", "По умолчанию"], ["cosy-auto", "GPU → CPU"], ["hybrid", "Гибридный"],
  ["cpu", "CPU"], ["gpu", "GPU"],
], selected);
export function options(items, selected) {
  return items.map(([id, label]) => `<option value="${escapeHTML(id)}"${id === selected ? " selected" : ""}>${escapeHTML(label)}</option>`).join("");
}

export let toastTimer;
export function toast(message, error = false) {
  const element = $("#toast");
  element.textContent = message;
  element.className = error ? "toast active bad" : "toast active";
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { element.className = "toast"; }, error ? 8000 : 3500);
}
export function dialog(title, body) {
  const element = $("#modal");
  element.innerHTML = `<div class="dialog-head"><h2 id="modal-title">${escapeHTML(title)}</h2><button class="icon-button" aria-label="Закрыть" type="button">${icon("close")}</button></div>${body}`;
  element.setAttribute("aria-labelledby", "modal-title");
  $(".dialog-head button", element).onclick = () => element.close();
  if (!element.open) element.showModal();
  return element;
}
export async function busy(button, action) {
  const label = button.innerHTML;
  button.disabled = true;
  button.textContent = "Выполняется…";
  try {
    await action();
  } catch (error) {
    toast(error.message, true);
  } finally {
    button.disabled = false;
    button.innerHTML = label;
  }
}
export function storage(key, fallback = "") {
  try { return localStorage.getItem(key) ?? fallback; } catch { return fallback; }
}
export function save(key, value) {
  try { localStorage.setItem(key, value); } catch { /* Хранилище может быть отключено. */ }
}
