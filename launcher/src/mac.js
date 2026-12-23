'use strict';
// What is different on a Mac: where Git comes from, the app the game runs as, and finding, showing or ending it.
// Only programs that every macOS has are used: ps, osascript, codesign, xattr, tar, ditto. (python3, git, lipo and the
// like are stand-ins until the player installs Apple's command line tools, and calling one opens a dialog.)
const fs = require('fs');
const fsp = fs.promises;
const path = require('path');
const { run } = require('./proc');

const GAME_APP = 'CLAUDE ZOMBIES.app';
const GAME_BINARY = 'CLAUDE ZOMBIES'; // the name Activity Monitor and macOS's own crash window show
const GAME_ICON = 'ClaudeZombies.icns';
const BREW = ['/opt/homebrew/bin', '/usr/local/bin', '/opt/local/bin'];

// ---------- Git ----------
/** The launcher's own copy (desktop/dugite-native: Git and Git LFS in one folder). */
const ownGit = (dataDir, version) => path.join(dataDir, 'git', version, 'bin', 'git');

/**
 * The environment a git on this Mac needs. An app started from the Finder has a PATH without Homebrew, where git-lfs
 * may be. The own copy runs from any folder, so it is told where its parts are.
 */
function gitEnv(git, own, base = process.env) {
  const env = { PATH: [path.posix.dirname(git), ...BREW, base.PATH || '/usr/bin:/bin:/usr/sbin:/sbin'].join(':') };
  if (git !== own) return env;
  const root = path.posix.dirname(path.posix.dirname(git));
  return { ...env, GIT_EXEC_PATH: `${root}/libexec/git-core`, GIT_TEMPLATE_DIR: `${root}/share/git-core/templates`, GIT_CONFIG_SYSTEM: `${root}/etc/gitconfig` };
}

/** Every real git on this Mac, best first. /usr/bin/git is never called: it is Apple's stand-in, see above. */
async function gitCandidates(own, runProc = run, exists = fs.existsSync) {
  const list = [own, ...BREW.map((d) => `${d}/git`)];
  const tools = await runProc('/usr/bin/xcode-select', ['-p']).catch(() => ({ code: 1 }));
  if (tools.code === 0 && tools.stdout.trim()) list.push(`${tools.stdout.trim()}/usr/bin/git`);
  return list.filter((g) => exists(g));
}

// ---------- the game's app ----------
const xml = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
function gamePlist(version) {
  const text = {
    CFBundleDevelopmentRegion: 'en', CFBundleExecutable: GAME_BINARY, CFBundleIconFile: GAME_ICON,
    CFBundleIdentifier: 'dev.gravelight.claudezombies', CFBundleInfoDictionaryVersion: '6.0',
    CFBundleName: 'CLAUDE ZOMBIES', CFBundleDisplayName: 'CLAUDE ZOMBIES', CFBundlePackageType: 'APPL',
    CFBundleShortVersionString: version, CFBundleVersion: version,
    LSApplicationCategoryType: 'public.app-category.action-games', LSMinimumSystemVersion: '11.0',
    NSMicrophoneUsageDescription: 'Voice chat: your squad hears you while you hold the talk key.',
    NSLocalNetworkUsageDescription: 'Co-op: playing with friends on the same network.',
    NSPrincipalClass: 'NSApplication',
  };
  const yes = ['NSHighResolutionCapable', 'LSSupportsGameMode', 'GCSupportsGameMode'];
  return ['<?xml version="1.0" encoding="UTF-8"?>',
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
    '<plist version="1.0"><dict>',
    ...Object.entries(text).map(([k, v]) => `<key>${k}</key><string>${xml(v)}</string>`),
    ...yes.map((k) => `<key>${k}</key><true/>`),
    '</dict></plist>', ''].join('\n');
}

