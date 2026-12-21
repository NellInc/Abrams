import {packOriginals, sha256, gameArchive} from './zip_store.mjs';
import {createBridgeHost} from './bridge_host.mjs';
import {installRemasterAssets} from './remaster_assets.mjs';
import {deriveGenesisArt, derivePcArt} from './derived_art.mjs';

const input = document.querySelector('#game-folder');
const simulation = document.querySelector('#simulation');
const pcZip = document.querySelector('#game-zip');
const pcFiles = () => pcZip.files.length ? pcZip.files : input.files;
const genesisInput = document.querySelector('#genesis-rom');
const clearGenesisButton = document.querySelector('#clear-genesis');
const startButton = document.querySelector('#start-game');
const reloadButton = document.querySelector('#reload-page');
const status = document.querySelector('#status');
const canvas = document.querySelector('#game-canvas');
const player = document.querySelector('.player');
const toolbar = document.querySelector('#web-controls');
const graphics = document.querySelector('#web-graphics');
const hudStyle = document.querySelector('#web-hud-style');
const saveSlot = document.querySelector('#web-save-slot');
const saveButton = document.querySelector('#web-save');
const loadSlot = document.querySelector('#web-load-slot');
const loadButton = document.querySelector('#web-load');
const loadPreviousButton = document.querySelector('#web-load-previous');
const speedButton = document.querySelector('#web-speed');
const fullscreenButton = document.querySelector('#web-fullscreen');
const controlStatus = document.querySelector('#web-control-status');
const extended = document.querySelector('#web-extended');
const checkpointStatus = document.querySelector('#web-checkpoint-status');
const recoveryStatus = document.querySelector('#web-recovery-status');
const checkpoints = document.querySelector('#web-checkpoints');
const settingsStatus = document.querySelector('#web-settings-status');
const audioNote = document.querySelector('#web-audio-note');
const qualityControls = {msaa: document.querySelector('#web-msaa'), anisotropy: document.querySelector('#web-anisotropy')};
const audioControls = Object.fromEntries(['master', 'effects', 'voice', 'motors', 'music', 'cannon', 'machinegun', 'impact', 'smoke', 'engine', 'turret', 'radio', 'switch']
  .map(channel => [channel, document.querySelector('#web-audio-' + channel)]));
