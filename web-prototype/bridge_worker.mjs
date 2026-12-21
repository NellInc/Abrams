// One source-paired original frame per Godot bridge request. This is separate
// from the automatic EGA feasibility runner, so its pacing belongs to Play.
// Each emulator core runs in its own core_worker.mjs and is terminated when a
// checkpoint load replaces it: the pinned pthread core has no other teardown.
// This worker keeps one Pyodide runtime and builds a fresh observer per load.
import {validCheckpoint} from './checkpoint_core.mjs';
import {loadObserverRuntime} from './browser_observer.mjs';

const keyCodes = Object.freeze({
  backspace: 8, tab: 9, return: 13, escape: 27, space: 32,
  up: 273, down: 274, right: 275, left: 276,
  shift: 304, ctrl: 306, alt: 308,
  ...Object.fromEntries(Array.from({length: 10}, (_, i) => [`kp${i}`, 256 + i])),
  ...Object.fromEntries(Array.from({length: 12}, (_, i) => [`f${i + 1}`, 282 + i])),
  ...Object.fromEntries(Array.from({length: 10}, (_, i) => [String(i), 48 + i])),
  ...Object.fromEntries(Array.from({length: 26}, (_, i) => [String.fromCharCode(97 + i), 97 + i])),
});
const FPS = 59.9227;
// Desktop Play hides the cold boot until original frame 241. Three observed
// frames reacquire all presented START cells without replaying 238 hidden
// frames through Pyodide. The displayed frame is still source-paired.
const HIDDEN_BOOT_FRAMES = 238;
const RAM_BYTES = 640 * 1024;
// Same upper bound as pc_bridge_web.gd, including the response envelope.
const MAX_RESPONSE = 8 * 1024 * 1024;
// The first retro_run after unserialize submits the stale native framebuffer.
// Like the desktop host, resend the held restore packet until two original
// frames have run on the restored timeline.
const RESTORE_PRIMING_FRAMES = 2;
const node = typeof process !== 'undefined' && process.versions?.node;
let core;
let observerRuntime;
let observer;
// RAM read after the latest frame. Desktop reads before-frame RAM before it
// applies held keys, so this is also the next frame's before-frame RAM.
let nextRam;
let zip;
let catalog;
let frames = 0;
let sequence = 0;
let held = new Set();
let busy = false;
// Sample JSON text of the presented frame, serialised once by the observer.
let lastSample;
let lastProgram = null;
let lastRgb;
let framesSinceRestore = RESTORE_PRIMING_FRAMES;
const slots = new Map();
const storedSlots = new Map();
// The row each save overwrote, as desktop keeps slot-N.previous.zip. Only
// rows this build can load are listed and offered for load_previous.
const previousSlots = new Map();
const previousKey = slot => `previous-${slot}`;
let undo;
// Only this session can attest that a recovery predates its latest load.
// A restart (even after quota exhaustion) always offers it by date instead.
let recoveryCurrent = false;
let undoUnavailable = false;
const stages = new Map([['START', 'Menu'], ['BRIEF', 'Briefing'], ['SIM', 'Simulation'], ['END', 'Debrief']]);
// Set when boot could not read checkpoint storage: checkpoints stay refused for
// the session, whatever requests them, so no unread slot is ever overwritten.
let storageUnavailable = '';
let buildId;
let database;

// IndexedDB also stores non-JSON objects. Apply the same structural gate
// before offering, loading or rotating a row over a known good previous save.
// RAM identity is independently verified by the fresh core on actual restore.
function validRow(row) {
  if (!row || !validCheckpoint(row.checkpoint) || !validSample(row.sample) ||
      !(row.rgb instanceof Uint8Array) || row.rgb.byteLength !== 320 * 200 * 3 ||
      !Number.isSafeInteger(row.sequence) || row.sequence < 0) return false;
  try { return JSON.stringify(row.sample).length <= MAX_RESPONSE; }
  catch { return false; }
}

