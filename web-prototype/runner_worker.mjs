import createCore from './.generated/core.js';
import { captureCheckpoint, restoreCheckpoint, restoreObserver } from './checkpoint_core.mjs';

let core;
let timer;
let frames = 0;
let running = false;
let observer;
let queue = Promise.resolve();
const heap = instance => (instance.getValue?.(0, 'i8'), instance.HEAPU8);

function settleObserver(savedObserver = undefined) {
  if (!observer) return;
  const before = core._abrams_web_ram_now();
  if (!before) throw new Error('Original RAM is unavailable to the source observer');
  const mode = observer.beforeFrame(heap(core).slice(before, before + 640 * 1024));
  if (mode.mode === 'frontend' && core._abrams_web_trace_frontend() !== 1) {
    observer.resetMode?.();
    throw new Error('Cannot attach the original frontend source observer');
  }
  if (mode.mode === 'sim' && core._abrams_web_trace_sim(mode.load_segment) !== 1) {
    observer.resetMode?.();
    throw new Error('Cannot attach the original SIM source observer');
  }
  if (savedObserver) {
    if (mode.mode !== 'frontend' && mode.mode !== 'sim')
      throw new Error('Cannot restore observer provenance without an active source observer');
    restoreObserver(core, savedObserver);
  }
}

function sample() {
  const pointer = core._abrams_web_video();
  const width = core._abrams_web_video_width();
  const height = core._abrams_web_video_height();
  const pitch = core._abrams_web_video_pitch();
  if (!pointer || !width || !height || pitch < width * 4) return;
  const source = heap(core);
  const pixels = new Uint8ClampedArray(width * height * 4);
  for (let row = 0; row < height; row++) {
    let from = pointer + row * pitch;
    let to = row * width * 4;
    for (let column = 0; column < width; column++) {
      pixels[to++] = source[from + 2];
      pixels[to++] = source[from + 1];
      pixels[to++] = source[from];
      pixels[to++] = 255;
      from += 4;
    }
  }
  postMessage({ type: 'frame', pixels, width, height, frames }, [pixels.buffer]);
}

function runFrame(final = true) {
  if (observer) settleObserver();
  const stepped = core._abrams_web_step();
  if (observer && (core._abrams_web_trace_overflow() || core._abrams_web_claim_fault()))
    throw new Error('The original source observer rejected this frame');
  if (stepped !== 1) throw new Error('The original game stopped or its memory map changed');
  frames++;
  if (observer) {
    const trace = core._abrams_web_trace_events(), traceSize = core._abrams_web_trace_size();
    const claim = core._abrams_web_claim_receipts(), claimSize = core._abrams_web_claim_receipts_size();
    // The step copied RAM just before retro_run submitted this framebuffer
    // (desktop last_video_ram). Copy it before ram_now() reuses the buffer.
    const pairedPointer = core._abrams_web_paired_ram();
    const paired = pairedPointer && heap(core).slice(pairedPointer, pairedPointer + 640 * 1024);
    const memory = core._abrams_web_ram_now();
    const video = core._abrams_web_video();
    const width = core._abrams_web_video_width(), height = core._abrams_web_video_height();
    const pitch = core._abrams_web_video_pitch();
    if (!paired || !memory || !video || !width || !height)
      throw new Error('The original game has no paired source frame');
    const bytes = heap(core);
    const json = observer.afterFrame(
      bytes.slice(trace, trace + traceSize),
      bytes.slice(claim, claim + claimSize), paired,
      bytes.slice(memory, memory + 640 * 1024),
      bytes.slice(video, video + pitch * height), width, height, pitch, final);
    if (final && json) postMessage({type: 'presentation', presentation: JSON.parse(json), frames});
  }
  if (final) sample();
}

function step() {
  if (!running) return;
  try {
    runFrame(true);
    timer = setTimeout(step, 1000 / 59.92);
  } catch (error) {
    running = false;
    postMessage({ type: 'error', message: String(error?.message || error) });
  }
}

