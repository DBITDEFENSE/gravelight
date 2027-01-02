'use strict';
// T-643: news, the social page and the guide come straight from master, whether or not the game is installed or up to
// date: launcher/feed.json, launcher/guide.json and the pictures under launcher/assets, over HTTPS, kept in a small
// cache. Offline the last copy shows, and before that the one the launcher was built with.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const PICTURE = /^launcher\/assets\/[\w\-./]+\.(png|jpe?g|webp|gif)$/i;
const MAX_PICTURE = 8 * 1024 * 1024;
const MAX_JSON = 1024 * 1024;
const MAX_CACHE = 160 * 1024 * 1024;
const LISTS = { 'feed.json': (f) => f && Array.isArray(f.news), 'guide.json': (g) => g && Array.isArray(g.chapters) };

class News {
  /** base: https address of the repository's root at master (…/master). */
  constructor({ dataDir, base, log = () => {}, fetchImpl }) {
    Object.assign(this, { dir: path.join(dataDir, 'cache'), base, log, fetchImpl: fetchImpl || fetch });
    this.text = {};
    this.going = new Map();
  }

  file(name) { return path.join(this.dir, name); }

  /** The last good copy of a list, or null. */
  cached(name) {
    try { const v = JSON.parse(this.text[name] || fs.readFileSync(this.file(name), 'utf8')); return LISTS[name](v) ? v : null; } catch (_) { return null; }
  }

  /** Fetches a list. Returns true when it changed. */
  async refresh(name) {
    try {
      const r = await this.fetchImpl(`${this.base}/launcher/${name}`, { cache: 'no-store', headers: { 'User-Agent': 'game-launcher' } });
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      const text = await r.text();
      if (text.length > MAX_JSON || !LISTS[name](JSON.parse(text))) throw new Error('not a list');
      let before = this.text[name];
      if (before === undefined) { try { before = fs.readFileSync(this.file(name), 'utf8'); } catch (_) { before = null; } }
      this.text[name] = text;
      if (before === text) return false;
      fs.mkdirSync(this.dir, { recursive: true });
      fs.writeFileSync(this.file(name), text);
      return true;
    } catch (e) { this.log(`${name}: ${e.message}`); return false; }
  }

  static isPicture(rel) { return PICTURE.test(rel) && !rel.split('/').includes('..'); }

  /** The path of a picture from master, fetched once; null when it cannot be had. */
  async picture(rel) {
    if (!News.isPicture(rel)) return null;
    const to = path.join(this.dir, 'img', crypto.createHash('sha1').update(rel).digest('hex') + path.extname(rel).toLowerCase());
    if (fs.existsSync(to)) return to;
    if (!this.going.has(rel)) this.going.set(rel, this.bring(rel, to).catch((e) => { this.log(`${rel}: ${e.message}`); return null; }).finally(() => this.going.delete(rel)));
    return this.going.get(rel);
  }

  async bring(rel, to) {
    const r = await this.fetchImpl(`${this.base}/${rel}`, { headers: { 'User-Agent': 'game-launcher' } });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const buf = Buffer.from(await r.arrayBuffer());
    if (buf.length > MAX_PICTURE) throw new Error('too large');
    const head = buf.subarray(0, 12).toString('latin1');
    if (!head.startsWith('\xff\xd8') && !head.startsWith('\x89PNG') && !head.startsWith('GIF8') && head.slice(8) !== 'WEBP') throw new Error('not a picture');
    fs.mkdirSync(path.dirname(to), { recursive: true });
    fs.writeFileSync(to + '.part', buf);
    fs.renameSync(to + '.part', to);
    this.trim(path.dirname(to));
    return to;
  }

  /** The oldest pictures go once the cache is over its size. */
  trim(dir) {
    const all = fs.readdirSync(dir).map((n) => { const f = path.join(dir, n); const s = fs.statSync(f); return { f, size: s.size, t: s.mtimeMs }; }).sort((a, b) => b.t - a.t);
    let sum = 0;
    for (const x of all) { sum += x.size; if (sum > MAX_CACHE) { try { fs.rmSync(x.f); } catch (_) { /* in use */ } } }
  }
}

module.exports = { News };
