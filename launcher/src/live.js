'use strict';
// T-643: the launcher updates itself from the game's repository, a few changed files at a time, and never needs the
// whole installer again unless Electron itself changes.
//
// launcher/live.json on master lists the launcher's own files with their SHA-256 (tools/live_manifest.js writes it). A
// newer version is fetched file by file over HTTPS into <data>/live/<version>, every file checked against the list;
// what has not changed is copied from the version that runs. boot.js starts the newest one that is whole. A version
// that fails to come up twice is put aside and the one before it runs again.
// Trust: the same as the game's own, which the launcher already downloads from this repository and starts.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const MANIFEST = 'live.json';
const MAX_FILE = 12 * 1024 * 1024;
const MAX_STARTS = 2;
// News, its pictures and the social clips are read live (src/news.js): posting one does not make a new launcher.
const SKIP = [/^assets\/(news|shorts|guide|media)\//, /^assets\/.*\.txt$/i];
const ROOTS = ['boot.js', 'main.js', 'preload.js', 'config.json', 'package.json', 'src', 'renderer', 'assets', 'build/icon.png'];

const sha256 = (buf) => crypto.createHash('sha256').update(buf).digest('hex');
const readJson = (f) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')); } catch (_) { return null; } };
const versionOf = (root) => (readJson(path.join(root, 'package.json')) || {}).version || '0.0.0';
const safe = (p) => typeof p === 'string' && /^[\w\-./]+$/.test(p) && !p.startsWith('/') && !p.split('/').some((s) => s === '..' || s === '.' || s === '');
const isVersion = (v) => typeof v === 'string' && /^\d+\.\d+\.\d+$/.test(v);

/** -1, 0 or 1 for two "a.b.c" versions. */
function compare(a, b) {
  const x = String(a).split('.').map(Number); const y = String(b).split('.').map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0) ? 1 : -1;
  return 0;
}

/** The launcher's own files under root, with / between folders. */
function listFiles(root) {
  const out = [];
  const walk = (rel) => {
    const full = path.join(root, rel);
    const st = fs.statSync(full, { throwIfNoEntry: false });
    if (!st) return;
    if (st.isDirectory()) { for (const n of fs.readdirSync(full).sort()) walk(rel + '/' + n); return; }
    if (!SKIP.some((re) => re.test(rel))) out.push(rel);
  };
  ROOTS.forEach(walk);
  return out.sort();
}

/** Text is stored with LF in the repository: the same bytes are hashed on every machine. */
function bytesOf(file) {
  const buf = fs.readFileSync(file);
  return /\.(js|json|html|css|svg)$/i.test(file) ? Buffer.from(buf.toString('utf8').replace(/\r\n/g, '\n'), 'utf8') : buf;
}

function manifest(root) {
  const pkg = readJson(path.join(root, 'package.json'));
  const files = {};
  for (const f of listFiles(root)) { const b = bytesOf(path.join(root, f)); files[f] = { sha256: sha256(b), size: b.length }; }
  return { format: 1, version: pkg.version, electron: Number(String(pkg.devDependencies.electron).replace(/^\D*/, '').split('.')[0]), files };
}

const stateFile = (dataDir) => path.join(dataDir, 'live', 'state.json');
const readState = (dataDir) => ({ version: null, starts: 0, bad: [], ...(readJson(stateFile(dataDir)) || {}) });
function writeState(dataDir, st) {
  fs.mkdirSync(path.dirname(stateFile(dataDir)), { recursive: true });
  fs.writeFileSync(stateFile(dataDir), JSON.stringify(st, null, 2));
}
const dirOf = (dataDir, v) => path.join(dataDir, 'live', v);

/** A downloaded version is whole when its list is there and every file has its size. */
function whole(root) {
  const m = readJson(path.join(root, MANIFEST));
  if (!m || !m.files || versionOf(root) !== m.version) return false;
  return Object.entries(m.files).every(([f, x]) => safe(f) && (fs.statSync(path.join(root, f), { throwIfNoEntry: false }) || {}).size === x.size);
}

/** What boot.js runs: { root, version, live }. Counts the start; confirm() clears the count once the window is up. */
function choose(dataDir, bundledRoot, electron) {
  const bundled = { root: bundledRoot, version: versionOf(bundledRoot), live: false };
  try {
    const st = readState(dataDir);
    if (!isVersion(st.version) || compare(st.version, bundled.version) <= 0 || st.bad.includes(st.version)) return bundled;
    const root = dirOf(dataDir, st.version);
    const m = readJson(path.join(root, MANIFEST));
    if (!whole(root) || (electron && m.electron > Number(String(electron).split('.')[0]))) return bundled;
    if (st.starts >= MAX_STARTS) { reject(dataDir, st.version, 'did not come up'); return bundled; }
    writeState(dataDir, { ...st, starts: st.starts + 1 });
    return { root, version: st.version, live: true };
  } catch (_) { return bundled; }
}

