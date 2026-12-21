// The Godot Web bridge has the same bounded request/response shape as the
// desktop pipe. Visitor game data stays inside this browser origin.
const MAX_QUEUE = 8;
const MAX_JSON = 8192;
const MAX_RESPONSE = 8 * 1024 * 1024; // pc_bridge_web.gd

function parseObject(json, limit = MAX_JSON) {
  if (typeof json !== 'string' || json.length > limit) return null;
  try {
    const value = JSON.parse(json);
    return value && typeof value === 'object' && !Array.isArray(value) ? value : null;
  } catch { return null; }
}

export function createBridgeHost(zip, catalog, buildId, onStatus, onControls, gameFixes = true) {
  const worker = new Worker(new URL('./bridge_worker.mjs', import.meta.url), {type: 'module'});
  const queue = [];
  const controls = [];
  let takenFrame = null;
  let ready = false;
  let failed = false;
  let closed = false;
  let pending = {id: -1, op: 'boot'};
  let firstResolve;
  let firstReject;
  const first = new Promise((resolve, reject) => { firstResolve = resolve; firstReject = reject; });
  let viewerResolve;
  let viewerReject;
  const viewerReady = new Promise((resolve, reject) => { viewerResolve = resolve; viewerReject = reject; });
  // Consumers may attach startup handlers after creation or never await viewerReady.
  first.catch(() => {});
  viewerReady.catch(() => {});
  function fail(message) {
    if (closed || failed) return;
    failed = true;
    ready = false;
    pending = null;
    takenFrame = null;
    queue.length = 0;
    controls.length = 0;
    queue.push({json: JSON.stringify({type: 'error', message}), rgb: null});
    firstReject(new Error(message));
    viewerReject(new Error(message));
    worker.terminate();
    worker.onmessage = null;
    worker.onerror = null;
    worker.onmessageerror = null;
    onStatus?.({type: 'error', message});
  }
  worker.onerror = event => {
    if (closed || failed) return;
    // A worker script that never loads (missing or partial deploy) has no message.
    fail(`Original PC worker failed: ${event?.message || 'its script could not load'}`);
  };
  // A reply that cannot be deserialised is a failure now, not a later timeout.
  worker.onmessageerror = () => {
    if (closed || failed) return;
    fail('Original PC worker sent an unreadable message');
  };
  worker.onmessage = event => {
    if (closed || failed) return;
    const message = event.data;
    if (!message || typeof message !== 'object') { fail('Invalid original worker message'); return; }
    if (message.type === 'progress') { onStatus?.(message); return; }
    if (message.type === 'error') { fail(String(message.message || 'Original PC worker failed')); return; }
    if (message.type !== 'packet') { fail('Invalid original worker message'); return; }
    const packet = message.packet;
    if (!packet || typeof packet !== 'object' || typeof packet.type !== 'string') {
      fail('Invalid original worker packet'); return;
    }
    if (queue.length >= MAX_QUEUE) { fail('Original bridge response queue is full'); return; }
    const expected = pending?.op === 'boot' ? 'ready' : pending?.op === 'step' ? 'sample' : 'state_result';
    if (!pending || packet.id !== pending.id || packet.type !== expected) {
      fail('Unexpected original worker response sequence'); return;
    }
    let json = message.json;
    let frame = true;
    if (expected === 'state_result') {
      frame = packet.success && pending.op !== 'save_state';
      const restored = packet.restored;
      if (json !== undefined || typeof packet.success !== 'boolean' ||
          (frame ? restored?.type !== 'sample' || restored.id !== packet.id : restored !== undefined)) {
        fail('Invalid original worker state result'); return;
      }
      try { json = JSON.stringify(packet); }
      catch { fail('Invalid original worker state result'); return; }
    }
    if (typeof json !== 'string' || json.length > MAX_RESPONSE || json[0] !== '{' || !json.endsWith('}')) {
      fail('Invalid original worker packet'); return;
    }
    // Validate the first packet before starting the engine. For live samples
    // Godot parses the complete text; avoid a second large parse per frame.
    if (expected === 'ready') {
      const firstPacket = parseObject(json, MAX_RESPONSE);
      if (firstPacket?.type !== 'ready' || firstPacket.id !== -1 || firstPacket.protocol !== 4) {
        fail('Invalid original worker ready packet'); return;
      }
    }
    if (frame ? !(message.rgb instanceof Uint8Array) || message.rgb.byteLength !== 320 * 200 * 3
              : message.rgb != null) {
      fail('Invalid original RGB frame'); return;
    }
    queue.push({json, rgb: message.rgb ?? null});
    pending = null;
    if (packet.type === 'ready') { ready = true; firstResolve(); }
    onStatus?.(packet);
  };
  try { worker.postMessage({op: 'boot', zip, catalog, buildId, gameFixes}, [zip.buffer, catalog.buffer]); }
  catch (error) { fail(`Original PC worker could not start: ${error.message}`); }
  return {
    first,
    viewerReady,
    attach() { return ready && !failed && !closed; },
    presentationReady() {
      if (!ready || failed || closed) return false;
      viewerResolve(); return true;
    },
    send(json) {
      if (!ready || failed || closed || pending !== null || queue.length >= MAX_QUEUE) return false;
      const message = parseObject(json);
      if (!message || !['step', 'save_state', 'load_state', 'load_previous'].includes(message.op) ||
          !Number.isSafeInteger(message.id) || message.id < 0) return false;
      if (message.op === 'step') {
        if (!Number.isInteger(message.frames) || message.frames < 1 || message.frames > 600 ||
            !Array.isArray(message.keys) || message.keys.length > 16 ||
            message.keys.some(key => typeof key !== 'string') || new Set(message.keys).size !== message.keys.length) return false;
      } else if (!Number.isInteger(message.slot) || message.slot < 0 || message.slot > 5 ||
                 (message.op !== 'load_state' && message.slot === 0)) return false;
      try { worker.postMessage(message); pending = message; return true; }
      catch (error) { fail(`Original PC worker send failed: ${error.message}`); return false; }
    },
    take() {
      if (closed || !queue.length) return '';
      const item = queue.shift();
      takenFrame = item.rgb;
      return item.json;
    },
    takeFrame() { const frame = takenFrame; takenFrame = null; return frame; },
    queueControl(value) {
      if (!ready || failed || closed || controls.length >= MAX_QUEUE) return false;
      try {
        const json = JSON.stringify(value);
        if (!parseObject(json)) return false;
        controls.push(json); return true;
      } catch { return false; }
    },
    takeControl() { return closed ? '' : controls.shift() || ''; },
    updateControls(json) {
      if (closed || failed) return false;
      const value = parseObject(json);
      if (!value) return false;
      onControls?.(value); return true;
    },
    // A failure Godot detected itself (timeout, invalid reply or audio) takes
    // the worker-failure route, so the page offers Reload with this message.
    reportFailure(message) {
      fail(String(message || 'Original PC bridge failed'));
      return true;
    },
    close() {
      if (closed) return true;
      closed = true;
      if (!failed) worker.terminate();
      worker.onmessage = null;
      worker.onerror = null;
      worker.onmessageerror = null;
      ready = false;
      pending = null;
      takenFrame = null;
      queue.length = 0;
      controls.length = 0;
      const error = new Error('Original PC bridge closed before startup completed');
      firstReject(error);
      viewerReject(error);
      return true;
    },
  };
}
