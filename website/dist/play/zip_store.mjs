// Recreate tools/package_setup.py's exact, uncompressed original-game ZIP.
// Source files are read by the browser and never sent to a server.
import { buildClaimCatalog } from './claim_catalog.mjs';
const MAX_ORIGINAL_BYTES = 1024 * 1024;
const text = new TextEncoder();
const DOS_TIME = (22 << 11) | (55 << 5) | (24 >> 1);
const DOS_DATE = ((2026 - 1980) << 9) | (9 << 5) | 26;
const CONFIG = '[dosbox]\nmachine=ega\nmemsize=16\n[cpu]\ncore=normal\ncputype=386\ncycles=fixed 3000\n[autoexec]\n@echo off\nc:\nABRAMS.COM EGA\n';
const CONTENT_SHA = 'c1821239d91a23883a44c4484ca13091479bf0c75347f01b8cb7b3a089565d05';

const crcTable = Uint32Array.from({ length: 256 }, (_, index) => {
  let value = index;
  for (let bit = 0; bit < 8; bit++) value = (value >>> 1) ^ (value & 1 ? 0xedb88320 : 0);
  return value >>> 0;
});

export function crc32(bytes) {
  let result = 0xffffffff;
  for (const byte of bytes) result = crcTable[(result ^ byte) & 255] ^ (result >>> 8);
  return (result ^ 0xffffffff) >>> 0;
}

export function sha256(bytes) {
  return crypto.subtle.digest('SHA-256', bytes).then(digest =>
    Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join(''));
}

export function buildStoredZip(entries) {
  const locals = [], central = [];
  let offset = 0;
  for (const [name, raw] of entries) {
    if (central.length >= 0xffff) throw new Error('Too many ZIP entries');
    const filename = text.encode(name);
    const data = raw instanceof Uint8Array ? raw : new Uint8Array(raw);
    if (!filename.length || filename.length > 65535 || data.length >= 0xffffffff)
      throw new Error('Invalid ZIP entry');
    const checksum = crc32(data);
    const local = new Uint8Array(30 + filename.length);
    const l = new DataView(local.buffer);
    l.setUint32(0, 0x04034b50, true);
    l.setUint16(4, 20, true);
    l.setUint16(10, DOS_TIME, true);
    l.setUint16(12, DOS_DATE, true);
    l.setUint32(14, checksum, true);
    l.setUint32(18, data.length, true);
    l.setUint32(22, data.length, true);
    l.setUint16(26, filename.length, true);
    local.set(filename, 30);
    locals.push(local, data);

    const record = new Uint8Array(46 + filename.length);
    const c = new DataView(record.buffer);
    c.setUint32(0, 0x02014b50, true);
    c.setUint16(4, (3 << 8) | 20, true);
    c.setUint16(6, 20, true);
    c.setUint16(12, DOS_TIME, true);
    c.setUint16(14, DOS_DATE, true);
    c.setUint32(16, checksum, true);
    c.setUint32(20, data.length, true);
    c.setUint32(24, data.length, true);
    c.setUint16(28, filename.length, true);
    c.setUint32(38, 0o600 << 16, true);
    c.setUint32(42, offset, true);
    record.set(filename, 46);
    central.push(record);
    offset += local.length + data.length;
    if (offset >= 0xffffffff) throw new Error('ZIP is too large');
  }
  const centralSize = central.reduce((sum, part) => sum + part.length, 0);
  if (centralSize >= 0xffffffff) throw new Error('ZIP is too large');
  const end = new Uint8Array(22);
  const e = new DataView(end.buffer);
  e.setUint32(0, 0x06054b50, true);
  e.setUint16(8, central.length, true);
  e.setUint16(10, central.length, true);
  e.setUint32(12, centralSize, true);
  e.setUint32(16, offset, true);
  const zip = new Uint8Array(offset + centralSize + end.length);
  let cursor = 0;
  for (const part of [...locals, ...central, end]) {
    zip.set(part, cursor);
    cursor += part.length;
  }
  return zip;
}

