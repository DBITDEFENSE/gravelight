'use strict';
// The built Mac launcher as a player gets it: out of the dmg into /Applications, started by macOS, driven through its
// own page. It never presses INSTALL (that would download the real game); it plays the tiny game tests/e2e.js left behind.
//   node tests/packaged.js <folder of e2e.js --keep> <folder for screenshots>       GitHub's Macs only: it uses /Applications
const assert = require('node:assert/strict');
const { execFileSync, spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const pkg = require('../package.json');
const mac = require('../src/mac');

if (process.platform !== 'darwin' || !process.env.CI) { console.log('Only for the build machine: it installs into /Applications.'); process.exit(1); }
const [work, shots] = process.argv.slice(2).map((p) => path.resolve(p));
const DIST = path.join(__dirname, '..', 'dist');
const NAME = pkg.productName; const APP = `/Applications/${NAME}.app`; const PORT = 9333;
fs.mkdirSync(shots, { recursive: true });
const sh = (cmd, ...a) => execFileSync(cmd, a, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 90000 }).trim();
const said = (cmd, ...a) => { const r = spawnSync(cmd, a, { encoding: 'utf8', timeout: 90000 }); return `${r.stdout}${r.stderr}`.trim(); };
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
const shot = (name) => sh('/usr/sbin/screencapture', '-x', path.join(shots, `${name}.png`));
const front = () => /"([^"]*)"/.exec(said('/usr/bin/lsappinfo', 'info', '-only', 'name', said('/usr/bin/lsappinfo', 'front')).replace(/^"?LSDisplayName"?=/, ''))?.[1];
setTimeout(() => { try { shot('failed'); } catch (_) { /* no screen */ } console.log('PACKAGED FAIL: not done after 12 minutes'); process.exit(1); }, 12 * 60000).unref();
const ui = (what) => said('/usr/bin/osascript', '-e', `tell application "System Events" to ${what}`); // what the screen says
/** What the windows on the screen say. The first button called `press` is pressed: by its name, or with the mouse. */
const screen = (press = '', mouse = false) => said('/usr/bin/osascript', '-e', `set AppleScript's text item delimiters to " / "
set seen to ""
tell application "System Events"
  repeat with p in (get processes)
    try
      repeat with w in (get windows of p)
        set seen to seen & "[" & (name of p) & ": " & ((value of every static text of w) as text) & " (" & ((name of every button of w) as text) & ")] "
        if "${press}" is not "" and (exists button "${press}" of w) then
          set {x, y} to position of button "${press}" of w
          set {ww, hh} to size of button "${press}" of w
          ${mouse ? 'click at {x + ww / 2, y + hh / 2}' : `click button "${press}" of w`}
          return seen & "pressed"
        end if
      end repeat
    end try
  end repeat
end tell
return seen`);
/** Waits for macOS's question about the microphone, asked in the launcher's name, and answers it. */
async function answer(button, picture) {
  const asks = (t) => t.includes(`\u201c${NAME}\u201d would like to access the microphone`);
  await until('the question', () => asks(screen()), 30); await pause(1000);
  if (picture) shot(picture);
  const words = screen(button); await pause(2500);
  if (asks(screen())) console.log(`  still there, now with the mouse: ${screen(button, true)}`);
  console.log(`  macOS asks: ${words}`);
  assert.match(words, /access the microphone.*voice chat/);
}
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch (_) { return false; } };
async function until(what, fn, seconds = 40) {
  for (let i = 0; i < seconds * 4; i++) { const v = await fn(); if (v) return v; await pause(250); }
  throw new Error(`waited ${seconds} s in vain: ${what}`);
}

/** Starts the app as the Finder does, and returns a way to ask its page. */
async function start(data) {
  sh('/usr/bin/open', '--env', `CZ_LAUNCHER_DATA=${data}`, APP, '--args', `--remote-debugging-port=${PORT}`);
  const target = await until('the main window', async () => {
    const list = await fetch(`http://127.0.0.1:${PORT}/json/list`).then((r) => r.json()).catch(() => []);
    return list.find((t) => t.type === 'page' && t.url.includes('index.html'));
  });
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = no; });
  const waiting = new Map(); let id = 0; let gone = false;
  ws.onmessage = (m) => { const r = JSON.parse(m.data); if (waiting.has(r.id)) { waiting.get(r.id)(r); waiting.delete(r.id); } };
  ws.onclose = () => { gone = true; for (const f of waiting.values()) f({ result: { result: {} } }); };
  const ask = async (expression) => {
    if (gone) return undefined;
    const r = await new Promise((ok) => { waiting.set(++id, ok); ws.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression, awaitPromise: true, returnByValue: true } })); });
    if (r.result?.exceptionDetails) throw new Error(`${expression}: ${JSON.stringify(r.result.exceptionDetails)}`);
    return r.result?.result?.value;
  };
  await until('the page', () => ask("typeof S === 'object' && !!S.status.channel && document.readyState === 'complete'"));
  await until('nobody is checking', () => ask('!S.checking && !S.status.busy'), 90);
  await pause(1500); // the window fades in
  return { ask, text: (i) => ask(`document.getElementById('${i}').textContent.trim()`), gone: () => gone,
    quit: async () => { await ask("void launcher.win('close')"); await until('the launcher closes', () => gone); await pause(700); } };
}