const resetAudioButton = document.querySelector('#web-reset-audio');
const resetQualityButton = document.querySelector('#web-reset-quality');
let runtimeFailure = '';
let runtimeFailureDetail = '';
let started = false;
let isolationReady = false;
let isolationRetry = false;
let busy = false;
let reloadRequired = false;
let storageWarning = '';
let host;
let engine;
let startup;
let lastControls;
let quitTimer;
const report = message => { if (status.textContent !== message) status.textContent = message; };
const notice = message => { controlStatus.textContent = message; };
const exitChordHint = 'Press Ctrl+Alt+B (or Cmd+B on macOS) to focus browser controls.';
const formatStorageWarning = detail => detail ? `Checkpoint saving is unavailable in this session. ${detail}` : '';
const descriptions = {
  ega: 'Exact original PC EGA artwork and palette.',
  ega_upscaled: 'EGA Upscaled (Black Wilson). Restored PC artwork and palette.',
  genesis: 'Original-resolution Genesis artwork. Unavailable in the Web edition: its captured Genesis screens are not published.',
  upscaled: 'Genesis Upscaled (White Wilson). Restored Genesis artwork and lettering.',
  modern: 'Modern 3D: clean low-poly vehicles, buildings and trees.',
  tactical: 'Tactical 3D: textured terrain, grounded vegetation and source-driven effects.',
};
// The render bitmap is exactly the canvas's CSS box: never larger (a squashed
// picture), never a different aspect. fitCanvas keeps that box on screen.
const syncCanvasSize = () => {
  if (canvas.hidden) return;
  const bounds = canvas.getBoundingClientRect();
  const width = Math.max(1, Math.round(bounds.width));
  const height = Math.max(1, Math.round(bounds.height));
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
    window.dispatchEvent(new Event('resize'));
  }
};
new ResizeObserver(syncCanvasSize).observe(canvas);
// While playing, the whole picture fits below the toolbar in the window: the
// HUD's bottom rows and status line are never pushed below the fold.
let collapsedCanvasTop;
const fitCanvas = () => {
  const container = canvas.parentElement;
  if (canvas.hidden || !document.body?.classList?.contains?.('playing') || !container || !container.clientWidth || typeof window.innerHeight !== 'number') return;
  const aspect = canvas.classList.contains?.('tactical') ? 16 / 9 : 4 / 3;
  const currentTop = canvas.getBoundingClientRect().top + (window.scrollY || 0);
  // A long slot date or the full mixer should never change the render scale.
  if (!extended.open && !checkpoints.open) collapsedCanvasTop = currentTop;
  const height = Math.max(1, window.innerHeight - (collapsedCanvasTop ?? currentTop));
  const width = Math.floor(Math.min(container.clientWidth, height * aspect));
  canvas.style.width = `${width}px`;
  canvas.style.height = `${Math.max(1, Math.floor(width / aspect))}px`;
};
window.addEventListener('resize', fitCanvas);
if (toolbar) new ResizeObserver(fitCanvas).observe(toolbar);
function deadline(promise, milliseconds, message, onTimeout, signal) {
  let timer;
  let onAbort;
  const timeout = new Promise((_, reject) => {
    if (signal?.aborted) { reject(new Error(message)); return; }
    onAbort = () => reject(new Error(message));
    signal?.addEventListener('abort', onAbort, {once: true});
    timer = setTimeout(() => { onTimeout?.(); reject(new Error(message)); }, milliseconds);
  });
  return Promise.race([promise, timeout]).finally(() => {
    clearTimeout(timer);
    if (onAbort) signal?.removeEventListener('abort', onAbort);
  });
}
// A hidden tab pauses Godot's frame loop: count only visible time, so a
// background tab is not reported as a failed start.
function visibleDeadline(promise, milliseconds, message, signal) {
  let timer, remaining = milliseconds, since = 0;
  const visible = () => !document.hidden;
  return new Promise((resolve, reject) => {
    const onAbort = () => { cleanup(); reject(new Error(message)); };
    const run = () => {
      clearTimeout(timer);
      if (!visible()) return;
      since = Date.now();
      timer = setTimeout(() => { cleanup(); reject(new Error(message)); }, remaining);
    };
    const pause = () => { if (since) remaining -= Date.now() - since; since = 0; clearTimeout(timer); run(); };
    const cleanup = () => {
      clearTimeout(timer);
      document.removeEventListener?.('visibilitychange', pause);
      signal?.removeEventListener('abort', onAbort);
    };
    if (signal?.aborted) { promise.catch(() => {}); reject(new Error(message)); return; }
    signal?.addEventListener('abort', onAbort, {once: true});
    document.addEventListener?.('visibilitychange', pause);
    run();
    promise.then(value => { cleanup(); resolve(value); }, error => { cleanup(); reject(error); });
  });
}
function selectionChanged() {
  document.querySelector('#pc-selection').textContent = pcZip.files.length ? pcZip.files[0].name : pcFiles().length
    ? `${pcFiles().length} files selected. Exact original files are verified when you start.`
    : 'No PC game selected.';
  document.querySelector('#genesis-selection').textContent = genesisInput.files.length
    ? `Selected: ${genesisInput.files[0].name}` : 'Optional. PC-only play is fully supported.';
  clearGenesisButton.hidden = !genesisInput.files.length;
  startButton.disabled = started || reloadRequired || !!engine || !isolationReady || !pcFiles().length;
  clearGenesisButton.disabled = started || reloadRequired || !!engine || !isolationReady || !genesisInput.files.length;
}
pcZip.disabled = input.disabled = true;
genesisInput.disabled = true;
function updateSelection() {
  selectionChanged();
  if (!isolationReady || started || reloadRequired || engine) return;
  report(pcFiles().length
    ? 'Start the remaster to verify your files locally.'
    : 'Choose your original PC folder or ZIP.');
}
for (const [chosen, other] of [[input, pcZip], [pcZip, input]]) {
  chosen.addEventListener('change', () => {
    if (chosen.files.length) other.value = '';
    input.required = !pcZip.files.length;
    updateSelection();
  });
}
genesisInput.addEventListener('change', updateSelection);
clearGenesisButton.addEventListener('click', () => {
  if (clearGenesisButton.disabled) return;
  genesisInput.value = '';
  selectionChanged();
  report(pcFiles().length
    ? pcZip.files.length ? 'Genesis ROM cleared. Your PC ZIP is retained.' : 'Genesis ROM cleared. Your PC folder is retained. Start PC-only, or choose another supported ROM.'
    : 'Genesis ROM cleared. Choose your PC folder or ZIP.');
  genesisInput.focus();
});
reloadButton.addEventListener('click', () => {
  if (!isolationRetry) { location.reload(); return; }
  // Clear the automatic-attempt guards so this reload registers again.
  try { sessionStorage.removeItem('abrams-web-isolation-attempt'); } catch { /* Storage may be disabled. */ }
  const url = new URL(location.href);
  url.searchParams.delete('abrams-isolation');
  if (url.href === location.href) location.reload();
  else location.replace(url);
});
async function prepareIsolation() {
  const attempt = 'abrams-web-isolation-attempt';
  const url = new URL(location.href);
  if (globalThis.crossOriginIsolated === true) {
    try { sessionStorage.removeItem(attempt); } catch { /* Storage may be disabled. */ }
    if (url.searchParams.has('abrams-isolation')) {
      url.searchParams.delete('abrams-isolation');
      history.replaceState(null, '', url);
    }
    if (typeof Engine === 'undefined') {
      report('The remaster engine script is missing. Check your connection, then reload this page.');
      reloadButton.hidden = false;
      return;
    }
    if (typeof WebAssembly !== 'object' || !Engine.isWebGLAvailable(2)) {
      report('This remaster requires WebAssembly and WebGL 2. Enable hardware acceleration or use a supported desktop browser.');
      return;
    }
    isolationReady = true;
    pcZip.disabled = input.disabled = false;
    genesisInput.disabled = false;
    updateSelection();
    return;
  }
  let attempted = url.searchParams.get('abrams-isolation') === '1';
  try { attempted ||= sessionStorage.getItem(attempt) === '1'; } catch { /* URL marker also bounds reloads. */ }
  const unsupported = !isSecureContext || !('serviceWorker' in navigator);
  if (unsupported || attempted) {
    report('This browser cannot provide the isolation required by the original game. Use HTTPS or localhost in a current desktop browser; allow this site’s service worker.');
    // After the one automatic attempt, a deliberate retry starts clean.
    if (!unsupported) { isolationRetry = true; reloadButton.hidden = false; }
    return;
  }
  report('Preparing the browser for the original game…');
  let onControllerChange;
  try {
    await deadline((async () => {
      const registration = await navigator.serviceWorker.register('./remaster.service.worker.js', {scope: './'});
      const hadActive = !!registration?.active;
      const installing = !!(registration?.installing || registration?.waiting);
      await navigator.serviceWorker.ready;
      // A hard reload bypasses an already active worker, which never claims
      // again; a normal navigation is controlled. Wait only for a first install.
      if (!navigator.serviceWorker.controller && !hadActive && installing)
        await new Promise(resolve => {
          onControllerChange = resolve;
          navigator.serviceWorker.addEventListener('controllerchange', resolve, {once: true});
        });
    })(), 15000, 'The isolation worker did not become ready. Check site permissions, then reload.', () => {
      if (onControllerChange) navigator.serviceWorker.removeEventListener?.('controllerchange', onControllerChange);
    });
    // The marker bounds only this automatic navigation, never a failed registration.
    try { sessionStorage.setItem(attempt, '1'); } catch { /* Bounded by the URL marker. */ }
    url.searchParams.set('abrams-isolation', '1');
    location.replace(url);
  } catch (error) {
    try { sessionStorage.removeItem(attempt); } catch { /* Storage may be disabled. */ }
    report(`The browser could not prepare the original game: ${error?.message || error}`);
    reloadButton.hidden = false;
  }
}
prepareIsolation();
const command = value => {
  if (!started || toolbar.hidden) return false;
  if ((busy && ['save_state', 'load_state', 'load_previous', 'quick_save', 'quick_load', 'speed'].includes(value.op)) ||
      (storageWarning && ['save_state', 'load_state', 'load_previous', 'quick_save', 'quick_load'].includes(value.op))) return false;
  if (!host?.queueControl(value)) {
    notice('The game could not accept this action. Wait for the current operation, then try again.');
    return false;
  }
  return true;
};
function updateExtended(state) {
  const warnings = [];
  let audioReady = Object.keys(state.audio || {}).some(key => Object.hasOwn(audioControls, key));
  let qualityReady = true;
  for (const [key, select] of Object.entries(qualityControls)) {
    const levels = state.quality_levels?.[key];
    const value = state.quality?.[key];
    const valid = Array.isArray(levels) && levels.includes(value) && Number.isInteger(value) &&
      [...select.options].some(option => Number(option.value) === value);
    select.disabled = !valid;
    qualityReady &&= valid;
    if (valid) {
      for (const option of select.options) option.disabled = !levels.includes(Number(option.value));
      select.value = String(value);
    }
  }
  for (const [key, select] of Object.entries(audioControls)) {
    if (!select) continue;
    const supported = Object.hasOwn(state.audio || {}, key) || Object.hasOwn(state.audio_defaults || {}, key);
    const label = select.closest('label');
    if (label) label.hidden = !supported;
    const value = state.audio?.[key];
    const valid = Number.isInteger(value) && value >= 0 && value <= 100;
    select.disabled = !supported || !valid;
    if (supported) audioReady &&= valid;
    if (valid) {
      for (const option of [...select.options])
        if (option.dataset.current === '1' && Number(option.value) !== value) option.remove();
      // Config files support every integer gain, including values between menu steps.
      if (![...select.options].some(option => Number(option.value) === value)) {
        const option = document.createElement('option');
        option.value = String(value); option.textContent = value + '%'; option.dataset.current = '1'; select.append(option);
      }
      select.value = String(value);
    }
  }
  resetAudioButton.disabled = !audioReady;
  resetQualityButton.disabled = !qualityReady;
  if (state.quality_error) warnings.push(state.quality_error);
  if (state.audio_error) warnings.push(state.audio_error);
  settingsStatus.textContent = warnings.join(' ');
  audioNote.textContent = state.speed === 8
    ? 'Audio is muted during 8× fast forward. Your mix is retained. Original F5 and pause still control sound.'
    : (state.audio?.master === 0 ? 'Master volume is muted. ' : '') +
      'Presentation mix. Original F5 and pause still control sound.';
}
// Narrow native selects truncate long dates. Keep the selected time readable
// beside its action without abbreviating the accessible option labels.
function savedMoment(row, prefix = '') {
  const program = row[prefix + 'program'];
  const stage = row[prefix + 'stage'];
  const time = row[prefix + 'saved_at'];
  const date = Number.isFinite(Date.parse(time)) ? new Date(time).toLocaleString() : '';
  return [stage || program, date].filter(Boolean).join(', ') || 'saved';
}
function updateSlotTimes() {
  for (const [select, target] of [[saveSlot, '#web-save-time'], [loadSlot, '#web-load-time']]) {
    const row = lastControls?.slots.find(row => String(row.slot) === select.value);
    document.querySelector(target).textContent = row?.valid && row.saved_at && Number.isFinite(Date.parse(row.saved_at))
      ? new Date(row.saved_at).toLocaleString() : '';
  }
}
function updateToolbar(state, announce = true) {
  if (!state || !Array.isArray(state.modes) || !Array.isArray(state.slots)) {
    notice('The game returned unavailable control information.');
    return;
  }
  lastControls = state;
  canvas.dataset.presentationRuntime = JSON.stringify(state.presentation_runtime || {});
  updateExtended(state);
  // The opening menu also blocks commands, without a checkpoint underway.
  if (state.busy && !busy && !state.presentation_runtime?.frontdoor_active)
    checkpointStatus.textContent = state.message || 'Checkpoint in progress…';
  busy = state.busy === true;
  const recovery = state.slots.find(row => row.slot === 0);
  const warning = recovery?.undo_unavailable ? 'Cannot undo this load. ' : '';
  const recoveryText = warning + (recovery?.earlier_recovery
    ? `Earlier recovery: ${savedMoment(recovery)}. Open Save & load to restore it.` : '');
  if (recoveryStatus.textContent !== recoveryText) recoveryStatus.textContent = recoveryText;
  const modes = new Set(state.modes);
  for (const option of graphics.options) {
    option.disabled = !modes.has(option.value);
    option.title = descriptions[option.value] || '';
  }
  graphics.value = state.graphics;
  graphics.title = descriptions[graphics.value] || '';
  document.querySelector('#graphics-description').textContent = graphics.title;
  const hudStyles = new Set(state.hud_styles || ['restored', 'tactical']);
  for (const option of hudStyle.options) option.disabled = !hudStyles.has(option.value);
  hudStyle.value = state.hud_style || (hudStyles.has('tactical') ? 'tactical' : 'restored');
  canvas.classList.toggle('tactical', hudStyle.value === 'tactical');
  const available = new Set(), selectable = new Set();
  for (const option of loadSlot.options) {
    const row = state.slots.find(row => String(row.slot) === option.value);
    const valid = row?.exists && row.valid;
    if (valid) available.add(option.value);
    if (valid || (Number(option.value) >= 1 && !!row?.previous_saved_at)) selectable.add(option.value);
    const label = option.value === '0' ? (row?.earlier_recovery ? 'Earlier recovery' : 'Undo last load') : `Slot ${option.value}`;
    const detail = row?.exists ? (valid ? savedMoment(row) : 'incompatible') : 'empty';
    option.textContent = `${label} (${detail})`;
    option.disabled = busy || !selectable.has(option.value);
  }
  // Saving over an occupied slot replaces it, so say what is there.
  for (const option of saveSlot.options) {
    const row = state.slots.find(row => String(row.slot) === option.value);
    let detail = 'empty';
    if (row?.exists) {
      detail = 'overwrite ' + (row.valid ? savedMoment(row) : 'incompatible');
    }
    option.textContent = `Slot ${option.value} (${detail})`;
  }
  if (!selectable.has(loadSlot.value)) loadSlot.value = [...available][0] || [...selectable][0] || '1';
  updateSlotTimes();
  loadButton.disabled = busy || !!storageWarning || !available.has(loadSlot.value);
  loadSlot.disabled = busy || !!storageWarning || !selectable.size;
  if (loadPreviousButton) {
    const selectedRow = state.slots.find(row => String(row.slot) === loadSlot.value);
    const hasPrevious = Number(loadSlot.value) >= 1 && !!selectedRow?.previous_saved_at;
    loadPreviousButton.hidden = !hasPrevious;
    loadPreviousButton.disabled = busy || !!storageWarning || !hasPrevious;
    loadPreviousButton.textContent = hasPrevious
      ? `Restore overwritten (${savedMoment(selectedRow, 'previous_')})` : 'Restore overwritten';
    loadPreviousButton.title = hasPrevious && Number.isFinite(Date.parse(selectedRow.previous_saved_at))
      ? `Restore overwritten Slot ${loadSlot.value} (${new Date(selectedRow.previous_saved_at).toLocaleString()})`
      : '';
  }
  saveButton.disabled = saveSlot.disabled = busy || !!storageWarning;
  speedButton.disabled = busy;
  toolbar.setAttribute('aria-busy', String(busy));
  speedButton.setAttribute('aria-pressed', String(state.speed === 8));
  speedButton.textContent = state.speed === 8 ? '8× muted' : '8× speed';
  if (announce && (state.message || !state.busy)) {
    const next = state.message || (started && !toolbar.hidden ? exitChordHint : '');
    if (next && next === checkpointStatus.textContent) notice('');
    else if (next !== exitChordHint || controlStatus.textContent !== exitChordHint) notice(next);
  }
  fitCanvas();
}
// A refused selection returns to the game's actual value; refreshing the
// toolbar this way never repeats the last status message.
const refresh = () => { if (lastControls) updateToolbar(lastControls, false); };
const choose = value => { if (!command(value)) refresh(); };
// After a toolbar button, keys go back to the game.
function focusGame() {
  checkpoints.open = extended.open = false;
  canvas.focus();
}
const act = value => { if (command(value)) focusGame(); };
for (const [setting, select] of Object.entries(qualityControls))
  select.addEventListener('change', () => choose({op: 'quality', setting, samples: Number(select.value)}));
