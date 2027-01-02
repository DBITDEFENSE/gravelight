'use strict';
// T-643: the launcher's own updates and the live news, against a small server on this machine.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const L = require('../src/live');
const { News } = require('../src/news');
const Feed = require('../renderer/feed');

const ROOT = path.join(__dirname, '..');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-live-'));
test.after(() => fs.rmSync(dir, { recursive: true, force: true }));

/** A copy of this launcher under a folder, as another version, with its list. */
function copyAs(name, version, change) {
  const to = path.join(dir, name);
  for (const f of L.listFiles(ROOT)) { fs.mkdirSync(path.dirname(path.join(to, f)), { recursive: true }); fs.copyFileSync(path.join(ROOT, f), path.join(to, f)); }
  for (const f of ['feed.json', 'guide.json']) fs.copyFileSync(path.join(ROOT, f), path.join(to, f));
  const pkg = JSON.parse(fs.readFileSync(path.join(to, 'package.json'), 'utf8')); pkg.version = version;
  if (change) change(to, pkg);
  fs.writeFileSync(path.join(to, 'package.json'), JSON.stringify(pkg, null, 2));
  fs.writeFileSync(path.join(to, 'live.json'), JSON.stringify(L.manifest(to)));
  return to;
}
async function serve(root, fn) {
  const asked = [];
  const s = http.createServer((q, r) => { asked.push(q.url); const f = path.join(root, decodeURIComponent(q.url)); if (!fs.existsSync(f)) { r.statusCode = 404; return r.end(); } r.end(fs.readFileSync(f)); });
  await new Promise((ok) => s.listen(0, '127.0.0.1', ok));
  try { await fn(`http://127.0.0.1:${s.address().port}`, asked); } finally { s.close(); }
}

test('live.json is up to date (raise the version in package.json, then: npm run live)', () => {
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(ROOT, 'live.json'), 'utf8')), L.manifest(ROOT));
});

test('versions compare by number, and a path never leaves its folder', () => {
  assert.equal(L.compare('1.10.0', '1.9.9'), 1); assert.equal(L.compare('1.6.0', '1.6.0'), 0); assert.equal(L.compare('1.6.0', '2.0.0'), -1);
  for (const bad of ['../x', '/x', 'a/../b', 'a//b', 'a\\b', './a', '']) assert.equal(L.safe(bad), false, bad);
  assert.ok(L.safe('renderer/app.js'));
});

test('a newer launcher comes in with only its changed files, starts next time, and stays once it has come up', async () => {
  const here = copyAs('v1', '9.0.0');
  const next = copyAs('v2', '9.1.0', (to) => fs.appendFileSync(path.join(to, 'renderer', 'app.js'), '\n// newer\n'));
  const data = path.join(dir, 'data-a');
  await serve(next, async (base, asked) => {
    const live = new L.Live({ dataDir: data, base, running: { root: here, version: '9.0.0' }, electron: '45.3.1' });
    const st = await live.update();
    assert.equal(st.ready, '9.1.0');
    assert.deepEqual(asked.sort(), ['/live.json', '/package.json', '/renderer/app.js'], 'nothing else is downloaded');
  });
  const pick = L.choose(data, here, '45.3.1');
  assert.equal(pick.version, '9.1.0'); assert.ok(pick.live);
  assert.match(fs.readFileSync(path.join(pick.root, 'renderer', 'app.js'), 'utf8'), /newer/);
  assert.ok(fs.existsSync(path.join(pick.root, 'feed.json')));
  L.confirm(data, '9.1.0');
  for (let i = 0; i < 5; i++) { assert.equal(L.choose(data, here, '45.3.1').version, '9.1.0'); L.confirm(data, '9.1.0'); }
});

test('a launcher that does not come up twice is put aside and never fetched again', async () => {
  const here = copyAs('v3', '9.0.0');
  const next = copyAs('v4', '9.2.0');
  const data = path.join(dir, 'data-b');
  await serve(next, async (base) => {
    const live = new L.Live({ dataDir: data, base, running: { root: here, version: '9.0.0' } });
    await live.update();
    assert.equal(L.choose(data, here).version, '9.2.0');
    assert.equal(L.choose(data, here).version, '9.2.0');
    assert.equal(L.choose(data, here).version, '9.0.0', 'the third start goes back');
    live.ready = null;
    assert.equal((await live.update()).ready, null);
    assert.equal(L.choose(data, here).version, '9.0.0');
  });
});

