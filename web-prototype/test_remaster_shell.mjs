import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import vm from 'node:vm';
const templateSource = await readFile(new URL('./remaster.mjs', import.meta.url), 'utf8');
const deployedSource = await readFile(new URL('../website/dist/play/remaster.mjs', import.meta.url), 'utf8');
const source = templateSource.replace(/^import .*;\n/gm, '');
class Element {
  constructor() { this.listeners = {}; this.files = []; this.options = []; this.value = ''; this.hidden = false; this.disabled = false; this.dataset = {}; this.attrs = {}; this.textContent = ''; this.classList = {toggle() {}, add() {}, remove() {}}; }
  set value(value) { this._value = value; if (value === '') this.files = []; }
  get value() { return this._value; }
  addEventListener(type, fn) { this.listeners[type] = fn; }
  setAttribute(key, value) { this.attrs[key] = value; }
  removeAttribute(key) { delete this.attrs[key]; }
  getBoundingClientRect() { return {width: 800, height: 450}; }
  focus() { this.focused = true; }
  closest(selector) { return selector === 'label' ? this.parentLabel : (this.form ? this : null); }
  append(option) { this.options.push(option); option.remove = () => { this.options = this.options.filter(value => value !== option); }; }
}
// A fake service worker container: register(), ready, controller, controllerchange.
function fakeWorkers({active = false, controlled = false, rejects = false, claims = true} = {}) {
  const listeners = [];
  const container = {
    controller: controlled ? {} : null, registrations: 0,
    register: async () => {
      container.registrations++;
      if (rejects) throw new Error('SecurityError: site data blocked');
      const registration = active ? {active: {}} : {installing: {}};
      if (!active && claims) setTimeout(() => { container.controller = {}; listeners.forEach(fn => fn()); }, 0);
      return registration;
    },
    get ready() { return Promise.resolve({active: {}}); },
    addEventListener: (type, fn) => { if (type === 'controllerchange') listeners.push(fn); },
  };
  return container;
}
function fixture({missingManifest = false, engineFailure = false, capability = true, isolated = true,
                  workers, href = 'http://localhost/remaster.html', storage = {}, secure = true, timers = {setTimeout, clearTimeout},
                  readyMessage = null} = {}) {
  const elements = new Map();
  const el = key => { if (!elements.has(key)) elements.set(key, new Element()); return elements.get(key); };
  el('#web-graphics').options = ['ega', 'ega_upscaled', 'genesis', 'upscaled', 'modern', 'tactical'].map(value => new Element());
  el('#web-graphics').options.forEach((option, i) => option.value = ['ega', 'ega_upscaled', 'genesis', 'upscaled', 'modern', 'tactical'][i]);
  el('#reload-page').hidden = true; // As in remaster.html.
  el('#web-controls').hidden = true; // As in remaster.html.
  el('#web-hud-style').options = ['restored', 'tactical'].map(value => Object.assign(new Element(), {value}));
  el('#web-load-slot').options = ['1', '2', '3', '4', '5', '0'].map(value => Object.assign(new Element(), {value}));
  el('#web-save-slot').options = ['1', '2', '3', '4', '5'].map(value => Object.assign(new Element(), {value}));
  el('#web-load-slot').value = el('#web-save-slot').value = '1';
  for (const [key, values] of Object.entries({msaa: [0,2,4,8], anisotropy: [0,2,4,8,16]}))
    el('#web-' + key).options = values.map(value => Object.assign(new Element(), {value: String(value)}));
  for (const key of ['master','effects','voice','motors','music','cannon','machinegun','impact','smoke','engine','turret','radio','switch']) {
    el('#web-audio-' + key).options = Array.from({length: 11}, (_, index) => Object.assign(new Element(), {value: String(index * 10)}));
    el('#web-audio-' + key).parentLabel = new Element();
  }
  const events = {}, sent = [], engines = [], hosts = [], replaced = [], copies = [];
  const document = {querySelector: el, createElement: () => new Element(), addEventListener: (type, fn) => events[type] = fn, body: new Element(), fullscreenEnabled: true,
    documentElement: {requestFullscreen: async () => { document.fullscreenElement = {}; events.fullscreenchange?.(); }},
    exitFullscreen: async () => { document.fullscreenElement = null; events.fullscreenchange?.(); }};
  class Engine {
    static isWebGLAvailable() { return capability; }
    constructor(config) { this.config = config; this.starts = 0; this.quits = 0; engines.push(this); }
    init() { return engineFailure ? Promise.reject(new Error('engine failed')) : Promise.resolve(); }
    preloadFile() { return Promise.resolve(); }
    copyToFS(path) { copies.push(path); }
    start() { this.starts++; copies.push('<engine.start>'); return Promise.resolve(); }
    requestQuit() { this.quits++; }
  }
  const installs = [];
  const ctx = vm.createContext({console, URL, Date, Set, Map, Number, WebAssembly: {}, Engine, document,
    location: {href, reload() { replaced.push('reload'); }, replace(url) { replaced.push(String(url)); }}, history: {replaceState() {}},
    isSecureContext: secure, crossOriginIsolated: isolated, navigator: workers ? {serviceWorker: workers} : {},
    sessionStorage: {getItem: key => storage[key] ?? null, setItem: (key, value) => { storage[key] = value; }, removeItem: key => { delete storage[key]; }},
    window: {addEventListener: (type, fn) => events[type] = fn, dispatchEvent() {}},
    ResizeObserver: class { observe() {} }, Event: class {}, AbortController, setTimeout: timers.setTimeout, clearTimeout: timers.clearTimeout,
    fetch: async () => ({ok: !missingManifest, json: async () => ({wasm_sha256: 'a'.repeat(64), bytes: 1, sha256: 'a'.repeat(64)})}),
    packOriginals: async () => ({zip: new Uint8Array(), catalog: new Uint8Array(), originalBytes: new Map()}),
    sha256: async () => 'a'.repeat(64), installRemasterAssets: async (_engine, _progress, options) => { installs.push(options); },
    derivePcArt: async () => new Map([['local-art/pc-portraits-v1/faces.json', new Uint8Array(1)], ['local-art/pc-modern/source-shapes.json', new Uint8Array(1)]]),
    deriveGenesisArt: async () => new Map([['local-art/genesis/source/effects-v1/effects.json', new Uint8Array(1)]]),
    createBridgeHost: (_zip, _catalog, _build, onStatus, _controls, gameFixes) => { const host = {gameFixes, first: Promise.resolve().then(() => { if (readyMessage) onStatus(readyMessage); }), viewerReady: Promise.resolve(), queueControl: value => {sent.push(value); return true;}, close() {this.closed = true;}}; host.status = onStatus; hosts.push(host); return host; }});
  vm.runInContext(source + '\nglobalThis.testAPI = {updateToolbar, command};', ctx);
  return {ctx, el, events, sent, engines, hosts, replaced, storage, installs, copies, workers};
}
const settle = () => new Promise(resolve => setTimeout(resolve, 5));
const plain = value => JSON.parse(JSON.stringify(value));
const state = busy => ({busy, graphics: 'tactical', modes: ['ega', 'ega_upscaled', 'upscaled', 'modern', 'tactical'],
  hud_style: 'tactical', hud_styles: ['restored', 'tactical'], speed: 1,
  slots: [{slot: 1, exists: true, valid: true, program: 'SIM', saved_at: '2026-10-14T12:00:00Z'},
    {slot: 2, exists: true, valid: false}], message: busy ? 'Saving' : 'Saved'});
