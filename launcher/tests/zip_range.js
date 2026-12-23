'use strict';
// The range reader against a real web server on this computer and small zips made here.
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { makeZip, serve } = require('./helpers');
const { readDirectory, extractEntry } = require('../src/zip_range');

const noise = crypto.randomBytes(300000);              // does not shrink: many chunks on the wire
const text = Buffer.from('the dead keep count\n'.repeat(4000));
const zip = makeZip([
  { name: 'templates/big.bin', data: noise }, { name: 'templates/text.txt', data: text },
  { name: 'templates/plain.txt', data: 'stored as it is', stored: true }, { name: 'templates/empty', data: '', stored: true },
  { name: 'templates/wrong.txt', data: 'not what the archive promised', crc: 12345 },
  { name: 'templates/last.bin', data: crypto.randomBytes(200000) },
]);
const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');
let web; let dir;
test.before(async () => { web = await serve({ '/a.zip': zip, '/text.txt': text }); dir = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-zip-')); });
test.after(async () => { await web.close(); fs.rmSync(dir, { recursive: true, force: true }); });
test.beforeEach(() => { for (const k of Object.keys(web.opts)) delete web.opts[k]; web.sent = 0; });
const get = (name, opts = {}) => extractEntry(`${web.url}/a.zip`, `templates/${name}`, path.join(dir, 'out'), { retryDelayMs: 1, ...opts });
const nothingLeft = () => assert.deepEqual(fs.readdirSync(dir), [], 'no file and no .part stays behind');

test('reads the table of contents and one file, not the archive', async () => {
  const { entries, total } = await readDirectory(`${web.url}/a.zip`);
  assert.equal(total, zip.length);
  assert.deepEqual(entries.map((e) => e.name.split('/')[1]), ['big.bin', 'text.txt', 'plain.txt', 'empty', 'wrong.txt', 'last.bin']);
  web.sent = 0;
  for (const [name, want] of [['text.txt', text], ['plain.txt', Buffer.from('stored as it is')], ['empty', Buffer.alloc(0)]]) {
    const r = await get(name, { sha256: sha(want).toUpperCase() });
    assert.deepEqual(r, { size: want.length, sha256: sha(want) });
    assert.ok(fs.readFileSync(path.join(dir, 'out')).equals(want), name);
  }
  assert.ok(web.sent < zip.length, `${web.sent} bytes sent for three small files of a ${zip.length} byte archive`);
  fs.rmSync(path.join(dir, 'out'));
});

test('large-file (ZIP64) records', async () => {
  web.files['/b.zip'] = makeZip([{ name: 'first', data: noise, zip64: true }, { name: 'second', data: text, zip64: true }]);
  await extractEntry(`${web.url}/b.zip`, 'second', path.join(dir, 'out'));
  assert.ok(fs.readFileSync(path.join(dir, 'out')).equals(text));
  fs.rmSync(path.join(dir, 'out'));
});

test('a damaged file, a wrong pin and a missing entry are refused and leave nothing', async () => {
  await assert.rejects(get('wrong.txt'), { code: 'checksum' });
  await assert.rejects(get('text.txt', { sha256: '0'.repeat(64) }), { code: 'checksum' });
  await assert.rejects(get('nope'), { code: 'no_entry' });
  const broken = Buffer.from(zip);
  broken.fill(7, 2000, 2100); // inside big.bin's data
  web.files['/broken.zip'] = broken;
  await assert.rejects(extractEntry(`${web.url}/broken.zip`, 'templates/big.bin', path.join(dir, 'out')), (e) => ['corrupt', 'checksum'].includes(e.code));
  await assert.rejects(readDirectory(`${web.url}/text.txt`), { code: 'not_zip' });
  nothingLeft();
});

test('a server without partial downloads is refused before the archive starts to flow', async () => {
  Object.assign(web.opts, { ranges: false, slowMs: 5 });
  await assert.rejects(get('text.txt'), { code: 'no_ranges' });
  await new Promise((r) => setTimeout(r, 200));
  assert.ok(web.sent < zip.length / 4, `${web.sent} of ${zip.length} bytes left the server`);
  nothingLeft();
});

test('errors of the server and an unreachable one', async () => {
  web.opts.status = 404;
  await assert.rejects(get('text.txt'), { code: 'http' });
  web.opts.status = 503;
  await assert.rejects(get('text.txt', { retries: 1 }), { code: 'http' });
  await assert.rejects(extractEntry('http://127.0.0.1:9/a.zip', 'x', path.join(dir, 'out'), { retries: 1, retryDelayMs: 1 }), { code: 'network' });
  nothingLeft();
});

test('a connection that breaks goes on where it stopped', async () => {
  Object.assign(web.opts, { cut: 3, cutAt: 40960 });
  const seen = [];
  await get('big.bin', { sha256: sha(noise), onProgress: (got) => seen.push(got) });
  assert.equal(web.opts.cut, 0, 'all three breaks happened');
  assert.ok(seen.every((n, i) => !i || n > seen[i - 1]), 'progress never goes back');
  assert.ok(web.sent < zip.length * 2, 'what had arrived was not fetched again');
  fs.rmSync(path.join(dir, 'out'));
});

test('cancel stops at once', async () => {
  web.opts.slowMs = 30;
  const ctrl = new AbortController();
  const t0 = Date.now();
  await assert.rejects(get('big.bin', { signal: ctrl.signal, onProgress: () => ctrl.abort() }));
  assert.ok(Date.now() - t0 < 2000);
  nothingLeft();
});

test('a stalled connection is given up and opened again', async () => {
  web.opts.slowMs = 400;
  await assert.rejects(get('big.bin', { stallMs: 100, retries: 1 }), { code: 'network' });
  nothingLeft();
});