async function start(zip, catalog, checkpoint, observe) {
  if (core) throw new Error('A game is already open in this browser worker');
  let nextFrames = 0;
  let nextObserver;
  const instance = await createCore({
    locateFile: name => new URL(`./.generated/${name}`, import.meta.url).href,
  });
  instance.FS.mkdir('/game');
  instance.FS.mkdir('/saves');
  instance.FS.writeFile('/game/abrams-ref.zip', zip);
  if (instance.ccall('abrams_web_start', 'number', ['string'], ['/game/abrams-ref.zip']) !== 1)
    throw new Error('The pinned original game did not boot');
  if (!(catalog instanceof Uint8Array) || catalog.length < 8 || catalog.length > 1024 * 1024)
    throw new Error('The original game source catalog is missing');
  const pointer = instance._malloc(catalog.length);
  if (!pointer) throw new Error('The browser could not allocate the source catalog');
  try {
    heap(instance).set(catalog, pointer);
    if (instance._abrams_web_set_claim_catalog(pointer, catalog.length) !== 1)
      throw new Error('The original game source catalog was rejected');
  } finally { instance._free(pointer); }
  if (checkpoint) {
    for (let frame = 0; frame < 240; frame++) {
      if (instance._abrams_web_step() !== 1) throw new Error('Original emulator restore boot failed');
    }
    nextFrames = await restoreCheckpoint(instance, checkpoint);
  } else if (observe) {
    for (let frame = 0; frame < 238; frame++) {
      if (instance._abrams_web_step() !== 1) throw new Error('Original emulator cold boot failed');
      nextFrames++;
    }
  }
  if (observe) {
    const {createObserver} = await import('./browser_observer.mjs');
    nextObserver = await createObserver(zip, nextFrames);
  }
  core = instance;
  observer = nextObserver;
  frames = nextFrames;
  try {
    if (checkpoint) {
      if (observer) settleObserver(checkpoint.observer);
      // The first retro_run after unserialize submits the stale boot framebuffer;
      // prime it with final = false so step() presents the first fresh paired frame.
      runFrame(false);
    }
  } catch (error) {
    core = undefined;
    observer = undefined;
    frames = 0;
    running = false;
    throw error;
  }
  running = true;
  postMessage({ type: 'ready', restored: !!checkpoint, frames });
  step();
}

async function handleMessage(message) {
  if (message.type === 'start') {
    await start(message.zip, message.catalog, message.checkpoint, message.observe)
      .catch(error => postMessage({ type: 'error', message: String(error?.message || error) }));
  } else if (message.type === 'key' && core && running) {
    core._abrams_web_key(message.key, message.down ? 1 : 0);
  } else if (message.type === 'save') {
    if (!core || !running) {
      postMessage({ type: 'save_error', message: 'The original game is not running' });
      return;
    }
    running = false;
    clearTimeout(timer);
    try {
      settleObserver();
      const checkpoint = await captureCheckpoint(core, frames);
      const transfers = [checkpoint.state.buffer, checkpoint.overlay.buffer,
        ...(checkpoint.observer ? [checkpoint.observer.buffer] : [])];
      postMessage({ type: 'checkpoint', checkpoint }, transfers);
    } catch (error) {
      postMessage({ type: 'save_error', message: String(error?.message || error) });
    }
  } else if (message.type === 'pause') {
    running = false;
    clearTimeout(timer);
    postMessage({ type: 'paused', frames });
  } else if (message.type === 'resume' && core && !running) {
    running = true;
    step();
  }
}

self.onmessage = event => {
  queue = queue.then(async () => {
    try {
      await handleMessage(event.data);
    } catch (error) {
      running = false;
      clearTimeout(timer);
      postMessage({ type: 'error', message: String(error?.message || error) });
    }
  });
};