async function start(f) { f.el('#game-folder').files = [{name: 'ABRAMS.COM'}]; await f.el('#start-game').listeners.click(); }

test('feature checks precede import and file selection reports locally', () => {
  const f = fixture({capability: false});
  assert.equal(f.el('#game-folder').disabled, true);
  assert.match(f.el('#status').textContent, /WebGL 2/);
  const supported = fixture(); supported.el('#game-folder').files = [{name: 'file'}]; supported.el('#game-folder').listeners.change();
  assert.equal(supported.el('#start-game').disabled, false);
  assert.match(supported.el('#pc-selection').textContent, /1 files selected/);
});
test('one engine starts, busy slots reflect provenance and queue refuses state commands', async () => {
  const f = fixture(); await Promise.all([start(f), start(f)]);
  assert.equal(f.engines.length, 1); assert.equal(f.engines[0].starts, 1);
  f.ctx.testAPI.updateToolbar(state(true));
  assert.equal(f.el('#web-save').disabled, true); assert.equal(f.el('#web-load').disabled, true);
  assert.equal(f.ctx.testAPI.command({op: 'save_state', slot: 1}), false);
  assert.match(f.el('#web-load-slot').options[0].textContent, /SIM/);
  assert.match(f.el('#web-load-slot').options[1].textContent, /incompatible/);
  // The Save select names what a save would replace, as the in-canvas menu does.
  assert.match(f.el('#web-save-slot').options[0].textContent, /^Slot 1 \(overwrite SIM, /);
  assert.equal(f.el('#web-save-slot').options[1].textContent, 'Slot 2 (overwrite incompatible)');
  assert.equal(f.el('#web-save-slot').options[2].textContent, 'Slot 3 (empty)');
  f.ctx.testAPI.updateToolbar(state(false)); assert.equal(f.el('#web-save').disabled, false);
  assert.equal(f.el('#web-graphics').options[2].disabled, true);
  assert.match(f.el('#graphics-description').textContent, /textured terrain/);
});
test('form editing owns shortcuts; canvas shortcut, focus and fullscreen work', async () => {
  const f = fixture(); await start(f); f.ctx.testAPI.updateToolbar(state(false));
  let prevented = 0;
  const event = target => ({target, code: 'KeyS', ctrlKey: true, altKey: true, preventDefault() {prevented++;}, stopImmediatePropagation() {}});
  const form = Object.assign(new Element(), {form: true}); f.events.keydown(event(form)); assert.equal(prevented, 0);
  // As natively: the chord is a quick save (occupied slot confirms on a second press).
  f.events.keydown(event(f.el('#game-canvas'))); assert.equal(prevented, 1); assert.equal(f.sent[0].op, 'quick_save');
  // AltGr typing a different character (Polish AltGr+S = ś) is not a chord.
  f.events.keydown({...event(f.el('#game-canvas')), key: 'ś'}); assert.equal(prevented, 1); assert.equal(f.sent.length, 1);
  f.events.keydown({...event(f.el('#game-canvas')), getModifierState: key => key === 'AltGraph'}); assert.equal(f.sent.length, 1);
  f.events.keydown({...event(f.el('#game-canvas')), code: 'KeyL', shiftKey: true}); assert.deepEqual(plain(f.sent.at(-1)), {op: 'quick_load', slot: 0});
  await f.el('#web-fullscreen').listeners.click(); assert.equal(f.el('#web-fullscreen').attrs['aria-pressed'], 'true');
  await f.el('#web-fullscreen').listeners.click(); assert.equal(f.el('#web-fullscreen').attrs['aria-pressed'], 'false');
  f.el('#web-focus').listeners.click(); assert.equal(f.el('#game-canvas').focused, true);
});
test('real slot labels do not squeeze the canvas; short windows keep the last row', async () => {
  const f = fixture(); await start(f);
  const canvas = f.el('#game-canvas'), panel = f.el('#web-checkpoints');
  canvas.parentElement = {clientWidth: 768};
  canvas.style = {};
  canvas.classList.contains = f.ctx.document.body.classList.contains = () => true;
  let top = 130;
  canvas.getBoundingClientRect = () => ({top});
  f.ctx.window.innerHeight = 432;
  f.ctx.testAPI.updateToolbar(state(false));
  assert.equal(canvas.style.height, '301px');
  const collapsed = {...canvas.style};
  panel.open = true;
  top = 310;
  f.ctx.testAPI.updateToolbar(state(false));
  assert.deepEqual(canvas.style, collapsed);
  assert.match(f.el('#web-save-slot').options[0].textContent, /overwrite SIM/);
  panel.open = false;
  f.ctx.window.innerHeight = 410;
  f.events.resize();
  assert.ok(parseInt(canvas.style.height) > 0 && top + parseInt(canvas.style.height) <= 410);
});
test('checkpoint panel keeps refused actions visible and returns keyboard on success or Escape', async () => {
  const f = fixture(); await start(f);
  const panel = f.el('#web-checkpoints'), canvas = f.el('#game-canvas');
  f.ctx.testAPI.updateToolbar(state(true));
  panel.open = true;
  f.el('#web-save').listeners.click();
  assert.equal(panel.open, true); assert.equal(f.sent.length, 0);
  f.ctx.testAPI.updateToolbar(state(false));
  f.el('#web-save').listeners.click();
  assert.deepEqual(plain(f.sent.at(-1)), {op: 'save_state', slot: 1});
  assert.equal(panel.open, false); assert.ok(canvas.focused);
  for (const item of [panel, f.el('#web-extended')]) {
    item.open = true; canvas.focused = false;
    let stopped = false;
    item.listeners.keydown({key: 'Escape', preventDefault() {}, stopPropagation() { stopped = true; }});
    assert.ok(stopped && canvas.focused); assert.equal(item.open, false);
  }
  assert.equal(f.sent.length, 1);
});
test('narrow checkpoint times follow the selected row and clear on an empty or incompatible selection', async () => {
  const f = fixture(); await start(f);
  const current = state(false);
  f.ctx.testAPI.updateToolbar(current);
  const stamp = new Date(current.slots[0].saved_at).toLocaleString();
  assert.equal(f.el('#web-save-time').textContent, stamp);
  assert.equal(f.el('#web-load-time').textContent, stamp);
  for (const slot of ['2', '3']) {
    f.el('#web-save-slot').value = slot;
    f.el('#web-save-slot').listeners.change();
    assert.equal(f.el('#web-save-time').textContent, '');
    assert.equal(f.el('#web-load-time').textContent, stamp);
  }
  current.slots[0].saved_at = 'bad date';
  f.ctx.testAPI.updateToolbar(current);
  assert.equal(f.el('#web-load-time').textContent, '');
});
test('pre-engine failure is retryable; partial engine failure requires clean reload', async () => {
  const early = fixture({missingManifest: true}); await start(early);
  assert.equal(early.engines.length, 0); assert.equal(early.el('#start-game').disabled, false); assert.match(early.el('#status').textContent, /connection/); assert.equal(early.el('#start-game').focused, true);
  const late = fixture({engineFailure: true}); await start(late);
  assert.equal(late.hosts[0].closed, true); assert.equal(late.engines[0].quits, 1);
  assert.equal(late.el('#reload-page').hidden, false); assert.equal(late.el('#start-game').disabled, true);
  late.engines[0].config.onExit(1); late.el('#game-folder').listeners.change();
  assert.equal(late.el('#start-game').disabled, true); assert.equal(late.ctx.AbramsWebHost, undefined);
});

test('blocked persistence cannot strand startup; a throwing engine cannot strand recovery', async () => {
  const denied = fixture();
  Object.defineProperty(denied.ctx.navigator, 'storage', {get() { throw new Error('storage denied'); }});
  await start(denied);
  assert.equal(denied.engines[0].starts, 1);
  const broken = fixture({engineFailure: true});
  const errors = [];
  broken.ctx.console = {error: (...args) => errors.push(args)};
  broken.ctx.Engine.prototype.requestQuit = () => { throw new Error('runtime unavailable'); };
  await start(broken);
  assert.match(errors[0][1].message, /runtime unavailable/);
  assert.equal(broken.hosts[0].closed, true);
  assert.equal(broken.el('#reload-page').hidden, false);
  assert.match(broken.el('#status').textContent, /engine failed/);
});

test('extended quality and all five gains dispatch incumbent controls and report status', async () => {
  const f = fixture(); await start(f);
  const value = {...state(false), quality: {msaa: 4, anisotropy: 16}, quality_levels: {msaa: [0,2,4,8], anisotropy: [0,2,4,8,16]},
    audio: {master: 100, effects: 30, voice: 67, motors: 100, music: 70}, audio_error: 'Mix changed, but could not save it'};
  f.ctx.testAPI.updateToolbar(value);
  assert.equal(f.el('#web-reset-audio').disabled, false, 'the existing five-channel player retains its working reset');
  assert.equal(f.el('#web-msaa').value, '4'); assert.equal(f.el('#web-anisotropy').value, '16');
  assert.equal(f.el('#web-audio-voice').value, '67'); assert.match(f.el('#web-settings-status').textContent, /could not save/);
  f.el('#web-msaa').value = '8'; f.el('#web-msaa').listeners.change();
  assert.equal(f.sent.at(-1).op, 'quality'); assert.equal(f.sent.at(-1).samples, 8);
  f.el('#web-audio-voice').value = '70'; f.el('#web-audio-voice').listeners.change();
  assert.equal(f.sent.at(-1).op, 'audio'); assert.equal(f.sent.at(-1).channel, 'voice');
  f.el('#web-reset-audio').listeners.click(); assert.equal(f.sent.at(-1).op, 'reset_audio');
  f.el('#web-reset-quality').listeners.click(); assert.equal(f.sent.at(-1).op, 'reset_quality');
  assert.equal(f.el('#web-reset-quality').disabled, false);
  assert.equal(f.el('#web-audio-cannon').disabled, true);
  assert.equal(f.el('#web-audio-cannon').parentLabel.hidden, true, 'unsupported new channels stay hidden on the old pack');
  const individual = {cannon: 0, machinegun: 40, impact: 50, smoke: 60, engine: 70, turret: 80, radio: 90, switch: 50};
  f.ctx.testAPI.updateToolbar({...value, audio: {...value.audio, ...individual}});
  assert.equal(f.el('#web-reset-audio').disabled, false);
  for (const [key, percent] of Object.entries(individual)) {
    const select = f.el('#web-audio-' + key);
    assert.equal(select.disabled, false); assert.equal(select.parentLabel.hidden, false); assert.equal(select.value, String(percent));
  }
  f.ctx.testAPI.updateToolbar({...value, slots: [{slot: 1, exists: true, valid: true, program: 'SIM', saved_at: '2026-10-14T12:00:00Z', previous_saved_at: '2026-10-13T12:00:00Z'}]});
  assert.equal(f.el('#web-load-previous').hidden, false);
  assert.equal(f.el('#web-load-previous').disabled, false);
  f.el('#web-load-previous').listeners.click();
  assert.deepEqual(plain(f.sent.at(-1)), {op: 'load_previous', slot: 1});
  assert.match(f.el('#web-control-status').textContent, /Restoring overwritten slot 1/);
  f.ctx.testAPI.updateToolbar({...value, speed: 8}); assert.match(f.el('#web-audio-note').textContent, /muted during/);
  f.ctx.testAPI.updateToolbar(state(false)); assert.equal(f.el('#web-msaa').disabled, true); assert.equal(f.el('#web-reset-audio').disabled, true); assert.equal(f.el('#web-reset-quality').disabled, true);
});
test('runtime failure exposes reload and retains real error through engine exit', async () => {
  const f = fixture(); await start(f);
  f.hosts[0].status({type: 'error', message: 'source observer failed.'});
  // The error reaches Godot before the bridge closes; the page shows it at once.
  assert.equal(f.hosts[0].closed, undefined);
  assert.match(f.el('#status').textContent, /source observer failed\. Reload/);
  assert.doesNotMatch(f.el('#status').textContent, /\.\./);
  await new Promise(resolve => setTimeout(resolve, 300));
  assert.equal(f.hosts[0].closed, true); assert.equal(f.engines[0].quits, 1);
  assert.equal(f.el('#web-controls').hidden, true); assert.equal(f.el('#game-canvas').hidden, true); assert.equal(f.el('#reload-page').hidden, false);
  assert.equal(f.el('.player').hidden, true); assert.equal(f.el('#reload-page').focused, true);
  f.engines[0].config.onExit(1); assert.match(f.el('#status').textContent, /source observer failed/);
  f.el('#game-folder').listeners.change(); assert.equal(f.el('#start-game').disabled, true);
});


test('PC folder comes first and setup guidance tracks the current selection', async () => {
  const html = await readFile(new URL('./remaster.html', import.meta.url), 'utf8');
  assert.match(html, /id="game-folder"[^>]* required[^>]*>[\s\S]*id="genesis-rom"/);
  const f = fixture();
  const folder = f.el('#game-folder');
  assert.equal(f.el('#clear-genesis').hidden, true);
  folder.files = [{name: 'ABRAMS.COM'}, {name: 'SIM.EXE'}];
  folder.listeners.change();
  assert.equal(f.el('#start-game').disabled, false);
  assert.equal(f.el('#pc-selection').textContent, '2 files selected. Exact original files are verified when you start.');
  assert.match(f.el('#status').textContent, /verify your files locally/);
  f.el('#genesis-rom').files = [{name: 'example.md'}];
  f.el('#genesis-rom').listeners.change();
  assert.equal(f.el('#clear-genesis').hidden, false);
  folder.files = [];
  folder.listeners.change();
  assert.equal(f.el('#start-game').disabled, true);
  assert.match(f.el('#status').textContent, /Choose your original PC/);
});

test('unsupported optional ROM clears without losing PC files and retries PC-only', async () => {
  const f = fixture();
  assert.equal(f.el('#clear-genesis').disabled, true);
  f.el('#game-folder').files = [{name: 'ABRAMS.COM'}];
  f.el('#genesis-rom').files = [{name: 'wrong.bin', size: 2}];
  f.el('#genesis-rom').listeners.change();
  assert.equal(f.el('#clear-genesis').disabled, false);
  await f.el('#start-game').listeners.click();
  assert.equal(f.engines.length, 0); assert.match(f.el('#status').textContent, /Unsupported Genesis ROM size/);
  f.el('#clear-genesis').listeners.click();
  assert.equal(f.el('#genesis-rom').files.length, 0); assert.equal(f.el('#game-folder').files.length, 1);
  assert.equal(f.el('#genesis-rom').focused, true); assert.equal(f.el('#clear-genesis').disabled, true);
  assert.match(f.el('#status').textContent, /cleared.*PC folder is retained/);
  assert.equal(f.el('#start-game').disabled, false); await f.el('#start-game').listeners.click();
  assert.equal(f.engines.length, 1); assert.equal(f.el('#clear-genesis').disabled, true);
});

test('visitor-derived recognition data is copied into Godot; Genesis parts only with a ROM', async () => {
  const pc = fixture(); await start(pc);
  assert.deepEqual([...pc.installs[0].sets], ['common']);
  assert.ok(pc.copies.includes('/local-art/pc-portraits-v1/faces.json'));
  // Modern/Tactical's SHAPE.TBL registry is in Godot's FS before the engine starts.
  assert.ok(pc.copies.indexOf('/local-art/pc-modern/source-shapes.json') >= 0);
  assert.ok(pc.copies.indexOf('/local-art/pc-modern/source-shapes.json') < pc.copies.indexOf('<engine.start>'));
  assert.ok(!pc.copies.some(path => path.includes('effects.json')));
  const both = fixture(); both.el('#genesis-rom').files = [{name: 'rom.md', size: 1, arrayBuffer: async () => new ArrayBuffer(1)}];
  await start(both);
  assert.deepEqual([...both.installs[0].sets], ['common', 'genesis']);
  assert.ok(both.copies.includes('/local-art/genesis/source/effects-v1/effects.json'));
});

// The service-worker isolation path GitHub Pages visitors take.
test('first visit waits for the new worker to claim, then navigates once', async () => {
  const f = fixture({isolated: false, workers: fakeWorkers()}); await settle();
  assert.equal(f.workers.registrations, 1);
  assert.match(f.replaced[0], /abrams-isolation=1/);
  assert.equal(f.storage['abrams-web-isolation-attempt'], '1');
});
test('an existing controller replaces the location immediately', async () => {
  const f = fixture({isolated: false, workers: fakeWorkers({active: true, controlled: true})}); await settle();
  assert.match(f.replaced[0], /abrams-isolation=1/);
});
test('hard reload with an active but uncontrolling worker does not stall', async () => {
  const f = fixture({isolated: false, workers: fakeWorkers({active: true})}); await settle();
  assert.match(f.replaced[0], /abrams-isolation=1/);
  assert.doesNotMatch(f.el('#status').textContent, /did not become ready/);
});
test('registration failure reports, offers reload and leaves retries possible', async () => {
  const storage = {};
  const f = fixture({isolated: false, workers: fakeWorkers({rejects: true}), storage}); await settle();
  assert.match(f.el('#status').textContent, /could not prepare.*SecurityError/);
  assert.equal(f.el('#reload-page').hidden, false);
  assert.equal(storage['abrams-web-isolation-attempt'], undefined);
  const retry = fixture({isolated: false, workers: fakeWorkers(), storage}); await settle();
  assert.equal(retry.workers.registrations, 1, 'a manual reload registers again');
});
test('the loop guard never re-registers, and its reload starts a clean attempt', async () => {
  for (const options of [{href: 'http://localhost/remaster.html?abrams-isolation=1'}, {storage: {'abrams-web-isolation-attempt': '1'}}]) {
    const f = fixture({isolated: false, workers: fakeWorkers(), ...options}); await settle();
    assert.equal(f.workers.registrations, 0);
    assert.match(f.el('#status').textContent, /cannot provide the isolation/);
    assert.equal(f.el('#reload-page').hidden, false);
    f.el('#reload-page').listeners.click();
    assert.doesNotMatch(f.replaced.at(-1), /abrams-isolation/);
    assert.equal(f.storage['abrams-web-isolation-attempt'], undefined);
  }
});
test('insecure contexts and missing workers report without registering', async () => {
  for (const options of [{secure: false, workers: fakeWorkers()}, {}]) {
    const f = fixture({isolated: false, ...options}); await settle();
    assert.equal(f.workers?.registrations ?? 0, 0);
    assert.match(f.el('#status').textContent, /cannot provide the isolation/);
    assert.equal(f.el('#reload-page').hidden, true);
  }
});
test('a worker that never claims hits the bounded deadline', async () => {
  const pending = [];
  const timers = {setTimeout: (fn, ms) => { pending.push({fn, ms}); return pending.length; }, clearTimeout() {}};
  const f = fixture({isolated: false, workers: fakeWorkers({claims: false}), timers});
  await settle();
  const deadline = pending.find(timer => timer.ms === 15000);
  assert.ok(deadline); deadline.fn(); await settle();
  assert.match(f.el('#status').textContent, /did not become ready/);
  assert.equal(f.replaced.length, 0); assert.equal(f.el('#reload-page').hidden, false);
});

test('Play defaults to bug fixes and honours Original DOS before boot', async () => {
  for (const choice of ['', 'original', 'fixed']) {
    const f = fixture();
    f.el('#simulation').value = choice;
    await start(f);
    assert.equal(f.hosts[0].gameFixes, choice !== 'original');
    assert.equal(f.el('#simulation').disabled, true);
  }
});

test('build templates match the deployed audio-capability controls', async () => {
  assert.equal(templateSource, deployedSource);
  assert.equal(await readFile(new URL('./remaster.html', import.meta.url), 'utf8'), await readFile(new URL('../website/dist/play/remaster.html', import.meta.url), 'utf8'));
});

test('a refused toolbar choice returns to the game value without repeating the last message', async () => {
  const f = fixture(); await start(f);
  f.ctx.testAPI.updateToolbar({...state(false), graphics: 'tactical', message: 'Saved slot 1'});
  f.el('#web-control-status').textContent = '';
  f.el('#web-load-slot').listeners.change();
  assert.equal(f.el('#web-control-status').textContent, '', 'changing the load slot does not repeat "Saved slot 1"');
  f.hosts[0].queueControl = () => false;
  f.el('#web-graphics').value = 'ega';
  f.el('#web-graphics').listeners.change();
  assert.equal(f.el('#web-graphics').value, 'tactical');
});

test('KeyB chord moves keyboard focus from canvas to browser toolbar without queuing game control', async () => {
  const f = fixture(); await start(f);
  assert.match(f.el('#status').textContent, /Ctrl\+Alt\+B.*Cmd\+B/);
  f.el('#web-focus').listeners.click();
  assert.match(f.el('#web-control-status').textContent, /Ctrl\+Alt\+B.*Cmd\+B/);
  let prevented = 0;
  let stopped = 0;
  const makeEvent = (target, extra = {}) => ({
    target, code: 'KeyB', ctrlKey: true, altKey: true,
    preventDefault() { prevented++; },
    stopImmediatePropagation() { stopped++; },
    ...extra,
  });
  const form = Object.assign(new Element(), {form: true});
  f.events.keydown(makeEvent(form));
  assert.equal(prevented, 0);
  assert.equal(stopped, 0);
  assert.equal(f.el('#web-graphics').focused, undefined);

  // Shift, AltGr, and non-Mac composed keys are ignored for KeyB.
  f.events.keydown(makeEvent(f.el('#game-canvas'), {shiftKey: true}));
  f.events.keydown(makeEvent(f.el('#game-canvas'), {getModifierState: key => key === 'AltGraph'}));
  f.events.keydown(makeEvent(f.el('#game-canvas'), {key: '∫'}));
  assert.equal(prevented, 0);
  assert.equal(stopped, 0);
  assert.equal(f.el('#web-graphics').focused, undefined);

  // Ctrl+Alt+B on the canvas focuses #web-graphics and leaves queueControl untouched.
  f.events.keydown(makeEvent(f.el('#game-canvas'), {key: 'b'}));
  assert.equal(prevented, 1);
  assert.equal(stopped, 1);
  assert.equal(f.el('#web-graphics').focused, true);
  assert.match(f.el('#web-control-status').textContent, /Browser controls active/);
  assert.equal(f.sent.length, 0);

  // Repeat swallows the key without re-focusing or queuing anything.
  f.el('#web-graphics').focused = false;
  f.events.keydown(makeEvent(f.el('#game-canvas'), {repeat: true}));
  assert.equal(prevented, 2);
  assert.equal(stopped, 2);
  assert.equal(f.el('#web-graphics').focused, false);
  assert.equal(f.sent.length, 0);

  // Cmd+B alone also focuses #web-graphics without queuing anything.
  f.events.keydown(makeEvent(f.el('#game-canvas'), {ctrlKey: false, altKey: false, metaKey: true}));
  assert.equal(prevented, 3);
  assert.equal(stopped, 3);
  assert.equal(f.el('#web-graphics').focused, true);
  assert.equal(f.sent.length, 0);
});

test('startup storage_warning is announced in status and synced to storage status after toolbar becomes visible', async () => {
  const warning = 'IndexedDB blocked in private browsing.';
  const f = fixture({readyMessage: {type: 'ready', sequence: 1, storage_warning: warning}});
  const writes = [];
  const storageEl = f.el('#web-storage-status');
  let storedText = '';
  Object.defineProperty(storageEl, 'textContent', {
    get() { return storedText; },
    set(value) { storedText = value; writes.push({value, toolbarHidden: f.el('#web-controls').hidden}); },
  });
  await start(f);
  const expected = `Checkpoint saving is unavailable in this session. ${warning}`;
  assert.equal(f.el('#web-controls').hidden, false);
  assert.ok(f.el('#status').textContent.includes(expected), 'startup status announces the storage warning');
  assert.equal(storageEl.textContent, expected);
  assert.ok(writes.some(entry => entry.toolbarHidden === true && entry.value === expected), 'ready wrote warning during startup');
  assert.ok(writes.some(entry => entry.toolbarHidden === false && entry.value === expected), 'warning re-synced after toolbar became visible');
});


test('older recovery needs selection and checkpoint feedback survives unrelated notices', async () => {
  const f = fixture(); await start(f);
  const current = state(false);
  current.slots.unshift({slot: 0, valid: true, exists: true, earlier_recovery: true, undo_unavailable: true,
    stage: 'Briefing', saved_at: '2026-10-14T12:00:00Z'});
  f.ctx.testAPI.updateToolbar(current);
  assert.match(f.el('#web-recovery-status').textContent, /Cannot undo.*Earlier recovery.*Briefing/);
  assert.match(f.el('#web-load-slot').options.at(-1).textContent, /Earlier recovery.*Briefing/);
  f.events.keydown({target: f.el('#game-canvas'), code: 'KeyL', shiftKey: true, ctrlKey: true, altKey: true,
    preventDefault() {}, stopImmediatePropagation() {}});
  assert.equal(f.sent.length, 0);
  assert.equal(f.el('#web-checkpoints').open, true);
  assert.equal(f.el('#web-load-slot').value, '0');
  f.ctx.testAPI.updateToolbar({...current, busy: true, message: 'Loading state...'});
  assert.match(f.el('#web-checkpoint-status').textContent, /Loading/);
  f.hosts[0].status({type: 'state_result', success: false, message: 'Capture failed'});
  f.ctx.testAPI.updateToolbar({...current, message: 'Audio changed'});
  assert.match(f.el('#web-checkpoint-status').textContent, /Progress unchanged.*retry.*Capture failed/);
  assert.equal(f.el('#web-load-slot').value, '0');
});

test('mission guide chord respects text entry, repeats and AltGr, and speed names the mute', async () => {
  const f = fixture();
  await start(f);
  f.ctx.testAPI.updateToolbar({...state(false), speed: 8});
  assert.equal(f.el('#web-speed').textContent, '8× muted');
  const chord = {target: f.el('#game-canvas'), code: 'KeyJ', key: 'j', ctrlKey: true, altKey: true,
    preventDefault() {}, stopImmediatePropagation() {}};
  f.events.keydown({...chord, target: {closest: () => true}});
  f.events.keydown({...chord, repeat: true});
  f.events.keydown({...chord, getModifierState: name => name === 'AltGraph'});
  assert.equal(f.sent.length, 0);
  f.events.keydown(chord);
  assert.deepEqual(plain(f.sent), [{op: 'mission_guide'}]);
  f.ctx.testAPI.updateToolbar(state(false));
  assert.equal(f.el('#web-speed').textContent, '8× speed');
});

test('choosing a PC ZIP or folder replaces the previous source', () => {
  const f = fixture();
  const folder = f.el('#game-folder'), archive = f.el('#game-zip');
  folder.files = [{name: 'ABRAMS.COM'}];
  folder.listeners.change();
  archive.files = [{name: 'Game.ZIP'}];
  archive.listeners.change();
  assert.equal(folder.files.length, 0);
  assert.equal(folder.required, false);
  assert.equal(f.el('#pc-selection').textContent, 'Game.ZIP');
  assert.equal(f.el('#start-game').disabled, false);
  folder.files = [{name: 'SIM.EXE'}];
  folder.listeners.change();
  assert.equal(archive.files.length, 0);
  assert.equal(folder.required, true);
});