function slotMeta(row) {
  if (!row) return undefined;
  return {buildId: row.buildId, savedAt: row.savedAt,
    sample: row.sample ? {program: row.sample.program} : undefined, _metaOnly: true};
}

function slotRows(recovery, loading = false) {
  return Array.from({length: 6}, (_, slot) => {
    const saved = slot === 0 && recovery ? recovery : storedSlots.get(slot);
    const row = {slot, exists: !!saved,
      valid: slot === 0 ? !!(recovery || undo) : slots.has(slot),
      label: slot === 0 ? 'Before last load' : `Slot ${slot}`};
    if (typeof saved?.savedAt === 'string') row.saved_at = saved.savedAt;
    if (typeof saved?.sample?.program?.name === 'string') row.program = saved.sample.program.name;
    row.stage = stages.get(row.program) || '';
    if (!slot) {
      row.earlier_recovery = row.valid && !(loading ? recovery : recoveryCurrent);
      row.undo_unavailable = loading ? !recovery : undoUnavailable;
      if (row.earlier_recovery) row.label = 'Earlier recovery';
    }
    const previous = previousSlots.get(slot);
    if (slot && typeof previous?.savedAt === 'string') {
      row.previous_saved_at = previous.savedAt;
      const name = previous.sample?.program?.name;
      row.previous_program = typeof name === 'string' ? name : '';
      row.previous_stage = stages.get(name) || '';
    }
    return row;
  });
}

const DATABASE_OPEN_TIMEOUT_MS = 8000;

function storageError(detail, cause) {
  const reason = cause ? ` (${cause.name || 'Error'}: ${cause.message || cause})` : '';
  return new Error(`Local checkpoint storage ${detail}${reason}. Check browser storage permissions and free space; close other Abrams tabs and retry.`, {cause});
}

function openDatabase() {
  if (typeof indexedDB === 'undefined')
    return Promise.reject(storageError('is unavailable'));
  if (!database) {
    const opening = new Promise((resolve, reject) => {
      let settled = false;
      let blocked = false;
      const timer = setTimeout(() => finish(storageError(blocked
        ? 'is blocked by another tab' : 'did not open in time')), DATABASE_OPEN_TIMEOUT_MS);
      function finish(error, db) {
        if (settled) { db?.close(); return; }
        settled = true;
        clearTimeout(timer);
        if (error) reject(error);
        else resolve(db);
      }
      let request;
      try { request = indexedDB.open('abrams-remaster-local', 1); }
      catch (error) { finish(storageError('could not open', error)); return; }
      request.onblocked = () => { blocked = true; };
      request.onupgradeneeded = () => {
        if (settled) { request.transaction.abort(); return; }
        request.result.createObjectStore('checkpoints');
      };
      request.onsuccess = () => {
        const db = request.result;
        db.onversionchange = () => {
          db.close();
          if (database === opening) database = undefined;
        };
        // The browser closes it itself when site data is cleared; reopen on
        // the next checkpoint instead of failing every later one.
        db.onclose = () => { if (database === opening) database = undefined; };
        finish(null, db);
      };
      request.onerror = () => finish(storageError('could not open', request.error));
    });
    database = opening;
    opening.catch(() => { if (database === opening) database = undefined; });
  }
  return database;
}

async function storedSlot(operation, slot, value, retried = false) {
  const opening = openDatabase();
  const db = await opening;
  let transaction;
  let request;
  try {
    transaction = db.transaction('checkpoints', operation === 'get' ? 'readonly' : 'readwrite');
    const store = transaction.objectStore('checkpoints');
    request = operation === 'get' ? store.get(slot) : store.put(value, slot);
  } catch (error) {
    if (!retried && error?.name === 'InvalidStateError') {
      if (database === opening) database = undefined;
      return storedSlot(operation, slot, value, true);
    }
    throw storageError('transaction could not start', error);
  }
  return new Promise((resolve, reject) => {
    let result;
    request.onsuccess = () => { result = request.result; };
    transaction.oncomplete = () => resolve(result);
    transaction.onerror = event => reject(storageError('transaction failed', transaction.error || event?.target?.error));
    transaction.onabort = () => reject(storageError('transaction aborted', transaction.error));
  });
}

