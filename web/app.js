// Voice Maker. Copyright (C) 2026 RenaudWay Corp. Free software under the GNU GPL v3 or later (see LICENSE).
// SPDX-License-Identifier: GPL-3.0-or-later
// Voice Maker page. Talks to the Mac app (Swift) through one message handler, "vm".
"use strict";
const $ = id => document.getElementById(id);
const esc = t => String(t == null ? "" : t).replace(/[&<>"']/g,
  c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"})[c]);

// the Mac app; outside it (a plain browser) a stand-in so the page can still be looked at
const host = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.vm
  ? m => window.webkit.messageHandlers.vm.postMessage(m)
  : async m => (m.cmd === "init" ? {voices: [{id: "gmw/en", code: "en-gb", name: "English (Great Britain)", short: "British", group: "English", cycle: 1}],
      variants: [{id: "", name: "Standard"}], settings: {}} : {error: "Open this page in the Voice Maker app."});

const LIGHTS = 7, DEFAULT_VOICE = "gmw/en";   // English (Great Britain), eSpeak's own "en"
const S = {playing: false, timer: null, startedAt: 0, dur: 0, words: [], lit: -2, idleTimer: null};

// a key that presses down for a moment when clicked (as in the Filler Cutter)
function tap(el) { el.classList.add("down"); setTimeout(() => el.classList.remove("down"), 140); }

function say(text) { $("d-msg").textContent = text.toUpperCase(); }
function lights(n, blinkAt) {
  $("d-lights").innerHTML = Array.from({length: LIGHTS},
    (_, i) => `<i class="${i < n ? "done" : i === blinkAt ? "now" : ""}"></i>`).join("");
}
function warn(w) {
  const box = $("warn");
  if (!w) { box.hidden = true; return; }
  $("warn-text").innerHTML = w.html;
  const keys = $("warn-keys");
  keys.innerHTML = (w.keys || []).map((k, i) => `<button class="key small" data-i="${i}">${esc(k[0])}</button>`).join("");
  keys.querySelectorAll("button").forEach(b => b.addEventListener("click", () => { tap(b); w.keys[+b.dataset.i][1](); }));
  box.hidden = false;
}

// ---- light / dark switch (the app always opens in light) ----
function showTheme(t) {
  const sw = $("theme"), cap = sw.querySelector(".cap");
  cap.style.left = t === "dark" ? "calc(100% - 22px)" : "4px";
  sw.querySelectorAll(".swt").forEach(s => s.classList.toggle("on", s.dataset.t === t));
  sw.dataset.t = t;
  document.documentElement.className = t;
}
$("theme").addEventListener("click", e => {
  const s = e.target.closest(".swt"), sw = $("theme");
  const t = s ? s.dataset.t : (sw.dataset.t === "light" ? "dark" : "light");
  showTheme(t);
  host({cmd: "theme", value: t});
});

// ---- the display ----
function words() { const t = $("line").value.trim(); return t ? t.split(/\s+/).length : 0; }
const opt = id => { const s = $(id); return s.options[s.selectedIndex]; };
function voiceName() { const o = opt("voice"); return o ? o.textContent : "—"; }
function showDisplay() {
  const vo = opt("voice"), vn = opt("variant");
  $("d-voice").textContent = vo ? vo.dataset.short.toUpperCase() : "—";
  $("d-var").textContent = vn ? vn.dataset.short.toUpperCase() : "—";
  $("d-speed").textContent = $("speed").value;
  $("d-words").textContent = words();
  if (!S.playing && !S.idleTimer) idle();
}
function showLength(sec) { $("d-len").textContent = sec == null ? "--.-s" : sec.toFixed(1) + "s"; }

// the black screen when nothing is playing: Ready, the voice and the speed
function idle() {
  clearTimeout(S.idleTimer); S.idleTimer = null;
  const vn = opt("variant"), ch = vn && vn.value ? " · " + vn.dataset.short : "";
  $("spoken").innerHTML = `<div class="ready">READY</div>` +
    `<div class="status"><span class="cyc" title="Click for the next English voice">${esc(voiceName())}${esc(ch)}</span>` +
    `<span>${esc($("speed").value)} words a minute</span></div>`;
  $("spoken").scrollTop = 0;
  $("spoken").querySelector(".cyc").addEventListener("click", nextEnglish);
}

function job() {
  return {text: $("line").value, voice: $("voice").value, variant: $("variant").value, speed: +$("speed").value};
}

// ---- voice: picker, or click the voice on the display to step through the English voices ----
function nextEnglish() {
  if (S.playing) return;
  const list = [...$("voice").options].filter(o => o.dataset.cycle);
  if (!list.length) return;
  const i = list.findIndex(o => o.value === $("voice").value);
  $("voice").value = list[(i + 1) % list.length].value;     // not English yet: starts at the first
  showDisplay(); showLength(null);
  say("Voice: " + voiceName());
}
$("d-voice").addEventListener("click", nextEnglish);

// ---- speed ----
function setSpeed(v) {
  const f = $("speed");
  f.value = Math.max(+f.min, Math.min(+f.max, v));
  showDisplay(); showLength(null);
  host({cmd: "set", key: "speed", value: +f.value});
}
$("speed").addEventListener("input", () => { showDisplay(); showLength(null); });
$("speed").addEventListener("change", () => host({cmd: "set", key: "speed", value: +$("speed").value}));
$("slower").addEventListener("click", e => { tap(e.currentTarget); setSpeed(+$("speed").value - 10); });
$("faster").addEventListener("click", e => { tap(e.currentTarget); setSpeed(+$("speed").value + 10); });

$("voice").addEventListener("change", () => { showDisplay(); showLength(null); });
$("variant").addEventListener("change", () => { showDisplay(); showLength(null); host({cmd: "set", key: "variant", value: $("variant").value}); });
$("line").addEventListener("input", () => { showDisplay(); showLength(null); });

// ---- the spoken-words screen ----
// words: [start ms, char position from 1, length]; positions count characters (code points)
function lay(text, words) {
  const ch = Array.from(text), box = $("spoken");
  let html = "", at = 0;
  words.forEach((w, i) => {
    const a = Math.max(at, w[1] - 1), b = Math.min(ch.length, a + w[2]);
    if (a > at) html += `<span data-w="${i - 1}">${esc(ch.slice(at, a).join(""))}</span>`;
    html += `<span data-w="${i}">${esc(ch.slice(a, b).join(""))}</span>`;
    at = b;
  });
  if (at < ch.length) html += `<span data-w="${words.length - 1}">${esc(ch.slice(at).join(""))}</span>`;
  if (!words.length) html = `<span data-w="-1">${esc(text)}</span>`;
  box.innerHTML = `<div class="words">${html}</div>`; box.scrollTop = 0;
  S.words = words; S.lit = -2;
}
function light(ms) {
  let k = -1;
  while (k + 1 < S.words.length && S.words[k + 1][0] <= ms) k++;
  if (k === S.lit) return;
  S.lit = k;
  const box = $("spoken");
  let cur = null;
  box.querySelectorAll("span[data-w]").forEach(s => {
    const w = +s.dataset.w;
    s.className = w < k ? "said" : w === k ? "now" : "";
    if (w === k && !cur) cur = s;
  });
  if (cur) {  // keep the word being said in view
    const top = cur.offsetTop - box.offsetTop;
    if (top + cur.offsetHeight > box.scrollTop + box.clientHeight || top < box.scrollTop) box.scrollTop = Math.max(0, top - 4);
  }
}
function allSaid() { $("spoken").querySelectorAll("span[data-w]").forEach(s => s.className = "said"); }

// ---- play / stop ----
function playing(on) {
  S.playing = on;
  $("play").classList.toggle("down", on);
  $("play-t").textContent = on ? "STOP" : "PLAY";
  clearInterval(S.timer);
  if (on) {
    S.timer = setInterval(() => {
      const p = Math.min(1, (performance.now() - S.startedAt) / 1000 / Math.max(S.dur, .1));
      const n = Math.floor(p * LIGHTS);
      lights(n, n);
      light(performance.now() - S.startedAt);
    }, 40);
  }
}
async function play() {
  if (S.playing) { await host({cmd: "stop"}); return ended(true); }
  if (!$("line").value.trim()) { say("Type a line first"); $("line").focus(); return; }
  warn(null);
  say("Making the voice…"); lights(0, 0);
  const r = await host({cmd: "play", ...job()});
  if (r.error) { say("Didn't play"); lights(0); warn({html: "⚠ " + esc(r.error)}); return; }
  clearTimeout(S.idleTimer); S.idleTimer = null;
  lay(r.text, r.words || []);
  S.dur = r.duration; S.startedAt = performance.now();
  light(0);
  showLength(r.duration);
  say("Playing"); playing(true);
}
function ended(stopped) {
  if (!S.playing) return;
  playing(false); lights(stopped ? 0 : LIGHTS);
  if (stopped) { idle(); say("Stopped"); return; }
  allSaid();
  say("Ready · press save to keep it");
  S.idleTimer = setTimeout(() => { S.idleTimer = null; if (!S.playing) idle(); }, 1800);  // then back to Ready
}
window.vmEvent = e => { if (e.type === "ended") ended(false); };
$("play").addEventListener("click", play);

// ---- save: a normal Mac save window (pick folder, name, and WAV or AIFF) ----
function suggestedName() {
  const w = $("line").value.trim().replace(/[\/:\\\n\r\t]+/g, " ").split(/\s+/).slice(0, 6).join(" ");
  return w.replace(/[.,;!?'"]+$/g, "") || "voice line";
}
async function save() {
  if (!$("line").value.trim()) { say("Type a line first"); $("line").focus(); return; }
  if (S.saving) return;
  S.saving = true;
  const b = $("save"); b.classList.add("down");
  try {
    const r = await host({cmd: "save", ...job(), name: suggestedName()});
    if (r.cancelled) { say("Not saved"); return; }
    if (r.error) { say("Didn't save"); warn({html: "⚠ " + esc(r.error)}); return; }
    showLength(r.duration);
    say("Saved");
    lights(LIGHTS);
    warn({html: `Saved <b>${esc(r.file)}</b> in ${esc(r.folder)}.`,
      keys: [["Show in Finder", () => host({cmd: "reveal", path: r.path})], ["OK", () => warn(null)]]});
  } finally { b.classList.remove("down"); S.saving = false; }
}
$("save").addEventListener("click", save);

// ---- keyboard ----
document.addEventListener("keydown", e => {
  if (e.metaKey && e.key === "Enter") { e.preventDefault(); play(); }
  else if (e.metaKey && (e.key === "s" || e.key === "S")) { e.preventDefault(); save(); }
  else if (e.key === "Escape" && S.playing) { play(); }
});

// ---- start: light mode, English (Great Britain) ----
(async () => {
  const r = await host({cmd: "init"});
  const st = r.settings || {};
  showTheme("light");
  const groups = {};
  r.voices.forEach(v => (groups[v.group] = groups[v.group] || []).push(v));
  $("voice").innerHTML = Object.keys(groups).map(g => `<optgroup label="${esc(g)}">` +
    groups[g].map(v => `<option value="${esc(v.id)}" data-short="${esc(v.short)}"${v.cycle ? ' data-cycle="1"' : ""}>${esc(v.name)}</option>`).join("") +
    "</optgroup>").join("");
  $("variant").innerHTML = r.variants.map(v =>
    `<option value="${esc(v.id)}" data-short="${esc(v.short || v.name)}">${esc(v.name)}</option>`).join("");
  $("voice").value = DEFAULT_VOICE;
  if (!$("voice").value) $("voice").selectedIndex = 0;
  $("variant").value = st.variant || "";
  if ($("variant").selectedIndex < 0) $("variant").value = "";
  $("speed").value = st.speed || 140;
  $("line").value = "";   // An empty text box every time it opens
  showDisplay(); showLength(null); lights(0);
  say("Type a line, then press play");
  $("line").focus();
})();
