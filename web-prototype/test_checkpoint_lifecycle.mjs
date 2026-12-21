import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {test} from 'node:test';
import {validCheckpoint} from './checkpoint_core.mjs';
import {createBridgeHost} from './bridge_host.mjs';

test('a bridge run cannot report success without exercising a restore', () => {
  for (const loads of ['0', '-1', '1.5', 'NaN', 'Infinity', '9007199254740992']) {
    const result = spawnSync(process.execPath, ['test_bridge.mjs'], {
      cwd: new URL('.', import.meta.url), encoding: 'utf8',
      env: {...process.env, ABRAMS_WEB_LOADS: loads}, timeout: 10000,
    });
    assert.equal(result.status, 1, loads);
    assert.match(result.stderr, /ABRAMS_WEB_LOADS must be a positive decimal integer/);
    assert.doesNotMatch(result.stdout, /step-save-load-step|SKIP:/);
  }
});

class FakeWorker {
  static last;
  constructor() { FakeWorker.last = this; this.sent = []; this.stops = 0; }
  postMessage(value) { this.sent.push(value); }
  terminate() { this.stops++; }
  emit(data) { this.onmessage?.({data}); }
}
globalThis.Worker = FakeWorker;
const host = () => createBridgeHost(new Uint8Array(1), new Uint8Array(1), 'a'.repeat(64));
function framePacket(id = -1) {
  const packet = id === -1 ? {type: 'ready', id, protocol: 4} : {type: 'sample', id};
  return {type: 'packet', packet, json: JSON.stringify(packet), rgb: new Uint8Array(192000)};
}

test('close settles startup promises, clears data, and ignores captured late handlers', async () => {
  const bridge = host();
  const worker = FakeWorker.last;
  const late = worker.onmessage;
  bridge.close(); bridge.close();
  await assert.rejects(bridge.first, /closed/);
  await assert.rejects(bridge.viewerReady, /closed/);
  late({data: {type: 'packet', packet: {type: 'ready'}, rgb: new Uint8Array(192000)}});
  assert.equal(worker.stops, 1);
  assert.equal(bridge.attach(), false);
  assert.equal(bridge.presentationReady(), false);
  assert.equal(bridge.take(), '');
  assert.equal(bridge.takeFrame(), null);
});

test('malformed sends/controls refuse safely, only one request is outstanding, queues bounded', async () => {
  const bridge = host();
  FakeWorker.last.emit(framePacket());
  await bridge.first;
  bridge.take();
  for (const json of ['{', 'null', '[]', '"step"']) {
    assert.equal(bridge.send(json), false);
    assert.equal(bridge.updateControls(json), false);
  }
  // Slot 0 is the undo row: load_state may read it, nothing else may name it.
  for (const op of ['save_state', 'load_previous'])
    assert.equal(bridge.send(JSON.stringify({op, id: 1, slot: 0})), false, op);
  assert.equal(bridge.send(JSON.stringify({op: 'unknown_state', id: 1, slot: 1})), false);
  const request = JSON.stringify({op: 'step', id: 1, frames: 1, keys: []});
  assert.equal(bridge.send(request), true);
  assert.equal(bridge.send(request), false);
  FakeWorker.last.emit(framePacket(1));
  assert.equal(bridge.send(request), true);
  const cyclic = {}; cyclic.self = cyclic;
  assert.equal(bridge.queueControl(cyclic), false);
  for (let i = 0; i < 8; i++) assert.equal(bridge.queueControl({op: 'pause'}), true);
  assert.equal(bridge.queueControl({op: 'pause'}), false);
  for (let i = 0; i < 7; i++) {
    FakeWorker.last.emit(framePacket(1));
    assert.equal(bridge.send(request), i < 6);
  }
  FakeWorker.last.emit(framePacket(1));
  assert.equal(bridge.attach(), false);
  assert.match(bridge.take(), /queue is full/);
  await assert.rejects(bridge.viewerReady, /queue is full/);
  bridge.close();
});

test('pre-serialised sample JSON passes through take() unchanged; malformed JSON fails closed', async () => {
  const statuses = [];
  const bridge = createBridgeHost(new Uint8Array(1), new Uint8Array(1), 'a'.repeat(64), value => statuses.push(value));
  const json = '{"type":"ready","id":-1,"protocol":4,"sequence":0,"program":{"name":"START"},"state":null}';
  FakeWorker.last.emit({type: 'packet', packet: {type: 'ready', id: -1, sequence: 0, program: {name: 'START'}},
    json, rgb: new Uint8Array(192000)});
  await bridge.first;
  assert.equal(statuses[0].program.name, 'START');
  assert.equal(bridge.take(), json);
  assert.equal(bridge.takeFrame().byteLength, 192000);
  assert.equal(bridge.send(JSON.stringify({op: 'step', id: 0, frames: 1, keys: []})), true);
  FakeWorker.last.emit({...framePacket(0), json: 42});
  assert.equal(bridge.attach(), false);
  assert.match(bridge.take(), /Invalid original worker packet/);
  bridge.close();
});

test('malformed boot, mismatched replies and unpaired frames fail before delivery', async () => {
  for (const json of ['{broken}', '{"type":"ready","id":1,"protocol":4}', '{"type":"ready","id":-1,"protocol":2}']) {
    const bridge = host();
    FakeWorker.last.emit({...framePacket(), json});
    await assert.rejects(bridge.first, /Invalid original worker ready/);
    assert.equal(FakeWorker.last.stops, 1);
  }
  for (const reply of [framePacket(), framePacket(2), {...framePacket(1), rgb: null},
    {...framePacket(1), json: '{"x":"' + 'x'.repeat(8 * 1024 * 1024) + '"}'},
    {type: 'packet', packet: {type: 'state_result', id: 1, success: true}}]) {
    const bridge = host();
    FakeWorker.last.emit(framePacket());
    await bridge.first;
    bridge.take();
    assert.equal(bridge.send(JSON.stringify({op: 'step', id: 1, frames: 1, keys: []})), true);
    FakeWorker.last.emit(reply);
    assert.equal(JSON.parse(bridge.take()).type, 'error');
    assert.equal(bridge.takeFrame(), null);
    assert.equal(FakeWorker.last.stops, 1);
  }
});

test('loads require their own restored sample and frame, saves have neither', async () => {
  for (const op of ['save_state', 'load_state', 'load_previous']) {
    const bridge = host();
    FakeWorker.last.emit(framePacket());
    bridge.take();
    const packet = {type: 'state_result', id: 1, success: true};
    const reply = {type: 'packet', packet};
    if (op !== 'save_state') {
      packet.restored = {type: 'sample', id: 1};
      reply.rgb = new Uint8Array(192000);
    }
    const request = JSON.stringify({op, id: 1, slot: 1});
    assert.equal(bridge.send(request), true);
    FakeWorker.last.emit(reply);
    assert.deepEqual(JSON.parse(bridge.take()), packet);
    assert.equal(bridge.takeFrame(), reply.rgb ?? null);
    assert.equal(bridge.send(request), true);
    packet.restored = {type: 'sample', id: 2};
    FakeWorker.last.emit(reply);
    assert.equal(JSON.parse(bridge.take()).type, 'error');
  }
});