// A save reads the slot and its previous row inside the same readwrite
// transaction that replaces them. Another Abrams tab may have saved since this
// one booted, so the rows on disk, not this tab's copies, decide what is kept:
// all rows are stored or none are, and a row this build cannot load never
// replaces a previous row it can. Resolves to the previous row now stored.
async function saveSlotRow(slot, saved, retried = false) {
  const opening = openDatabase();
  const db = await opening;
  let transaction;
  let current;
  let previous;
  let store;
  try {
    transaction = db.transaction('checkpoints', 'readwrite');
    store = transaction.objectStore('checkpoints');
    current = store.get(slot);
    previous = store.get(previousKey(slot));
  } catch (error) {
    try { transaction?.abort(); } catch {}
    if (!retried && error?.name === 'InvalidStateError') {
      if (database === opening) database = undefined;
      return saveSlotRow(slot, saved, true);
    }
    throw storageError('transaction could not start', error);
  }
  return new Promise((resolve, reject) => {
    let kept;
    previous.onsuccess = () => {
      try {
        const storedFallback = storedSlots.get(slot);
        const previousFallback = previousSlots.get(slot);
        const overwritten = current.result ?? (storedFallback?._metaOnly ? undefined : storedFallback);
        kept = previous.result ?? (previousFallback?._metaOnly ? undefined : previousFallback);
        if (overwritten && (overwritten.buildId === buildId ? validRow(overwritten) : kept?.buildId !== buildId)) {
          store.put(overwritten, previousKey(slot));
          kept = overwritten;
        }
        store.put(saved, slot);
      } catch (error) {
        try { transaction.abort(); } catch {}
        reject(storageError('transaction failed', error));
      }
    };
    transaction.oncomplete = () => resolve(kept);
    transaction.onerror = event => reject(storageError('transaction failed', transaction.error || event?.target?.error));
    transaction.onabort = () => reject(storageError('transaction aborted', transaction.error));
  });
}

// The row on disk for a load: another tab may have replaced it since boot. A
// read failure falls back to this tab's copy; a row from another build is not
// loadable here.
async function currentRow(key, cached) {
  const fallback = cached?._metaOnly ? undefined : cached;
  let stored;
  try { stored = await storedSlot('get', key); }
  catch (error) {
    if (fallback !== undefined) return fallback;
    throw new Error(`Local storage could not read this slot: ${error?.message || error}`);
  }
  if (stored === undefined) return fallback;
  return stored.buildId === buildId ? stored : null;
}

// Request/response client for one core_worker.mjs. A crashed or terminated
// worker rejects every outstanding and later call.
class CoreWorker {
  static async spawn() {
    const url = new URL('./core_worker.mjs', import.meta.url);
    const worker = node
      ? new (await import('node:worker_threads')).Worker(url)
      : new Worker(url, {type: 'module', name: 'abrams-original-core'});
    return new CoreWorker(worker);
  }

  constructor(worker) {
    this.worker = worker;
    this.calls = new Map();
    this.nextId = 0;
    this.failure = null;
    this.terminated = false;
    const receive = message => this.receive(message);
    const crash = error => this.crash(`Original PC core worker failed: ${error?.message || error}`);
    if (node) {
      worker.on('message', receive);
      worker.on('error', crash);
      worker.on('exit', () => this.crash('Original PC core worker exited'));
    } else {
      worker.onmessage = event => receive(event.data);
      worker.onerror = event => {
        event?.preventDefault?.();
        crash(event?.message || 'its script could not load');
      };
      worker.onmessageerror = () => crash('unreadable message');
    }
  }