/**
 * <game>/CLAUDE ZOMBIES.app around the engine's release build, so the Dock shows the game's name and icon and macOS
 * knows it is a game. The engine plays the project.godot in its app's Resources folder; that folder is a link to the
 * game folder itself, so nothing is copied but the engine. The app as a whole is not signed (its Resources are the
 * living game folder); macOS asks only for a signed program, and the engine is one.
 */
async function buildGameApp({ gameDir, binary, version, icon, log }) {
  const app = path.join(gameDir, GAME_APP);
  const tmp = `${app}.part`;
  await fsp.rm(tmp, { recursive: true, force: true });
  try {
    const contents = path.join(tmp, 'Contents');
    await fsp.mkdir(path.join(contents, 'MacOS'), { recursive: true });
    const exe = path.join(contents, 'MacOS', GAME_BINARY);
    await fsp.copyFile(binary, exe, fs.constants.COPYFILE_FICLONE); // a clone on the Mac's file system: no extra room
    await fsp.chmod(exe, 0o755);
    await fsp.writeFile(path.join(contents, 'Info.plist'), gamePlist(version));
    await fsp.writeFile(path.join(contents, '.gdignore'), ''); // the import must not look for assets in here
    await fsp.symlink('../..', path.join(contents, 'Resources'));
    if (icon) await fsp.writeFile(path.join(gameDir, GAME_ICON), await fsp.readFile(icon)).catch((e) => log(`game icon: ${e.message}`));
    await fsp.rm(app, { recursive: true, force: true });
    await fsp.rename(tmp, app);
  } finally { await fsp.rm(tmp, { recursive: true, force: true }); }
}

/**
 * macOS starts only signed programs on Apple silicon. The engine comes signed; if that did not survive, sign it here.
 * For the stored copy, not the one in the app: inside an app codesign judges the whole app. True when it was signed here.
 */
async function makeRunnable(file, log) {
  if (process.platform !== 'darwin') return false;
  await run('/usr/bin/xattr', ['-d', 'com.apple.quarantine', file]).catch(() => null); // usually not there
  const check = await run('/usr/bin/codesign', ['--verify', file]);
  if (check.code === 0) return false;
  log(`signature of ${path.basename(file)}: ${check.stderr.trim()}; signing it on this Mac`);
  const r = await run('/usr/bin/codesign', ['--force', '--sign', '-', file]);
  if (r.code !== 0) throw Object.assign(new Error(`codesign: ${r.stderr.trim()}`), { code: 'EACCES' });
  return true;
}

// ---------- the microphone ----------
const MIC_FILE = 'override.cfg'; // the engine reads it after project.godot
const MIC_MARK = '; Written by the CLAUDE ZOMBIES Launcher';
const NO_MIC = `${MIC_MARK}: there is no microphone, or macOS was told not to share it.
; Without this the engine tries to open one while it starts, and may then play without any sound.
[audio]

driver/enable_input=false
`;
/** Does the game have voice chat? Then the engine opens the microphone while it starts. */
function wantsMicrophone(gameDir) {
  try { return /^driver\/enable_input\s*=\s*true/m.test(fs.readFileSync(path.join(gameDir, 'project.godot'), 'utf8')); } catch (_) { return false; }
}
/** Is a microphone there? Looking for one asks the player nothing. */
async function hasMicrophone() {
  const r = await run('/usr/sbin/system_profiler', ['SPAudioDataType', '-json']);
  return JSON.parse(r.stdout).SPAudioDataType.flatMap((x) => x._items || []).some((d) => d.coreaudio_default_audio_input_device === 'spaudio_yes');
}
/** `on`: the engine does what the game says. Else it leaves the microphone alone. A file somebody else wrote stays as it is. */
async function setMicrophone(gameDir, on) {
  const file = path.join(gameDir, MIC_FILE);
  const now = await fsp.readFile(file, 'utf8').catch(() => null);
  if (now != null && !now.startsWith(MIC_MARK)) return;
  if (on) await fsp.rm(file, { force: true });
  else await fsp.writeFile(file, NO_MIC);
}