test('a failure Godot detects reaches the page recovery once', async () => {
  const statuses = [];
  const bridge = createBridgeHost(new Uint8Array(1), new Uint8Array(1), 'a'.repeat(64), value => statuses.push(value));
  FakeWorker.last.emit(framePacket());
  await bridge.first;
  assert.equal(bridge.reportFailure('PC bridge response timed out'), true);
  bridge.reportFailure('a second report');
  bridge.close();
  const errors = statuses.filter(value => value.type === 'error');
  assert.deepEqual(errors.map(value => value.message), ['PC bridge response timed out']);
  assert.equal(FakeWorker.last.stops, 1);
  assert.equal(bridge.queueControl({op: 'graphics'}), false);
});

test('a worker script that never loads, or an unreadable reply, fails with a real reason', async () => {
  let bridge = host();
  FakeWorker.last.onerror({});
  await assert.rejects(bridge.first, /script could not load/);
  bridge.close();
  bridge = host();
  FakeWorker.last.onmessageerror({});
  await assert.rejects(bridge.first, /unreadable message/);
  assert.equal(FakeWorker.last.stops, 1);
  bridge.close();
});

test('worker startup/send failures reject viewer readiness too', async () => {
  const bridge = host();
  FakeWorker.last.onerror({message: 'crashed'});
  await assert.rejects(bridge.first, /crashed/);
  await assert.rejects(bridge.viewerReady, /crashed/);
  assert.equal(bridge.send('{}'), false);
  bridge.close();
  assert.equal(FakeWorker.last.stops, 1);
});

const workerSource = (await readFile(new URL('./bridge_worker.mjs', import.meta.url), 'utf8'))
  .replace(/^import .*;\n/gm, '').replaceAll('import.meta.url', '"file:///worker.mjs"');

const RAM = 640 * 1024;
const VIDEO = RAM + 4096;
const checkpoint = frames => ({version: 1, frames, state: new Uint8Array([1]),
  overlay: new Uint8Array(), ramSha256: '0'.repeat(64)});
// A core worker double speaking the core_worker.mjs protocol. Its heap marks
// current RAM with 2; the separately returned VGA-paired RAM is marked 1.
function fakeCores(failures = {}) {
  const cores = [];
  class FakeCoreWorker {
    constructor(url, options) {
      cores.push(this);
      Object.assign(this, {url: String(url), options, ops: [], terminated: 0});
      this.heap = new Uint8Array(VIDEO + 320 * 200 * 4);
      this.heap.fill(2, 0, RAM);
      this.heap.fill(9, VIDEO);
    }
    postMessage(message) {
      this.ops.push(message);
      queueMicrotask(() => {
        if (this.terminated) return;
        const failure = failures[message.op];
        if (failure) { this.onmessage({data: {id: message.id, ok: false, message: failure}}); return; }
        const ram = {heap: this.heap, ram: 0};
        const result = {
          start: {}, run: {}, keys: {}, attach: {}, ram,
          capture: checkpoint(message.frames),
          restore: {frames: 20, ...ram},
          advance: {heap: this.heap, pairedRam: new Uint8Array(RAM).fill(1), current: 0,
            trace: [0, 0], claims: [0, 0], video: [VIDEO, 320, 200, 1280]},
        }[message.op];
        this.onmessage({data: {id: message.id, ok: true, result}});
      });
    }
    terminate() { this.terminated++; }
  }
  return {cores, FakeCoreWorker};
}
function fakeObservers(failure = false) {
  const observers = [];
  const runtime = {createObserver(frameBase) {
    if (failure) throw new Error('observer failed');
    const observer = {frameBase, destroyed: 0, before: [], after: [], programName: 'SIM',
      destroy() { this.destroyed++; },
      beforeFrame(ram) { this.before.push(ram[0]); return {mode: 'unchanged'}; },
      afterFrame(trace, claims, paired, current, video, width, height, pitch, final) {
        this.after.push({paired: paired[0], current: current[0], video: video[0], final});
        return final ? JSON.stringify({program: {name: 'SIM'}, state: {frame: this.after.length},
          presentation: {}, audio: {schema: 3, events: []}, events: 0}) : undefined;
      }};
    observers.push(observer);
    return observer;
  }};
  return {observers, runtime};
}

function workerContext(overrides = {}) {
  const context = vm.createContext({validCheckpoint, Uint8Array, Set, Map, URL, structuredClone, console,
    setTimeout, clearTimeout, queueMicrotask, self: {}, postMessage() {}, ...overrides});
  vm.runInContext(workerSource + `
self.inspect = () => ({core, observer, frames, sequence, held, lastSample, lastRgb, undo,
  framesSinceRestore});
self.seed = (runtime, saved) => {
core = new CoreWorker(new Worker('seed')); observerRuntime = runtime;
observer = runtime.createObserver(50); frames = 50; sequence = 8; held = new Set(['a']);
nextRam = new Uint8Array(640 * 1024).fill(2);
lastSample = JSON.stringify({program: {name: 'current'}, audio: {events: []}});
lastProgram = 'current'; lastRgb = new Uint8Array(192000).fill(7);
zip = new Uint8Array(1); catalog = new Uint8Array(1);
buildId = 'a'.repeat(64); slots.set(1, saved);
}; self.state = state; self.boot = boot; self.openDatabase = openDatabase; self.storedSlot = storedSlot;
self.storedSlots = storedSlots; self.previousSlots = previousSlots;`, context);
  return context;
}
function fakeStorage(failWrite = false, failKey) {
  const writes = [];
  const rows = new Map();
  // Like IndexedDB, a transaction commits all of its puts or none of them,
  // after its reads have answered (puts may follow from a read's onsuccess).
  const db = {closeCount: 0, close() { this.closeCount++; }, transaction() {
    const pending = [];
    let reads = 0;
    let scheduled = false;
    const tx = {};
    const commit = () => {
      if (scheduled || reads) return;
      scheduled = true;
      queueMicrotask(() => {
        if (pending.length && (failWrite || pending.some(write => write.slot === failKey))) {
          tx.error = new Error('quota'); tx.onabort(); return;
        }
        for (const write of pending) rows.set(write.slot, write.value);
        writes.push(...pending); tx.oncomplete?.();
      });
    };
    tx.objectStore = () => ({
      get(key) {
        const request = {};
        reads++;
        queueMicrotask(() => { request.result = rows.get(key); request.onsuccess?.(); reads--; commit(); });
        return request;
      },
      put(value, slot) { pending.push({value, slot}); commit(); return {}; },
    });
    return tx;
  }};
  const indexedDB = {open() { const request = {result: db}; queueMicrotask(() => request.onsuccess()); return request; }};
  return {indexedDB, db, writes, rows};
}
function restoreContext({observerFail = false, presentationFail = false, writeFail = false,
  failKey, coreFailures = {}} = {}) {
  const storage = fakeStorage(writeFail, failKey);
  const {cores, FakeCoreWorker} = fakeCores();
  const {observers, runtime} = fakeObservers();
  const replies = [];
  const ctx = workerContext({indexedDB: storage.indexedDB, Worker: FakeCoreWorker,
    postMessage: message => replies.push(message)});
  const saved = {checkpoint: checkpoint(20), sample: {program: {name: 'saved'}},
    rgb: new Uint8Array(192000).fill(5), sequence: 4};
  if (presentationFail) saved.sample.bad = () => {};
  ctx.self.seed(runtime, saved);
  const seeded = cores[0];
  // Failures apply only to cores and observers prepared by the load.
  if (observerFail) runtime.createObserver = () => { throw new Error('observer failed'); };
  if (Object.keys(coreFailures).length) {
    const fail = fakeCores(coreFailures);
    ctx.Worker = class extends fail.FakeCoreWorker {
      constructor(...args) { super(...args); cores.push(this); }
    };
  }
  return {ctx, storage, cores, seeded, observers, replies, saved};
}
// Worker-realm objects have their own prototypes; compare their JSON shape.
const plain = value => JSON.parse(JSON.stringify(value));
const step = (ctx, id, frames = 1) => ctx.self.onmessage({data: {op: 'step', id, frames, keys: []}});