  call(op, payload = {}) {
    if (this.failure) return Promise.reject(new Error(this.failure));
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.calls.set(id, {resolve, reject});
      try { this.worker.postMessage({...payload, id, op}); }
      catch (error) { this.calls.delete(id); reject(error); }
    });
  }

  receive(message) {
    const call = this.calls.get(message?.id);
    if (!call) { this.crash('unexpected reply'); return; }
    this.calls.delete(message.id);
    if (message.ok) call.resolve(message.result);
    else call.reject(new Error(String(message.message || 'Original PC core request failed')));
  }

  crash(reason) {
    if (this.failure) return;
    this.failure = reason;
    for (const call of this.calls.values()) call.reject(new Error(reason));
    this.calls.clear();
    if (!node) this.worker.onmessage = this.worker.onerror = this.worker.onmessageerror = null;
    if (!this.terminated) { this.terminated = true; this.worker.terminate(); }
  }

  // Releases the core's pthread pool and shared heap with its worker.
  terminate() {
    this.crash('Original PC core worker was terminated');
    if (!this.terminated) { this.terminated = true; this.worker.terminate(); }
  }
}

function releaseCore(instance) {
  try { instance?.terminate(); }
  catch { console.warn('Checkpoint worker cleanup failed'); }
}

async function spawnCore() {
  const instance = await CoreWorker.spawn();
  try {
    await instance.call('start', {zip, catalog});
    return instance;
  } catch (error) {
    releaseCore(instance);
    throw error;
  }
}

function ramView(reply) {
  return reply.heap.subarray(reply.ram, reply.ram + RAM_BYTES);
}

function rgbFrame(heap, pointer, width, height, pitch) {
  if (!pointer || width !== 320 || height !== 200 || pitch !== 1280)
    throw new Error('The original PC framebuffer is unavailable');
  const rgb = new Uint8Array(width * height * 3);
  if (typeof Uint32Array === 'function' && ((heap.byteOffset + pointer) & 3) === 0) {
    const words = new Uint32Array(heap.buffer, heap.byteOffset + pointer, width * height);
    for (let i = 0, target = 0; i < words.length; i++, target += 3) {
      const px = words[i];
      rgb[target] = (px >>> 16) & 255;
      rgb[target + 1] = (px >>> 8) & 255;
      rgb[target + 2] = px & 255;
    }
    return rgb;
  }
  for (let y = 0; y < height; y++) {
    let source = pointer + y * pitch;
    let target = y * width * 3;
    for (let x = 0; x < width; x++) {
      rgb[target++] = heap[source + 2];
      rgb[target++] = heap[source + 1];
      rgb[target++] = heap[source];
      source += 4;
    }
  }
  return rgb;
}

// IndexedDB can return structured clones such as Dates and typed arrays.
// They can stringify successfully without being dictionaries in the viewer.
const record = value => Object.prototype.toString.call(value) === '[object Object]';
function validSample(value) {
  // Only the bridge owns the envelope, including on the held frame after load.
  return record(value) &&
    (value.program === null || (record(value.program) && typeof value.program.name === 'string')) &&
    (!Object.hasOwn(value, 'state') || value.state === null || record(value.state)) &&
    (!Object.hasOwn(value, 'presentation') || record(value.presentation)) &&
    (!Object.hasOwn(value, 'audio') || record(value.audio)) &&
    (!Object.hasOwn(value, 'original_exited') || typeof value.original_exited === 'boolean') &&
    !['type', 'id', 'sequence', 'fps', 'held_frame', 'timeline_reset', 'protocol', 'backend',
      'startup', 'slots', 'storage_warning', 'restored', 'rgb_raw', 'rgb_same', 'rgb_bytes',
      'static_wire_geometry'].some(key => Object.hasOwn(value, key));
}

function parseSampleJson(text) {
  if (typeof text !== 'string' || text.length > MAX_RESPONSE)
    throw new Error('Invalid original source sample JSON');
  let parsed;
  try { parsed = JSON.parse(text); }
  catch (cause) { throw new Error('Invalid original source sample JSON', {cause}); }
  if (!validSample(parsed))
    throw new Error('Invalid original source sample JSON');
  return parsed;
}

