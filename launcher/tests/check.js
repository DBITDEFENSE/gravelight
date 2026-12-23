'use strict';
// Offline checks of the launcher core: node tests/check.js   (exit code = failures)
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');
const { GameManager, explainGitError, importProgress, MARKER } = require('../src/manager');
const Feed = require('../renderer/feed'); // the renderer's feed logic (plain functions, shared with the page)

/** Width and height of a JPEG, from its start-of-frame marker. */
function jpegSize(buf) {
  let i = 2;
  while (i < buf.length) {
    if (buf[i] !== 0xff) { i++; continue; }
    const marker = buf[i + 1];
    if (marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc) return [buf.readUInt16BE(i + 7), buf.readUInt16BE(i + 5)];
    i += 2 + buf.readUInt16BE(i + 2);
  }
  throw new Error('no JPEG frame header');
}

/** The size of a file that may be here only as its Git LFS pointer (a checkout without the big files, as on GitHub). */
function realSize(file) {
  const head = fs.readFileSync(file).subarray(0, 200).toString('latin1');
  return head.startsWith('version https://git-lfs') ? Number(/^size (\d+)$/m.exec(head)[1]) : fs.statSync(file).size;
}

let fails = 0;
const t = async (name, fn) => { try { await fn(); console.log('ok   ' + name); } catch (e) { fails++; console.log('FAIL ' + name + '\n     ' + e.message); } };
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-'));
const config = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'config.json'), 'utf8'));
const events = [];
const settings = { installDir: path.join(tmp, 'game'), channel: 'stable' };
const m = new GameManager({ dataDir: path.join(tmp, 'data'), config, getSettings: () => settings, emit: (e, p) => events.push([e, p]) });