test('every pre-commit restore failure keeps the session and terminates the prepared core', async () => {
  for (const failure of [{coreFailures: {start: 'core boot failed'}},
    {coreFailures: {run: 'The restore core could not boot'}},
    {coreFailures: {restore: 'Restored original RAM does not match the checkpoint'}},
    {observerFail: true}, {presentationFail: true}, {writeFail: true}]) {
    const {ctx, storage, cores, seeded, observers} = restoreContext(failure);
    const before = ctx.self.inspect();
    await assert.rejects(ctx.self.state({op: 'load_state', id: 1, slot: 1}),
      failure.writeFail ? /quota/ : undefined);
    const after = ctx.self.inspect();
    for (const key of ['core', 'observer', 'frames', 'sequence', 'held', 'lastSample', 'lastRgb', 'undo'])
      assert.equal(after[key], before[key], key);
    assert.equal(storage.writes.length, 0);
    assert.equal(seeded.terminated, 0, 'active core retained');
    const prepared = cores.filter(core => core !== seeded);
    assert.equal(prepared.length, failure.presentationFail ? 0 : 1, JSON.stringify(failure));
    for (const core of prepared) assert.equal(core.terminated, 1, `prepared core released: ${JSON.stringify(failure)}`);
    assert.equal(observers[0].destroyed, 0, 'active observer retained');
    for (const observer of observers.slice(1)) assert.equal(observer.destroyed, 1, 'prepared observer released');
  }
});

test('a failed transaction start preserves the storage error even if abort fails', async () => {
  const {ctx, storage} = restoreContext();
  let aborted = 0;
  storage.db.transaction = () => ({
    objectStore() { throw Error('open failed'); },
    abort() { aborted++; throw Error('already closed'); },
  });
  await assert.rejects(ctx.self.state({op: 'save_state', id: 1, slot: 1}), /open failed/);
  assert.equal(aborted, 1);
  assert.equal(storage.writes.length, 0);
});

test('cleanup errors cannot mask a failed undo write or undo a committed load', async () => {
  for (const writeFail of [true, false]) {
    const {ctx, observers, cores, storage} = restoreContext({writeFail});
    const active = ctx.self.inspect();
    const retiring = writeFail ? 1 : 0;
    const transaction = storage.db.transaction.bind(storage.db);
    storage.db.transaction = (...args) => {
      if (observers.length === 2) {
        observers[retiring].destroy = function () { this.destroyed++; throw Error('observer cleanup'); };
        cores[retiring].terminate = function () { this.terminated++; throw Error('core cleanup'); };
      }
      return transaction(...args);
    };
    const load = ctx.self.state({op: 'load_state', id: 1, slot: 1});
    if (writeFail) await assert.rejects(load, /quota/);
    else await load;
    assert.equal(ctx.self.inspect().core === active.core, writeFail);
    assert.equal(observers[retiring].destroyed, 1);
    assert.equal(cores[retiring].terminated, 1);
    assert.equal(cores[1 - retiring].terminated, 0);
  }
});

test('successful loads retire the old core and observer, so repeated loads stay bounded', async () => {
  const {ctx, storage, cores, seeded, observers} = restoreContext();
  for (let load = 1; load <= 5; load++) {
    const previousCore = ctx.self.inspect().core;
    await ctx.self.state({op: 'load_state', id: load, slot: 1});
    const current = ctx.self.inspect();
    assert.notEqual(current.core, previousCore);
    assert.equal(cores.filter(core => !core.terminated).length, 1, `load ${load}: one live core`);
    assert.equal(observers.filter(observer => !observer.destroyed).length, 1, `load ${load}: one live observer`);
    assert.equal(current.observer, observers.at(-1));
    assert.equal(current.observer.frameBase, 20);
  }
  assert.equal(seeded.terminated, 1);
  assert.ok(cores.every(core => core.terminated <= 1), 'no core terminated twice');
  assert.equal(cores.at(-1).options.type, 'module');
  assert.match(cores.at(-1).url, /core_worker\.mjs$/);
  // The load restores into a freshly booted core: start, 240 frames, restore.
  assert.deepEqual(cores.at(-1).ops.map(message => message.op), ['start', 'run', 'restore']);
  assert.equal(cores.at(-1).ops[1].frames, 240);
  const current = ctx.self.inspect();
  assert.equal(current.frames, 20);
  assert.equal(current.sequence, 4);
  assert.equal(current.held.size, 0);
  assert.equal(JSON.parse(current.lastSample).audio.enabled, false);
  assert.equal(storage.writes.at(-1).slot, 0);
  assert.equal(current.undo._metaOnly, true);
  assert.equal(current.undo.savedAt, storage.writes.at(-1).value.savedAt);
  assert.equal(current.undo.checkpoint, undefined);
  assert.equal(storage.writes[0].value.sample.program.name, 'current');
});