// Runs one observed original frame. Only a final frame builds the packet
// sample and RGB; earlier frames of a request still feed the observer.
async function pairedFrame(final) {
  // The observer synchronously copies this view into its own Pyodide heap.
  // The core worker stays paused until the next request.
  const mode = observer.beforeFrame(nextRam);
  const frame = await core.call('advance', {mode: mode.mode, loadSegment: mode.load_segment});
  frames++;
  const {heap} = frame;
  const span = ([pointer, size]) => heap.subarray(pointer, pointer + size);
  const [video, width, height, pitch] = frame.video;
  nextRam = heap.subarray(frame.current, frame.current + RAM_BYTES);
  const json = observer.afterFrame(span(frame.trace), span(frame.claims), frame.pairedRam,
    nextRam, heap.subarray(video, video + pitch * height), width, height, pitch, final);
  if (!final) return null;
  // The original's own EXIT leaves the DOS prompt (640x350 text). The observer
  // flags that sample; the last game frame stays on screen and Godot closes Play.
  if ((width !== 320 || height !== 200) && parseSampleJson(json).original_exited === true)
    return {json, rgb: null};
  return {json, rgb: rgbFrame(heap, video, width, height, pitch)};
}

// The observer's JSON object is spliced after the envelope, so the per-frame
// sample is serialised once (as on desktop) and parsed only by Godot.
function sendSample(type, id, sample, rgb, extras = {}) {
  if (typeof sample !== 'string' || sample[0] !== '{' || !sample.endsWith('}') || sample.length < 3)
    throw new Error('Invalid original source sample');
  const envelope = {type, id, sequence, fps: FPS, ...extras};
  const json = JSON.stringify(envelope).slice(0, -1) + ',' + sample.slice(1);
  if (json.length > MAX_RESPONSE) throw new Error('Oversized original PC browser response');
  postMessage({type: 'packet', json, rgb,
    packet: {...envelope, program: lastProgram === null ? null : {name: lastProgram}}},
    [rgb.buffer]);
}

async function applyKeys(keys) {
  if (!Array.isArray(keys) || keys.length > 16 || new Set(keys).size !== keys.length ||
      keys.some(key => typeof key !== 'string' || !Object.hasOwn(keyCodes, key)))
    throw new Error('Invalid original-game keyboard set');
  const next = new Set(keys);
  const changes = [];
  for (const key of held) if (!next.has(key)) changes.push([keyCodes[key], 0]);
  for (const key of next) if (!held.has(key)) changes.push([keyCodes[key], 1]);
  if (changes.length) await core.call('keys', {changes});
  held = next;
}

// One tab owns checkpoint storage at a time: two would share recovery slot 0
// and show each other stale slot lists. The lock lasts this worker's life; a
// browser without the Web Locks API keeps the previous behaviour.
function claimCheckpointStorage() {
  const locks = globalThis.navigator?.locks;
  if (!locks?.request) return Promise.resolve(true);
  return new Promise((resolve, reject) => {
    locks.request('abrams-checkpoints', {ifAvailable: true}, lock => {
      resolve(!!lock);
      return lock ? new Promise(() => {}) : undefined;
    }).catch(reject);
  });
}