// ---------- the running game ----------
/** The running programs whose file `match` accepts, as { pid, file }. ps prints a program's full path as "comm". */
async function findPrograms(match) {
  const r = await run('/bin/ps', ['-axww', '-o', 'pid=,comm='], { env: { LC_ALL: 'en_US.UTF-8' } });
  return r.stdout.split('\n').map((l) => /^\s*(\d+)\s+(.+?)\s*$/.exec(l)).filter((m) => m && match(m[2])).map((m) => ({ pid: Number(m[1]), file: m[2] }));
}

const script = (src, ...args) => run('/usr/bin/osascript', ['-l', 'JavaScript', '-e', src, ...args.map(String)]).then((r) => r.stdout.trim());

/** 'window' once the program has a window on the screen, 'exited' when it is gone, else 'timeout'. */
function waitForWindow(pid, timeoutMs) {
  return script(`ObjC.import('CoreGraphics'); ObjC.import('signal');
function run(argv) {
  const pid = Number(argv[0]), end = Date.now() + Number(argv[1]);
  do {
    const all = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0))) || [];
    if (all.some((w) => w.kCGWindowOwnerPID === pid && w.kCGWindowLayer === 0 && w.kCGWindowBounds.Width > 64)) return 'window';
    if ($.kill(pid, 0) !== 0) return 'exited';
    delay(0.3);
  } while (Date.now() < end);
  return 'timeout';
}`, pid, Math.round(timeoutMs));
}

/** Brings a running program to the front. `file` is its program: opening the app around it is the second way. */
async function focus(pid, file) {
  const r = await script(`ObjC.import('AppKit');
function run(argv) {
  const a = $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(argv[0]));
  if (a.isNil()) return 'none';
  a.unhide; a.activateWithOptions(3); delay(0.4);
  return a.active ? 'ok' : 'no';
}`, pid).catch(() => 'no');
  if (r === 'ok') return true;
  const inside = file.indexOf('.app/Contents/MacOS/');
  if (inside < 0) return false;
  return (await run('/usr/bin/open', [file.slice(0, inside + 4)]).catch(() => ({ code: 1 }))).code === 0;
}

const alive = (pid) => { try { process.kill(pid, 0); return true; } catch (e) { return e.code === 'EPERM'; } };
/** Asks a program to quit and, if it does not within a few seconds, ends it. */
async function end(pid, patienceMs = 3000) {
  for (const sig of ['SIGTERM', 'SIGKILL']) {
    try { process.kill(pid, sig); } catch (_) { return; }
    for (const stop = Date.now() + patienceMs; Date.now() < stop;) {
      if (!alive(pid)) return;
      await new Promise((r) => setTimeout(r, 100));
    }
  }
}

/** Free room as the Finder shows it: macOS clears caches and old snapshots when a program needs the space. 0: not known. */
async function freeBytes(dir) {
  if (process.platform !== 'darwin') return 0;
  return Number(await script(`ObjC.import('Foundation');
function run(argv) {
  const key = 'NSURLVolumeAvailableCapacityForImportantUsageKey';
  const v = $.NSURL.fileURLWithPath(argv[0]).resourceValuesForKeysError([key], null);
  return v.isNil() ? 0 : ObjC.unwrap(v.objectForKey(key));
}`, dir).catch(() => 0)) || 0;
}

/** True when this (Intel) launcher runs translated on an Apple silicon Mac: the game must not inherit that. */
async function isTranslated() {
  if (process.platform !== 'darwin' || process.arch !== 'x64') return false;
  return (await run('/usr/sbin/sysctl', ['-in', 'sysctl.proc_translated']).catch(() => ({ stdout: '' }))).stdout.trim() === '1';
}

module.exports = {
  GAME_APP, GAME_BINARY, GAME_ICON, MIC_FILE, ownGit, gitEnv, gitCandidates, gamePlist, buildGameApp, makeRunnable,
  wantsMicrophone, hasMicrophone, setMicrophone, findPrograms, waitForWindow, focus, end, freeBytes, isTranslated,
};
