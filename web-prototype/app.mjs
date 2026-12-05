import { packOriginals } from './zip_store.mjs';

const input = document.querySelector('#game-folder');
const status = document.querySelector('#status');
const canvas = document.querySelector('#screen');
const context = canvas.getContext('2d', { alpha: false });
const pause = document.querySelector('#pause');
const save = document.querySelector('#save');
const load = document.querySelector('#load');
const count = document.querySelector('#frame-count');
let worker;
let ready = false;
let paused = false;
let saving = false;
let originalZip;
let claimCatalog;
let buildId;
const held = new Set();
const saveKey = 'original-pc-v1';
const observeSources = new URL(location.href).searchParams.get('observe') === '1';

function report(message) { status.textContent = message; }

function savedCheckpoint(mode, value) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const finish = (fn, arg) => {
      if (settled) return;
      settled = true;
      fn(arg);
    };
    const request = indexedDB.open('abrams-local-prototype', 1);
    request.onupgradeneeded = () => {
      if (settled) { request.transaction.abort(); return; }
      request.result.createObjectStore('checkpoints');
    };
    request.onblocked = () => finish(reject, new Error('Local checkpoint storage is blocked by another tab'));
    request.onerror = () => finish(reject, request.error);
    request.onsuccess = () => {
      const db = request.result;
      if (settled) { db.close(); return; }
      try {
        const transaction = db.transaction('checkpoints', mode === 'get' ? 'readonly' : 'readwrite');
        const operation = transaction.objectStore('checkpoints')[mode](
          ...(mode === 'get' ? [saveKey] : [value, saveKey]));
        let result;
        operation.onsuccess = () => { if (mode === 'get') result = operation.result; };
        transaction.oncomplete = () => { db.close(); finish(resolve, mode === 'get' ? result : undefined); };
        transaction.onerror = event => { db.close(); finish(reject, transaction.error || event?.target?.error || new Error('Local checkpoint transaction failed')); };
        transaction.onabort = () => { db.close(); finish(reject, transaction.error || new Error('Local checkpoint transaction aborted')); };
      } catch (error) {
        db.close();
        finish(reject, error);
      }
    };
  });
}

async function updateLoad(current = worker) {
  const stored = await savedCheckpoint('get');
  if (worker !== current || saving) return;
  load.disabled = !ready || !originalZip || stored?.buildId !== buildId;
}

function stopWorker() {
  releaseAll();
  worker?.terminate();
  worker = undefined;
  ready = false;
  paused = false;
  saving = false;
  pause.disabled = save.disabled = load.disabled = true;
  pause.textContent = 'Pause';
}