async function boot(message) {
  if (core) throw new Error('The original game is already open');
  if (!(message.zip instanceof Uint8Array) || !(message.catalog instanceof Uint8Array) ||
      message.catalog.byteLength !== 336060)
    throw new Error('Verified original PC files and source catalog are required');
  zip = message.zip;
  catalog = message.catalog;
  if (!/^[0-9a-f]{64}$/.test(message.buildId || ''))
    throw new Error('Browser core build identity is missing');
  buildId = message.buildId;
  let storageWarning;
  storageUnavailable = '';
  try {
    // This tab plays, but never shares recovery slot 0 or a stale slot list.
    if (!await claimCheckpointStorage()) throw new Error('Another Abrams tab is using checkpoints.');
    for (let slot = 0; slot <= 5; slot++) {
      const saved = await storedSlot('get', slot);
      // Retain only lightweight metadata at boot instead of pinning all 11
      // multi-MB IndexedDB checkpoints in JS RAM; loads read full blobs on demand.
      if (saved) storedSlots.set(slot, slotMeta(saved));
      if (saved?.buildId === buildId && validRow(saved)) {
        if (slot === 0) undo = slotMeta(saved);
        else slots.set(slot, slotMeta(saved));
      }
      const previous = slot ? await storedSlot('get', previousKey(slot)) : undefined;
      if (previous?.buildId === buildId && validRow(previous)) previousSlots.set(slot, slotMeta(previous));
    }
  } catch (error) {
    // Gameplay can start without durable storage; checkpoint actions still
    // require successful IndexedDB transactions and never fall back to RAM.
    slots.clear();
    storedSlots.clear();
    previousSlots.clear();
    undo = undefined;
    storageWarning = String(error?.message || error) || 'Local checkpoint storage is unavailable.';
    storageUnavailable = storageWarning;
  }
  // The observer always uses the verified import. Only the DOS core gets
  // the selected session image, also when a load spawns a replacement core.
  observerRuntime = await loadObserverRuntime(zip, message.gameFixes !== false);
  zip = observerRuntime.playZip;
  core = await spawnCore();
  while (frames < HIDDEN_BOOT_FRAMES) {
    const count = Math.min(30 - frames % 30, HIDDEN_BOOT_FRAMES - frames);
    await core.call('run', {frames: count,
      failure: 'The original PC game stopped during hidden cold boot'});
    frames += count;
    if (frames % 30 === 0)
      postMessage({type: 'progress', frame: frames, total: 241});
  }
  observer = observerRuntime.createObserver(HIDDEN_BOOT_FRAMES);
  nextRam = ramView(await core.call('ram'));
  let frame;
  for (let i = HIDDEN_BOOT_FRAMES; i < 241; i++) {
    frame = await pairedFrame(i === 240);
    if ((i + 1) % 30 === 0)
      postMessage({type: 'progress', frame: i + 1, total: 241});
  }
  lastSample = frame.json;
  lastProgram = observer.programName;
  lastRgb = frame.rgb;
  sendSample('ready', -1, lastSample, lastRgb.slice(), {protocol: 4, backend: 'trace',
    startup: 'original-cold-boot', slots: slotRows(),
    ...(storageWarning ? {storage_warning: storageWarning} : {})});
}

async function step(message) {
  if (!Number.isInteger(message.frames) || message.frames < 1 || message.frames > 600 ||
      !Number.isSafeInteger(message.id) || message.id < 0)
    throw new Error('Invalid original-game frame request');
  await applyKeys(message.keys);
  framesSinceRestore += message.frames;
  const live = framesSinceRestore >= RESTORE_PRIMING_FRAMES;
  let frame;
  for (let i = 0; i < message.frames; i++)
    frame = await pairedFrame(live && i === message.frames - 1);
  sequence += message.frames;
  if (!live) {
    // Held restore packet; the observer keeps these frames' audio events
    // queued for the first live sample.
    sendSample('sample', message.id, lastSample, lastRgb.slice(),
      {held_frame: true, timeline_reset: false});
    return;
  }
  lastSample = frame.json;
  lastProgram = observer.programName;
  if (frame.rgb) lastRgb = frame.rgb;
  sendSample('sample', message.id, lastSample, lastRgb.slice());
}

function checkpointRow(checkpoint) {
  return {buildId, checkpoint, sample: parseSampleJson(lastSample), rgb: lastRgb.slice(),
    sequence, savedAt: new Date().toISOString()};
}