export async function packOriginals(files, manifest, progress = () => {}) {
  if (!manifest || manifest.schema !== 1 || !Array.isArray(manifest.files) ||
      manifest.files.length !== 68)
    throw new Error('Unsupported original PC manifest');
  const names = new Set();
  for (const row of manifest.files) {
    if (!row || typeof row.name !== 'string' || !/^[A-Z0-9_]{1,8}(\.[A-Z0-9_]{1,3})?$/.test(row.name) || row.name === 'DOSBOX.CONF' ||
        names.has(row.name) || typeof row.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(row.sha256) ||
        (row.bytes !== undefined && (!Number.isSafeInteger(row.bytes) || row.bytes < 0 || row.bytes > MAX_ORIGINAL_BYTES)))
      throw new Error('Invalid original PC manifest entry');
    names.add(row.name);
  }
  if (files.length === 1 && /\.zip$/i.test(files[0].name)) files = await gameArchive(files[0], names);
  const selected = new Map();
  for (const file of files) {
    const path = file.webkitRelativePath || file.name;
    if (typeof path !== 'string' || path.includes('\\')) continue;
    const parts = path.split('/');
    if (parts.length > 2 || parts.some(part => !part || part === '.' || part === '..')) continue;
    const name = parts.at(-1).toUpperCase();
    // Only required DOS basenames participate. Unrelated folder extras are
    // ignored without reading their contents, as in the desktop importer.
    if (!names.has(name)) continue;
    if (selected.has(name)) throw new Error(`Ambiguous original filename: ${name}`);
    selected.set(name, file);
  }
  // Bound every selected required file before reading even the first one.
  for (const record of manifest.files) {
    const file = selected.get(record.name);
    if (!file) throw new Error(`Missing original PC file: ${record.name}`);
    if (!Number.isSafeInteger(file.size) || file.size < 0 || file.size > MAX_ORIGINAL_BYTES ||
        (record.bytes !== undefined && file.size !== record.bytes))
      throw new Error(`Wrong size for original PC file: ${record.name}`);
  }
  const entries = [];
  const originalBytes = new Map();
  for (const record of manifest.files) {
    const file = selected.get(record.name.toUpperCase());
    if (!file) throw new Error(`Missing original PC file: ${record.name}`);
    const bytes = new Uint8Array(await file.arrayBuffer());
    if (bytes.byteLength !== file.size || await sha256(bytes) !== record.sha256)
      throw new Error(`Unsupported or changed original PC file: ${record.name}`);
    entries.push([record.name, bytes]);
    originalBytes.set(record.name.toUpperCase(), bytes);
    if (entries.length < manifest.files.length) progress(entries.length, manifest.files.length);
  }
  entries.push(['dosbox.conf', text.encode(CONFIG)]);
  const zip = buildStoredZip(entries);
  if (await sha256(zip) !== CONTENT_SHA)
    throw new Error('Original-game ZIP did not match the pinned content');
  const catalog = buildClaimCatalog(originalBytes);
  progress(manifest.files.length, manifest.files.length);
  return { zip, catalog, originalBytes };
}

// Read only requested members in memory. Never turn archive paths into disk paths.
export async function gameArchive(file, required) {
  const invalid = () => { throw new Error('Choose a valid, unencrypted ZIP with stored or deflated files.'); };
  if (!Number.isSafeInteger(file.size) || file.size < 22 || file.size > 32 * 1024 * 1024) invalid();
  const bytes = new Uint8Array(await file.arrayBuffer());
  if (bytes.length !== file.size) invalid();
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
  const u16 = i => view.getUint16(i, true), u32 = i => view.getUint32(i, true);
  let end = bytes.length - 22;
  const floor = Math.max(0, end - 65535);
  while (end >= floor && (u32(end) !== 0x06054b50 || end + 22 + u16(end + 20) !== bytes.length)) end--;
  if (end < floor || u32(end + 4) || u16(end + 8) !== u16(end + 10) || u16(end + 10) > 2048) invalid();
  const central = u32(end + 16);
  if (central + u32(end + 12) !== end) invalid();
  let at = central, folder, total = 0;
  const decoder = new TextDecoder(), selected = new Map();
  for (let i = 0; i < u16(end + 10); i++) {
    if (at + 46 > end || u32(at) !== 0x02014b50 || u16(at + 34)) invalid();
    const flags = u16(at + 8), method = u16(at + 10), crc = u32(at + 16);
    const length = u32(at + 20), size = u32(at + 24), n = u16(at + 28);
    const local = u32(at + 42), mode = u16(at + 40) & 0xf000;
    const raw = bytes.subarray(at + 46, at + 46 + n);
    at += 46 + n + u16(at + 30) + u16(at + 32);
    if (at > end || !n || n > 1024) invalid();
    const path = decoder.decode(raw).replaceAll('\\', '/');
    const parts = path.split('/'), name = parts.pop().toUpperCase();
    if (parts.includes('__MACOSX') || !name || name.startsWith('._')) continue;
    if (required ? !required.has(name) : !/\.(MD|BIN|GEN|ROM)$/.test(name)) continue;
    if (path.includes(':') || path.includes('\0') || parts.some(p => !p || p === '.' || p === '..') ||
        (mode && mode !== 0x8000) || flags & 1 || ![0, 8].includes(method) || size > MAX_ORIGINAL_BYTES ||
        (total += size) > 4 * MAX_ORIGINAL_BYTES || local + 30 > central || u32(local) !== 0x04034b50 ||
        u16(local + 6) !== flags || u16(local + 8) !== method || u16(local + 26) !== n ||
        raw.some((b, j) => bytes[local + 30 + j] !== b)) invalid();
    const start = local + 30 + n + u16(local + 28);
    if (start + length > central || (!method && length !== size)) invalid();
    if (selected.has(name) || (folder !== undefined && folder !== parts.join('/')))
      throw new Error('Choose a ZIP containing one copy of the game.');
    folder = parts.join('/');
    selected.set(name, {name, size, async arrayBuffer() {
      const compressed = bytes.subarray(start, start + length);
      if (!method) {
        if (crc32(compressed) !== crc) invalid();
        return compressed.slice().buffer;
      }
      const output = new Uint8Array(size);
      const reader = new Blob([compressed]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
      let used = 0;
      try {
        while (true) {
          const {value, done} = await reader.read();
          if (done) break;
          if (used + value.length > size) invalid();
          output.set(value, used);
          used += value.length;
        }
      } finally { await reader.cancel().catch(() => {}); }
      if (used !== size || crc32(output) !== crc) invalid();
      return output.buffer;
    }});
  }
  if (at !== end) invalid();
  if (!required && selected.size !== 1) throw new Error('Choose a ZIP containing one Genesis ROM.');
  return [...selected.values()];
}