test('undo names the restored session rather than exposing internal slot zero', async () => {
  const {ctx, replies, storage} = restoreContext();
  await ctx.self.state({op: 'load_state', id: 1, slot: 1});
  await ctx.self.state({op: 'load_state', id: 2, slot: 0});
  const result = replies.at(-1).packet;
  assert.equal(result.success, true);
  assert.equal(result.restored.program.name, 'current');
  assert.equal(storage.rows.get(0).sample.program.name, 'saved');
  assert.equal(result.message, 'Restored previous session');
});

test('after a load the stale first framebuffer is held, as on desktop', async () => {
  const {ctx, observers, replies, saved} = restoreContext();
  await ctx.self.state({op: 'load_state', id: 1, slot: 1});
  replies.length = 0;
  await step(ctx, 2);
  const held = replies.find(message => message.type === 'packet');
  const heldPacket = JSON.parse(held.json);
  assert.equal(heldPacket.held_frame, true);
  assert.equal(heldPacket.timeline_reset, false);
  assert.equal(heldPacket.sequence, 5);
  assert.equal(heldPacket.program.name, 'saved');
  assert.deepEqual(held.rgb, saved.rgb);
  const observer = observers.at(-1);
  assert.deepEqual(observer.after.map(frame => frame.final), [false]);
  replies.length = 0;
  await step(ctx, 3);
  const live = JSON.parse(replies.find(message => message.type === 'packet').json);
  assert.equal(live.held_frame, undefined);
  assert.equal(live.program.name, 'SIM');
  assert.equal(live.sequence, 6);
  assert.deepEqual(observer.after.map(frame => frame.final), [false, true]);
  assert.equal(replies[0].rgb[0], 9, 'live RGB comes from the core framebuffer');
});

test('frames pair VGA RAM with their framebuffer and hand current RAM to audio', async () => {
  const {ctx, observers, replies} = restoreContext();
  await step(ctx, 1, 3);
  const observer = observers[0];
  // Pre-retro_run (paired) RAM is marked 1; RAM read after the frame is 2.
  assert.deepEqual(observer.after.map(({paired, current, final}) => [paired, current, final]),
    [[1, 2, false], [1, 2, false], [1, 2, true]]);
  assert.deepEqual(observer.before, [2, 2, 2]);
  const message = replies.find(item => item.type === 'packet');
  const packet = JSON.parse(message.json);
  assert.deepEqual([packet.type, packet.id, packet.sequence, packet.fps], ['sample', 1, 11, 59.9227]);
  assert.deepEqual(packet.state, {frame: 3});
  assert.deepEqual(plain(message.packet), {type: 'sample', id: 1, sequence: 11, fps: 59.9227, program: {name: 'SIM'}});
});

test('original EXIT to DOS is flagged with the last game frame; an unflagged DOS frame still fails', async () => {
  const {ctx, seeded, observers, replies} = restoreContext();
  const observer = observers[0];
  let flag = true;
  observer.afterFrame = (trace, claims, paired, current, video, width, height, pitch, final) =>
    final ? JSON.stringify({program: null, state: null, presentation: {}, audio: {schema: 3, events: []}, events: 0,
      ...(flag && width === 640 ? {original_exited: true} : {})}) : undefined;
  const ordinary = seeded.postMessage.bind(seeded);
  seeded.postMessage = message => {
    if (message.op !== 'advance') return ordinary(message);
    queueMicrotask(() => seeded.onmessage({data: {id: message.id, ok: true, result: {heap: seeded.heap,
      pairedRam: new Uint8Array(RAM).fill(1), current: 0, trace: [0, 0], claims: [0, 0],
      video: [VIDEO, 640, 350, 2560]}}}));
  };
  await step(ctx, 1);
  const message = replies.find(item => item.type === 'packet');
  assert.equal(JSON.parse(message.json).original_exited, true);
  assert.ok(message.rgb.length === 192000 && message.rgb.every(value => value === 7), 'last game frame is resent');
  assert.ok(ctx.self.inspect().lastRgb.every(value => value === 7), 'DOS never replaces the kept game frame');
  replies.length = 0;
  flag = false;
  await step(ctx, 2);
  assert.ok(replies.some(item => item.type === 'error' && /framebuffer is unavailable/.test(item.message)));
});

test('save_state persists the parsed presented sample; key changes reach the core in order', async () => {
  const {ctx, storage, seeded, replies} = restoreContext();
  await ctx.self.onmessage({data: {op: 'step', id: 1, frames: 1, keys: ['space', 'up']}});
  await ctx.self.onmessage({data: {op: 'step', id: 2, frames: 1, keys: ['up']}});
  assert.deepEqual(seeded.ops.filter(message => message.op === 'keys').map(message => plain(message.changes)),
    [[[97, 0], [32, 1], [273, 1]], [[32, 0]]]);
  replies.length = 0;
  await ctx.self.onmessage({data: {op: 'save_state', id: 3, slot: 2}});
  const result = replies[0].packet;
  assert.equal(result.success, true);
  assert.equal(result.slots[2].valid, true);
  assert.equal(result.slots[2].program, 'SIM');
  assert.equal(storage.writes[0].slot, 2);
  assert.equal(storage.writes[0].value.sample.program.name, 'SIM');
  assert.equal(storage.writes[0].value.checkpoint.frames, 52);
});

test('saving over a slot keeps its row for load_previous, which restores without rewriting the slot', async () => {
  const {ctx, storage, replies, saved} = restoreContext();
  Object.assign(saved, {buildId: 'a'.repeat(64), savedAt: '2026-10-01T00:00:00.000Z'});
  ctx.self.storedSlots.set(1, saved);
  await ctx.self.onmessage({data: {op: 'save_state', id: 1, slot: 1}});
  // The overwritten row is written first, so a failed slot write keeps both equal.
  assert.deepEqual(storage.writes.map(write => write.slot), ['previous-1', 1]);
  assert.equal(storage.writes[0].value, saved);
  const rows = replies.at(-1).packet.slots;
  assert.equal(rows[1].previous_saved_at, saved.savedAt);
  assert.equal(rows.filter(row => 'previous_saved_at' in row).length, 1);
  replies.length = 0;
  await ctx.self.onmessage({data: {op: 'load_previous', id: 2, slot: 1}});
  const result = replies.at(-1).packet;
  assert.equal(result.success, true);
  assert.equal(result.restored.program.name, 'saved');
  assert.match(result.message, /Loaded previous slot 1/);
  // Only the undo row is written; slot 1 still holds the newer save.
  assert.deepEqual(storage.writes.slice(2).map(write => write.slot), [0]);
  assert.equal(ctx.self.inspect().undo._metaOnly, true);
  assert.equal(ctx.self.inspect().undo.savedAt, storage.writes[2].value.savedAt);
  assert.equal(ctx.self.storedSlots.get(1)._metaOnly, true);
  assert.equal(ctx.self.storedSlots.get(1).savedAt, storage.writes[1].value.savedAt);
  replies.length = 0;
  await ctx.self.onmessage({data: {op: 'load_previous', id: 3, slot: 0}});
  assert.equal(replies.at(-1).packet.success, false);
  assert.match(replies.at(-1).packet.message, /Invalid local state request/);
});