// Reconcile the native observer attachment against post-frame RAM before
// capturing a checkpoint or immediately after restoring one.
async function settleObserver(targetCore, targetObserver, ram, savedObserver = undefined) {
  const mode = targetObserver.beforeFrame(ram);
  if (mode.mode === 'frontend' || mode.mode === 'sim') {
    try {
      await targetCore.call('attach', {
        mode: mode.mode, loadSegment: mode.load_segment, observer: savedObserver});
    } catch (error) {
      targetObserver.resetMode?.();
      throw error;
    }
  } else if (savedObserver) {
    throw new Error('Cannot restore observer provenance without an active source observer');
  }
}

function sendCommitted(response, action) {
  try { postMessage(response, response.rgb ? [response.rgb.buffer] : []); }
  catch (cause) {
    const error = new Error(`Checkpoint ${action}, but the bridge response could not be delivered`, {cause});
    error.committedTransportFailure = true;
    throw error;
  }
}

async function state(message) {
  if (!Number.isSafeInteger(message.id) || message.id < 0 ||
      !Number.isInteger(message.slot) || message.slot < 0 || message.slot > 5 ||
      (message.op !== 'load_state' && message.slot === 0))
    throw new Error('Invalid local state request');
  // Storage is read once at boot, so only a page reload can retry it.
  if (storageUnavailable) throw new Error(`Checkpoints are unavailable in this session: ${storageUnavailable} Reload the page to use checkpoints.`);
  if (message.op === 'save_state') {
    await settleObserver(core, observer, nextRam);
    const saved = checkpointRow(await core.call('capture', {frames}));
    // One transaction: a failed save (quota) leaves the slot and its previous
    // row exactly as they were.
    const kept = await saveSlotRow(message.slot, saved);
    if (kept?.buildId === buildId && validRow(kept)) previousSlots.set(message.slot, slotMeta(kept));
    else previousSlots.delete(message.slot);
    const meta = slotMeta(saved);
    slots.set(message.slot, meta);
    storedSlots.set(message.slot, meta);
    sendCommitted({type: 'packet', packet: {type: 'state_result', id: message.id,
      success: true, slots: slotRows(), message: `Saved slot ${message.slot}`}}, 'saved');
    return;
  }
  // load_previous never rewrites the slot; like any load it captures undo.
  const previousLoad = message.op === 'load_previous';
  const saved = previousLoad ? await currentRow(previousKey(message.slot), previousSlots.get(message.slot))
    : message.slot === 0 ? await currentRow(0, undo) : await currentRow(message.slot, slots.get(message.slot));
  if (saved === null) {
    // The menu stops offering a row this version can never load.
    if (previousLoad) previousSlots.delete(message.slot);
    else {
      storedSlots.set(message.slot, {buildId: null, _metaOnly: true});
      if (message.slot === 0) undo = undefined;
      else slots.delete(message.slot);
    }
    throw new Error(`Local ${previousLoad ? 'previous ' : ''}slot ${message.slot} was saved by a different version`);
  }
  if (!saved) {
    if (previousLoad) previousSlots.delete(message.slot);
    else {
      storedSlots.delete(message.slot);
      if (message.slot === 0) undo = undefined;
      else slots.delete(message.slot);
    }
    throw new Error(previousLoad ? `Local slot ${message.slot} has no previous save`
      : `Local slot ${message.slot} is empty`);
  }
  if (!validRow(saved)) {
    if (previousLoad) previousSlots.delete(message.slot);
    else if (message.slot === 0) undo = undefined;
    else slots.delete(message.slot);
    throw new Error('Invalid local checkpoint presentation');
  }
  const cachedSaved = saved.buildId === buildId ? slotMeta(saved) : saved;
  if (message.slot && previousLoad) previousSlots.set(message.slot, cachedSaved);
  else if (message.slot) { slots.set(message.slot, cachedSaved); storedSlots.set(message.slot, cachedSaved); }
  const restoredSample = structuredClone(saved.sample);
  const restoredRgb = saved.rgb.slice();
  // The recovery capture of the live game must not block the way back to a
  // good save: without it the load proceeds and keeps the old recovery slot.
  let previous;
  let undoProblem = '';
  try {
    await settleObserver(core, observer, nextRam);
    previous = checkpointRow(await core.call('capture', {frames}));
  }
  catch (error) { undoProblem = String(error?.message || error); }
  // Prepare every fallible restore component before persisting undo or
  // swapping. A failure terminates the prepared core and keeps the session.
  let fresh;
  let freshObserver;
  let freshRam;
  let restored;
  let response;
  let responseRgb;
  let restoredJson;
  try {
    fresh = await spawnCore();
    await fresh.call('run', {frames: 240, failure: 'The restore core could not boot'});
    restored = await fresh.call('restore', {checkpoint: saved.checkpoint});
    freshObserver = observerRuntime.createObserver(restored.frames);
    freshRam = ramView(restored);
    await settleObserver(fresh, freshObserver, freshRam, saved.checkpoint.observer);
    restoredSample.audio = {schema: 3, frame: restored.frames, epoch: 0, last_id: 0,
      events: [], active: false, enabled: false};
    responseRgb = restoredRgb.slice();
    response = {type: 'packet', packet: {type: 'state_result', id: message.id,
      sequence: saved.sequence, fps: FPS,
      restored: {type: 'sample', id: message.id, sequence: saved.sequence, fps: FPS,
        ...restoredSample, timeline_reset: true, held_frame: true},
      success: true, slots: slotRows(previous, true),
      message: (message.slot === 0 ? (recoveryCurrent ? 'Restored previous session' : 'Restored earlier recovery') : `Loaded ${previousLoad ? 'previous ' : ''}slot ${message.slot}`) +
        (previous ? '' : `; recovery slot not updated (${undoProblem})`)},
      rgb: responseRgb};
    // IndexedDB can hold cycles and BigInts. Prove both the held sample and
    // the complete reply can cross the JSON bridge before committing undo.
    restoredJson = JSON.stringify(restoredSample);
    if (JSON.stringify(response.packet).length > MAX_RESPONSE)
      throw new Error('Oversized local checkpoint presentation');
    if (previous) await storedSlot('put', 0, previous);
  } catch (error) {
    try { freshObserver?.destroy(); } catch {}
    releaseCore(fresh);
    throw error;
  }
  if (previous) storedSlots.set(0, slotMeta(previous));
  const retiredCore = core;
  const retiredObserver = observer;
  core = fresh;
  observer = freshObserver;
  nextRam = freshRam;
  held = new Set();
  frames = restored.frames;
  sequence = saved.sequence;
  recoveryCurrent = !!previous;
  undoUnavailable = !previous;
  if (previous) undo = slotMeta(previous);
  lastSample = restoredJson;
  lastProgram = restoredSample.program?.name ?? null;
  lastRgb = restoredRgb;
  framesSinceRestore = 0;
  try { sendCommitted(response, 'loaded'); }
  finally {
    // The load is committed: retiring the old core can never turn it into a failure.
    try { retiredObserver.destroy(); } catch {}
    releaseCore(retiredCore);
  }
}

self.onmessage = async event => {
  if (busy) {
    postMessage({type: 'error', message: 'Overlapping original-game bridge request'});
    return;
  }
  busy = true;
  try {
    const message = event.data;
    if (message.op === 'boot') await boot(message);
    else if (!core) throw new Error('The original game has not booted');
    else if (message.op === 'step') await step(message);
    else if (['save_state', 'load_state', 'load_previous'].includes(message.op)) {
      try { await state(message); }
      catch (error) {
        if (error.committedTransportFailure) throw error;
        postMessage({type: 'packet', packet: {type: 'state_result', id: message.id,
          success: false, slots: slotRows(),
          message: String(error?.message || error)}});
      }
    }
    else throw new Error('Unsupported original-game bridge request');
  } catch (error) {
    postMessage({type: 'error', message: String(error?.message || error)});
  } finally { busy = false; }
};
