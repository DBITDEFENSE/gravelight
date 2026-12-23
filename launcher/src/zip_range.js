'use strict';
// One file out of a big zip on a web server, without downloading the rest of it.
// A zip keeps its table of contents at the end, so three small HTTP Range requests find the file, and a fourth fetches
// only its bytes. They are inflated on the way to the disk and checked against the size and the CRC-32 the zip states,
// and against a pinned SHA-256 when the caller has one. Nothing is left at `dest` unless every check passed.
// The engine's release templates are the reason: 45 to 125 MB out of a 1.2 GB archive.
const fs = require('fs');
const zlib = require('zlib');
const crypto = require('crypto');
const { pipeline } = require('stream/promises');
const { removeFile } = require('./files');

const EOCD = 0x06054b50;          // end of central directory
const EOCD64_LOCATOR = 0x07064b50;
const EOCD64 = 0x06064b50;
const CENTRAL = 0x02014b50;
const LOCAL = 0x04034b50;
const TAIL = 65535 + 22 + 20 + 56; // the longest comment, the end record, and the two ZIP64 records before it
const MAX_DIRECTORY = 32 * 1048576;

/** An Error with a code: no_ranges, http, network, not_zip, no_entry, unsupported, corrupt, checksum. */
function zipError(code, message) {
  const e = new Error(message);
  e.code = code;
  return e;
}

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

/**
 * The bytes start..end (inclusive) of url as { res, total }. A server that ignores Range answers 200 with the whole
 * file: that is refused at once (its body is never read), because "the whole file" is what this module exists to avoid.
 */
async function openRange(url, start, end, { signal, fetchImpl = fetch } = {}) {
  let res;
  try {
    res = await fetchImpl(url, { signal, redirect: 'follow', headers: { Range: `bytes=${start}-${end}`, 'User-Agent': 'game-launcher', 'Accept-Encoding': 'identity' } });
  } catch (e) {
    throw zipError('network', `Could not reach the download server (${(e.cause && e.cause.code) || e.message}).`);
  }
  const drop = () => { try { res.body && res.body.cancel().catch(() => {}); } catch (_) { /* already closed */ } };
  if (res.status === 200) { drop(); throw zipError('no_ranges', 'The download server does not offer partial downloads.'); }
  if (res.status !== 206) { drop(); throw zipError('http', `The download server answered ${res.status}.`); }
  const m = /^bytes (\d+)-(\d+)\/(\d+)$/.exec(res.headers.get('content-range') || '');
  if (!m || Number(m[1]) !== start || Number(m[2]) > end) { drop(); throw zipError('no_ranges', 'The download server sent a different part of the file than the one asked for.'); }
  return { res, total: Number(m[3]) };
}

/**
 * Yields the bytes start..end. A connection that drops or stalls is opened again from the byte it stopped at, so a
 * weak line does not throw away what already arrived. `retries` counts failures in a row without any progress.
 */
async function* readRange(url, start, end, { signal, fetchImpl, retries = 4, stallMs = 45000, retryDelayMs = 800 } = {}) {
  let pos = start;
  let left = retries;
  while (pos <= end) {
    const ctrl = new AbortController();
    const abort = () => ctrl.abort();
    if (signal) { if (signal.aborted) abort(); else signal.addEventListener('abort', abort, { once: true }); }
    let timer = setTimeout(abort, stallMs);
    try {
      const { res } = await openRange(url, pos, end, { signal: ctrl.signal, fetchImpl });
      for await (const chunk of res.body) {
        clearTimeout(timer);
        const b = Buffer.from(chunk.buffer, chunk.byteOffset, chunk.byteLength);
        if (pos + b.length > end + 1) throw zipError('corrupt', 'The download server sent more than was asked for.');
        pos += b.length;
        left = retries;
        yield b;
        timer = setTimeout(abort, stallMs);
      }
      if (pos <= end) throw zipError('network', 'The connection closed early.');
    } catch (e) {
      if (signal && signal.aborted) throw e;
      const again = !e.code || e.code === 'network' || (e.code === 'http' && / 5\d\d\./.test(e.message)) || e.name === 'AbortError';
      if (!again || left-- <= 0) throw e.code ? e : zipError('network', `The download stopped (${(e.cause && e.cause.code) || e.message}).`);
      await wait(retryDelayMs * (retries - left));
    } finally {
      clearTimeout(timer);
      if (signal) signal.removeEventListener('abort', abort);
      ctrl.abort(); // closes the connection when the reader stopped early
    }
  }
}

async function readBytes(url, start, end, opts) {
  const parts = [];
  for await (const b of readRange(url, start, end, opts)) parts.push(b);
  return Buffer.concat(parts);
}