test('a previous row from another build is kept on disk but never offered', async () => {
  const {ctx, storage, replies, saved} = restoreContext();
  Object.assign(saved, {buildId: 'b'.repeat(64), savedAt: '2026-10-01T00:00:00.000Z'});
  ctx.self.storedSlots.set(2, saved);
  await ctx.self.onmessage({data: {op: 'save_state', id: 1, slot: 2}});
  assert.deepEqual(storage.writes.map(write => write.slot), ['previous-2', 2]);
  assert.equal(replies.at(-1).packet.slots.some(row => 'previous_saved_at' in row), false);
  await ctx.self.onmessage({data: {op: 'load_previous', id: 2, slot: 2}});
  assert.equal(replies.at(-1).packet.success, false);
  assert.match(replies.at(-1).packet.message, /saved by a different version/);
  assert.equal(storage.writes.length, 2);
});

const malformedPresentations = [
  {presentation: []}, {presentation: new Date(0)}, {state: new Map()}, {audio: new Uint8Array(1)},
  {slots: []}, {storage_warning: 'stale'}, {restored: {}}, {rgb_bytes: []}, {rgb_raw: true},
  {rgb_same: true}, {original_exited: 'false'}, {static_wire_geometry: {}},
  {protocol: 4}, {backend: 'trace'}, {startup: 'cold'},
].map(fields => ({program: null, ...fields}));

test('an invalid same-build row never displaces a loadable previous save', async () => {
  const cyclic = {program: null};
  cyclic.self = cyclic;
  for (const bad of [{sample: []}, {rgb: new Uint8Array(1)}, {sequence: -1},
    {checkpoint: {version: 1}}, {sample: cyclic}, {sample: {program: null, value: 1n}},
    ...malformedPresentations.map(sample => ({sample}))]) {
    const {ctx, storage, replies, saved} = restoreContext();
    Object.assign(saved, {buildId: 'a'.repeat(64), savedAt: '2026-10-01T00:00:00.000Z'});
    storage.rows.set(1, {...saved, ...bad});
    storage.rows.set('previous-1', saved);
    await ctx.self.onmessage({data: {op: 'save_state', id: 1, slot: 1}});
    assert.equal(replies.at(-1).packet.success, true);
    assert.deepEqual(storage.writes.map(write => write.slot), [1]);
    assert.equal(storage.rows.get('previous-1'), saved);
    await ctx.self.onmessage({data: {op: 'load_previous', id: 2, slot: 1}});
    assert.equal(replies.at(-1).packet.restored.program.name, 'saved');
  }
});

test('a failed save keeps both the slot and its previous row', async () => {
  const {ctx, storage, replies, saved} = restoreContext({failKey: 1});
  Object.assign(saved, {buildId: 'a'.repeat(64), savedAt: '2026-10-01T00:00:00.000Z'});
  const older = {...saved, savedAt: '2026-09-01T00:00:00.000Z'};
  ctx.self.storedSlots.set(1, saved);
  ctx.self.previousSlots.set(1, older);
  await ctx.self.onmessage({data: {op: 'save_state', id: 1, slot: 1}});
  assert.equal(replies.at(-1).packet.success, false);
  assert.equal(storage.writes.length, 0);
  assert.equal(ctx.self.storedSlots.get(1), saved);
  assert.equal(ctx.self.previousSlots.get(1), older);
});

test('a row from another build never replaces a loadable previous row', async () => {
  const {ctx, storage, replies, saved} = restoreContext();
  Object.assign(saved, {buildId: 'b'.repeat(64), savedAt: '2026-10-01T00:00:00.000Z'});
  const loadable = {...saved, buildId: 'a'.repeat(64), savedAt: '2026-09-01T00:00:00.000Z'};
  ctx.self.storedSlots.set(3, saved);
  ctx.self.previousSlots.set(3, loadable);
  await ctx.self.onmessage({data: {op: 'save_state', id: 1, slot: 3}});
  assert.deepEqual(storage.writes.map(write => write.slot), [3]);
  assert.equal(ctx.self.previousSlots.get(3)._metaOnly, true);
  assert.equal(ctx.self.previousSlots.get(3).savedAt, loadable.savedAt);
  assert.equal(replies.at(-1).packet.slots[3].previous_saved_at, loadable.savedAt);
});

test("another tab's newer save decides what a save keeps and what a load restores", async () => {
  const {ctx, storage, replies, saved} = restoreContext();
  Object.assign(saved, {buildId: 'a'.repeat(64), savedAt: '2026-10-01T00:00:00.000Z'});
  ctx.self.storedSlots.set(1, saved);
  // Another tab saved slot 1 after this tab booted.
  const newer = {...saved, savedAt: '2026-10-02T00:00:00.000Z', sample: {program: {name: 'other tab'}}};
  storage.rows.set(1, newer);
  await ctx.self.onmessage({data: {op: 'save_state', id: 1, slot: 1}});
  assert.equal(replies.at(-1).packet.success, true);
  assert.equal(storage.rows.get('previous-1'), newer, "the other tab's save becomes the previous row");
  assert.equal(ctx.self.previousSlots.get(1)._metaOnly, true);
  assert.equal(ctx.self.previousSlots.get(1).savedAt, newer.savedAt);
  // A load restores the row on disk, not this tab's stale copy.
  storage.rows.set(1, {...newer, sample: {program: {name: 'latest on disk'}}});
  replies.length = 0;
  await ctx.self.onmessage({data: {op: 'load_state', id: 2, slot: 1}});
  assert.equal(replies.at(-1).packet.success, true);
  assert.equal(replies.at(-1).packet.restored.program.name, 'latest on disk');
  // A row another version wrote is refused, not restored.
  storage.rows.set(2, {...saved, buildId: 'b'.repeat(64)});
  replies.length = 0;
  await ctx.self.onmessage({data: {op: 'load_state', id: 3, slot: 2}});
  assert.equal(replies.at(-1).packet.success, false);
  assert.match(replies.at(-1).packet.message, /different version/);
});

test('a slot another version overwrote stops being offered as loadable', async () => {
  const {ctx, storage, replies, saved} = restoreContext();
  storage.rows.set(1, {...saved, buildId: 'b'.repeat(64)});
  await ctx.self.onmessage({data: {op: 'load_state', id: 1, slot: 1}});
  assert.equal(replies.at(-1).packet.success, false);
  assert.match(replies.at(-1).packet.message, /different version/);
  assert.equal(replies.at(-1).packet.slots[1].valid, false);
});