test('a file that does not match its list, a broken list and an older list change nothing', async () => {
  const here = copyAs('v5', '9.0.0');
  const next = copyAs('v6', '9.3.0', (to) => fs.appendFileSync(path.join(to, 'main.js'), '\n// a\n'));
  fs.appendFileSync(path.join(next, 'main.js'), '// changed after the list was written\n');
  const data = path.join(dir, 'data-c');
  const said = [];
  await serve(next, async (base) => {
    const live = new L.Live({ dataDir: data, base, running: { root: here, version: '9.0.0' }, log: (m) => said.push(m) });
    assert.equal((await live.update()).ready, null);
    fs.writeFileSync(path.join(next, 'live.json'), '{"format":1,"version":"9.9.9","files":{"../evil.js":{}}}');
    assert.equal((await live.update()).ready, null);
    fs.writeFileSync(path.join(next, 'live.json'), JSON.stringify({ ...L.manifest(here), version: '8.0.0' }));
    assert.equal((await live.update()).ready, null);
  });
  assert.match(said[0], /does not match/); assert.match(said[1], /unreadable/);
  assert.equal(L.choose(data, here).version, '9.0.0');
});

test('a launcher for a newer Electron asks for the full installer', async () => {
  const here = copyAs('v7', '9.0.0');
  const next = copyAs('v8', '10.0.0', (to, pkg) => { pkg.devDependencies.electron = '99.0.0'; });
  await serve(next, async (base) => {
    const live = new L.Live({ dataDir: path.join(dir, 'data-d'), base, running: { root: here, version: '9.0.0' }, electron: '45.3.1' });
    assert.deepEqual(await live.update(), { version: '9.0.0', ready: null, needsInstaller: '10.0.0' });
  });
});

test('news: a list is kept when it is good, a picture comes once, and only from launcher/assets', async () => {
  const site = path.join(dir, 'site');
  fs.mkdirSync(path.join(site, 'launcher', 'assets', 'news'), { recursive: true });
  const put = (f, v) => fs.writeFileSync(path.join(site, 'launcher', f), v);
  put('feed.json', JSON.stringify({ news: [{ title: 'One' }] }));
  const pic = fs.readFileSync(path.join(ROOT, 'assets', 'news', fs.readdirSync(path.join(ROOT, 'assets', 'news')).find((n) => n.endsWith('.jpg'))));
  put('assets/news/a.jpg', pic); put('assets/news/b.jpg', '<html>not a picture</html>');
  await serve(site, async (base, asked) => {
    const n = new News({ dataDir: path.join(dir, 'data-e'), base });
    assert.equal(n.cached('feed.json'), null);
    assert.equal(await n.refresh('feed.json'), true);
    assert.equal(await n.refresh('feed.json'), false, 'nothing new');
    put('feed.json', '{ "news": "broken"');
    assert.equal(await n.refresh('feed.json'), false);
    assert.equal(n.cached('feed.json').news[0].title, 'One');
    const [a, b] = await Promise.all([n.picture('launcher/assets/news/a.jpg'), n.picture('launcher/assets/news/a.jpg')]);
    assert.ok(a && a === b); assert.deepEqual(fs.readFileSync(a), pic);
    assert.equal(asked.filter((u) => u.endsWith('a.jpg')).length, 1);
    for (const bad of ['launcher/assets/news/b.jpg', 'launcher/assets/../main.js', 'gravelight/a.png', 'launcher/assets/none.png']) assert.equal(await n.picture(bad), null, bad);
  });
});

test('feed: a release clip streams without the game, and the guide drops empty chapters', () => {
  assert.equal(Feed.videoCandidates('release:social/S-14.mp4', false)[0], 'game://clip/social/S-14.mp4');
  for (const bad of ['release:../a.mp4', 'release:social/a.exe', 'release:a.mp4', 'release:x/y/z.mp4']) assert.equal(Feed.clipPath(bad), null, bad);
  const g = Feed.guide({ title: 'G', chapters: [{ title: 'A', parts: [{ text: 'x' }, {}, null] }, { title: 'B', parts: [] }, { parts: [{ text: 'y' }] }] });
  assert.equal(g.chapters.length, 1); assert.equal(g.chapters[0].parts.length, 1);
  assert.deepEqual(Feed.guide(null).chapters, []);
});
