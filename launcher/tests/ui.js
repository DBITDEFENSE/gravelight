'use strict';
// Run the real home screen and sandbox preload without showing a window or starting the game: npm run check:ui
const { app, BrowserWindow, ipcMain } = require('electron');
// Everything else happens inside test(): an error while this file loads would open Electron's error box on the screen
// and wait there for a click.
for (const name of ['uncaughtException', 'unhandledRejection']) process.on(name, (e) => { console.error(e); process.exit(1); });

async function test() {
  const assert = require('node:assert/strict');
  const path = require('node:path');
  const fs = require('node:fs');
  const os = require('node:os');
  const config = require('../config.json');
  const Feed = require('../renderer/feed');
  const graphics = require('../src/graphics');
  const playtime = require('../src/playtime');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-ui-'));
  const videoFile = path.join(dir, 'test-video.cfg');
  const profile = playtime.profileFile(videoFile);
  const saveTime = seconds => fs.writeFileSync(profile, JSON.stringify({ playtime_seconds: seconds }));
  app.setPath('userData', dir);

  // The real feed, with a story in front that a player's older launcher has never seen.
  const cover = 'launcher/assets/news/crossroads_bomber.jpg';
  const real = require('../feed.json');
  const latest = { id: 'ui-test', date: '2099-01-01', tag: 'TEST', hero: true, title: 'A story from the newest build', headline: 'The newest story', summary: 'It came with the update.', body: 'One.\n\nTwo.',
    images: [{ src: `repo:${cover}`, caption: 'The first picture' }, { src: 'repo:launcher/assets/news/u19_snow.jpg', caption: 'The second picture' }] };
  latest.image = latest.images[0].src;
  const feed = { ...real, news: [latest, ...real.news] };
  const status = { installed: true, engineReady: true, onChannel: true, channels: config.channels, channel: config.channels[0], head: '1234567', fast: { wanted: true, ready: false, note: null } };
  const headline = item => item.headline || item.title;
  const previous = Feed.visibleNews(real, 'stable').filter(n => n.hero)[0];
  const gallery = Feed.gallery(latest);
  assert.equal(gallery.length, 2);
  const coverFile = path.posix.basename(cover);
  const fallbackFile = path.posix.basename(Feed.DEFAULT_IMAGE);

  const ok = value => ({ ok: true, value });
  const settings = { autoCheck: false, installDir: 'somewhere' };
  let system = { platform: 'win32', drivers: ['vulkan', 'd3d12', 'opengl3'] };
  let launch; let checks = 0; let engines = 0; const first = [];
  const note = (title, text) => ({ date: '2026-12-20', title, text });
  const answers = {
    boot: () => ok({ config, feed: real, status, settings, version: 'test', ...system }),
    status: () => ok(status),
    engine: () => { engines++; status.fast = { wanted: true, ready: true, note: null }; return ok(true); },
    setSettings: patch => { Object.assign(settings, patch); return ok({ settings, status }); },
    requirements: () => ok({ git: false, gitVersion: null, lfs: false, godot: false, godotVersion: '4.7.2', freeGB: 100, needGB: config.freeSpaceGB, winget: true }),
    getGraphics: () => ok(graphics.load(videoFile)),
    setGraphics: patch => ok(graphics.save(videoFile, patch)),
    getPlaytime: async () => ok(await playtime.load(profile)),
    patchNotes: () => ok({ incoming: status.updateAvailable ? [note('New doors', 'They open.'), note('Quieter hinges.', '')] : [], recent: [note('Old doors', 'They closed.')] }),
    play: opts => { launch = opts; return { ok: false, error: 'test response' }; },
    check: () => { checks++; status.remote = '7654321'; status.updateAvailable = true; return ok({ feed }); },
    feed: () => ok(feed),
    update: () => { status.head = status.remote; status.updateAvailable = false; return ok({}); },
    win: async what => { if (what === 'ready') first.push(await run("[$('playText').textContent, !$('welcome').hidden, document.body.classList.contains('mac'), $('heroTitle').textContent]")); return ok(); },
  };
  for (const [name, answer] of Object.entries(answers)) ipcMain.handle(name, (_e, ...a) => answer(...a));

  const w = new BrowserWindow({ width: 1080, height: 660, show: false, useContentSize: true,
    webPreferences: { preload: path.join(__dirname, '../preload.js'), sandbox: true, contextIsolation: true } });
  const run = code => w.webContents.executeJavaScript(code);
  const thumbShows = file => "$('newsList').querySelector('.thumb').style.backgroundImage.includes(" + JSON.stringify('/' + file) + ")";
  // Model a launcher built before the new art. The file becomes readable on update.
  w.webContents.session.webRequest.onBeforeRequest((req, done) => {
    done({ cancel: req.url.endsWith('/' + coverFile) && status.head === '1234567' });
  });
  const wait = async condition => {
    for (let i = 0; i < 250; i++) {
      if (await run(condition)) return;
      await new Promise(resolve => setTimeout(resolve, 40));
    }
    throw Error('waited in vain: ' + condition);
  };

  // ---------- home ----------
  saveTime(28.5);
  await w.loadFile(path.join(__dirname, '../renderer/index.html'));
  await wait("document.querySelectorAll('.film').length > 0");
  await wait("$('playtime').textContent === '0 h 28 s'");
  saveTime(480);
  w.webContents.send('playtimeChanged');
  await wait("$('playtime').textContent === '0 h 08 min'");
  saveTime(3600 * 12345 + 31 * 60);
  w.webContents.send('game', { state: 'exited' });
  await wait("$('playtime').textContent === '12,345 h 31 min'");
  assert.ok(await run("$('playtime').scrollWidth <= $('playtime').clientWidth && $('playtime').getBoundingClientRect().bottom <= innerHeight"),
    'five-digit playtime fits the smallest launcher');
  assert.equal(await run("$('heroTitle').textContent"), headline(previous));
  assert.deepEqual(first, [['PLAY', false, false, headline(previous)]], 'the window appears once, with the real state');
  assert.equal(await run("$('heroPause').getBoundingClientRect().right < document.querySelector('.home-right').getBoundingClientRect().left"), true);
  await run("$('heroNext').click()");
  assert.equal(await run("$('heroCount').textContent.startsWith('02')"), true);
  await run("$('buildsTab').click()");
  assert.equal(await run("$('recentBuilds').hidden"), false);
  await run("$('playBtn').click()");
  await wait("!$('playBtn').disabled");
  assert.deepEqual(launch, { safe: false });
  assert.equal(engines, 1, 'an older install gets the fast engine once, by itself');
  await run("toast('Launching', 'Good hunting.', 'ok')");
  w.webContents.send('game', { state: 'failed', reason: 'crashed', seconds: 0.3, code: null, early: true, offerSafe: true, lines: ['the last line'] });
  await wait("!$('gameErr').hidden");
  assert.equal(await run("$('toasts').children.length"), 0, 'nothing beside the reason says that the game is about to open');
  await run("$('gameErr').querySelector('.modal-x').click()");
  w.webContents.send('game', { state: 'asking' });
  await wait("$('playSub').textContent === 'waits for your answer' && $('toasts').textContent.includes('microphone')");
  await run("$('toasts').replaceChildren()");
  w.webContents.send('game', { state: 'exited' });
  await wait('!S.game');

  // ---------- updates ----------
  await run("Object.defineProperty(document, 'hidden', { configurable: true, value: false }); checkIfDue()");
  assert.equal(checks, 0, 'respects manual-only checks');
  await run("S.settings.autoCheck = true; lastCheck = Date.now(); checkIfDue()");
  assert.equal(checks, 0, 'no repeated fetch on focus');
  await run("lastCheck = 0; checkIfDue()");
  assert.equal(checks, 1, 'refreshes a stale launcher');
  await wait("!$('checkBtn').disabled && $('playText').textContent === 'UPDATE'");
  assert.match(await run("$('progDetail').textContent"), /1234567.*7654321/);
  // an update that waits does not lock the game: the installed version plays from its own button
  await wait("$('playSub').textContent === '2 new changes'");
  assert.equal(await run("$('playInstalled').hidden"), false);
  const boxes = JSON.parse(await run(`JSON.stringify(Object.fromEntries(['playBtn', 'playInstalled', 'checkBtn', 'prog'].map((id) => { const b = $(id).getBoundingClientRect(); return [id, { l: b.left, r: b.right, t: b.top, b: b.bottom, cut: $(id).scrollWidth > $(id).clientWidth + 1 }]; })))`));
  const { playBtn, playInstalled, checkBtn, prog } = boxes;
  assert.ok(playBtn.r <= 1080 && playInstalled.r <= playBtn.l && playInstalled.b <= checkBtn.t && checkBtn.b <= 660 && prog.r <= playInstalled.l && !playInstalled.cut,
    'the buttons fit the smallest window beside each other: ' + JSON.stringify(boxes));
  launch = null;
  await run("$('playInstalled').click()");
  await wait('!S.game');
  assert.deepEqual(launch, { safe: false });
  await run("go('notes')");
  await wait("$('notesScroll').innerText.includes('They open.')");
  assert.deepEqual(await run("[...document.querySelectorAll('#notesScroll h3')].map((x) => x.textContent)"), ['In the next update', 'Installed']);
  await run("go('home')");

  // ---------- news ----------
  await run("$('newsTab').click()");
  assert.equal(await run("$('newsList').firstElementChild.querySelector('.t').textContent"), headline(latest));
  assert.equal(await run("$('heroTitle').textContent"), headline(latest));
  await wait(thumbShows(fallbackFile));
  await run("$('newsList').firstElementChild.click()");
  await wait("!$('article').hidden && $('articleStrip').children.length === " + gallery.length);
  assert.equal(await run("$('articleTitle').textContent"), latest.title);
  await run("$('articleNext').click()");
  assert.equal(await run("$('articleCaption').textContent"), `2 / 2  ·  ${gallery[1].caption}`);
  await run("$('article').querySelector('.modal-x').click(); $('heroNext').click()");
  assert.equal(await run("$('heroTitle').textContent"), headline(previous));
  await run("$('checkBtn').click()");
  await wait("!$('checkBtn').disabled");
  assert.equal(checks, 2, 'manual refresh always available');
  assert.equal(await run("$('heroTitle').textContent"), headline(previous), 'same feed preserves the selected slide');
  await wait("$('playText').textContent === 'UPDATE'");
  await run("$('playBtn').click()");
  await wait("$('playText').textContent === 'PLAY' && " + thumbShows(coverFile));
  assert.equal(await run("$('playInstalled').hidden"), true);

  // ---------- settings ----------
  await run("go('settings')");
  await wait("!$('setGraphics').disabled && $('setGraphics').value === 'auto'");
  await run("$('setGraphics').value = 'performance'; $('setGraphics').dispatchEvent(new Event('change'))");
  await wait("!$('setGraphics').disabled");
  assert.equal(graphics.load(videoFile).preset, 'performance');
  await run("$('setFrameCap').value = '60'; $('setFrameCap').dispatchEvent(new Event('change'))");
  await wait("!$('setFrameCap').disabled && $('setGraphics').value === 'performance'");
  assert.equal(graphics.load(videoFile).fps, 60);
  graphics.save(videoFile, { preset: 'ultra' });
  saveTime(3600);
  await run("window.dispatchEvent(new Event('focus'))");
  await wait("$('playtime').textContent === '1 h 00 min'");
  await wait("$('setGraphics').value === 'ultra' && $('setFrameCap').value === '60'");
  assert.match(await run("$('setFastNote').textContent"), /^Ready/);
  await run("$('setFast').click()");
  await wait("$('setFastNote').textContent.startsWith('Off')");
  assert.equal(settings.fastEngine, false);
  status.fast = { wanted: true, ready: false, note: null };
  await run("$('setFast').click()");
  await wait("$('setFastNote').textContent.startsWith('Ready')");
  assert.deepEqual([settings.fastEngine, engines], [true, 2], 'switched on again: set up again');
  const drivers = "[...$('setDriver').options].map((o) => o.value)";
  assert.deepEqual(await run(drivers), ['auto', 'vulkan', 'd3d12', 'opengl3']);
  const words = "['titlebar', 'welcome', 'bottombar', 'view-settings', 'gameErr'].map((id) => $(id).innerText).join(' ')";
  assert.doesNotMatch(await run(words), /gravelight/i);
  const title = "(() => { const at = (q) => document.querySelector(q).getBoundingClientRect(); return { brand: at('.brand').left, gap: at('#tabs').left - at('.brand').right, end: innerWidth - at('#channel').right }; })()";
  const bar = await run(title);
  assert.ok(bar.gap >= 0 && bar.end >= 0, 'the title bar fits the smallest window: ' + JSON.stringify(bar));

  // ---------- the same page on a Mac, with nothing installed yet ----------
  system = { platform: 'darwin', drivers: ['metal', 'vulkan', 'opengl3'] };
  status.installed = false;
  await w.loadFile(path.join(__dirname, '../renderer/index.html'));
  await wait("document.querySelectorAll('#reqList li').length >= 4");
  assert.deepEqual(first.slice(1), [['INSTALL', true, true, headline(previous)]]);
  assert.deepEqual(await run(drivers), ['auto', 'metal', 'vulkan', 'opengl3']);
  assert.doesNotMatch(await run(words), /windows|winget|taskbar|minimize|this pc|gravelight/i);
  assert.equal(await run("getComputedStyle(document.querySelector('.winctl')).display"), 'none', 'macOS draws its own window buttons');
  const macBar = await run(title);
  assert.ok(macBar.brand >= 80 && macBar.gap >= 0 && macBar.end >= 0, 'and they do not cover the logo: ' + JSON.stringify(macBar));
  w.webContents.send('go', 'settings'); // the menu bar
  await wait("$('view-settings').classList.contains('active') && $('welcome').hidden");
  console.log('Home, playtime, carousel, build history, both ways to play, notes, the fast engine, video sync, update detection and the Mac page passed.');
  w.destroy();
}
app.commandLine.appendSwitch('mute-audio');
app.whenReady().then(test).then(() => app.exit(0), (e) => { console.error(e); app.exit(1); });