function startWorker(checkpoint = null) {
  stopWorker();
  const current = new Worker(new URL('./runner_worker.mjs', import.meta.url), { type: 'module' });
  worker = current;
  current.onerror = event => { if (worker !== current) return; stopWorker(); report(`Browser worker failed: ${event?.message || 'its script could not load'}`); };
  current.onmessageerror = () => { if (worker !== current) return; stopWorker(); report('Browser worker sent an unreadable message.'); };
  current.onmessage = async event => {
    if (worker !== current) return;
    const message = event.data;
    if (message.type === 'ready') {
      ready = true;
      count.textContent = `FRAME ${message.frames}`;
      try { await updateLoad(current); }
      catch { if (worker === current) load.disabled = true; }
      if (worker !== current) return;
      pause.disabled = save.disabled = false;
      report(message.restored ? 'Local save restored. Original PC game running. Press Ctrl+Alt+B (or Cmd+B on macOS) to leave the game keyboard.' :
        'Original PC game running. Click the display to use its keyboard. Press Ctrl+Alt+B (or Cmd+B on macOS) to leave the game keyboard.');
      if (message.restored && document.activeElement === document.body) pause.focus();
    } else if (message.type === 'frame') {
      if (canvas.width !== message.width || canvas.height !== message.height) {
        canvas.width = message.width;
        canvas.height = message.height;
      }
      context.putImageData(new ImageData(message.pixels, message.width, message.height), 0, 0);
      if (message.frames % 120 === 0) count.textContent = `FRAME ${message.frames}`;
    } else if (message.type === 'presentation' && observeSources) {
      const paired = message.presentation.presentation;
      const source = paired?.draw_pass ? 'DRAW PASS' : paired?.ui_overlay ? 'SOURCE PAIRED' : 'OBSERVING';
      count.textContent = `FRAME ${message.frames} · ${source}`;
    } else if (message.type === 'checkpoint') {
      try {
        await savedCheckpoint('put', { buildId, checkpoint: message.checkpoint });
        if (worker !== current) return;
        paused = true;
        pause.textContent = 'Resume';
        saving = false;
        try { await updateLoad(current); } catch { if (worker === current) load.disabled = true; }
        if (worker !== current) return;
        report('Checkpoint saved in this browser. Original game paused.');
      } catch (error) {
        if (worker !== current) return;
        paused = true;
        pause.textContent = 'Resume';
        saving = false;
        try { await updateLoad(current); } catch { if (worker === current) load.disabled = true; }
        if (worker !== current) return;
        report(`Local save failed: ${error?.message || error}`);
      } finally {
        if (worker === current) {
          saving = false;
          pause.disabled = false;
          if (document.activeElement === document.body) pause.focus();
        }
      }
    } else if (message.type === 'save_error') {
      paused = true;
      pause.textContent = 'Resume';
      saving = false;
      try {
        try { await updateLoad(current); } catch { if (worker === current) load.disabled = true; }
        if (worker !== current) return;
        report(`Local save failed: ${message.message}. The current game can resume.`);
      } finally {
        if (worker === current) {
          pause.disabled = false;
          if (document.activeElement === document.body) pause.focus();
        }
      }
    } else if (message.type === 'error') {
      stopWorker();
      report(`The game stopped: ${message.message}`);
    }
  };
  const zip = originalZip.slice();
  const catalog = claimCatalog.slice();
  const transfers = [zip.buffer, catalog.buffer];
  if (checkpoint) {
    transfers.push(checkpoint.state.buffer, checkpoint.overlay.buffer);
    if (checkpoint.observer) transfers.push(checkpoint.observer.buffer);
  }
  worker.postMessage({ type: 'start', zip, catalog, checkpoint, observe: observeSources }, transfers);
}

function originalKey(event) {
  const byCode = {
    ArrowUp: 273, ArrowDown: 274, ArrowRight: 275, ArrowLeft: 276,
    Backspace: 8, Tab: 9, Enter: 13, Escape: 27, Space: 32,
    ShiftLeft: 304, ShiftRight: 304, ControlLeft: 306, ControlRight: 306,
    AltLeft: 308, AltRight: 308,
  };
  if (Object.hasOwn(byCode, event.code)) return byCode[event.code];
  if (/^Numpad[0-9]$/.test(event.code)) return 256 + Number(event.code.slice(-1));
  if (/^F([1-9]|1[0-2])$/.test(event.code)) return 281 + Number(event.code.slice(1));
  if (/^Key[A-Z]$/.test(event.code)) return event.code.charCodeAt(3) + 32;
  if (/^Digit[0-9]$/.test(event.code)) return event.code.charCodeAt(5);
  return null;
}

function releaseAll() {
  for (const key of held) worker?.postMessage({ type: 'key', key, down: false });
  held.clear();
}

function isExitChord(event) {
  if (event.code !== 'KeyB' || event.shiftKey || event.getModifierState?.('AltGraph')) return false;
  const modifier = (event.metaKey && !event.ctrlKey && !event.altKey) ||
    (event.ctrlKey && event.altKey && !event.metaKey);
  if (!modifier) return false;
  const mac = /Mac|iPhone|iPad/.test(globalThis.navigator?.platform || globalThis.navigator?.userAgent || '');
  if (!mac && event.ctrlKey && typeof event.key === 'string' && event.key.length === 1 && event.key.toLowerCase() !== 'b') return false;
  return true;
}