/**
 * Presses PLAY. If macOS asks about the microphone, the player says `yes` or no, and the game has to start either way, with
 * its sound. Returns the game's process id.
 */
async function playAndAnswer(l, yes, there) {
  sh('/usr/bin/tccutil', 'reset', 'Microphone', pkg.build.appId); // as if the player had never been asked
  await l.ask("document.getElementById('playBtn').click()");
  if (there) {
    await until('the launcher says so', () => l.ask('!!S.game?.asked'), 20);
    await answer(yes ? 'Allow' : 'Don\u2019t Allow', yes ? 'q_microphone_yes' : 'q_microphone_no');
  }
  const pid = await until('the game', () => l.ask("S.game && S.game.state === 'running' ? S.game.pid : 0"), 130);
  const lastLine = (re) => [...fs.readFileSync(path.join(work, 'Launcher dâta', 'logs', 'launcher_play.log'), 'utf8').matchAll(re)].at(-1)?.[0];
  const line = lastLine(/^E2E .*$/gm);
  console.log(`  ${line}`);
  assert.ok(line.includes(`sound=CoreAudio microphone=${yes && there}`));
  if (yes && there) console.log(`  voice chat: ${await until('the microphone', () => lastLine(/^MIC .*$/gm), 15)}`);
  assert.doesNotMatch(screen(), /access the microphone/, 'the game itself does not ask again');
  return pid;
}

