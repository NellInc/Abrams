// The sound channels that the exported game opens at its start must lead to the speakers.
// Starts the real browser build in Node, with stand-ins for the page and the sound
// graph: no window, no browser, no sound. Godot 4.7.2 cut every path as soon as a
// game added its own channel (godotengine/godot#119026), and only streamed music played.
// It plays nothing, and the channels that a tank adds later are not there yet: whether
// a sound is heard, only a browser shows.
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import vm from 'node:vm';

const folder = process.env.ABRAMS_WEB_EXPORT_TEST_PATH || fileURLToPath(new URL('./.generated/godot', import.meta.url));
const available = ['index.js', 'index.wasm', 'index.pck'].every(name => existsSync(join(folder, name)));

const parameter = () => ({value: 1, setValueAtTime() {}});
class SoundNode {
  to = new Set(); gain = parameter(); playbackRate = parameter(); parameters = {get: parameter}; port = {postMessage() {}};
  connect(node) { this.head ??= !this.fed; node.fed = true; this.to.add(node); return node; }
  disconnect(node) { if (node) this.to.delete(node); else this.to.clear(); }
}
const speakers = Object.assign(new SoundNode(), {channelCount: 2});
// How loud something at this node arrives at the speakers: 0 when it is cut off or muted.
const loudness = (node, path = []) => node === speakers ? 1 : path.includes(node) ? 0 :
  node.gain.value * Math.max(0, ...[...node.to].map(next => loudness(next, [...path, node])));

test('the channels the exported game opens at its start lead to the speakers',
  {skip: !available && 'NOT RUN: no browser export', timeout: 300000}, async () => {
    // A channel is a row of gain nodes, and nothing fed its first one when the row was made. The gain nodes of a
    // single sound hang on a splitter, and a channel that was taken away leads nowhere: neither counts.
    const gains = [], errors = [];
    const channels = () => gains.filter(node => node.head && node.to.size);
    const silent = () => channels().filter(node => !(loudness(node) > 0)).length;
    let engineAlone;
    class AudioContext {
      sampleRate = 48000; currentTime = 0; state = 'running'; destination = speakers;
      audioWorklet = {addModule: async () => {}};
      createGain() {
        if (channels().length === 1) engineAlone ??= silent(); // Master stands, and the game adds its first channel
        const node = new SoundNode(); gains.push(node); return node;
      }
      createChannelSplitter() { return new SoundNode(); }
      createChannelMerger() { return new SoundNode(); }
      createBufferSource() { return Object.assign(new SoundNode(), {start() {}, stop() {}}); }
      createBuffer(channels, length) { return {length, copyToChannel() {}, getChannelData: () => new Float32Array(length)}; }
    }
    // The canvas has no size on purpose. On a change of size the engine's browser loop takes
    // any display for its own (DisplayServerWeb), and this run uses the headless one.
    class HTMLCanvasElement extends EventTarget { id = 'canvas'; style = {}; tabIndex = 0; width = 0; height = 0; focus() {} }
    const canvas = new HTMLCanvasElement();
    const element = () => Object.assign(new EventTarget(), {style: {}, setAttribute() {}, appendChild() {}, focus() {}});
    Object.assign(globalThis, {
      window: globalThis, AudioContext, AudioWorkletNode: SoundNode, HTMLCanvasElement,
      document: Object.assign(element(), {getElementsByTagName: () => [canvas], getElementById: () => canvas,
        querySelector: () => canvas, createElement: element, head: element(), body: element()}),
      location: {href: 'http://localhost/'}, isSecureContext: true, devicePixelRatio: 1,
      addEventListener() {}, removeEventListener() {}, setInterval() {}, requestAnimationFrame() {}, // more frames add no channel
      alert: text => errors.push(text),
      AbramsWebHost: {attach: () => true, send: () => true, take: () => '', takeFrame: () => null, reportFailure() {}, close() {}},
      fetch: async file => new Response(readFileSync(join(folder, file)),
        {headers: {'content-type': file.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream'}}),
    });
    vm.runInThisContext(readFileSync(join(folder, 'index.js'), 'utf8'), {filename: 'index.js'});
    await new globalThis.Engine({
      canvas, executable: 'index', persistentPaths: [], canvasResizePolicy: 0, focusCanvas: false,
      args: ['--display-driver', 'headless'], onPrint() {},
      onPrintError: (...text) => { if (text.join(' ').includes('ERROR')) errors.push(text.join(' ')); },
    }).startGame();
    assert.deepEqual(errors, []);
    assert.equal(engineAlone, 0, 'control: the engine alone reaches the speakers in this stand-in');
    assert.ok(channels().length > 1, 'the game adds its own channel');
    assert.equal(silent(), 0, `${silent()} of ${channels().length} channels are cut off from the speakers or muted`);
  });