window.addEventListener('keydown', event => {
  if (!ready || paused || document.activeElement !== canvas) return;
  if (isExitChord(event)) {
    event.preventDefault();
    releaseAll();
    pause.focus();
    report('Browser controls active. Use Tab to move between controls, or focus the display to return.');
    return;
  }
  if (event.metaKey) return;
  const key = originalKey(event);
  if (key === null) return;
  event.preventDefault();
  if (!held.has(key)) worker.postMessage({ type: 'key', key, down: true });
  held.add(key);
});
window.addEventListener('keyup', event => {
  const key = originalKey(event);
  if (key === null || !held.has(key)) return;
  event.preventDefault();
  worker?.postMessage({ type: 'key', key, down: false });
  held.delete(key);
});
window.addEventListener('blur', releaseAll);
window.addEventListener('pagehide', stopWorker);
canvas.addEventListener('blur', releaseAll);
canvas.addEventListener('click', () => canvas.focus());

pause.addEventListener('click', () => {
  if (!ready) return;
  releaseAll();
  worker.postMessage({ type: paused ? 'resume' : 'pause' });
  paused = !paused;
  pause.textContent = paused ? 'Resume' : 'Pause';
  save.disabled = paused;
  report(paused ? 'Original game paused.' : 'Original PC game running. Press Ctrl+Alt+B (or Cmd+B on macOS) to leave the game keyboard.');
});

save.addEventListener('click', () => {
  if (!ready || paused || saving) return;
  releaseAll();
  paused = true;
  saving = true;
  save.disabled = true;
  pause.disabled = load.disabled = true;
  worker.postMessage({ type: 'save' });
  report('Saving the original game and its disk locally…');
});

load.addEventListener('click', async () => {
  if (!ready || !originalZip || load.disabled || saving) return;
  const current = worker;
  load.disabled = save.disabled = pause.disabled = true;
  try {
    const stored = await savedCheckpoint('get');
    if (worker !== current || !ready || !originalZip) return;
    if (stored?.buildId !== buildId || !stored.checkpoint)
      throw new Error('This save needs the exact browser build that made it');
    const cp = stored.checkpoint;
    if (!(cp.state instanceof Uint8Array) || !(cp.overlay instanceof Uint8Array) || (cp.observer !== undefined && !(cp.observer instanceof Uint8Array)))
      throw new Error('This saved checkpoint is incomplete or corrupted');
    report('Starting a fresh emulator for the local checkpoint…');
    startWorker(cp);
  } catch (error) {
    if (worker === current) {
      try {
        try { await updateLoad(current); } catch { if (worker === current) load.disabled = true; }
        if (worker !== current) return;
        report(`Local load failed: ${error?.message || error}`);
      } finally {
        if (worker === current) {
          save.disabled = paused;
          pause.disabled = false;
          if (document.activeElement === document.body) (load.disabled ? pause : load).focus();
        }
      }
    }
  }
});

let selectionId = 0;
input.addEventListener('change', async () => {
  if (!input.files?.length) return;
  const currentSelection = ++selectionId;
  input.disabled = true;
  stopWorker();
  originalZip = undefined;
  claimCatalog = undefined;
  buildId = undefined;
  report('Checking the original PC game files locally…');
  try {
    if (!crossOriginIsolated) throw new Error('This page needs cross origin isolation for the emulator threads. Start it with serve.py.');
    const [response, build] = await Promise.all([
      fetch('./.generated/game-inputs.json', { cache: 'no-store' }),
      fetch('./.generated/build-info.json', { cache: 'no-store' }),
    ]);
    if (currentSelection !== selectionId) return;
    if (!response.ok || !build.ok) throw new Error('The browser build is incomplete. Run build_core.py first.');
    const prepared = await packOriginals(input.files, await response.json());
    if (currentSelection !== selectionId) return;
    const nextBuildId = (await build.json()).wasm_sha256;
    if (currentSelection !== selectionId) return;
    if (!/^[0-9a-f]{64}$/.test(nextBuildId)) throw new Error('Invalid browser build identity');
    originalZip = prepared.zip;
    claimCatalog = prepared.catalog;
    buildId = nextBuildId;
    report('Verified 68 original files. Starting the DOS emulator…');
    startWorker();
  } catch (error) {
    if (currentSelection === selectionId) report(String(error?.message || error));
  } finally {
    if (currentSelection === selectionId) {
      input.value = '';
      input.disabled = false;
    }
  }
});