(async () => {
  const arch = process.arch;
  const file = (ext) => path.join(DIST, `ClaudeZombiesLauncher-${pkg.version}-mac-${arch}.${ext}`);
  for (const ext of ['dmg', 'zip']) console.log(`${path.basename(file(ext))}: ${(fs.statSync(file(ext)).size / 1e6).toFixed(1)} MB`);

  // ---------- the dmg, and the zip beside it ----------
  const disk = path.join(work, 'disk'); fs.mkdirSync(disk);
  sh('/usr/bin/hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', disk, file('dmg'));
  assert.equal(fs.readlinkSync(path.join(disk, 'Applications')), '/Applications', 'the dmg shows where to drag it');
  fs.rmSync(APP, { recursive: true, force: true });
  sh('/usr/bin/ditto', path.join(disk, `${NAME}.app`), APP);
  sh('/usr/bin/hdiutil', 'detach', disk);
  const unzipped = path.join(work, 'unzipped');
  sh('/usr/bin/ditto', '-xk', file('zip'), unzipped);
  for (const app of [APP, path.join(unzipped, `${NAME}.app`)]) {
    sh('/usr/bin/codesign', '--verify', '--deep', '--strict', app);
    assert.match(said('/usr/bin/codesign', '-dv', app), /Signature=adhoc/);
  }
  const plist = JSON.parse(sh('/usr/bin/plutil', '-convert', 'json', '-o', '-', path.join(APP, 'Contents', 'Info.plist')));
  assert.equal(plist.CFBundleShortVersionString, pkg.version);
  assert.equal(plist.LSMinimumSystemVersion, '13.0');
  assert.equal(plist.LSApplicationCategoryType, 'public.app-category.games');
  assert.match(plist.NSMicrophoneUsageDescription, /voice chat/);
  assert.match(plist.NSLocalNetworkUsageDescription, /co-op/);
  assert.equal(sh('/usr/bin/lipo', '-archs', path.join(APP, 'Contents', 'MacOS', NAME)), arch === 'x64' ? 'x86_64' : 'arm64');

  // ---------- as a browser downloads it, and the README's Terminal line before the first start ----------
  const downloaded = (app) => sh('/usr/bin/xattr', '-r', '-w', 'com.apple.quarantine', `0081;${Math.floor(Date.now() / 1000).toString(16)};Safari;`, app);
  const trust = (app) => sh('/usr/bin/xattr', '-dr', 'com.apple.quarantine', app);
  downloaded(APP);
  console.log(`Gatekeeper: ${said('/usr/sbin/spctl', '--status')}; ${said('/usr/sbin/spctl', '-a', '-t', 'exec', '-vv', APP)}`);
  trust(APP);

  // ---------- the first start of a new player ----------
  let l = await start(path.join(work, 'fresh data'));
  assert.equal(await l.text('playText'), 'INSTALL');
  assert.equal(await l.ask("document.getElementById('welcome').hidden"), false);
  await until('the requirements', () => l.ask("document.querySelectorAll('#reqList li').length >= 4"));
  console.log(`requirements: ${await l.ask("[...document.querySelectorAll('#reqList li')].map((x) => x.innerText.replace(/\\s+/g, ' ')).join(' | ')")}`);
  assert.equal(await l.ask("document.body.classList.contains('mac')"), true);
  assert.doesNotMatch(await l.ask("['titlebar', 'welcome', 'bottombar', 'view-settings'].map((id) => document.getElementById(id).innerText).join(' ')"), /gravelight|windows|taskbar/i);
  assert.equal(front(), NAME);
  await pause(9000); // GitHub's Mac has to prepare its graphics driver first
  shot('1_first_start');
  await l.ask("document.getElementById('welcome').hidden = true"); await pause(900); shot('2_home');
  await l.ask("go('settings')"); await pause(900); shot('3_settings');
  console.log(`graphics APIs: ${await l.ask("[...document.getElementById('setDriver').options].map((o) => o.value).join(', ')")}`);
  await l.quit();

  // ---------- with the tiny game installed: PLAY ----------
  const data = path.join(work, 'Launcher dâta');
  const settings = { installDir: path.join(work, 'My Games', 'Zömbies'), renderingDriver: 'auto' };
  const save = (more) => fs.writeFileSync(path.join(data, 'settings.json'), JSON.stringify({ ...settings, ...more }));
  const there = await mac.hasMicrophone();
  console.log(`a microphone: ${there}`);
  if (arch === 'x64') { // this machine has no Metal: the engine gives up at once. The launcher has to come back and say so.
    save({});
    l = await start(data);
    await l.ask("document.getElementById('playBtn').click()");
    if (there) await answer('Allow');
    await until('the reason', () => l.ask("!document.getElementById('gameErr').hidden"), 60); await pause(1500);
    console.log(`failed start: ${await l.text('gameErrMsg')} / ${await l.text('gameErrActions')}`);
    assert.match(await l.text('gameErrActions'), /Start in safe mode/);
    assert.equal(front(), NAME, 'the launcher is in front again');
    shot('4_failed_start');
    await l.quit();
    settings.renderingDriver = 'opengl3';
  }
  save({});
  l = await start(data);
  assert.equal(await l.text('playText'), 'PLAY');
  assert.equal(await l.ask('S.status.fast.ready'), true);
  shot('5_ready_to_play');
  const pid = await playAndAnswer(l, false, there);
  await pause(3000);
  shot('6_playing');
  assert.equal(front(), 'CLAUDE ZOMBIES', 'the game is in front');
  assert.equal(await l.text('playText'), 'RUNNING');
  console.log(`game: ${sh('/bin/ps', '-ww', '-o', 'comm=', '-p', String(pid))}`);
  assert.equal(await l.ask(`launcher.gameAction('end', [${pid}]).then((r) => r.value)`), true);
  await until('PLAY again', async () => await l.text('playText') === 'PLAY');
  sh('/usr/bin/open', APP); await pause(1500); // the Dock icon of a hidden launcher
  assert.equal(front(), NAME);
  await l.quit();

  // ---------- "close the launcher": the game has to stay ----------
  save({ afterLaunch: 'close' });
  l = await start(data);
  const pid2 = await playAndAnswer(l, true, there);
  await until('the launcher closes itself', () => l.gone(), 40);
  await pause(2500);
  assert.ok(alive(pid2), 'the game outlives the launcher');
  shot('7_launcher_closed_game_runs');
  process.kill(pid2);
  await until('the game ends', () => !alive(pid2), 10);

  // ---------- without that line macOS refuses, and this is what the player sees (a second copy, for the picture) ----------
  const other = path.join(unzipped, `${NAME}.app`);
  const running = () => !!said('/usr/bin/pgrep', '-f', `${other}/Contents/MacOS`);
  downloaded(other);
  const asking = spawn('/usr/bin/open', [other], { stdio: 'ignore' }); // it waits until somebody answers
  await pause(9000); shot('8_first_opening_refused');
  assert.equal(running(), false, 'macOS lets only a signed or approved program start');
  console.log(`  the question: ${ui('tell process "CoreServicesUIAgent" to get entire contents of window 1')}`);
  console.log(`  pressed Done: ${ui('tell process "CoreServicesUIAgent" to click button "Done" of window 1')}`);
  await pause(1500); asking.kill(); trust(other);
  console.log(`  the Terminal line afterwards: ${said('/usr/bin/open', '--env', `CZ_LAUNCHER_DATA=${path.join(work, 'fresh data')}`, other) || 'no complaint'}`);
  await pause(6000); console.log(`  and it runs: ${running()}`); shot('9_after_the_terminal_line');
  console.log('PACKAGED PASS');
  process.exit(0);
})().catch((e) => {
  console.error(e);
  try { shot('failed'); } catch (_) { /* no screen */ }
  console.log(`on the screen: ${screen()}`);
  console.log('PACKAGED FAIL'); process.exit(1);
});