test('a failed recovery capture still loads the slot and keeps the old recovery row', async () => {
  const {ctx, storage, seeded, replies} = restoreContext();
  const before = ctx.self.inspect();
  const post = seeded.postMessage.bind(seeded);
  seeded.postMessage = message => {
    if (message.op !== 'capture') return post(message);
    seeded.ops.push(message);
    queueMicrotask(() => seeded.onmessage({data: {id: message.id, ok: false, message: 'Unable to allocate checkpoint memory'}}));
  };
  await ctx.self.onmessage({data: {op: 'load_state', id: 1, slot: 1}});
  const result = replies.find(message => message.packet?.type === 'state_result').packet;
  assert.equal(result.success, true, result.message);
  assert.match(result.message, /recovery slot not updated \(Unable to allocate checkpoint memory\)/);
  assert.equal(storage.writes.length, 0, 'recovery slot left as it was');
  assert.equal(ctx.self.inspect().undo, before.undo);
  assert.equal(seeded.terminated, 1, 'the old core is retired');
});

test('a checkpoint row without its frame image is refused with a clear message', async () => {
  const {ctx, replies, saved} = restoreContext();
  delete saved.rgb;
  await ctx.self.onmessage({data: {op: 'load_state', id: 1, slot: 1}});
  assert.equal(replies.at(-1).packet.success, false);
  assert.equal(replies.at(-1).packet.message, 'Invalid local checkpoint presentation');
});

test('a held frame can be saved immediately and read back without its transport envelope', async () => {
  const {ctx, saved, replies, storage} = restoreContext();
  saved.sample = {program: null, state: null, presentation: {draw_pass: null}};
  await ctx.self.state({op: 'load_state', id: 1, slot: 1});
  await ctx.self.state({op: 'save_state', id: 2, slot: 2});
  const copy = storage.rows.get(2);
  assert.equal(copy.sequence, saved.sequence);
  assert.equal(copy.sample.program, null);
  assert.equal(copy.sample.state, null);
  assert.deepEqual(plain(copy.sample.presentation), saved.sample.presentation);
  assert.ok(!Object.hasOwn(copy.sample, 'timeline_reset') && !Object.hasOwn(copy.sample, 'slots'));
  await ctx.self.state({op: 'load_state', id: 3, slot: 2});
  assert.equal(replies.at(-1).packet.restored.id, 3);
  assert.equal(replies.at(-1).packet.restored.held_frame, true);
});

test('invalid saved samples cannot rewrite undo, replace the live core or override held packet IDs', async () => {
  const cyclic = {program: null};
  cyclic.self = cyclic;
  for (const sample of [[], {}, {program: null, id: 42}, cyclic, {program: null, value: 1n}, ...malformedPresentations,
    {program: null, data: 'x'.repeat(8 * 1024 * 1024)}]) {
    const {ctx, saved, replies, seeded, cores, storage} = restoreContext();
    saved.sample = sample;
    await ctx.self.onmessage({data: {op: 'load_state', id: 1, slot: 1}});
    assert.equal(replies.at(-1).packet.success, false);
    assert.equal(storage.writes.length, 0);
    assert.deepEqual(cores.filter(core => !core.terminated), [seeded]);
    await step(ctx, 2);
    assert.equal(JSON.parse(replies.at(-1).json).id, 2);
  }
});

test('invalid final observer JSON cannot be saved or accepted as a DOS exit', async () => {
  for (const text of ['{oops}', '[]', 'null']) {
    const {ctx, replies, observers, storage, seeded} = restoreContext();
    observers[0].afterFrame = () => text;
    await step(ctx, 1);
    await ctx.self.onmessage({data: {op: 'save_state', id: 2, slot: 1}});
    assert.equal(replies.at(-1).packet.success, false);
    assert.equal(storage.writes.length, 0);
    const send = seeded.onmessage;
    seeded.onmessage = event => {
      if (event.data.result?.video) event.data.result.video = [VIDEO, 640, 350, 2560];
      send(event);
    };
    await step(ctx, 3);
    assert.match(replies.at(-1).message, /Invalid original source sample JSON/);
  }
});

test('invalid keys and overlapping requests are rejected without touching the core', async () => {
  const {ctx, seeded, replies} = restoreContext();
  await ctx.self.onmessage({data: {op: 'step', id: 0, frames: 1, keys: [1]}});
  assert.match(replies.at(-1).message, /Invalid original-game keyboard set/);
  await ctx.self.onmessage({data: {op: 'step', id: 1, frames: 1, keys: ['not-a-key']}});
  assert.match(replies.at(-1).message, /Invalid original-game keyboard set/);
  assert.equal(seeded.ops.length, 0);
  replies.length = 0;
  const first = step(ctx, 2);
  await step(ctx, 3);
  await first;
  assert.deepEqual(replies.map(message => message.type), ['error', 'packet']);
  assert.match(replies[0].message, /Overlapping/);
});

test('storage unavailable rejects, blocked open is bounded and late success closes', async () => {
  await assert.rejects(workerContext().self.openDatabase(), /unavailable/);
  let timeout;
  const request = {};
  const db = {closed: 0, close() { this.closed++; }};
  const ctx = workerContext({indexedDB: {open() { return request; }},
    setTimeout(fn, ms) { assert.equal(ms, 8000); timeout = fn; return 1; }, clearTimeout() {}});
  const opening = ctx.self.openDatabase();
  request.onblocked(); timeout();
  await assert.rejects(opening, /blocked by another tab/);
  request.result = db; request.onsuccess();
  assert.equal(db.closed, 1);
});

test('version change closes database and a subsequent operation reopens it', async () => {
  const storage = fakeStorage();
  let opens = 0;
  const open = storage.indexedDB.open;
  storage.indexedDB.open = () => { opens++; return open(); };
  const ctx = workerContext({indexedDB: storage.indexedDB});
  await ctx.self.openDatabase();
  storage.db.onversionchange();
  assert.equal(storage.db.closeCount, 1);
  await ctx.self.openDatabase();
  assert.equal(opens, 2);
  // Cleared site data: the browser closes the database without a version change.
  storage.db.onclose();
  await ctx.self.openDatabase();
  assert.equal(opens, 3);
});