for (const [channel, select] of Object.entries(audioControls))
  select.addEventListener('change', () => choose({op: 'audio', channel, percent: Number(select.value)}));
resetAudioButton.addEventListener('click', () => command({op: 'reset_audio'}));
resetQualityButton.addEventListener('click', () => command({op: 'reset_quality'}));
for (const panel of [extended, checkpoints]) panel.addEventListener('keydown', event => {
  if (event.key === 'Escape' && panel.open) {
    event.preventDefault();
    event.stopPropagation();
    focusGame();
  }
});
saveButton.addEventListener('click', () => {
  const slot = Number(saveSlot.value);
  if (command({op: 'save_state', slot})) {
    notice(`Saving slot ${slot}…`);
    focusGame();
  }
});
loadButton.addEventListener('click', () => {
  const slot = Number(loadSlot.value);
  if (command({op: 'load_state', slot})) {
    const row = lastControls?.slots.find(row => row.slot === slot);
    notice(slot === 0 ? (row?.earlier_recovery ? 'Restoring earlier recovery…' : 'Restoring previous session…') : `Loading slot ${slot}…`);
    focusGame();
  }
});
loadPreviousButton?.addEventListener('click', () => {
  const slot = Number(loadSlot.value);
  if (slot >= 1 && command({op: 'load_previous', slot})) {
    notice(`Restoring overwritten slot ${slot}…`);
    focusGame();
  }
});
saveSlot.addEventListener('change', updateSlotTimes);
loadSlot.addEventListener('change', refresh);
graphics.addEventListener('change', () => choose({op: 'graphics', mode: graphics.value}));
hudStyle.addEventListener('change', () => choose({op: 'hud_style', style: hudStyle.value}));
speedButton.addEventListener('click', () => act({op: 'speed'}));
document.querySelector('#web-help').addEventListener('click', () => act({op: 'help'}));
document.querySelector('#web-focus').addEventListener('click', () => {
  focusGame();
  notice('Game keyboard active. Tab toggles fast forward; press Ctrl+Alt+B (or Cmd+B on macOS) to focus browser controls.');
});
canvas.addEventListener('focus', () => {
  if (started && !toolbar.hidden && (!controlStatus.textContent || controlStatus.textContent.startsWith('Browser controls active.'))) {
    notice(exitChordHint);
  }
});
function syncFullscreen() {
  const active = !!document.fullscreenElement;
  fullscreenButton.setAttribute('aria-pressed', String(active));
}
fullscreenButton.hidden = !document.fullscreenEnabled;
fullscreenButton.addEventListener('click', async () => {
  try {
    if (document.fullscreenElement) await document.exitFullscreen();
    else await document.documentElement.requestFullscreen();
    syncFullscreen();
    focusGame();
  } catch (error) { notice(`Fullscreen unavailable: ${error?.message || error}`); }
});
document.addEventListener('fullscreenchange', () => { syncFullscreen(); fitCanvas(); });
window.addEventListener('keydown', event => {
  if (!started || toolbar.hidden || !['KeyS', 'KeyL', 'KeyG', 'KeyB', 'KeyJ'].includes(event.code)) return;
  if (event.target?.closest?.('input, select, textarea, button, summary, [contenteditable="true"]')) return;
  const modifier = (event.metaKey && !event.ctrlKey && !event.altKey) ||
    (event.ctrlKey && event.altKey && !event.metaKey);
  if (!modifier || (event.shiftKey && event.code !== 'KeyL')) return;
  // AltGr reports Ctrl+Alt on many layouts: a key that types a different
  // character there (Polish AltGr+S is ś) is that character, not a chord.
  if (event.getModifierState?.('AltGraph')) return;
  const letter = event.code.slice(3).toLowerCase();
  // On a Mac, Ctrl+Option composes a character (Option+S is ß) yet is still the
  // documented chord; elsewhere a composed character means AltGr typing.
  const mac = /Mac|iPhone|iPad/.test(globalThis.navigator?.platform || globalThis.navigator?.userAgent || '');
  if (!mac && event.ctrlKey && typeof event.key === 'string' && event.key.length === 1 && event.key.toLowerCase() !== letter) return;
  event.preventDefault();
  event.stopImmediatePropagation();
  if (event.repeat) return;
  if (event.code === 'KeyB') {
    document.querySelector('#web-graphics')?.focus();
    notice('Browser controls active. Use Tab to move between controls, or choose Game keyboard to return to the game.');
    return;
  }
  // As the native chords: an occupied slot needs a confirming second press,
  // and an open canvas menu or reader withholds the chord.
  if (event.code === 'KeyJ') command({op: 'mission_guide'});
  else if (event.code === 'KeyG') command({op: 'cycle_graphics'});
  else if (event.code === 'KeyS') command({op: 'quick_save'});
  else if (event.shiftKey && lastControls?.slots.some(row => row.slot === 0 && row.earlier_recovery)) {
    checkpoints.open = true;
    loadSlot.value = '0';
    updateToolbar(lastControls, false);
    loadSlot.focus();
  }
  else command({op: 'quick_load', slot: event.shiftKey ? 0 : 1});
}, true);
function requestEngineQuit() {
  // A failed Wasm runtime can throw during teardown. Keep the original
  // failure visible and let resetPlayer release the worker and offer Reload.
  try { engine?.requestQuit(); }
  catch (error) { console.error('Godot shutdown failed:', error); }
}
function closeHost() {
  host?.close();
  if (globalThis.AbramsWebHost === host) delete globalThis.AbramsWebHost;
  host = undefined;
}
function resetPlayer() {
  clearTimeout(quitTimer);
  quitTimer = undefined;
  closeHost();
  started = false;
  busy = false;
  lastControls = undefined;
  checkpoints.open = extended.open = false;
  collapsedCanvasTop = undefined;
  updateSlotTimes();
  settingsStatus.textContent = '';
  controlStatus.textContent = '';
  checkpointStatus.textContent = recoveryStatus.textContent = '';
  document.querySelector('#graphics-description').textContent = '';
  storageWarning = '';
  document.querySelector('#web-storage-status').textContent = '';
  toolbar.hidden = true;
  canvas.hidden = true;
  canvas.classList.remove('tactical');
  canvas.style && (canvas.style.width = canvas.style.height = '');
  player.hidden = true;
  document.body.classList.remove('playing');
  if (document.fullscreenElement) document.exitFullscreen?.().catch?.(() => {});
  simulation.disabled = pcZip.disabled = input.disabled = genesisInput.disabled = !isolationReady || reloadRequired;
  selectionChanged();
}
window.addEventListener('pagehide', () => { startup?.abort(); closeHost(); requestEngineQuit(); });
// Leaving a running game asks first: progress since the last checkpoint is lost.
window.addEventListener('beforeunload', event => {
  if (!started || toolbar.hidden || reloadRequired) return;
  event.preventDefault();
  event.returnValue = '';
});
startButton.addEventListener('click', async () => {
  if (started || reloadRequired || engine || !isolationReady) return;
  started = true;
  // Ask the browser to keep checkpoints through storage pressure (best effort).
  try { navigator.storage?.persist?.().catch(() => {}); } catch {}
  simulation.disabled = pcZip.disabled = input.disabled = genesisInput.disabled = startButton.disabled = true;
  clearGenesisButton.disabled = true;
  document.querySelector('.file-choices').setAttribute('aria-busy', 'true');
  startup = new AbortController();
  runtimeFailure = '';
  let engineStarted = false;
  try {
    report('Verifying your original PC files locally…');
    const fetchManifest = async name => {
      const response = await fetch(`./.generated/${name}`, {signal: startup.signal, cache: 'no-cache'});
      if (!response.ok) throw new Error(`Missing browser manifest: ${name}. Reload to get a complete build.`);
      return response.json();
    };
    const [manifest, build, genesis] = await deadline(Promise.all([
      fetchManifest('game-inputs.json'), fetchManifest('build-info.json'), fetchManifest('genesis-input.json'),
    ]), 120000, 'The browser build could not download. Check your connection, then try again.', () => startup.abort());
    if (!/^[0-9a-f]{64}$/.test(build.wasm_sha256 || ''))
      throw new Error('The original-game browser core has no valid build identity');
    const {zip, catalog, originalBytes} = await packOriginals(pcFiles(), manifest,
      (done, total) => report(`Verifying original PC files ${done}/${total}…`));
    let genesisEnabled = false;
    let rom;
    if (genesisInput.files.length) {
      if (genesisInput.files.length !== 1) throw new Error('Choose one original Genesis ROM');
      let file = genesisInput.files[0];
      if (/\.zip$/i.test(file.name || '')) [file] = await gameArchive(file);
      if (!Number.isSafeInteger(genesis.bytes) || file.size !== genesis.bytes || !/^[0-9a-f]{64}$/.test(genesis.sha256))
        throw new Error('Unsupported Genesis ROM size. Choose the supported original ROM, or clear this optional selection.');
      rom = new Uint8Array(await file.arrayBuffer());
      if (await sha256(rom) !== genesis.sha256)
        throw new Error('Unsupported Genesis ROM. The selected file was not imported.');
      genesisEnabled = true;
    }
    // Recognition data decoded here, from the visitor's verified files, is
    // never fetched from the site. A decode failure only leaves original
    // pixels in place; Godot verifies every derived file before using it.
    const derived = new Map();
    for (const [label, derive] of [['PC', () => derivePcArt(originalBytes)],
        ...(genesisEnabled ? [['Genesis', () => deriveGenesisArt(rom)]] : [])]) {
      try { for (const [path, bytes] of await derive()) derived.set(path, bytes); }
      catch (error) { console.error(`${label} recognition data could not be derived:`, error); }
    }
    rom = undefined;
    startup.signal.throwIfAborted();
    report('Starting the original game and downloading the remaster…');
    host = createBridgeHost(zip, catalog, build.wasm_sha256, message => {
      if (message.type === 'progress') report(`Starting the original PC game ${message.frame}/${message.total}…`);
      if (message.type === 'ready' || message.type === 'sample') {
        canvas.dataset.originalSequence = String(message.sequence);
        canvas.dataset.originalProgram = message.program?.name || '';
      }
      if (message.type === 'state_result') {
        checkpointStatus.textContent = message.success ? message.message
          : `Checkpoint refused. Progress unchanged. Open Save & load to retry. ${message.message}`;
      }
      if (message.type === 'ready' && message.storage_warning) {
        storageWarning = message.storage_warning;
        document.querySelector('#web-storage-status').textContent = formatStorageWarning(storageWarning);
        if (lastControls) updateToolbar(lastControls);
      }
      if (message.type === 'error') {
        runtimeFailureDetail = String(message.message).replace(/\.\s*$/, '');
        // During startup the toolbar is still hidden: end the start now, and
        // its handler formats the retry-or-reload message based on engine state.
        startup?.abort();
        if (!toolbar.hidden) {
          runtimeFailure = `Original game stopped: ${runtimeFailureDetail}. Reload to restart; saved slots are retained.`;
          notice(runtimeFailure);
          reloadRequired = true;
          reloadButton.hidden = false;
          startButton.disabled = true;
          report(runtimeFailure);
          // Let Godot receive the error before the page closes the bridge.
          clearTimeout(quitTimer);
          quitTimer = setTimeout(() => { quitTimer = undefined; requestEngineQuit(); resetPlayer(); reloadButton.focus(); }, 250);
        }
      }
    }, updateToolbar, simulation.value !== 'original');
    globalThis.AbramsWebHost = host;
    canvas.hidden = false;
    player.hidden = false;
    syncCanvasSize();
    startup.signal.throwIfAborted();
    const bundleFetch = new AbortController();
    const onStartupAbort = () => bundleFetch.abort(startup.signal.reason);
    startup.signal.addEventListener('abort', onStartupAbort, {once: true});
    const bundleInfo = await deadline(
      fetch('./BUNDLE.json', {signal: bundleFetch.signal, cache: 'no-cache'})
        .then(response => response.ok ? response.json() : null),
      10000, 'Manifest progress timeout', () => bundleFetch.abort(), startup.signal
    ).catch(() => null).finally(() => startup.signal.removeEventListener('abort', onStartupAbort));
    startup.signal.throwIfAborted();
    const fileSizes = {};
    for (const [key, path] of [
      ['./.generated/godot/index.wasm', '.generated/godot/index.wasm'],
      ['./.generated/godot/index.pck', '.generated/godot/index.pck'],
    ]) {
      const bytes = bundleInfo?.files?.[path]?.bytes;
      if (Number.isSafeInteger(bytes) && bytes > 0) fileSizes[key] = bytes;
    }
    const megabytes = bytes => (bytes / 1e6).toFixed(0);
    engine = new Engine({canvas, executable: 'index', canvasResizePolicy: 0,
      focusCanvas: true, ensureCrossOriginIsolationHeaders: true, fileSizes,
      onProgress: (done, total) => {
        if (total) report(`Downloading remaster engine ${Math.min(100, Math.floor(done / total * 10) * 10)}%…`);
        else if (done > 0) report(`Downloading remaster engine ${megabytes(done)} MB…`);
      },
      onExit: code => {
        startup?.abort();
        engine = undefined;
        reloadRequired = true;
        if (!runtimeFailure) {
          runtimeFailure = `The game has closed${code ? ` (code ${code})` : ''}. Reload to start a fresh session. Saved slots are retained.`;
        }
        resetPlayer();
        reloadButton.hidden = false;
        reloadButton.focus();
        startButton.disabled = true;
        report(runtimeFailure);
      },
      onPrintError: line => console.error('Godot:', line)});
    await deadline(Promise.all([
      host.first, engine.init('./.generated/godot/index'),
      engine.preloadFile('./.generated/godot/index.pck', 'index.pck'),
    ]), 300000, 'The original game or remaster engine did not become ready. Reload to retry safely.', () => startup.abort(), startup.signal);
    // Genesis-gated artwork downloads only for a verified ROM. The
    // loader fails on a stalled connection rather than a fixed deadline.
    await installRemasterAssets(engine, (done, total, received, size) =>
      report(`Loading remaster artwork ${megabytes(received)} of ${megabytes(size)} MB (${done}/${total} files)…`),
      {signal: startup.signal, sets: genesisEnabled ? ['common', 'genesis'] : ['common']});
    startup.signal.throwIfAborted();
    for (const [name, bytes] of originalBytes) engine.copyToFS('/GAME/' + name, bytes);
    for (const [path, bytes] of derived) engine.copyToFS('/' + path, bytes);
    startup.signal.throwIfAborted();
    report('Starting the remastered presentation…');
    engineStarted = true;
    await visibleDeadline(engine.start({args: ['--main-pack', 'index.pck', '--', '--boot', '--play',
      ...(genesisEnabled ? [] : ['--pc-only'])]}), 30000, 'The remaster could not start its viewer. Reload to retry safely.', startup.signal);
    await visibleDeadline(host.viewerReady, 30000, 'The remastered viewer did not present an original game frame. Reload to retry safely.', startup.signal);
    startup.signal.throwIfAborted();
    const storageNotice = formatStorageWarning(storageWarning);
    report(
      'Original PC game running. Press Ctrl+Alt+B (or Cmd+B on macOS) to focus browser controls, and choose Game keyboard to return.' +
      (storageNotice ? ` ${storageNotice}` : '')
    );
    toolbar.hidden = false;
    if (!controlStatus.textContent) notice(exitChordHint);
    if (storageNotice) {
      const storageStatus = document.querySelector('#web-storage-status');
      storageStatus.textContent = '';
      storageStatus.textContent = storageNotice;
    }
    document.body.classList.add('playing');
    fitCanvas();
    canvas.focus();
  } catch (error) {
    startup.abort();
    const needsReload = !!engine || engineStarted || reloadRequired;
    const workerFailure = runtimeFailureDetail
      ? `Original game stopped: ${runtimeFailureDetail}.${needsReload ? ' Reload to restart; saved slots are retained.' : ' Correct the selection or connection, then try again.'}`
      : '';
    const detail = String(error?.message || error).trim();
    const punctuated = detail && /[.!?]$/.test(detail) ? detail : `${detail}.`;
    const failure = runtimeFailure || workerFailure || `The remaster could not start: ${punctuated}${needsReload ? ' Use Reload page to start a clean engine; saved slots are retained.' : ' Correct the selection or connection, then try again.'}`;
    runtimeFailureDetail = '';
    if (needsReload) { runtimeFailure = failure; reloadRequired = true; }
    requestEngineQuit();
    resetPlayer();
    if (needsReload) { startButton.disabled = true; reloadButton.hidden = false; pcZip.disabled = input.disabled = genesisInput.disabled = true; }
    report(failure);
    (needsReload ? reloadButton : startButton).focus();
  } finally {
    document.querySelector('.file-choices').setAttribute('aria-busy', 'false');
  }
});
