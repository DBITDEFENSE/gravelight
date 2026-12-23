'use strict';
// Electron main process: the window, settings, IPC to the renderer, and the GameManager that does the work.
const { app, BrowserWindow, Menu, ipcMain, dialog, shell, protocol, net, powerSaveBlocker, systemPreferences } = require('electron');
const path = require('path');
const fs = require('fs');
const { pathToFileURL } = require('url');
const argv = process.argv.slice(1);
const CAPTURE = (argv.find((a) => a.startsWith('--capture=')) || '').slice(10);
// Screenshots are taken without a window: an error must not open Electron's box on the screen and wait for a click.
if (CAPTURE) process.on('uncaughtException', (e) => { console.error(e); process.exit(1); });
const { Readable } = require('stream');
const { GameManager } = require('./src/manager');
const graphics = require('./src/graphics');
const playtime = require('./src/playtime');

const ROOT = __dirname;
const MAC = process.platform === 'darwin';
const CONFIG = JSON.parse(fs.readFileSync(path.join(ROOT, 'config.json'), 'utf8'));
const BUNDLED_FEED = (() => { try { return JSON.parse(fs.readFileSync(path.join(ROOT, 'feed.json'), 'utf8')); } catch (_) { return null; } })();
// One feature is available even on a fresh machine. An LFS pointer is not playable.
const FEATURE = 'launcher/media/merge/T-552.mp4';
const featureFile = path.join(app.isPackaged ? process.resourcesPath : ROOT, FEATURE.slice('launcher/'.length));
const bundledVideo = fs.statSync(featureFile, { throwIfNoEntry: false })?.size > 1024 ? FEATURE : null;
// Windows: %LOCALAPPDATA%. A Mac: ~/Library/Application Support. The game goes there too: no password, no permission question.
const LOCAL = process.env.LOCALAPPDATA || app.getPath('appData');
const DATA_DIR = process.env.CZ_LAUNCHER_DATA || path.join(LOCAL, 'ClaudeZombies', 'launcher');
const SETTINGS_FILE = path.join(DATA_DIR, 'settings.json');
const DEMO = (argv.find((a) => a.startsWith('--demo=')) || '').slice(7);
const GRAPHICS_FILE = CAPTURE || DEMO ? path.join(DATA_DIR, 'capture-profile', 'gravelight_settings.cfg')
  : graphics.settingsFile(app.getPath('appData'));
const PROFILE_FILE = playtime.profileFile(GRAPHICS_FILE);
if (CAPTURE) {
  fs.mkdirSync(path.join(DATA_DIR, 'capture-profile'), { recursive: true });
  app.setPath('userData', path.join(DATA_DIR, 'capture-profile'));
  app.commandLine.appendSwitch('mute-audio');
}