/** The zip's table of contents: { total, entries: [{ name, method, flags, crc, compressedSize, size, offset }] }. */
async function readDirectory(url, opts = {}) {
  // The size first, with an ordinary range: some file servers do not know the "last N bytes" form.
  const probe = await openRange(url, 0, 0, opts);
  const total = probe.total;
  try { await probe.res.arrayBuffer(); } catch (_) { /* one byte, not needed */ }
  if (total < 22) throw zipError('not_zip', 'The download is not a zip archive.');
  const tailStart = Math.max(0, total - TAIL);
  const tail = await readBytes(url, tailStart, total - 1, opts);
  let at = -1;
  for (let i = tail.length - 22; i >= 0; i--) {
    if (tail.readUInt32LE(i) === EOCD && i + 22 + tail.readUInt16LE(i + 20) === tail.length) { at = i; break; }
  }
  if (at < 0) throw zipError('not_zip', 'The download is not a zip archive (no table of contents).');
  let count = tail.readUInt16LE(at + 10);
  let size = tail.readUInt32LE(at + 12);
  let offset = tail.readUInt32LE(at + 16);
  if (count === 0xffff || size === 0xffffffff || offset === 0xffffffff) {
    const l = at - 20;
    if (l < 0 || tail.readUInt32LE(l) !== EOCD64_LOCATOR) throw zipError('not_zip', 'The zip archive is damaged (large-file record missing).');
    const pos = Number(tail.readBigUInt64LE(l + 8));
    const rec = pos >= tailStart ? tail.subarray(pos - tailStart, pos - tailStart + 56) : await readBytes(url, pos, pos + 55, opts);
    if (rec.length < 56 || rec.readUInt32LE(0) !== EOCD64) throw zipError('not_zip', 'The zip archive is damaged (large-file record).');
    count = Number(rec.readBigUInt64LE(32));
    size = Number(rec.readBigUInt64LE(40));
    offset = Number(rec.readBigUInt64LE(48));
  }
  if (size > MAX_DIRECTORY || offset + size > total) throw zipError('not_zip', 'The zip archive is damaged (table of contents out of range).');
  const dir = offset >= tailStart ? tail.subarray(offset - tailStart, offset - tailStart + size)
    : size ? await readBytes(url, offset, offset + size - 1, opts) : Buffer.alloc(0);
  const entries = [];
  let p = 0;
  for (let i = 0; i < count; i++) {
    if (p + 46 > dir.length || dir.readUInt32LE(p) !== CENTRAL) throw zipError('not_zip', 'The zip archive is damaged (table of contents).');
    const nameLen = dir.readUInt16LE(p + 28); const extraLen = dir.readUInt16LE(p + 30); const commentLen = dir.readUInt16LE(p + 32);
    const e = {
      name: dir.toString('utf8', p + 46, p + 46 + nameLen),
      flags: dir.readUInt16LE(p + 8), method: dir.readUInt16LE(p + 10), crc: dir.readUInt32LE(p + 16),
      compressedSize: dir.readUInt32LE(p + 20), size: dir.readUInt32LE(p + 24), offset: dir.readUInt32LE(p + 42),
    };
    // sizes past 4 GB live in the ZIP64 extra field, in this order, only the ones that did not fit
    for (let x = p + 46 + nameLen, stop = x + extraLen; x + 4 <= stop;) {
      const id = dir.readUInt16LE(x); const len = dir.readUInt16LE(x + 2);
      if (id === 1) {
        let q = x + 4;
        for (const k of ['size', 'compressedSize', 'offset']) if (e[k] === 0xffffffff && q + 8 <= x + 4 + len) { e[k] = Number(dir.readBigUInt64LE(q)); q += 8; }
      }
      x += 4 + len;
    }
    entries.push(e);
    p += 46 + nameLen + extraLen + commentLen;
  }
  return { total, entries };
}

/**
 * Writes the entry `name` of the zip at url to dest. Resolves { size, sha256 }.
 * opts: sha256 (pinned hex digest), signal, onProgress(got, total in compressed bytes), fetchImpl, retries, stallMs.
 */
async function extractEntry(url, name, dest, opts = {}) {
  const { total, entries } = await readDirectory(url, opts);
  const e = entries.find((x) => x.name === name);
  if (!e) throw zipError('no_entry', `The archive does not contain ${name}.`);
  if (e.flags & 1) throw zipError('unsupported', `${name} is encrypted in the archive.`);
  if (e.method !== 0 && e.method !== 8) throw zipError('unsupported', `${name} is packed in a way this launcher cannot read (method ${e.method}).`);
  // the local header repeats the name and has its own extra field: its lengths say where the data starts
  const head = await readBytes(url, e.offset, e.offset + 29, opts);
  if (head.length < 30 || head.readUInt32LE(0) !== LOCAL) throw zipError('corrupt', 'The archive is damaged (file header).');
  const start = e.offset + 30 + head.readUInt16LE(26) + head.readUInt16LE(28);
  if (start + e.compressedSize > total) throw zipError('corrupt', 'The archive is damaged (file data out of range).');

  const tmp = `${dest}.part`;
  const sha = crypto.createHash('sha256');
  let crc = 0; let size = 0; let got = 0;
  const packed = async function* packed() {
    if (!e.compressedSize) return;
    for await (const b of readRange(url, start, start + e.compressedSize - 1, opts)) {
      got += b.length;
      if (opts.onProgress) opts.onProgress(got, e.compressedSize);
      yield b;
    }
  };
  const checked = async function* checked(source) {
    for await (const b of source) {
      size += b.length;
      if (size > e.size) throw zipError('corrupt', `${name} unpacks to more than the archive says.`);
      crc = zlib.crc32(b, crc);
      sha.update(b);
      yield b;
    }
  };
  try {
    await pipeline([packed, ...(e.method === 8 ? [zlib.createInflateRaw()] : []), checked, fs.createWriteStream(tmp)]);
    if (size !== e.size) throw zipError('corrupt', `${name} is incomplete (${size} of ${e.size} bytes).`);
    if ((crc >>> 0) !== e.crc) throw zipError('checksum', `${name} arrived damaged (checksum).`);
    const digest = sha.digest('hex');
    if (opts.sha256 && digest !== String(opts.sha256).toLowerCase()) throw zipError('checksum', `${name} is not the file this launcher expects (checksum).`);
    fs.renameSync(tmp, dest);
    return { size, sha256: digest };
  } catch (err) {
    removeFile(tmp);
    if (/^Z_/.test(err.code || '')) throw zipError('corrupt', `${name} arrived damaged (it does not unpack).`);
    throw err;
  }
}

module.exports = { readDirectory, extractEntry, readRange, readBytes };