test('postcommit reply failure is fatal transport error, never a recoverable save or load rejection', async () => {
  const {ctx, storage, cores, seeded} = restoreContext();
  const replies = [];
  ctx.postMessage = message => {
    if (message.packet?.type === 'state_result' && message.packet.success)
      throw new Error('transport unavailable');
    replies.push(message);
  };
  await ctx.self.onmessage({data: {op: 'load_state', id: 1, slot: 1}});
  assert.equal(ctx.self.inspect().core.worker, cores.at(-1));
  assert.equal(seeded.terminated, 1);
  assert.equal(storage.writes.length, 1);
  assert.equal(replies.length, 1);
  assert.equal(replies[0].type, 'error');
  assert.match(replies[0].message, /loaded.*could not be delivered/);
  assert.equal(replies.some(message => message.packet?.success === false), false);
  const save = restoreContext();
  save.ctx.postMessage = ctx.postMessage;
  await save.ctx.self.onmessage({data: {op: 'save_state', id: 2, slot: 2}});
  assert.equal(save.storage.writes.length, 1);
  assert.equal(replies.length, 2);
  assert.equal(replies[1].type, 'error');
  assert.match(replies[1].message, /saved.*could not be delivered/);
});

test('a rejected browser lock prevents writes while keeping gameplay available', async () => {
  const storage = fakeStorage();
  const replies = [];
  const ctx = workerContext({Worker: fakeCores().FakeCoreWorker, loadObserverRuntime: async () => fakeObservers().runtime,
    indexedDB: storage.indexedDB, postMessage: message => replies.push(message),
    navigator: {locks: {request: async () => { throw new Error('lock denied'); }}}});
  await ctx.self.boot({zip: new Uint8Array(1), catalog: new Uint8Array(336060), buildId: 'a'.repeat(64)});
  assert.match(JSON.parse(replies.at(-1).json).storage_warning, /lock denied/);
  await assert.rejects(ctx.self.state({op: 'save_state', id: 1, slot: 1}), /lock denied/);
  assert.equal(storage.writes.length, 0);
  await step(ctx, 2);
  assert.equal(JSON.parse(replies.at(-1).json).type, 'sample');
});

test('missing and bounded blocked storage permit ready with explicit durable warning', async () => {
  for (const blocked of [false, true]) {
    const replies = [];
    let timeout;
    const {cores, FakeCoreWorker} = fakeCores();
    const {runtime} = fakeObservers();
    const overrides = {Worker: FakeCoreWorker, loadObserverRuntime: async () => runtime,
      postMessage: message => replies.push(message)};
    if (blocked) {
      overrides.setTimeout = (callback, ms) => { assert.equal(ms, 8000); timeout = callback; return 1; };
      overrides.clearTimeout = () => {};
      overrides.indexedDB = {open() {
        const request = {};
        queueMicrotask(() => { request.onblocked(); timeout(); });
        return request;
      }};
    }
    const ctx = workerContext(overrides);
    await ctx.self.boot({zip: new Uint8Array(1), catalog: new Uint8Array(336060), buildId: 'a'.repeat(64)});
    const ready = JSON.parse(replies.find(message => message.packet?.type === 'ready').json);
    assert.match(ready.storage_warning, blocked ? /blocked by another tab/ : /unavailable/);
    assert.equal(ready.protocol, 4);
    assert.equal(ready.slots.every(slot => !slot.exists && !slot.valid), true);
    // 238 hidden frames run in progress-sized chunks before three observed frames.
    const ops = cores[0].ops;
    assert.deepEqual(ops.filter(message => message.op === 'run').map(message => message.frames),
      [30, 30, 30, 30, 30, 30, 30, 28]);
    assert.equal(ops.filter(message => message.op === 'advance').length, 3);
    assert.deepEqual(replies.filter(message => message.type === 'progress').map(message => message.frame),
      [30, 60, 90, 120, 150, 180, 210, 240]);
    await assert.rejects(ctx.self.storedSlot('put', 1, {}), /Local checkpoint storage/);
    // Any requester, including the in-canvas Session menu, is refused for the session.
    await assert.rejects(ctx.self.state({op: 'save_state', id: 9, slot: 1}), /Checkpoints are unavailable in this session/);
    await assert.rejects(ctx.self.state({op: 'load_state', id: 10, slot: 0}), /Checkpoints are unavailable in this session/);
    assert.equal(cores[0].ops.some(message => message.op === 'capture'), false);
  }
});

test('a second tab plays but leaves checkpoint storage to the tab that holds it', async () => {
  const replies = [];
  const {cores, FakeCoreWorker} = fakeCores();
  const {runtime} = fakeObservers();
  const requested = [];
  const storage = fakeStorage();
  const ctx = workerContext({Worker: FakeCoreWorker, loadObserverRuntime: async () => runtime,
    indexedDB: storage.indexedDB, postMessage: message => replies.push(message),
    navigator: {locks: {request(name, options, callback) {
      requested.push([name, options.ifAvailable]);
      return Promise.resolve(callback(null));
    }}}});
  await ctx.self.boot({zip: new Uint8Array(1), catalog: new Uint8Array(336060), buildId: 'a'.repeat(64)});
  assert.deepEqual(requested, [['abrams-checkpoints', true]]);
  const ready = JSON.parse(replies.find(message => message.packet?.type === 'ready').json);
  assert.match(ready.storage_warning, /Another Abrams tab is using checkpoints/);
  await assert.rejects(ctx.self.state({op: 'load_state', id: 1, slot: 0}), /Another Abrams tab.*Reload the page/);
  assert.equal(cores[0].ops.some(message => message.op === 'capture'), false);
  assert.equal(storage.writes.length, 0);
});

test('the core worker passes the original EXIT frame and rejects an unbounded one', async () => {
  const source = (await readFile(new URL('./core_worker.mjs', import.meta.url), 'utf8'))
    .replace(/^import .*;\n/gm, '')
    .replace(/^const port = .*;\n/m, 'const port = self;\n')
    .replace(/^const node = .*;\n/m, 'const node = false;\n')
    .replaceAll('import.meta.url', '"file:///core_worker.mjs"');
  const context = vm.createContext({self: {}, Promise, Error, Uint8Array, SharedArrayBuffer});
  vm.runInContext(source + '\nself.advance = advance; self.setCore = value => { core = value; };', context);
  const heap = new Uint8Array(RAM + 8);
  const video = {width: 640, height: 350, pitch: 2560};
  context.self.setCore({HEAPU8: heap, _abrams_web_step: () => 1, _abrams_web_trace_overflow: () => 0,
    _abrams_web_claim_fault: () => 0, _abrams_web_paired_ram: () => 4, _abrams_web_paired_ram_size: () => RAM,
    _abrams_web_ram_now: () => 4, _abrams_web_video: () => 8, _abrams_web_video_width: () => video.width,
    _abrams_web_video_height: () => video.height, _abrams_web_video_pitch: () => video.pitch,
    _abrams_web_trace_events: () => 0, _abrams_web_trace_size: () => 0,
    _abrams_web_claim_receipts: () => 0, _abrams_web_claim_receipts_size: () => 0});
  const exited = context.self.advance({mode: 'none'});
  assert.deepEqual([...exited.result.video].slice(1), [640, 350, 2560]);
  Object.assign(video, {width: 4096, height: 350, pitch: 16384});
  assert.throws(() => context.self.advance({mode: 'none'}), /lost its paired source/);
});