/** The running version has come up: it is good. */
function confirm(dataDir, version) {
  const st = readState(dataDir);
  if (st.version === version && st.starts) writeState(dataDir, { ...st, starts: 0 });
}

function reject(dataDir, version, why) {
  const st = readState(dataDir);
  writeState(dataDir, { ...st, version: null, starts: 0, bad: [...new Set([...st.bad, version])].slice(-20), why: `${version}: ${why}` });
}

class Live {
  /** base: https address of the repository's launcher folder. running: { root, version }. */
  constructor({ dataDir, base, running, electron, log = () => {}, fetchImpl }) {
    Object.assign(this, { dataDir, base, running, electron, log, fetchImpl: fetchImpl || fetch });
    this.ready = null;        // a version that is downloaded and waits for a restart
    this.needsInstaller = null;
    this.busy = null;
  }

  status() { return { version: this.running.version, ready: this.ready, needsInstaller: this.needsInstaller }; }

  async get(rel, limit) {
    const r = await this.fetchImpl(`${this.base}/${rel}`, { cache: 'no-store', redirect: 'follow', headers: { 'User-Agent': 'game-launcher' } });
    if (!r.ok) throw new Error(`${rel}: HTTP ${r.status}`);
    const buf = Buffer.from(await r.arrayBuffer());
    if (buf.length > limit) throw new Error(`${rel}: too large`);
    return buf;
  }

  /** Looks for a newer launcher and brings it in. Returns status(). One at a time; a failure is logged and tried again later. */
  update() {
    if (!this.busy) this.busy = this._update().catch((e) => { this.log('launcher update: ' + e.message); return this.status(); }).finally(() => { this.busy = null; });
    return this.busy;
  }

  async _update() {
    const m = JSON.parse((await this.get(MANIFEST, 1024 * 1024)).toString('utf8'));
    if (m.format !== 1 || !isVersion(m.version) || !m.files || typeof m.files !== 'object') throw new Error('unreadable list');
    const names = Object.keys(m.files);
    if (!names.every(safe) || !names.includes('main.js') || !names.includes('package.json')) throw new Error('unreadable list');
    if (compare(m.version, this.running.version) <= 0) { this.needsInstaller = null; return this.status(); }
    if (this.electron && m.electron > Number(String(this.electron).split('.')[0])) { this.needsInstaller = m.version; return this.status(); }
    const st = readState(this.dataDir);
    if (st.bad.includes(m.version)) return this.status();
    const dest = dirOf(this.dataDir, m.version);
    if (!whole(dest)) await this.bring(m, dest);
    if (st.version !== m.version) writeState(this.dataDir, { ...st, version: m.version, starts: 0 });
    this.ready = m.version;
    this.tidy(m.version);
    return this.status();
  }

  async bring(m, dest) {
    const tmp = dest + '.part';
    fs.rmSync(tmp, { recursive: true, force: true });
    let fetched = 0; let bytes = 0;
    for (const [f, want] of Object.entries(m.files)) {
      if (!(want.size >= 0 && want.size <= MAX_FILE) || !/^[0-9a-f]{64}$/.test(want.sha256)) throw new Error(`${f}: unreadable row`);
      const here = path.join(this.running.root, f);
      let buf = fs.existsSync(here) ? bytesOf(here) : null;
      if (!buf || sha256(buf) !== want.sha256) { buf = await this.get(f, MAX_FILE); fetched++; bytes += buf.length; }
      if (buf.length !== want.size || sha256(buf) !== want.sha256) throw new Error(`${f} does not match the list (a new version may still be on its way out)`);
      const to = path.join(tmp, f);
      fs.mkdirSync(path.dirname(to), { recursive: true });
      fs.writeFileSync(to, buf);
    }
    for (const f of ['feed.json', 'guide.json']) {   // what shows before the live copies arrive
      const here = path.join(this.running.root, f);
      if (fs.existsSync(here)) fs.writeFileSync(path.join(tmp, f), fs.readFileSync(here));
    }
    fs.writeFileSync(path.join(tmp, MANIFEST), JSON.stringify(m));
    fs.rmSync(dest, { recursive: true, force: true });
    fs.renameSync(tmp, dest);
    this.log(`launcher ${m.version} is ready: ${fetched} files, ${(bytes / 1024).toFixed(0)} KB`);
  }

  /** Keeps the version that runs and the one that waits. */
  tidy(next) {
    const dir = path.join(this.dataDir, 'live');
    for (const n of fs.readdirSync(dir)) {
      if (!/^\d+\.\d+\.\d+(\.part)?$/.test(n) || n === next || path.join(dir, n) === path.resolve(this.running.root)) continue;
      try { fs.rmSync(path.join(dir, n), { recursive: true, force: true }); } catch (_) { /* in use: next time */ }
    }
  }
}

module.exports = { Live, MANIFEST, manifest, listFiles, compare, choose, confirm, reject, versionOf, whole, safe, sha256, readState };