const DEFAULT_SETTINGS = {
  installDir: path.join(LOCAL, 'ClaudeZombies', 'game'),
  channel: CONFIG.defaultChannel,
  renderingDriver: 'auto',
  fullscreen: false,
  extraArgs: '',
  afterLaunch: 'minimize', // minimize | close | keep
  autoCheck: true,
  livePreviews: false,
  safeMode: false, // The standard engine, without custom render-thread arguments and with a limited worker pool.
  fastEngine: true, // Play with the engine's release build where it can be used (src/fast_engine.js).
};
let settings = loadSettings();
// Demo captures use the bundled news, never the player's own installation.
if (CAPTURE && DEMO) settings.installDir = app.isPackaged ? path.join(DATA_DIR, 'demo-game') : path.dirname(ROOT);
function loadSettings() {
  try { return { ...DEFAULT_SETTINGS, ...JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8')) }; } catch (_) { return { ...DEFAULT_SETTINGS }; }
}
function saveSettings() {
  fs.mkdirSync(DATA_DIR, { recursive: true });
  fs.writeFileSync(SETTINGS_FILE, JSON.stringify(settings, null, 2));
}

let win = null;
const send = (ch, payload) => { if (win && !win.isDestroyed()) win.webContents.send(ch, payload); };
/** The window stays hidden until the page says that it shows the real state, or for five seconds. Pictures: always. */
let shown = false;
function showWindow() {
  if (shown || CAPTURE || !win || win.isDestroyed()) return;
  shown = true;
  win.show();
}
function bringBack() {
  if (!shown || win.isDestroyed()) return;
  if (win.isMinimized()) win.restore();
  win.show();
  win.focus();
  if (MAC) app.focus({ steal: true });
}
// a game that failed to start brings the launcher back with the reason (it may have minimized itself)
const emit = (ch, payload) => {
  if (ch === 'game' && payload && payload.state === 'failed') bringBack();
  if (ch === 'state') keepAwake(!!payload.busy && payload.busy !== 'check');
  send(ch, payload);
};
// An install takes a while: a computer left alone must not fall asleep in the middle of it (the screen may).
let awake = null;
function keepAwake(on) {
  if (on && awake == null) awake = powerSaveBlocker.start('prevent-app-suspension');
  else if (!on && awake != null) { powerSaveBlocker.stop(awake); awake = null; }
}
/** May the game use the microphone? A Mac asks the player once, in the name of the launcher that starts the game. */
async function askMicrophone(asking) {
  const known = systemPreferences.getMediaAccessStatus('microphone');
  if (known !== 'not-determined') return known === 'granted';
  asking();
  return systemPreferences.askForMediaAccess('microphone');
}
fs.mkdirSync(DATA_DIR, { recursive: true });
const icon = app.isPackaged ? path.join(process.resourcesPath, 'icon.icns') : path.join(ROOT, 'build', 'icon.icns');
const mgr = new GameManager({ dataDir: DATA_DIR, config: CONFIG, getSettings: () => settings, emit, icon, askMicrophone });

// One launcher at a time: a second start focuses the first.
if (!CAPTURE && !app.requestSingleInstanceLock()) { app.quit(); }
app.on('second-instance', bringBack);
app.on('activate', bringBack); // a Mac: a click on the Dock icon

// game://img/<repo path> serves images from the installed game (news art that lives in the repo). Images only.
// game://media/<repo path> streams trailers from launcher/media/ (mp4 / webm) with byte ranges, so <video> can seek.
protocol.registerSchemesAsPrivileged([{ scheme: 'game', privileges: { standard: true, secure: true, supportFetchAPI: true, stream: true } }]);

function createWindow() {
  // screenshots only: CZ_CAPTURE_SIZE=1080x660 captures at another window size (the window is never shown)
  const size = /^(\d{3,4})x(\d{3,4})$/.exec((CAPTURE && process.env.CZ_CAPTURE_SIZE) || '');
  win = new BrowserWindow({
    width: size ? Number(size[1]) : 1280, height: size ? Number(size[2]) : 760, minWidth: 1080, minHeight: 660,
    ...(MAC ? { titleBarStyle: 'hiddenInset', trafficLightPosition: { x: 19, y: 20 } } : { frame: false }), // styles.css: body.mac
    backgroundColor: '#08070c', show: false, title: CONFIG.productName,
    icon: path.join(ROOT, 'build', 'icon.png'),
    webPreferences: { preload: path.join(ROOT, 'preload.js'), contextIsolation: true, sandbox: true, nodeIntegration: false, spellcheck: false },
  });
  if (MAC) Menu.setApplicationMenu(macMenu()); else win.removeMenu();
  win.webContents.setWindowOpenHandler(({ url }) => { openExternal(url); return { action: 'deny' }; });
  win.webContents.on('will-navigate', (e) => e.preventDefault());
  win.on('maximize', () => send('window', { maximized: true }));
  win.on('unmaximize', () => send('window', { maximized: false }));
  if (!CAPTURE && !DEMO) {
    // Watch the path rather than an individual file handle. This also
    // catches the first profile creation and Godot's atomic replacements.
    const changed = () => send('playtimeChanged');
    fs.watchFile(PROFILE_FILE, { persistent: false, interval: 4000 }, changed);
    win.once('closed', () => fs.unwatchFile(PROFILE_FILE, changed));
  }
  win.loadFile(path.join(ROOT, 'renderer', 'index.html'), { query: DEMO ? { demo: DEMO } : {} });
  if (CAPTURE) {
    win.webContents.once('did-finish-load', () => setTimeout(async () => {
      const img = await win.webContents.capturePage();
      fs.writeFileSync(CAPTURE, img.toPNG());
      app.exit(0);
    }, Number(process.env.CZ_CAPTURE_DELAY || 2500)));
  } else {
    setTimeout(showWindow, 5000);
  }
}

/** The menu bar of a Mac. The first menu carries the app's own name. */
function macMenu() {
  const view = (name) => () => { bringBack(); send('go', name); };
  return Menu.buildFromTemplate([
    { label: app.name, submenu: [
      { role: 'about', label: `About ${CONFIG.productName}` }, { type: 'separator' },
      { label: 'Settings…', accelerator: 'Cmd+,', click: view('settings') }, { type: 'separator' },
      { role: 'services' }, { type: 'separator' },
      { role: 'hide' }, { role: 'hideOthers' }, { role: 'unhide' }, { type: 'separator' }, { role: 'quit', label: 'Quit Launcher' },
    ] },
    { role: 'editMenu' },
    { label: 'View', submenu: [
      { label: 'Home', accelerator: 'Cmd+1', click: view('home') },
      { label: 'Trailers', accelerator: 'Cmd+2', click: view('trailers') },
      { label: 'Patch Notes', accelerator: 'Cmd+3', click: view('notes') }, { type: 'separator' }, { role: 'togglefullscreen' },
    ] },
    { role: 'windowMenu' },
    { role: 'help', submenu: [
      { label: 'Report a Bug', click: () => openExternal(`${CONFIG.repoWeb}/issues/new`) },
      { label: 'Show the Launcher\u2019s Logs', click: () => shell.openPath(path.join(DATA_DIR, 'logs')) },
    ] },
  ]);
}

/** A video file as a (ranged) response: 206 for "Range: bytes=a-b", else the whole file. */
function serveVideo(file, range) {
  const size = fs.statSync(file).size;
  const type = /\.webm$/i.test(file) ? 'video/webm' : 'video/mp4';
  const m = /^bytes=(\d*)-(\d*)$/.exec(range || '');
  if (!m || (!m[1] && !m[2])) {
    return new Response(Readable.toWeb(fs.createReadStream(file)), { status: 200, headers: { 'Content-Type': type, 'Content-Length': String(size), 'Accept-Ranges': 'bytes' } });
  }
  const start = m[1] ? Number(m[1]) : Math.max(0, size - Number(m[2]));
  const end = m[1] && m[2] ? Math.min(Number(m[2]), size - 1) : size - 1;
  if (start >= size || start > end) return new Response('', { status: 416, headers: { 'Content-Range': `bytes */${size}` } });
  return new Response(Readable.toWeb(fs.createReadStream(file, { start, end })), {
    status: 206,
    headers: { 'Content-Type': type, 'Content-Length': String(end - start + 1), 'Content-Range': `bytes ${start}-${end}/${size}`, 'Accept-Ranges': 'bytes' },
  });
}

function openExternal(url) {
  if (/^https:\/\//i.test(url)) shell.openExternal(url);
}

app.whenReady().then(async () => {
  protocol.handle('game', (req) => {
    const u = new URL(req.url);
    const rel = decodeURIComponent(u.pathname).replace(/^\/+/, '');
    if (u.host === 'media' && rel === bundledVideo) return serveVideo(featureFile, req.headers.get('range'));
    const base = path.resolve(settings.installDir);
    const file = path.resolve(base, rel);
    const inside = file.startsWith(base + path.sep);
    if (inside && u.host === 'media' && /\.(mp4|webm)$/i.test(file) && file.startsWith(path.join(base, 'launcher', 'media') + path.sep) && fs.existsSync(file)) {
      return serveVideo(file, req.headers.get('range'));
    }
    if (!inside || !/\.(png|jpe?g|webp|gif|svg)$/i.test(file) || !fs.existsSync(file)) {
      return new Response('not found', { status: 404 });
    }
    return net.fetch(pathToFileURL(file).toString());
  });
  // Local build information and notes should work with auto-check disabled.
  if (!CAPTURE && mgr.isInstalled()) await mgr.detectGit().catch(() => null);
  await mgr.loadFeed(BUNDLED_FEED).catch(() => {});
  if (MAC && !app.isPackaged) app.dock.setIcon(path.join(ROOT, 'build', 'icon.png'));
  createWindow();
});
app.on('window-all-closed', () => app.quit());
app.on('will-quit', () => mgr.cancel());

// ---------- IPC ----------
const handle = (ch, fn) => ipcMain.handle(ch, async (_e, ...a) => {
  try { return { ok: true, value: await fn(...a) }; } catch (e) {
    return { ok: false, error: e.message, cancelled: !!e.cancelled, code: e.code || null, action: e.action || null, pids: e.pids || null };
  }
});

handle('boot', async () => ({
  config: { productName: CONFIG.productName, tagline: CONFIG.tagline, repoWeb: CONFIG.repoWeb, installSizeGB: CONFIG.installSizeGB, freeSpaceGB: CONFIG.freeSpaceGB },
  platform: process.platform,
  drivers: await mgr.drivers(),
  version: app.getVersion(),
  bundledVideo,
  settings,
  status: await mgr.status(),
  feed: mgr.feed,
  demo: DEMO || null,
}));
handle('status', () => mgr.status());
handle('requirements', () => mgr.requirements());
handle('feed', async () => mgr.feed);
handle('patchNotes', () => mgr.patchNotes());
handle('check', async () => { const r = await mgr.checkForUpdate(); return { ...r, feed: mgr.feed }; });
handle('install', () => mgr.install());
handle('update', () => mgr.update());
handle('repair', () => mgr.repair());
handle('prepare', () => mgr.prepare());
handle('engine', () => mgr.setupFastEngine());
handle('gameAction', (what, pids) => mgr.gameAction(what, pids));
handle('cancel', () => mgr.cancel());
handle('play', async (opts) => {
  const r = await mgr.play({ safe: !!(opts && opts.safe) });
  afterStart(r.pid).catch((e) => mgr.log('after start: ' + e.message));
  return r;
});
// T-289: the launcher steps aside only once the game's window is up (minimizing at once let Windows open the game
// behind other programs), and "close the launcher" waits until the game has outlived its start, so a crash at start
// still finds the launcher there to explain it.
async function afterStart(pid) {
  const seen = await mgr.waitForWindow(pid);
  if (seen === 'exited') return;
  if (settings.afterLaunch !== 'keep') {
    // A Mac hands the front to the next program only when this one hides; a minimized launcher would stay the active one.
    if (MAC) app.hide();
    else if (win && !win.isDestroyed()) win.minimize();
  }
  if (MAC) await mgr.gameAction('focus', [pid]);
  if (settings.afterLaunch === 'close' && await mgr.survivesStart(pid)) app.quit();
}
handle('uninstall', async () => {
  const r = await dialog.showMessageBox(win, {
    type: 'warning', buttons: ['Uninstall', 'Cancel'], defaultId: 1, cancelId: 1,
    title: 'Uninstall', message: `Delete the game files in\n${settings.installDir}?`, detail: 'Your settings and saves in the user folder stay. The engine download stays too.',
  });
  if (r.response !== 0) return false;
  await mgr.uninstall();
  return true;
});
handle('getSettings', () => settings);
handle('getPlaytime', () => playtime.load(PROFILE_FILE));
handle('getGraphics', () => graphics.load(GRAPHICS_FILE));
handle('setGraphics', async (patch) => {
  await mgr.assertGameClosed();
  return graphics.save(GRAPHICS_FILE, patch);
});
handle('setSettings', async (patch) => {
  const allowed = Object.keys(DEFAULT_SETTINGS);
  mgr.assertSettingsChange(patch, settings);
  if (patch && 'installDir' in patch && patch.installDir !== settings.installDir && mgr.isInstalled()) {
    throw new Error('Uninstall the game first, then pick another folder.');
  }
  for (const k of allowed) if (patch && k in patch) settings[k] = patch[k];
  saveSettings();
  if ('channel' in patch || 'installDir' in patch) {
    mgr.remoteSha = null;
    await mgr.loadFeed().catch(() => {});
  }
  return { settings, status: await mgr.status() };
});
handle('pickDir', async () => {
  const r = await dialog.showOpenDialog(win, { title: 'Install folder', properties: ['openDirectory', 'createDirectory'], defaultPath: settings.installDir });
  if (r.canceled || !r.filePaths[0]) return null;
  let dir = r.filePaths[0];
  // a non-empty folder gets a subfolder, so the launcher never mixes its files with others
  try { if (fs.readdirSync(dir).some((f) => f !== '.DS_Store') && !fs.existsSync(path.join(dir, '.launcher-managed'))) dir = path.join(dir, 'ClaudeZombies'); } catch (_) { /* ignore */ }
  return dir;
});
handle('openFolder', (which) => {
  if (which === 'playLog') { const f = mgr.playLogPath(); if (fs.existsSync(f)) shell.showItemInFolder(f); return; }
  const p = which === 'logs' ? path.join(DATA_DIR, 'logs') : which === 'gameLogs' ? path.join(settings.installDir, 'logs') : settings.installDir;
  if (fs.existsSync(p)) shell.openPath(p);
});
handle('openExternal', (url) => openExternal(url));
handle('win', (what) => {
  if (!win) return;
  if (what === 'ready') showWindow();
  else if (what === 'min') win.minimize();
  else if (what === 'max') { if (win.isMaximized()) win.unmaximize(); else win.maximize(); }
  else if (what === 'close') win.close();
});
