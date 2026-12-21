// Local-only checkpoint adapter for the pinned DOSBox Pure overlay ABI.
const overlayPath = '/saves/abrams-ref.pure.zip';
const maxState = 128 * 1024 * 1024;
const maxOverlay = 32 * 1024 * 1024;
const maxObserver = 2 * 1024 * 1024;
// Refresh Emscripten's SharedArrayBuffer HEAPU8 view if a pthread grew wasmMemory.
const heap = core => (core.getValue?.(0, 'i8'), core.HEAPU8);

// Host-only EGA ownership and cockpit plate provenance, as desktop observer.bin.
// A core built without the observer exports keeps the earlier behaviour.
function observerSize(core) {
  if (typeof core._abrams_observer_checkpoint_save !== 'function') return 0;
  if (core._abrams_observer_checkpoint_abi() !== 1) throw new Error('Unsupported observer checkpoint ABI');
  const size = Number(core._abrams_observer_checkpoint_size());
  if (!(size > 0 && size <= maxObserver)) throw new Error('Unsupported observer checkpoint ABI');
  return size;
}

export function captureObserver(core) {
  const size = observerSize(core);
  if (!size) return undefined;
  const pointer = core._malloc(size);
  if (!pointer) throw new Error('Unable to allocate observer checkpoint memory');
  try {
    // No attached observer, or a claim mid-flight: save the guest alone, as
    // before, rather than refusing the player's checkpoint.
    if (!core._abrams_observer_checkpoint_save(pointer, size)) return undefined;
    return heap(core).slice(pointer, pointer + size);
  } finally { core._free(pointer); }
}

// Call after the restored frame's observer attaches, as desktop does.
export function restoreObserver(core, observer) {
  if (!(observer instanceof Uint8Array)) return false;
  const size = observerSize(core);
  if (!size) return false;
  if (observer.byteLength !== size) throw new Error('Invalid observer checkpoint size');
  const pointer = core._malloc(size);
  if (!pointer) throw new Error('Unable to allocate observer restore memory');
  try {
    heap(core).set(observer, pointer);
    if (!core._abrams_observer_checkpoint_load(pointer, size))
      throw new Error('Observer checkpoint does not match the restored native display');
  } finally { core._free(pointer); }
  return true;
}

async function sha256(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}

function currentRam(core) {
  const pointer = core._abrams_web_ram_now();
  if (!pointer || core._abrams_web_paired_ram_size() !== 640 * 1024)
    throw new Error('The original RAM map is unavailable');
  return heap(core).slice(pointer, pointer + 640 * 1024);
}

export async function captureCheckpoint(core, frames) {
  if (core._abrams_web_flush_overlay() !== 1)
    throw new Error('The original game disk could not be flushed');
  const size = core._abrams_web_state_size();
  if (!size || size > maxState) throw new Error('Invalid original emulator state size');
  const pointer = core._malloc(size);
  if (!pointer) throw new Error('Unable to allocate checkpoint memory');
  let state;
  try {
    if (core._abrams_web_save_state(pointer, size) !== 1)
      throw new Error('The original emulator rejected this checkpoint');
    state = heap(core).slice(pointer, pointer + size);
  } finally {
    core._free(pointer);
  }
  const overlay = core.FS.analyzePath(overlayPath).exists
    ? core.FS.readFile(overlayPath) : new Uint8Array();
  if (overlay.byteLength > maxOverlay) throw new Error('Original game disk overlay is too large');
  const observer = captureObserver(core);
  return { version: 1, frames, state, overlay, ramSha256: await sha256(currentRam(core)), ...(observer ? {observer} : {}) };
}

export function validCheckpoint(checkpoint) {
  const { state, overlay, ramSha256, frames } = checkpoint || {};
  return !(checkpoint?.version !== 1 || !(state instanceof Uint8Array) ||
      !(overlay instanceof Uint8Array) || !state.byteLength ||
      state.byteLength > maxState || overlay.byteLength > maxOverlay ||
      !Number.isSafeInteger(frames) || frames < 0 ||
      typeof ramSha256 !== 'string' || !/^[0-9a-f]{64}$/.test(ramSha256) ||
      (checkpoint.observer !== undefined && (!(checkpoint.observer instanceof Uint8Array) || checkpoint.observer.byteLength > maxObserver)));
}

export async function restoreCheckpoint(core, checkpoint) {
  if (!validCheckpoint(checkpoint)) throw new Error('Invalid local checkpoint');
  const {state, overlay, ramSha256, frames} = checkpoint;
  if (overlay.byteLength) core.FS.writeFile(overlayPath, overlay);
  else if (core.FS.analyzePath(overlayPath).exists) core.FS.unlink(overlayPath);
  const pointer = core._malloc(state.byteLength);
  if (!pointer) throw new Error('Unable to allocate restore memory');
  try {
    heap(core).set(state, pointer);
    if (core._abrams_web_restore_state(pointer, state.byteLength) !== 1)
      throw new Error('The original emulator rejected the checkpoint');
  } finally {
    core._free(pointer);
  }
  if (await sha256(currentRam(core)) !== ramSha256)
    throw new Error('Restored original RAM does not match the checkpoint');
  return frames;
}