(async () => {
  await t('git progress: receiving objects maps to 0-85% with speed', () => {
    events.length = 0;
    m.gitProgress('clone', 'Receiving objects:  50% (500/1000), 12.00 MiB | 3.00 MiB/s');
    const p = events.find((e) => e[0] === 'progress')[1];
    assert.strictEqual(Math.round(p.pct), 43);
    assert.strictEqual(p.speedText, '3.00 MB/s');
    assert.match(p.detail, /Receiving objects · 500\/1000 · 12.00 MiB/);
  });
  await t('git progress: updating files is 0-100%', () => {
    events.length = 0;
    m.gitProgress('checkout', 'Updating files:  60% (9269/15447)');
    assert.strictEqual(events.find((e) => e[0] === 'progress')[1].pct, 60);
  });
  await t('git progress: noise lines are logged, not shown', () => {
    events.length = 0;
    m.gitProgress('clone', "Cloning into 'x'...");
    assert.ok(!events.some((e) => e[0] === 'progress'));
  });
  await t('errors: auth, network, long paths', () => {
    assert.match(explainGitError('remote: Repository not found.\nfatal: repository ... not found'), /GitHub refused access/);
    assert.match(explainGitError('fatal: unable to access ...: Could not resolve host: github.com'), /internet/);
    assert.match(explainGitError('error: unable to create file x: Filename too long'), /shorter install folder/);
    assert.doesNotMatch(explainGitError("error: pathspec 'x' did not match"), /refused/);
  });
  await t('errors: a download without a connection says so', async () => {
    const web = await require('./helpers').serve({}); await web.close();
    await assert.rejects(m.download(`${web.url}/engine.zip`, path.join(tmp, 'engine.zip'), 'godot'), /Check your internet connection/);
  });
  await t('errors: the used-up download allowance of the month is not "refused access"', () => {
    for (const s of ['batch response: This repository is over its data quota. Purchase more data packs to restore access.\nerror: failed to fetch some objects\nHTTP 403',
      'batch response: This repository exceeded its LFS budget. The account responsible for the budget should increase it to restore access.']) {
      assert.match(explainGitError(s), /download allowance .* is used up/);
      assert.doesNotMatch(explainGitError(s), /refused|internet|quota|LFS/);
    }
  });
  await t('import progress: one rising bar across the editor tasks, colours stripped', () => {
    const st = { overall: 0, t: 0 };
    const lines = fs.readFileSync(path.join(__dirname, 'fixtures', 'import_sample.log'), 'utf8').split(/\r?\n/);
    let last = -1; let seen = 0;
    for (const l of lines) {
      st.t = 0; // no throttling in the test
      const p = importProgress(l, st);
      if (!p) continue;
      seen++;
      assert.ok(p.pct >= last, `went back: ${p.pct} < ${last} at ${l}`);
      assert.ok(!/\x1b|\[\d+m/.test(p.detail), 'ANSI left in ' + p.detail);
      last = p.pct;
    }
    assert.ok(seen > 10, 'parsed ' + seen);
    assert.ok(last > 25, 'reached the reimport phase: ' + last);
    assert.strictEqual(importProgress('[  16% ] first_scan_filesystem | Loading global class names...\x1b[39m\x1b[0m', { overall: 0, t: 0 }).detail, 'Loading global class names');
  });
  await t('install dir: missing or empty is fine', async () => {
    await m.assertInstallDirUsable(path.join(tmp, 'nope'));
    fs.mkdirSync(path.join(tmp, 'empty'));
    await m.assertInstallDirUsable(path.join(tmp, 'empty'));
  });
  await t('install dir: a foreign non-empty folder (a dev checkout) is refused', async () => {
    const d = path.join(tmp, 'devrepo'); fs.mkdirSync(path.join(d, '.git'), { recursive: true });
    await assert.rejects(m.assertInstallDirUsable(d), /not empty/);
  });
  await t('install dir: a launcher-managed folder is accepted', async () => {
    const d = path.join(tmp, 'mine'); fs.mkdirSync(d); fs.writeFileSync(path.join(d, MARKER), '{}');
    await m.assertInstallDirUsable(d);
  });
  await t('uninstall refuses a folder without the marker', async () => {
    settings.installDir = path.join(tmp, 'devrepo');
    fs.writeFileSync(path.join(tmp, 'devrepo', MARKER), '{}'); // isInstalled true...
    fs.rmSync(path.join(tmp, 'devrepo', MARKER));               // ...then not ours
    await m.uninstall(); // not installed -> no-op, folder stays
    assert.ok(fs.existsSync(path.join(tmp, 'devrepo', '.git')));
    settings.installDir = path.join(tmp, 'game');
  });
  await t('channels: feed overrides config, unknown channel falls back to default', async () => {
    settings.channel = 'bogus';
    assert.strictEqual(m.channel.id, config.defaultChannel);
    m.feed = { channels: [{ id: 'x', name: 'X', branch: 'x' }] };
    assert.strictEqual(m.channel.id, 'x');
    m.feed = null; settings.channel = 'stable';
  });
  await t('channels: a player on the retired Preview channel lands on Stable, whatever an old build\'s feed lists', () => {
    settings.channel = 'preview';
    assert.deepStrictEqual(m.channels().map((c) => c.id), ['stable']);
    assert.strictEqual(m.channel.branch, 'master');
    const stable = { id: 'stable', name: 'Stable', branch: 'master' };
    m.feed = { channels: [stable, { id: 'preview', name: 'Preview', branch: 'claude/boss-rework' }] };
    assert.strictEqual(m.channel.id, 'stable');
    assert.strictEqual(m.channels().length, 1);
    m.feed = { channels: [{ id: 'preview', name: 'Preview', branch: 'claude/boss-rework' }] };
    assert.strictEqual(m.channel.id, 'stable');
    assert.deepStrictEqual(require('../feed.json').channels, config.channels, 'launchers from before 1.4.0 drop it too');
    m.feed = null; settings.channel = 'stable';
  });
  await t('channel checks report new builds and fail clearly on an unreadable revision', async () => {
    const mgr = new GameManager({ dataDir: tmp, config, getSettings: () => settings });
    mgr.detectGit = async () => true;
    mgr.isInstalled = () => true;
    mgr.migrateOrigin = mgr.loadFeed = async () => {};
    mgr.headSha = async () => '1'.repeat(40);
    mgr.gitRun = async () => ({ code: 0, stdout: '2'.repeat(40) });
    assert.equal((await mgr.checkForUpdate()).available, true);
    assert.equal(mgr.remoteSha, '2'.repeat(40));
    mgr.gitRun = async () => ({ code: 0, stdout: '1'.repeat(40) });
    assert.equal((await mgr.checkForUpdate()).available, false);
    mgr.gitRun = async () => ({ code: 0, stdout: '' });
    await assert.rejects(mgr.checkForUpdate(), /verify both builds/);
    assert.match(mgr.lastError, /verify both builds/);
  });
  await t('a channel check reads the fetched News before updating the installed tree', async () => {
    const mgr = new GameManager({ dataDir: tmp, config, getSettings: () => settings });
    mgr.detectGit = async () => true;
    mgr.isInstalled = () => true;
    mgr.git = 'git';
    mgr.migrateOrigin = async () => {};
    mgr.headSha = async () => '1'.repeat(40);
    const calls = [];
    mgr.gitRun = async args => {
      calls.push(args.join(' '));
      if (args[0] === 'show') return { code: 0, stdout: JSON.stringify(require('../feed.json')) };
      return { code: 0, stdout: '2'.repeat(40) };
    };
    assert.equal((await mgr.checkForUpdate()).available, true);
    assert.match(calls[0], /^fetch origin /);
    assert.equal(calls[1], 'show origin/master:launcher/feed.json');
    assert.equal(mgr.feed._source, 'origin/master');
    assert.equal(Feed.visibleNews(mgr.feed, 'stable')[0].id, Feed.visibleNews(require('../feed.json'), 'stable')[0].id);
    assert.ok(calls.every(command => /^(fetch|show|rev-parse) /.test(command)));
  });
  await t('feed.json parses and every image resolves', () => {
    const feed = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'feed.json'), 'utf8'));
    assert.ok(feed.news.length > 0);
    const repo = path.join(__dirname, '..', '..');
    const ids = new Set();
    let newBytes = 0; const counted = new Set();
    for (const n of feed.news) {
      assert.ok(n.id && n.title && n.date && n.tag, 'news needs id, title, date, tag: ' + n.id);
      assert.match(n.date, /^\d{4}-\d{2}-\d{2}$/, 'date is YYYY-MM-DD: ' + n.id);
      assert.ok(!ids.has(n.id), 'news id used twice: ' + n.id); ids.add(n.id);
      const pics = Feed.gallery(n);
      assert.ok(pics.length >= 1, 'news needs a picture: ' + n.id);
      for (const g of pics) {
        const src = g.src;
        assert.ok(/^(art\/|repo:)/.test(src), 'a picture is art/<file> or repo:<path>: ' + src);
        const rel = src.startsWith('art/') ? src : src.slice(5);
        assert.ok(Feed.safePath(rel), 'picture path: ' + src);
        const file = src.startsWith('art/') ? path.join(__dirname, '..', 'assets', src) : path.join(repo, rel);
        assert.ok(fs.existsSync(file), 'picture missing: ' + src);
        // a repo: picture must also be in the launcher's bundle, or a player without the game sees only the key art
        if (src.startsWith('repo:')) assert.ok(rel.startsWith('launcher/assets/'), 'repo: pictures live under launcher/assets: ' + src);
        if (rel.startsWith('launcher/assets/news/') && !counted.has(rel)) { counted.add(rel); newBytes += fs.statSync(file).size; }
        // 16:9 like every other picture box in the launcher (JPEG: read the size from the frame header)
        if (/\.jpe?g$/i.test(file)) { const [w, h] = jpegSize(fs.readFileSync(file)); assert.strictEqual(Math.round((w / h) * 100), 178, `16:9 expected, ${w}x${h}: ${src}`); }
      }
    }
    assert.ok(newBytes < 6 * 1048576, `launcher/assets/news stays under 6 MB (${newBytes} bytes)`);
    for (const l of feed.links || []) assert.match(l.url, /^https:\/\//);
    assert.ok(!/@[\w-]+\.[a-z]{2,}/i.test(JSON.stringify(feed)), 'no e-mail address in the feed');
  });
  await t('feed: the upcoming list is labelled as proposals, has no dates, and every item has a title and a summary', () => {
    const feed = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'feed.json'), 'utf8'));
    const up = Feed.upcoming(feed, 'stable');
    assert.ok(up.items.length >= 8 && up.items.length <= 10, 'eight to ten proposals: ' + up.items.length);
    assert.match(up.note, /proposed, not promised/i);
    const ids = new Set();
    for (const it of up.items) {
      assert.ok(it.title && it.summary && it.area, 'upcoming item needs title, summary, area: ' + it.id);
      assert.ok(!ids.has(it.id), 'upcoming id used twice: ' + it.id); ids.add(it.id);
      assert.ok(!/\b20\d\d\b|\b(january|february|march|april|june|july|august|september|october|november|december|next week|next month|soon)\b/i.test(it.title + ' ' + it.summary), 'no dates or promises: ' + it.id);
    }
    assert.strictEqual(feed.upcoming.items.length, up.items.length, 'no item was dropped');
  });
  await t('feed: a missing or odd upcoming block gives an empty list, never a throw', () => {
    for (const feed of [null, undefined, {}, { upcoming: null }, { upcoming: 'soon' }, { upcoming: { items: 'x' } }, { upcoming: { items: [null, 3, {}, { title: '  ' }] } }]) {
      const up = Feed.upcoming(feed, 'stable');
      assert.deepStrictEqual(up.items, []);
      assert.ok(up.title && up.note);
    }
    const up = Feed.upcoming({ upcoming: { title: 7, items: [{ title: 'A', summary: 5 }, { title: 'B', channels: ['preview'] }, { id: 'c', title: ' C ', area: 'MAPS', summary: 's' }] } }, 'stable');
    assert.deepStrictEqual(up.items, [{ id: 'upcoming-1', area: '', title: 'A', summary: '' }, { id: 'c', area: 'MAPS', title: 'C', summary: 's' }]);
    assert.strictEqual(up.title, 'Upcoming');
  });
  await t('feed: pictures fall back cleanly (bundled copy, then the installed game, then the key art)', () => {
    const D = Feed.DEFAULT_IMAGE;
    assert.deepStrictEqual(Feed.candidates('art/map01_kaltenbrunn.png', false), ['../assets/art/map01_kaltenbrunn.png', D]);
    assert.deepStrictEqual(Feed.candidates('repo:launcher/assets/news/u19_snow.jpg', false), ['../assets/news/u19_snow.jpg', D]);
    assert.deepStrictEqual(Feed.candidates('repo:launcher/assets/news/u19_snow.jpg', true), ['../assets/news/u19_snow.jpg', 'game://img/launcher/assets/news/u19_snow.jpg', D]);
    assert.deepStrictEqual(Feed.candidates('repo:docs/captures/a b.png', true), [D], 'spaces are not a feed path');
    assert.deepStrictEqual(Feed.candidates('repo:docs/captures/x.png', true), ['game://img/docs/captures/x.png', D]);
    assert.deepStrictEqual(Feed.candidates('repo:docs/captures/x.png', false), [D], 'a repo picture needs the game');
    // nothing, nonsense, a remote host, a climb out of the folder, a non-picture: the key art only
    for (const bad of [undefined, null, '', 42, {}, 'https://example.com/a.png', 'art/../../main.js', 'repo:../secret.png', 'repo:/etc/x.png', 'art/readme.txt', 'file:///c:/x.png'])
      assert.deepStrictEqual(Feed.candidates(bad, true), [D], String(bad));
    assert.ok(fs.existsSync(path.join(__dirname, '..', 'renderer', D)), 'the fallback picture is in the bundle');
  });
  await t('feed: an item\'s gallery is its image, then its images, without doubles; captions are optional', () => {
    assert.deepStrictEqual(Feed.gallery({}), []);
    assert.deepStrictEqual(Feed.gallery(null), []);
    assert.deepStrictEqual(Feed.gallery({ image: 'art/a.png' }), [{ src: 'art/a.png', caption: '' }]);
    assert.deepStrictEqual(Feed.gallery({ image: 'art/a.png', images: 'art/b.png' }), [{ src: 'art/a.png', caption: '' }]);
    assert.deepStrictEqual(
      Feed.gallery({ image: 'art/a.png', images: [{ src: 'art/a.png', caption: 'lead' }, 'art/b.png', null, 5, { caption: 'no src' }, { src: 'art/b.png' }, { src: 'art/c.png', caption: 9 }] }),
      [{ src: 'art/a.png', caption: 'lead' }, { src: 'art/b.png', caption: '' }, { src: 'art/c.png', caption: '' }]);
    assert.deepStrictEqual(Feed.gallery({ images: ['art/b.png'] }), [{ src: 'art/b.png', caption: '' }], 'images without image');
    const many = Feed.gallery({ images: Array.from({ length: 40 }, (_, i) => `art/p${i}.png`) });
    assert.strictEqual(many.length, Feed.MAX_GALLERY);
  });
  await t('feed: news is filtered by channel, newest first, same-day items in file order', () => {
    const feed = { news: [{ id: 'a', date: '2026-11-10', title: 'A' }, { id: 'b', date: '2026-11-15', title: 'B' }, { id: 'c', date: '2026-11-15', title: 'C' },
      { id: 'p', date: '2026-11-16', title: 'P', channels: ['preview'] }, { id: 'untitled', date: '2026-11-17' }, null] };
    assert.deepStrictEqual(Feed.visibleNews(feed, 'stable').map((n) => n.id), ['b', 'c', 'a']);
    assert.deepStrictEqual(Feed.visibleNews(feed, 'preview').map((n) => n.id), ['p', 'b', 'c', 'a']);
    assert.deepStrictEqual(Feed.visibleNews(null, 'stable'), []);
    assert.deepStrictEqual(Feed.visibleNews({ news: 'x' }, 'stable'), []);
    // the real feed leads with today's work on the stable channel
    const real = Feed.visibleNews(JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'feed.json'), 'utf8')), 'stable');
    assert.ok(real.length > 20 && real.every((n, i) => !i || n.date <= real[i - 1].date), 'newest first');
    assert.equal(real[0].hero, true);
    assert.equal(Feed.gallery(real.find(n => n.id === 'crossroads-aftershock')).length, 2);
    assert.ok(real.filter((n) => n.hero).length >= 3, 'a carousel of three or more');
  });
  await t('renderer: the page loads feed.js before app.js and its picture policy allows only bundled and game:// pictures', () => {
    const html = fs.readFileSync(path.join(__dirname, '..', 'renderer', 'index.html'), 'utf8');
    assert.ok(html.indexOf('src="feed.js"') > 0 && html.indexOf('src="feed.js"') < html.indexOf('src="app.js"'));
    assert.match(html, /img-src 'self' game: data:;/);
    for (const id of ['upList', 'upTitle', 'upNote', 'upTeaser', 'heroStrip', 'articleStrip', 'articlePrev', 'articleNext', 'articleCaption'])
      assert.ok(html.includes(`id="${id}"`), 'missing #' + id);
    assert.ok(html.includes('data-view="upcoming"'), 'the Upcoming tab');
  });
  const { execFileSync } = require('child_process');
  const g = (cwd, ...a) => execFileSync('git', a, { cwd, stdio: 'pipe' }).toString();
  await t('excludes: a folder the feed lists leaves the install and stays out', async () => {
    const src = path.join(tmp, 'src'); const dst = path.join(tmp, 'dst');
    fs.mkdirSync(path.join(src, 'assets', 'user_supplied', 'mocap_online', 'pack'), { recursive: true });
    fs.mkdirSync(path.join(src, 'assets', 'zombies'), { recursive: true });
    fs.writeFileSync(path.join(src, 'assets', 'user_supplied', 'mocap_online', 'pack', 'raw.fbx'), 'raw');
    fs.writeFileSync(path.join(src, 'assets', 'zombies', 'clip.glb'), 'clip');
    fs.writeFileSync(path.join(src, 'project.godot'), '');
    g(src, 'init', '-q'); g(src, 'add', '-A'); g(src, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'x');
    g(tmp, 'clone', '-q', src, dst);
    await m.detectGit();
    settings.installDir = dst;
    m.feed = { excludeFolders: ['assets/user_supplied/mocap_online/'] };
    await m.applyExcludes(dst);
    m.feed = null;
    assert.ok(!fs.existsSync(path.join(dst, 'assets', 'user_supplied', 'mocap_online', 'pack', 'raw.fbx')), 'raw pack still there');
    assert.ok(fs.existsSync(path.join(dst, 'assets', 'zombies', 'clip.glb')), 'converted clip missing');
    assert.strictEqual(g(dst, 'config', 'lfs.fetchexclude').trim(), 'assets/user_supplied/mocap_online/**');
    g(dst, 'checkout', '-q', '-f', '-B', 'x', 'HEAD');
    assert.ok(!fs.existsSync(path.join(dst, 'assets', 'user_supplied', 'mocap_online')), 'came back after checkout');
    settings.installDir = path.join(tmp, 'game');
  });
  await t('excludes: the list leaves out what players never need, and nothing the launcher shows', () => {
    const feed = require('../feed.json');
    assert.deepStrictEqual(feed.excludeFolders, config.exclude, 'config.json and feed.json say the same');
    assert.ok(!('exclude' in feed), 'launchers before 1.4.0 read this key, and would fetch every file it leaves out one by one');
    for (const p of config.exclude) assert.match(p, /^[a-z_]+(\/[a-z_]+)*\/$/, p);
    const files = feed.news.flatMap((n) => [...Feed.gallery(n).map((x) => x.src), n.backdrop, Feed.video(n) && Feed.video(n).src]).filter((s) => s && s.startsWith('repo:')).map((s) => s.slice(5));
    assert.ok(files.length > 30);
    for (const f of [...files, 'launcher/feed.json', 'project.godot', 'tools/x', 'gravelight/tools_src/x', 'addons/x', 'gravelight/audio/x.ogg', 'assets/x.glb', 'data/x.json']) {
      assert.ok(!config.exclude.some((p) => f.startsWith(p)), `${f} would be missing`);
    }
  });
  await t('excludes: an old full install shrinks, with the engine\'s copies of what goes; nothing outside is touched', async () => {
    const src = path.join(tmp, 'big'); const dst = path.join(tmp, 'old install');
    const put = (root, f, text = 'x') => { fs.mkdirSync(path.dirname(path.join(root, f)), { recursive: true }); fs.writeFileSync(path.join(root, f), text); };
    for (const f of ['project.godot', 'docs/plan.md', 'docs/shots/a.png', 'assets/lamp.png', 'tests/unit/t.gd', 'gravelight/tests/x.gd']) put(src, f);
    g(src, 'init', '-q'); g(src, 'add', '-A'); g(src, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'x');
    g(tmp, 'clone', '-q', src, dst);
    const hash = (c) => c.repeat(32);
    put(dst, 'docs/shots/a.png.import', `path="res://.godot/imported/a.png-${hash('a')}.ctex"\n`);
    put(dst, 'assets/lamp.png.import', `path="res://.godot/imported/lamp.png-${hash('b')}.ctex"\n`);
    for (const f of [`a.png-${hash('a')}.ctex`, `a.png-${hash('a')}.md5`, `lamp.png-${hash('b')}.ctex`]) put(dst, `.godot/imported/${f}`);
    put(tmp, 'outside/keep.txt'); put(dst, 'keep/me.txt');
    settings.installDir = dst;
    m.feed = { excludeFolders: ['docs/', 'tests/', '../outside/', '.git/', 'keep/../keep/'] };
    assert.strictEqual(await m.applyExcludes(dst), true);
    assert.ok(!fs.existsSync(path.join(dst, 'docs')) && !fs.existsSync(path.join(dst, 'tests')), 'the folders are gone, the engine\'s notes in them too');
    assert.deepStrictEqual(fs.readdirSync(path.join(dst, '.godot', 'imported')), [`lamp.png-${hash('b')}.ctex`]);
    for (const f of [path.join(tmp, 'outside/keep.txt'), path.join(dst, 'keep/me.txt'), path.join(dst, '.git/HEAD'), path.join(dst, 'gravelight/tests/x.gd')]) assert.ok(fs.existsSync(f), f);
    assert.strictEqual(await m.applyExcludes(dst), false, 'the second time there is nothing to do');
    m.feed = { excludeFolders: ['tests/'] }; // a later version of the game needs docs/ after all
    m.writeState({ managedBy: 'launcher', importedSha: 'x' });
    await m.applyExcludes(dst);
    assert.ok(fs.existsSync(path.join(dst, 'docs', 'plan.md')), 'it comes back');
    assert.strictEqual(m.readState().importedSha, null, 'and the engine has to look at it');
    m.feed = { excludeFolders: ['docs/', 'tests/'] };
    const gitRun = m.gitRun;
    m.gitRun = async function old(args, o) { return args[0] === '--no-lazy-fetch' ? { code: 129, stdout: '', stderr: 'unknown option' } : gitRun.call(this, args, o); };
    await m.applyExcludes(dst);
    m.gitRun = gitRun; m.feed = null;
    assert.ok(fs.existsSync(path.join(dst, 'tests', 'unit', 't.gd')), 'a Git before 2.45 gets the whole game');
    settings.installDir = path.join(tmp, 'game');
  });
  await t('excludes: every big file that stays arrives, also those after a left-out folder; an old install loses only what goes', async () => {
    const work = path.join(tmp, 'lfs'); const src = path.join(work, 'src'); const origin = path.join(work, 'origin.git');
    fs.mkdirSync(work); g(work, 'init', '-q', '--bare', origin); g(work, 'init', '-q', '-b', 'master', src);
    for (const k of ['uploadpack.allowFilter', 'uploadpack.allowAnySHA1InWant']) g(origin, 'config', k, 'true');
    g(src, 'lfs', 'install', '--local'); g(src, 'remote', 'add', 'origin', pathToFileURL(origin).href);
    const files = ['assets/a.png', 'docs/b.png', 'my tests/c.png', 'world/d.png'];
    for (const f of files) { fs.mkdirSync(path.dirname(path.join(src, f)), { recursive: true }); fs.writeFileSync(path.join(src, f), f.repeat(300)); }
    fs.writeFileSync(path.join(src, '.gitattributes'), '*.png filter=lfs diff=lfs merge=lfs -text\n'); fs.writeFileSync(path.join(src, 'project.godot'), '');
    g(src, 'add', '-A'); g(src, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'x'); g(src, 'push', '-q', 'origin', 'master');
    let dst;
    /** What an install or an update does with the files, for a version that leaves these folders out. */
    const sync = async (...excludeFolders) => {
      m.feed = { excludeFolders };
      const shrunk = await m.applyExcludes(dst);
      await m.gitRun(['checkout', '-q', '-f', '-B', 'x', 'origin/master'], { cwd: dst, env: { GIT_LFS_SKIP_SMUDGE: '1' }, check: true });
      await m.lfsPull(dst);
      if (shrunk) await m.pruneLfs(dst);
      assert.strictEqual(g(dst, 'status', '--porcelain'), '');
    };
    const clone = (name) => {
      dst = settings.installDir = path.join(work, name);
      g(work, 'clone', '-q', '--filter=blob:none', '--no-checkout', '--branch', 'master', pathToFileURL(origin).href, dst);
      g(dst, 'lfs', 'install', '--local', '--skip-smudge');
    };
    const here = () => files.filter((f) => fs.existsSync(path.join(dst, f)) && fs.readFileSync(path.join(dst, f), 'utf8') === f.repeat(300));
    const store = () => path.join(dst, '.git', 'lfs', 'objects');
    const stored = () => fs.readdirSync(store(), { recursive: true }).filter((f) => /[0-9a-f]{64}$/.test(f)).length;
    clone('new install');
    await sync('docs/', 'my tests/');
    assert.deepStrictEqual([here(), stored()], [['assets/a.png', 'world/d.png'], 2]);
    assert.strictEqual(g(dst, 'rev-list', '--objects', '--all', '--missing=print').match(/^\?/gm).length, 2, 'nothing of the left-out folders was fetched');
    // without the note in .git/info/attributes Git LFS stops at docs/b.png and says that all went well
    fs.writeFileSync(path.join(dst, '.git', 'info', 'attributes'), '');
    fs.unlinkSync(path.join(dst, 'world', 'd.png')); g(dst, '-c', 'filter.lfs.process=', '-c', 'filter.lfs.smudge=cat', '-c', 'filter.lfs.required=false', 'checkout', '-q', '-f');
    fs.rmSync(store(), { recursive: true });
    await assert.rejects(m.lfsPull(dst), /1 of 4 files did not arrive/);
    await sync('docs/', 'my tests/'); // the next try writes it again
    assert.deepStrictEqual(here(), ['assets/a.png', 'world/d.png']);
    clone('old install'); // from a launcher before 1.4.0: everything is there
    await sync();
    assert.deepStrictEqual([here(), stored()], [files, 4]);
    await sync('docs/', 'my tests/');
    assert.deepStrictEqual([here(), stored()], [['assets/a.png', 'world/d.png'], 2]);
    await sync('my tests/'); // a later version needs docs/ after all
    assert.deepStrictEqual([here(), stored()], [['assets/a.png', 'docs/b.png', 'world/d.png'], 3]);
    m.feed = null; settings.installDir = path.join(tmp, 'game');
  });
  await t('free space is checked before anything is downloaded', async () => {
    const tight = new GameManager({ dataDir: path.join(tmp, 'data'), config: { ...config, freeSpaceGB: 1e6 }, getSettings: () => settings });
    tight.ensureDeps = async () => assert.fail('too late');
    await assert.rejects(tight.install(), (e) => e.code === 'space' && /1000000 GB must be free/.test(e.message));
    assert.ok(config.freeSpaceGB >= 9 && config.installSizeGB < config.freeSpaceGB, 'an install takes about 7 GB, and its downloads some more on the way');
  });
  await t('patch notes: the feed\'s news and "Players:" lines, never commit subjects', async () => {
    const src = path.join(tmp, 'notes'); const dst = path.join(tmp, 'notes install');
    const write = (news) => { fs.mkdirSync(path.join(src, 'launcher'), { recursive: true }); fs.writeFileSync(path.join(src, 'launcher', 'feed.json'), JSON.stringify({ news })); };
    const commit = (...msg) => { g(src, 'add', '-A'); g(src, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '--allow-empty', ...msg.flatMap((x) => ['-m', x])); };
    fs.mkdirSync(src); g(src, 'init', '-q', '-b', 'master');
    const old = { id: 'old', date: '2026-12-01', title: 'The old one', summary: 'What it was.' };
    write([old]); commit('T-1: first', 'Players: The door opens again.');
    g(tmp, 'clone', '-q', src, dst);
    write([{ id: 'new', date: '2026-12-20', title: 'Long title', headline: 'The new one', summary: 'What it is.' }, old, { id: 'p', date: '2026-12-21', title: 'Other channel', channels: ['preview'] }]);
    commit('fix(x): internal words nobody should read', 'Body text.'); commit('T-3: more', 'Players: Faster doors.\nPlayers: Quieter hinges.\n\nCo-Authored-By: x');
    fs.writeFileSync(path.join(dst, MARKER), JSON.stringify({ managedBy: 'launcher', branch: 'master' }));
    settings.installDir = dst;
    const n = new GameManager({ dataDir: path.join(tmp, 'data'), config, getSettings: () => settings });
    await n.checkForUpdate();
    const { incoming, recent } = await n.patchNotes();
    assert.deepStrictEqual(incoming.map((x) => x.title).sort(), ['Faster doors.', 'Quieter hinges.', 'The new one']);
    assert.strictEqual(incoming.find((x) => x.title === 'The new one').text, 'What it is.');
    assert.deepStrictEqual(recent.map((x) => x.title).sort(), ['The door opens again.', 'The old one']);
    settings.installDir = path.join(tmp, 'game');
  });
  await t('an update that waits changes nothing for the version that is installed: its engine and start scene stay', async () => {
    const dir = path.join(tmp, 'waiting'); fs.mkdirSync(path.join(dir, 'launcher'), { recursive: true });
    settings.installDir = dir;
    fs.writeFileSync(path.join(dir, 'launcher', 'feed.json'), JSON.stringify({ godot: { version: '4.7.2' }, mainScene: 'res://a.tscn' }));
    m.feed = { godot: { version: '5.0' }, mainScene: 'res://b.tscn' };
    assert.strictEqual(m.godotVersion(), '4.7.2');
    assert.strictEqual(m.mainScene(), 'res://a.tscn');
    fs.writeFileSync(path.join(dir, 'launcher', 'feed.json'), '{ broken');
    assert.strictEqual(m.godotVersion(), config.godot.version);
    m.feed = null; settings.installDir = path.join(tmp, 'game');
  });
  await t('players read CLAUDE ZOMBIES, never the project\'s working name', () => {
    for (const f of ['config.json', 'main.js', 'renderer/index.html', 'renderer/app.js', 'src/manager.js', 'src/fast_engine.js', 'src/mac.js', 'package.json']) {
      assert.doesNotMatch(fs.readFileSync(path.join(__dirname, '..', f), 'utf8'), /Gravelight|GRAVELIGHT/, f);
    }
  });
  // ---------- T-289: starting the game ----------
  // A fake install the play checks accept, a fake engine exe, and a spawn that never starts a real process.
  const { EventEmitter } = require('events');
  const { run: runProc } = require('../src/proc');
  const fakeGame = () => {
    const root = fs.mkdtempSync(path.join(tmp, 'play-'));
    const game = path.join(root, 'My Games', 'Claude Zombies'); // spaces on purpose
    fs.mkdirSync(path.join(game, '.git'), { recursive: true });
    fs.mkdirSync(path.join(game, '.godot', 'imported'), { recursive: true });
    fs.writeFileSync(path.join(game, '.godot', 'global_script_class_cache.cfg'), '');
    fs.writeFileSync(path.join(game, MARKER), JSON.stringify({ managedBy: 'launcher', branch: 'master', sha: 'abc', lfsSha: 'abc', importedSha: 'abc' }));
    const st = { installDir: game, channel: 'stable', extraArgs: '', renderingDriver: 'auto', fullscreen: false, safeMode: false };
    const ev = [];
    const calls = [];
    let behave = (child) => setImmediate(() => child.emit('spawn'));
    const pm = new GameManager({
      dataDir: path.join(root, 'data'), config, getSettings: () => st, emit: (e, p) => ev.push([e, p]),
      platform: 'win32', earlyExitMs: 400, findGame: async () => pm._running || [],
      spawn: (exe, args, opts) => {
        calls.push({ exe, args, opts });
        const child = new EventEmitter();
        child.pid = 4242 + calls.length; child.unref = () => {};
        behave(child, opts);
        return child;
      },
    });
    pm.headSha = async () => (pm._noGit ? null : 'abc');
    pm.git = 'git';
    fs.mkdirSync(path.dirname(pm.godotExe()), { recursive: true });
    fs.writeFileSync(pm.godotExe(), 'not really an exe');
    return { pm, st, ev, calls, game, setBehave: (f) => { behave = f; } };
  };
  const waitFor = async (fn, ms = 3000) => { const t0 = Date.now(); while (!fn()) { if (Date.now() - t0 > ms) throw new Error('timed out waiting'); await new Promise((r) => setTimeout(r, 20)); } };

  await t('play args: no experimental renderer unless explicitly requested', () => {
    const { pm, st } = fakeGame();
    for (const platform of ['win32', 'linux']) {
      pm.platform = platform;
      const { args, renderThread } = pm.playArgs();
      assert.ok(!args.includes('--render-thread'));
      assert.strictEqual(renderThread, false);
      assert.strictEqual(args.at(-1), config.mainScene);
      assert.strictEqual(args[args.indexOf('--path') + 1], st.installDir);
    }
    pm.platform = 'win32';
    st.extraArgs = '-- --render-thread separate';
    assert.strictEqual(pm.playArgs().renderThread, false, 'game arguments are separate');
    st.extraArgs = '--render-thread separate';
    assert.strictEqual(pm.playArgs().renderThread, true);
    assert.ok(!pm.playArgs({safe: true}).args.includes('--render-thread'));
    st.safeMode = true;
    assert.ok(!pm.playArgs().args.includes('--render-thread'));
    assert.strictEqual(pm.playArgs().renderThread, false);
  });
  await t('play args: extra arguments keep quoted values whole, user args after "--" follow the scene, no doubled render thread', () => {
    const { pm, st } = fakeGame();
    st.extraArgs = '--resolution 1920x1080 --log-file "C:\\Temp\\my log.txt" -- --frame-log';
    let a = pm.playArgs().args;
    assert.ok(a.includes('C:\\Temp\\my log.txt'), 'quoted value split: ' + JSON.stringify(a));
    assert.deepStrictEqual(a.slice(-3), [config.mainScene, '--', '--frame-log']);
    st.extraArgs = '--render-thread safe';
    a = pm.playArgs().args;
    assert.strictEqual(a.filter((x) => x === '--render-thread').length, 1, 'the player\'s own choice wins');
    assert.strictEqual(pm.playArgs().renderThread, false);
    assert.ok(!pm.playArgs({ safe: true }).args.includes('--render-thread'), 'safe mode drops a typed render thread too');
    st.extraArgs = '--render-thread=separate';
    assert.ok(!pm.playArgs({ safe: true }).args.some((x) => x.startsWith('--render-thread')));
    st.renderingDriver = 'opengl3'; st.fullscreen = true; st.extraArgs = '';
    a = pm.playArgs().args;
    assert.strictEqual(a[a.indexOf('--rendering-driver') + 1], 'opengl3');
    assert.ok(a.includes('--fullscreen'));
  });
  await t('play: spawns detached with the window shown, output into launcher_play.log, never through a shell', async () => {
    const { pm, calls, ev } = fakeGame();
    const r = await pm.play();
    assert.strictEqual(r.pid, 4243);
    const c = calls[0];
    assert.strictEqual(c.exe, pm.godotExe());
    assert.strictEqual(c.opts.detached, true, 'the game outlives the launcher');
    assert.strictEqual(c.opts.windowsHide, false, 'windowsHide would start the game window hidden');
    assert.strictEqual(c.opts.env, undefined, 'ordinary launches inherit the environment');
    assert.ok(!c.opts.shell, 'no shell: spaces and quotes cannot split arguments');
    assert.strictEqual(c.opts.cwd, pm.gameDir);
    assert.strictEqual(c.opts.stdio[0], 'ignore');
    assert.strictEqual(typeof c.opts.stdio[1], 'number', 'stdout goes to a file handle (survives the launcher closing)');
    assert.ok(ev.some((e) => e[0] === 'game' && e[1].state === 'starting'));
    const log = fs.readFileSync(pm.playLogPath(), 'utf8');
    assert.match(log, /PLAY/); assert.doesNotMatch(log, /--render-thread/);
    assert.deepStrictEqual((await pm.status()).game.pid, 4243);
    await assert.rejects(pm.play(), (e) => e.code === 'running', 'a second PLAY while the first game runs is refused');
  });
  await t('play: safe workers are local to the Windows game and preserve inherited features', async () => {
    const { pm, st, calls } = fakeGame();
    const env = { GODOT_EDITOR_CUSTOM_FEATURES: 'qa,extra', Path: 'example' };
    const limited = pm.playEnvironment(true, env);
    assert.deepStrictEqual(limited, { GODOT_EDITOR_CUSTOM_FEATURES: 'qa,extra,gl_safe_workers', Path: 'example' });
    assert.strictEqual(env.GODOT_EDITOR_CUSTOM_FEATURES, 'qa,extra');
    assert.deepStrictEqual(pm.playEnvironment(true, limited), limited);
    assert.strictEqual(pm.playEnvironment(false, env), undefined);
    pm.platform = 'linux';
    assert.strictEqual(pm.playEnvironment(true, env), undefined);
    pm.platform = 'win32';
    st.safeMode = true;
    const before = process.env.GODOT_EDITOR_CUSTOM_FEATURES;
    await pm.play();
    assert.ok(calls[0].opts.env.GODOT_EDITOR_CUSTOM_FEATURES.split(',').includes('gl_safe_workers'));
    assert.strictEqual(process.env.GODOT_EDITOR_CUSTOM_FEATURES, before);
  });
  await t('play: a native startup crash offers a one-time safe retry on default render settings', async () => {
    const { pm, st, ev, calls } = fakeGame();
    await pm.play();
    assert.strictEqual(pm.game.renderThread, false);
    pm.onGameExit(pm.game, -1073740940, null);
    const failed = () => ev.find(([name, g]) => name === 'game' && g.state === 'failed')?.[1];
    assert.strictEqual(failed().offerSafe, true);
    ev.length = 0;
    await pm.play({ safe: true });
    assert.ok(calls[1].opts.env.GODOT_EDITOR_CUSTOM_FEATURES.split(',').includes('gl_safe_workers'));
    assert.strictEqual(st.safeMode, false);
    pm.onGameExit(pm.game, -1073740940, null);
    assert.strictEqual(failed().offerSafe, false);
    ev.length = 0;
    await pm.play();
    assert.strictEqual(calls[2].opts.env, undefined);
    pm.onGameExit(pm.game, 1, null);
    assert.strictEqual(failed().offerSafe, false);
  });
  await t('play: an exit within seconds reports failed with the exit reason, the log lines and the safe-mode offer', async () => {
    const { pm, ev, setBehave, st } = fakeGame();
    st.extraArgs = '--render-thread separate';
    setBehave((child, opts) => setImmediate(() => {
      child.emit('spawn');
      fs.writeSync(opts.stdio[1], 'Godot Engine v4.7.2\nERROR: Condition "!rd" is true.\n');
      fs.writeFileSync(path.join(pm.gameLogDir(), 'game_last.log'), 'Godot Engine v4.7.2\nVulkan 1.4 - Forward+\nERROR: finalize can only be called from the render thread.\n');
      setTimeout(() => child.emit('exit', 3221225477, null), 30);
    }));
    await pm.play();
    await waitFor(() => ev.some((e) => e[0] === 'game' && e[1].state === 'failed'));
    const f = ev.find((e) => e[0] === 'game' && e[1].state === 'failed')[1];
    assert.match(f.reason, /crashed \(access violation\)/);
    assert.ok(f.offerSafe, 'started with the render thread: offer safe mode');
    assert.ok(f.lines.some((l) => /finalize can only be called/.test(l)), 'the game log tail: ' + JSON.stringify(f.lines));
    assert.ok(f.output.some((l) => /Condition "!rd"/.test(l)), 'the captured stdout: ' + JSON.stringify(f.output));
    assert.match(fs.readFileSync(pm.playLogPath(), 'utf8'), /===== exit 3221225477 \(crashed \(access violation\)\) after/);
    assert.strictEqual((await pm.status()).game, null);
    // the same in safe mode does not offer safe mode again
    ev.length = 0;
    await pm.play({ safe: true });
    await waitFor(() => ev.some((e) => e[0] === 'game' && e[1].state === 'failed'));
    assert.strictEqual(ev.find((e) => e[0] === 'game' && e[1].state === 'failed')[1].offerSafe, false);
  });
  await t('play: heap corruption after loading is reported even outside the startup window', async () => {
    const { pm, ev, calls } = fakeGame();
    await pm.play();
    pm.game.started -= 49900;
    pm.game.windowSeen = true;
    pm.onGameExit(pm.game, 3221226356, null);
    const failure = ev.find(([name, g]) => name === 'game' && g.state === 'failed')?.[1];
    assert.ok(failure);
    assert.match(failure.reason, /heap corruption/);
    assert.strictEqual(failure.early, false);
    assert.strictEqual(failure.offerSafe, true);
  });
  await t('play: a game that ends while its window is still awaited has not started, however long that took', async () => {
    const { pm, ev } = fakeGame();
    await pm.play();
    pm.game.started -= 49900;
    pm.game.waiting = true;
    pm.onGameExit(pm.game, 1, null);
    assert.strictEqual(ev.find(([name, g]) => name === 'game' && g.state === 'failed')?.[1].early, true);
  });
  await t('play: a game that keeps running past the start window, then quits, is a normal exit (no error)', async () => {
    const { pm, ev, setBehave } = fakeGame();
    setBehave((child) => setImmediate(() => { child.emit('spawn'); setTimeout(() => child.emit('exit', 0, null), 600); }));
    const r = await pm.play();
    assert.strictEqual(await pm.survivesStart(r.pid), true);
    await waitFor(() => ev.some((e) => e[0] === 'game' && e[1].state === 'exited'));
    assert.ok(!ev.some((e) => e[0] === 'game' && e[1].state === 'failed'));
  });
  await t('play: a spawn error (missing exe, antivirus) becomes a clear message, not a crash of the launcher', async () => {
    const { pm, setBehave } = fakeGame();
    for (const [code, re] of [['ENOENT', /not found/], ['EPERM', /antivirus/], ['UNKNOWN', /Smart App Control|antivirus/]]) {
      setBehave((child) => setImmediate(() => { const e = new Error('spawn ' + code); e.code = code; child.emit('error', e); }));
      await assert.rejects(pm.play(), (e) => e.code === 'spawn' && re.test(e.message), code);
    }
    assert.match(fs.readFileSync(pm.playLogPath(), 'utf8'), /could not start: UNKNOWN/);
    assert.strictEqual(pm.game, null);
  });
  await t('play: refused while an update / import runs, allowed during the quiet update check', async () => {
    const { pm, calls } = fakeGame();
    for (const op of ['update', 'install', 'repair', 'prepare']) {
      pm.busy = op;
      await assert.rejects(pm.play(), (e) => e.code === 'busy', op);
    }
    pm.busy = 'check';
    await pm.play();
    assert.strictEqual(calls.length, 1);
    pm.busy = null;
  });
  await t('play: a half-finished update (LFS files or the import missing) asks for PREPARE instead of starting', async () => {
    const { pm, game, calls } = fakeGame();
    const write = (o) => fs.writeFileSync(path.join(game, MARKER), JSON.stringify({ managedBy: 'launcher', branch: 'master', sha: 'abc', ...o }));
    write({ lfsSha: null, importedSha: null });
    await assert.rejects(pm.play(), (e) => e.code === 'files' && e.action === 'prepare');
    write({ lfsSha: 'abc', importedSha: 'old' });
    await assert.rejects(pm.play(), (e) => e.code === 'import' && e.action === 'prepare');
    write({ importedSha: 'abc' }); // an install from before T-289 (no lfsSha): the import implies the files
    await pm.play();
    pm.game.exited = true; pm.game = null;
    fs.rmSync(path.join(game, '.godot', 'imported'), { recursive: true });
    await assert.rejects(pm.play(), (e) => e.code === 'import', 'no import cache: the first start would import');
    fs.rmSync(pm.godotExe());
    await assert.rejects(pm.play(), (e) => e.code === 'engine');
    assert.strictEqual(calls.length, 1);
    pm.git = 'git'; // status() reads HEAD only with git found
    const s = await pm.status();
    assert.ok(s.needsImport);
  });
  await t('play: without git to read the version, PLAY is not blocked (only a missing import cache blocks it)', async () => {
    const { pm, game, calls } = fakeGame();
    fs.writeFileSync(path.join(game, MARKER), JSON.stringify({ managedBy: 'launcher', branch: 'master', sha: 'abc' }));
    pm._noGit = true;
    await pm.play();
    assert.strictEqual(calls.length, 1);
    pm.game.exited = true; pm.game = null;
    fs.rmSync(path.join(game, '.godot', 'imported'), { recursive: true });
    await assert.rejects(pm.play(), (e) => e.code === 'import');
  });
  await t('play: a game already running from an earlier launcher session is found; update and repair wait for it', async () => {
    const { pm } = fakeGame();
    pm._running = [777];
    await assert.rejects(pm.play(), (e) => e.code === 'running' && e.pids[0] === 777);
    await assert.rejects(pm.assertGameClosed(), (e) => e.code === 'running');
    pm._running = [];
    await pm.assertGameClosed();
  });
  await t('channel or folder changes are refused while files are written (not during the quiet check)', () => {
    const { pm } = fakeGame();
    const cur = { channel: 'stable', installDir: 'x' };
    pm.busy = 'update';
    assert.throws(() => pm.assertSettingsChange({ channel: 'preview' }, cur), /before changing the channel/);
    assert.throws(() => pm.assertSettingsChange({ installDir: 'y' }, cur), /install folder/);
    pm.assertSettingsChange({ fullscreen: true }, cur);
    pm.assertSettingsChange({ channel: 'stable' }, cur);
    pm.busy = 'check';
    pm.assertSettingsChange({ channel: 'preview' }, cur);
    pm.busy = null;
  });
  await t('logs: launcher_play.log rotates past its size; the previous games\' logs are kept, five in all', () => {
    const { rotateFile, rotateGameLogs } = require('../src/manager');
    const d = fs.mkdtempSync(path.join(tmp, 'logs-'));
    const f = path.join(d, 'launcher_play.log');
    fs.writeFileSync(f, 'x'.repeat(50));
    assert.strictEqual(rotateFile(f, 100, 3), false);
    for (let i = 0; i < 5; i++) { fs.writeFileSync(f, String(i).repeat(200)); assert.ok(rotateFile(f, 100, 3)); }
    assert.deepStrictEqual(fs.readdirSync(d).sort(), ['launcher_play.log.1', 'launcher_play.log.2', 'launcher_play.log.3']);
    assert.match(fs.readFileSync(f + '.1', 'utf8'), /^4/);
    const g = path.join(d, 'game');
    fs.mkdirSync(g);
    for (let i = 0; i < 8; i++) {
      fs.writeFileSync(path.join(g, 'game_last.log'), 'run ' + i);
      const t0 = new Date(Date.UTC(2026, 10, 26, 7, i));
      fs.utimesSync(path.join(g, 'game_last.log'), t0, t0);
      rotateGameLogs(g, 5);
    }
    const kept = fs.readdirSync(g).sort();
    assert.strictEqual(kept.length, 4, 'four older ones (+ the new game_last.log written next): ' + kept);
    assert.strictEqual(fs.readFileSync(path.join(g, kept[kept.length - 1]), 'utf8'), 'run 7');
  });
  await t('exit codes in words', () => {
    const { exitWords } = require('../src/manager');
    assert.match(exitWords(3221225477), /access violation/);
    assert.match(exitWords(-1073741819), /access violation/, 'the same code as a signed number');
    assert.match(exitWords(0xC0000135), /DLL/);
    assert.match(exitWords(0xC0001234), /crashed \(0xC0001234\)/);
    assert.match(exitWords(2), /exit code 2/);
  });
  await t('import: a crash or a stall is a failure (the state stays "not imported"); exit 0 marks the version ready', async () => {
    const { pm, game } = fakeGame();
    const setRun = (res) => { pm.runProc = async () => res; };
    fs.writeFileSync(path.join(game, MARKER), JSON.stringify({ managedBy: 'launcher', sha: 'abc', lfsSha: 'abc', importedSha: 'old' }));
    let runs = 0;
    pm.runProc = async () => { runs++; return { code: 3221225477, stdout: '', stderr: '' }; };
    await assert.rejects(pm.importAssets(false), /crashed twice while preparing assets \(crashed \(access violation\)\)/);
    assert.strictEqual(runs, 2, 'a crash gets one more try');
    assert.strictEqual(pm.readState().importedSha, null);
    pm.runProc = async () => (runs++ === 2 ? { code: null, signal: 'SIGABRT', stdout: '', stderr: '' } : { code: 0, stdout: '', stderr: '' });
    await pm.importAssets(false);
    assert.strictEqual(pm.readState().importedSha, 'abc', 'a crash as the engine closes, then a clean second run: fine');
    pm.writeState({ importedSha: 'old' });
    setRun({ code: 1, stdout: '', stderr: '', timedOut: true });
    await assert.rejects(pm.importAssets(false), /stopped responding/);
    setRun({ code: 0, stdout: '', stderr: '' });
    await pm.importAssets(false);
    assert.strictEqual(pm.readState().importedSha, 'abc');
  });
  await t('proc: a child that prints nothing for idleTimeoutMs is ended and reported timedOut', async () => {
    const t0 = Date.now();
    const r = await runProc(process.execPath, ['-e', 'setTimeout(() => {}, 20000)'], { idleTimeoutMs: 400 });
    assert.ok(r.timedOut, JSON.stringify(r));
    assert.ok(Date.now() - t0 < 10000, 'ended quickly');
    const ok = await runProc(process.execPath, ['-e', 'console.log("hi")'], { idleTimeoutMs: 5000 });
    assert.ok(!ok.timedOut);
  });

  // ---------- T-289 part 2: trailers ----------
  await t('feed: a video item resolves to the installed game (repo:launcher/media) or the launcher bundle (media/)', () => {
    const v = Feed.video({ type: 'video', image: 'repo:launcher/assets/news/u19_snow.jpg', video: { src: 'repo:launcher/media/teaser_720p.mp4', label: 'Watch the teaser', duration: '1:07' } });
    assert.deepStrictEqual(v, { src: 'repo:launcher/media/teaser_720p.mp4', poster: 'repo:launcher/assets/news/u19_snow.jpg', label: 'Watch the teaser', duration: '1:07' });
    assert.deepStrictEqual(Feed.videoCandidates(v.src, true), ['game://media/launcher/media/teaser_720p.mp4']);
    assert.deepStrictEqual(Feed.videoCandidates(v.src, false), [], 'not installed: the poster and "after install"');
    assert.deepStrictEqual(Feed.videoCandidates('media/clip.webm', false), ['../assets/media/clip.webm']);
    assert.strictEqual(Feed.video({ video: 'repo:launcher/media/a.mp4' }).label, 'Watch trailer');
    for (const bad of [undefined, null, {}, { video: 5 }, { video: 'repo:docs/x.mp4' }, { video: 'repo:launcher/media/../../x.mp4' }, { video: 'https://example.com/t.mp4' },
      { video: 'repo:launcher/media/a.mkv' }, { video: { src: 'media/a b.mp4' } }, { video: 'file:///c:/t.mp4' }])
      assert.strictEqual(Feed.video(bad), null, JSON.stringify(bad));
    const feed = { news: [{ id: 'a', date: '2026-11-20', title: 'A', video: 'repo:launcher/media/a.mp4' }, { id: 'b', date: '2026-11-25', title: 'B' }, { id: 'c', date: '2026-11-26', title: 'C', video: 'media/c.mp4', channels: ['preview'] }] };
    assert.deepStrictEqual(Feed.trailers(feed, 'stable').map((n) => n.id), ['a']);
    assert.deepStrictEqual(Feed.trailers(feed, 'preview').map((n) => n.id), ['c', 'a']);
  });
  await t('feed: every trailer in feed.json exists, sits in launcher/media under Git LFS, and is H.264-sized (<= 80 MB)', () => {
    const feed = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'feed.json'), 'utf8'));
    const repo = path.join(__dirname, '..', '..');
    const attrs = fs.readFileSync(path.join(repo, '.gitattributes'), 'utf8');
    assert.match(attrs, /^launcher\/media\/\*\*\/\*\.mp4 filter=lfs/m, '.gitattributes sends launcher/media videos to LFS');
    for (const n of feed.news) {
      const v = Feed.video(n);
      if (!v) { assert.ok(!n.video && n.type !== 'video', 'a video item that does not parse: ' + n.id); continue; }
      assert.ok(n.image, 'a trailer needs its poster image: ' + n.id);
      if (v.src.startsWith('repo:')) {
        const file = path.join(repo, v.src.slice(5));
        assert.ok(fs.existsSync(file), 'trailer missing: ' + v.src);
        const head = fs.readFileSync(file).subarray(0, 200).toString('latin1');
        if (!head.startsWith('version https://git-lfs')) assert.ok(fs.statSync(file).size <= 80 * 1048576, 'a 720p trailer, not the 1080p master: ' + v.src);
      }
    }
  });
  await t('renderer: trailer elements exist and the page may play media from the bundle and game:// only', () => {
    const html = fs.readFileSync(path.join(__dirname, '..', 'renderer', 'index.html'), 'utf8');
    assert.match(html, /media-src 'self' game:;/);
    for (const id of ['bgVideo', 'trailerBtn', 'heroWatch', 'player', 'playerVideo', 'gameErr', 'gameErrLines', 'gameErrActions', 'setSafe'])
      assert.ok(html.includes(`id="${id}"`), 'missing #' + id);
    assert.match(html, /id="bgVideo"[^>]*muted/, 'the carousel preview is muted');
    const main = fs.readFileSync(path.join(__dirname, '..', 'main.js'), 'utf8');
    assert.match(main, /stream: true/, 'game:// streams (video needs it)');
    assert.match(main, /launcher', 'media'/, 'videos only from launcher/media');
    const pre = fs.readFileSync(path.join(__dirname, '..', 'preload.js'), 'utf8');
    for (const c of ["'prepare'", "'gameAction'", "'game'"]) assert.ok(pre.includes(c), 'preload lacks ' + c);
  });
  await t('the bundled Station Square trailer works without a game install and the original remains playable after install', () => {
    const pkg = require('../package.json');
    const pathInRepo = 'launcher/' + pkg.build.extraResources[0].from;
    const trailers = Feed.trailers(require('../feed.json'), 'stable');
    const feature = trailers.find((n) => Feed.video(n).src === 'repo:' + pathInRepo);
    assert.equal(feature.id, 'station-square');
    assert.equal(feature.video.duration, '0:24');
    for (const id of ['last-call', 'one-front', 'all-aboard', 'station-square']) {
      const film = trailers.find(n => n.id === id);
      const src = path.join(__dirname, '../..', Feed.video(film).src.slice(5));
      const bytes = realSize(src);
      assert.ok(bytes > 1024 && bytes <= 15000000, id + ' must ship playable media up to 15 MB');
      const poster = path.join(__dirname, '../..', film.image.slice(5));
      assert.deepStrictEqual(jpegSize(fs.readFileSync(poster)), [960, 540]);
    }
    assert.equal(pkg.build.extraResources[0].to, pkg.build.extraResources[0].from);
    const previous = Feed.video(trailers.find(n => n.id === 'crossroads-gameplay'));
    assert.deepStrictEqual(Feed.videoCandidates(previous.src, true, pathInRepo), ['game://media/launcher/media/crossroads_gameplay_720p.mp4']);
    const source = Feed.video(feature).src;
    assert.strictEqual(source, 'repo:' + pathInRepo);
    assert.deepStrictEqual(Feed.videoCandidates(source, false, pathInRepo), ['game://media/' + pathInRepo]);
    assert.deepStrictEqual(Feed.videoCandidates('repo:launcher/media/other.mp4', false, pathInRepo), []);
    assert.ok(Feed.safePath(feature.backdrop.slice(5)));
    assert.ok(fs.existsSync(path.join(__dirname, '../..', feature.backdrop.slice(5))));
  });
  await t('only the former official remote on managed installs migrates', async () => {
    const dir = path.join(tmp, 'legacy');
    fs.mkdirSync(path.join(dir, '.git'), { recursive: true });
    const old = 'https://github.com/DBITDEFENSE/bolt-and-sprocket-ultimate.git';
    const test = new GameManager({ dataDir: tmp, config, getSettings: () => ({ installDir: dir }), emit: () => {} });
    let origin = old;
    test.gitRun = async (args) => {
      if (args[0] === 'config') return { code: 0, stdout: origin };
      assert.deepStrictEqual(args.slice(0, 3), ['remote', 'set-url', 'origin']);
      origin = args[3];
      return { code: 0 };
    };
    await test.migrateOrigin();
    assert.strictEqual(origin, old);
    test.writeState({ managedBy: 'launcher' });
    await test.migrateOrigin();
    assert.strictEqual(origin, config.repoUrl);
    origin = 'https://example.org/fork.git';
    await test.migrateOrigin();
    assert.strictEqual(origin, 'https://example.org/fork.git');
  });
  await t('status before install', async () => {
    const s = await m.status();
    assert.strictEqual(s.installed, false);
    assert.strictEqual(s.channel.branch, 'master');
  });
  fs.rmSync(tmp, { recursive: true, force: true });
  console.log(fails ? `${fails} FAILED` : 'all passed');
  process.exit(fails);
})();
