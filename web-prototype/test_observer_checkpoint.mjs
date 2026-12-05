import test from 'node:test';
import assert from 'node:assert/strict';
import {captureObserver, restoreObserver} from './checkpoint_core.mjs';

// A fake core exposing the observer checkpoint ABI over a small heap.
function fakeCore({exports = true, saves = true, loads = true, abi = 1, size = 16} = {}) {
  const heap = new Uint8Array(1024);
  let next = 64, loaded;
  const core = {HEAPU8: heap, _malloc: n => { const at = next; next += n; return at; }, _free() {}};
  if (exports) Object.assign(core, {
    _abrams_observer_checkpoint_abi: () => abi,
    _abrams_observer_checkpoint_size: () => size,
    _abrams_observer_checkpoint_save: (at, n) => { if (!saves) return 0; heap.fill(7, at, at + n); return 1; },
    _abrams_observer_checkpoint_load: (at, n) => { loaded = heap.slice(at, at + n); return loads ? 1 : 0; },
  });
  return {core, loaded: () => loaded};
}

test('an attached observer is captured and restored byte for byte', () => {
  const {core} = fakeCore();
  const bytes = captureObserver(core);
  assert.equal(bytes.byteLength, 16);
  const target = fakeCore();
  assert.equal(restoreObserver(target.core, bytes), true);
  assert.deepEqual([...target.loaded()], [...bytes]);
});

test('a refused capture saves the guest alone; a core without exports keeps the old format', () => {
  assert.equal(captureObserver(fakeCore({saves: false}).core), undefined);
  assert.equal(captureObserver(fakeCore({exports: false}).core), undefined);
  assert.equal(restoreObserver(fakeCore({exports: false}).core, new Uint8Array(16)), false);
  assert.equal(restoreObserver(fakeCore().core, undefined), false);
});

test('a mismatched or rejected observer block fails closed', () => {
  assert.throws(() => restoreObserver(fakeCore().core, new Uint8Array(15)), /size/);
  assert.throws(() => restoreObserver(fakeCore({loads: false}).core, new Uint8Array(16)), /does not match/);
  assert.throws(() => captureObserver(fakeCore({abi: 2}).core), /ABI/);
});
