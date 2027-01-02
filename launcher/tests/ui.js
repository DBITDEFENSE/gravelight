'use strict';
// Run the real home screen and sandbox preload without showing a window or starting the game.
const { app, BrowserWindow, ipcMain } = require('electron');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');
const config = require('../config.json');
const feed = require('../feed.json');
const Feed = require('../renderer/feed');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-ui-'));
const graphics = require('../src/graphics');
const playtime = require('../src/playtime');
const videoFile = path.join(dir, 'test-video.cfg');
const profile = playtime.profileFile(videoFile);
const saveTime = seconds => fs.writeFileSync(profile, JSON.stringify({ playtime_seconds: seconds }));
app.setPath('userData', dir);
app.commandLine.appendSwitch('mute-audio');
const status = { installed: true, engineReady: true, onChannel: true, channels: config.channels, channel: config.channels[0], head: '1234567' };
const ok = value => ({ ok: true, value });
// Simulate a player on the previous build receiving a newer feed before checkout.
const [latest, previous] = Feed.visibleNews(feed, status.channel.id).filter(n => n.hero);
assert.ok(latest && previous, 'the channel needs two featured stories for the update simulation');
// The picture strip is checked with two pictures. A newest story that has one gets a second here, in this
// test's copy of the feed only, so the check does not fail each time a story with one picture is posted.
if (Feed.gallery(latest).length < 2) latest.images = [{ src: previous.image, caption: 'A second picture, added by this test.' }];
const headline = item => item.headline || item.title;
const gallery = Feed.gallery(latest);
assert.ok(gallery.length >= 2 && gallery[1].caption, 'the new story has a second photo with a caption');
const coverFile = path.posix.basename(gallery[0].src);
const fallbackFile = path.posix.basename(Feed.DEFAULT_IMAGE);
assert.notEqual(coverFile, fallbackFile, 'the new cover must be distinguishable from fallback artwork');
const previousFeed = { ...feed, news: feed.news.filter(n => n.id !== latest.id) };
ipcMain.handle('boot', () => ok({ config, feed: previousFeed, status, settings: { autoCheck: false }, version: 'test' }));
ipcMain.handle('status', () => ok(status));
ipcMain.handle('getGraphics', () => ok(graphics.load(videoFile)));
ipcMain.handle('getPlaytime', async () => ok(await playtime.load(profile)));
ipcMain.handle('setGraphics', (_, patch) => ok(graphics.save(videoFile, patch)));
ipcMain.handle('patchNotes', () => ok({ incoming: [], recent: [] }));
let launch;
ipcMain.handle('play', (_, opts) => { launch = opts; return { ok: false, error: 'test response' }; });
const opened = [];
ipcMain.handle('openExternal', (_, url) => { opened.push(url); return ok(null); });
let readies = 0;
ipcMain.handle('ready', () => { readies++; return ok(null); });
let restarts = 0;
ipcMain.handle('launcherRestart', () => { restarts++; return ok(null); });
ipcMain.handle('launcherCheck', () => ok({ version: 'test', ready: null, needsInstaller: null }));
let checks = 0;
ipcMain.handle('check', () => { checks++; status.remote = '7654321'; status.updateAvailable = true; return ok({ feed }); });
ipcMain.handle('feed', () => ok(feed));
ipcMain.handle('update', () => {
  status.head = status.remote;
  status.updateAvailable = false;
  return ok({});
});
async function test() {
  const w = new BrowserWindow({ width: 1080, height: 660, show: false,
    webPreferences: { preload: path.join(__dirname, '../preload.js'), sandbox: true, contextIsolation: true } });
  const run = code => w.webContents.executeJavaScript(code);
  const thumbShows = file => "$('newsList').querySelector('.thumb').style.backgroundImage.includes(" + JSON.stringify('/' + file) + ")";
  // Model a launcher built before the new art. The file becomes readable on update.
  w.webContents.session.webRequest.onBeforeRequest((req, done) => {
    done({ cancel: req.url.endsWith('/' + coverFile) && status.head === '1234567' });
  });
  saveTime(28.5);
  await w.loadFile(path.join(__dirname, '../renderer/index.html'));
  const wait = async condition => {
    for (let i = 0; i < 100; i++) {
      if (await run(condition)) return;
      await new Promise(resolve => setTimeout(resolve, 40));
    }
    throw Error(condition);
  };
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
  assert.equal(await run("$('heroPause').getBoundingClientRect().right < document.querySelector('.home-right').getBoundingClientRect().left"), true);
  await run("$('heroNext').click()");
  assert.equal(await run("$('heroCount').textContent.startsWith('02')"), true);
  await run("$('buildsTab').click()");
  assert.equal(await run("$('recentBuilds').hidden"), false);
  await run("$('playBtn').click()");
  await wait("!$('playBtn').disabled");
  assert.deepEqual(launch, { safe: false });
  await run("Object.defineProperty(document, 'hidden', { configurable: true, value: false }); checkIfDue()");
  assert.equal(checks, 0, 'respects manual-only checks');
  await run("S.settings.autoCheck = true; lastCheck = Date.now(); checkIfDue()");
  assert.equal(checks, 0, 'no repeated fetch on focus');
  await run("lastCheck = 0; checkIfDue()");
  assert.equal(checks, 1, 'refreshes a stale launcher');
  await wait("!$('checkBtn').disabled && $('playText').textContent === 'UPDATE'");
  assert.match(await run("$('progDetail').textContent"), /1234567.*7654321/);
  await run("$('newsTab').click()");
  assert.equal(await run("$('newsList').firstElementChild.querySelector('.t').textContent"), headline(latest));
  assert.equal(await run("$('heroTitle').textContent"), headline(latest));
  await wait(thumbShows(fallbackFile));
  await run("$('newsList').firstElementChild.click()");
  await wait("!$('article').hidden && $('articleStrip').children.length === " + gallery.length);
  assert.equal(await run("$('articleTitle').textContent"), latest.title);
  await run("$('articleNext').click()");
  assert.equal(await run("$('articleCaption').textContent"), `2 / ${gallery.length}  ·  ${gallery[1].caption}`);
  await run("$('article').querySelector('.modal-x').click(); $('heroNext').click()");
  assert.equal(await run("$('heroTitle').textContent"), headline(previous));
  await run("$('checkBtn').click()");
  await wait("!$('checkBtn').disabled");
  assert.equal(checks, 2, 'manual refresh always available');
  assert.equal(await run("$('heroTitle').textContent"), headline(previous), 'same feed preserves the selected slide');
  await wait("$('playText').textContent === 'UPDATE'");
  await run("$('playBtn').click()");
  await wait("$('playText').textContent === 'PLAY' && " + thumbShows(coverFile));
  // Social: the accounts open in the browser, a clip plays in a vertical player
  // T-643: the page reports that it is up; news, the guide and a new launcher arrive while it is open
  assert.equal(readies, 1);
  assert.equal(await run("$('selfUpdate').hidden && document.querySelector('.tab[data-view=guide]').hidden"), true);
  w.webContents.send('guide', { chapters: [{ title: 'One', intro: 'i', parts: [{ title: 'p', text: 'a\n\nb', list: ['x'] }] }, { title: 'Two', parts: [{ text: 'c' }] }] });
  w.webContents.send('launcherUpdate', { version: 'test', ready: '9.9.9' });
  await new Promise(r => setTimeout(r, 150));
  assert.equal(await run("!$('selfUpdate').hidden && $('selfUpdate').textContent.includes('9.9.9')"), true);
  await run("$('selfUpdate').click()");
  assert.equal(restarts, 1);
  await run("document.querySelector('.tab[data-view=guide]').click()");
  assert.equal(await run("$('guideNav').children.length + '|' + $('guideBody').querySelector('h2').textContent + '|' + $('guideBody').querySelectorAll('.guide-words p').length"), '2|One|2');
  await run("$('guideBody').querySelector('.guide-next').click()");
  assert.equal(await run("$('guideBody').querySelector('h2').textContent"), 'Two');
  w.webContents.send('launcherUpdate', { version: 'test', ready: null, needsInstaller: null });
  const social = Feed.social(feed, status.channel.id);
  await run("document.querySelector('.tab[data-view=social]').click()");
  assert.equal(await run("$('view-social').classList.contains('active') && !document.querySelector('.tab[data-view=social]').hidden"), true);
  assert.equal(await run("$('accounts').children.length"), social.accounts.length);
  assert.equal(await run("$('shorts').querySelectorAll('.short:not(:disabled)').length"), social.shorts.length);
  await run("$('accounts').firstElementChild.click()");
  assert.deepEqual(opened, [social.accounts[0].url]);
  await run("$('shorts').firstElementChild.click()");
  assert.equal(await run("!$('player').hidden && $('player').classList.contains('vertical') && $('playerVideo').getAttribute('src')"),
    Feed.videoCandidates(social.shorts[0].src, true)[0]);
  await run("$('playerLink').click()");
  assert.equal(opened.length, 2);
  await run("$('player').querySelector('.modal-x').click()");
  assert.equal(await run("$('playerVideo').hasAttribute('src')"), false, 'closing stops the clip');
  assert.ok(await run("$('titlebar').scrollWidth <= innerWidth && document.querySelector('.winctl').getBoundingClientRect().right <= innerWidth + 1"),
    'six tabs fit the smallest window');
  await run("go('settings')");
  await wait("!$('setGraphics').disabled && $('setGraphics').value === 'auto'");
  await run("$('setGraphics').value = 'performance'; $('setGraphics').dispatchEvent(new Event('change'))");
  await wait("!$('setGraphics').disabled");
  assert.equal(graphics.load(videoFile).preset, 'performance');
  await run("$('setFrameCap').value = '60'; $('setFrameCap').dispatchEvent(new Event('change'))");
  await wait("!$('setFrameCap').disabled && $('setGraphics').value === 'custom'");
  assert.equal(graphics.load(videoFile).fps, 60);
  graphics.save(videoFile, { preset: 'ultra' });
  saveTime(3600);
  await run("window.dispatchEvent(new Event('focus'))");
  await wait("$('playtime').textContent === '1 h 00 min'");
  await wait("$('setGraphics').value === 'ultra' && $('setFrameCap').value === '60'");
  console.log('Home, playtime, carousel, build history, Play IPC, video sync and update detection passed.');
  w.destroy();
}
app.whenReady().then(test).then(() => app.exit(0)).catch(e => { console.error(e); app.exit(1); });