test('fatal host errors reach status callback once', async () => {
  const statuses = [];
  const bridge = createBridgeHost(new Uint8Array(1), new Uint8Array(1), 'a'.repeat(64), value => statuses.push(value));
  const lateError = FakeWorker.last.onerror;
  lateError({message: 'failed'});
  lateError({message: 'late failure'});
  await assert.rejects(bridge.first, /failed/);
  await assert.rejects(bridge.viewerReady, /failed/);
  assert.equal(statuses.length, 1);
  assert.equal(statuses[0].type, 'error');
  assert.match(statuses[0].message, /failed/);
  bridge.close();
});

test('save settles observer attachment before capture; restore observer failure keeps live session', async () => {
  const replies = [];
  const storage = fakeStorage();
  let failAttach = false;
  let attachCalls = [];
  const cores = [];
  class CustomCoreWorker {
    constructor() {
      cores.push(this);
      this.ops = [];
      this.terminated = 0;
      this.heap = new Uint8Array(VIDEO + 320 * 200 * 4);
      this.heap.fill(2, 0, RAM);
      this.heap.fill(9, VIDEO);
    }
    postMessage(message) {
      this.ops.push(message);
      queueMicrotask(() => {
        if (this.terminated) return;
        if (message.op === 'attach') {
          attachCalls.push({core: cores.indexOf(this), mode: message.mode, hasObserver: !!message.observer});
          if (failAttach) {
            this.onmessage({data: {id: message.id, ok: false, message: 'observer provenance mismatch'}});
            return;
          }
        }
        const ram = {heap: this.heap, ram: 0};
        const result = {
          start: {}, run: {}, keys: {}, attach: {}, ram,
          capture: {...checkpoint(message.frames), observer: new Uint8Array([1, 2, 3, 4])},
          restore: {frames: 20, ...ram},
          advance: {heap: this.heap, pairedRam: new Uint8Array(RAM).fill(1), current: 0,
            trace: [0, 0], claims: [0, 0], video: [VIDEO, 320, 200, 1280]},
        }[message.op];
        this.onmessage({data: {id: message.id, ok: true, result}});
      });
    }
    terminate() { this.terminated++; }
  }
  const observers = [];
  let forceNextMode = null;
  const runtime = {createObserver(frameBase) {
    let attached = false;
    const observer = {frameBase, destroyed: 0, programName: 'SIM',
      destroy() { this.destroyed++; },
      beforeFrame() {
        if (forceNextMode) { const mode = forceNextMode; forceNextMode = null; return {mode, load_segment: 0x100}; }
        if (!attached) { attached = true; return {mode: 'sim', load_segment: 0x100}; }
        return {mode: 'unchanged'};
      },
      afterFrame(_t, _c, _p, _cur, _v, _w, _h, _pi, final) {
        return final ? JSON.stringify({program: {name: 'SIM'}, state: {frame: 1}, presentation: {}}) : undefined;
      }};
    observers.push(observer);
    return observer;
  }};
  const ctx = workerContext({Worker: CustomCoreWorker, loadObserverRuntime: async () => runtime,
    indexedDB: storage.indexedDB, postMessage: message => replies.push(message)});
  await ctx.self.boot({zip: new Uint8Array(1), catalog: new Uint8Array(336060), buildId: 'a'.repeat(64)});
  // Simulate a transition right before saving slot 1.
  forceNextMode = 'sim';
  attachCalls = [];
  await ctx.self.state({op: 'save_state', id: 1, slot: 1});
  const opNames = cores[0].ops.slice(-2).map(op => op.op);
  assert.deepEqual(opNames, ['attach', 'capture']);
  assert.deepEqual(attachCalls, [{core: 0, mode: 'sim', hasObserver: false}]);

  // Now fail attach during load_state observer restore: live core & observer stay alive.
  failAttach = true;
  await assert.rejects(ctx.self.state({op: 'load_state', id: 2, slot: 1}), /observer provenance mismatch/);
  assert.equal(cores[0].terminated, 0);
  assert.equal(observers[0].destroyed, 0);
  assert.equal(cores[1].terminated, 1);
  assert.equal(observers[1].destroyed, 1);
});

test('loading an empty slot clears stale storedSlots status instead of marking it incompatible', async () => {
  const {ctx} = restoreContext();
  ctx.self.storedSlots.set(2, {slot: 2, empty: false, compatible: true, summary: 'stale'});
  await assert.rejects(ctx.self.state({op: 'load_state', id: 9, slot: 2}), /Local slot 2 is empty/);
  assert.equal(ctx.self.storedSlots.has(2), false);
});

test('second load without capture retains the dated earlier session until explicitly restored', async () => {
  const {ctx, storage, cores, replies, saved} = restoreContext();
  saved.sample.program.name = 'BRIEF';
  await ctx.self.state({op: 'load_state', id: 1, slot: 1});
  const first = storage.rows.get(0);
  assert.equal(replies.at(-1).packet.slots[0].earlier_recovery, false);
  assert.equal(replies.at(-1).packet.slots[1].stage, 'Briefing');
  const live = cores.at(-1);
  const send = live.postMessage.bind(live);
  live.postMessage = message => message.op === 'capture'
    ? queueMicrotask(() => live.onmessage({data: {id: message.id, ok: false, message: 'capture failed'}}))
    : send(message);
  await ctx.self.state({op: 'load_state', id: 2, slot: 1});
  const second = replies.at(-1).packet;
  assert.equal(second.success, true);
  assert.equal(storage.rows.get(0), first);
  assert.equal(second.slots[0].label, 'Earlier recovery');
  assert.equal(second.slots[0].saved_at, first.savedAt);
  assert.equal(second.slots[0].undo_unavailable, true);
  const bootMessages = [];
  const reopened = workerContext({Worker: fakeCores().FakeCoreWorker, loadObserverRuntime: async () => fakeObservers().runtime,
    indexedDB: storage.indexedDB, postMessage: message => bootMessages.push(message)});
  await reopened.self.boot({zip: new Uint8Array(1), catalog: new Uint8Array(336060), buildId: 'a'.repeat(64)});
  const prior = JSON.parse(bootMessages.at(-1).json).slots[0];
  assert.equal(prior.earlier_recovery, true);
  assert.equal(prior.saved_at, first.savedAt);
  await ctx.self.state({op: 'load_state', id: 3, slot: 0});
  const restored = replies.at(-1).packet;
  assert.equal(restored.restored.program.name, 'current');
  assert.equal(restored.slots[0].earlier_recovery, false);
  assert.equal(restored.slots[0].undo_unavailable, false);
});
