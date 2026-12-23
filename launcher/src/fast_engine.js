'use strict';
// The fast engine: the engine's official release build, used for playing. The editor build the launcher also has (it
// prepares the assets) can play too, but it checks far more on every frame: on Crossroads with 24 zombies and 3 bots
// the game's thread needs 19.3 ms a frame with it and 13.4 ms with the release build.
//
// The release build refuses --path. It plays the project.godot in its own folder, so a copy of it stands in the game
// folder and is started there; nothing is exported or packed. It is one file out of the official template archive
// (1.2 GB), fetched with src/zip_range.js once per engine version into <data>/godot/<version>/ and compared with the
// SHA-256 in config.json (feed.json can add a newer engine's).
//
// Everything here may throw. manager.ensureFast() turns that into one line for the player and the editor build.
const fs = require('fs');
const fsp = fs.promises;
const path = require('path');
const crypto = require('crypto');
const { Readable } = require('stream');
const { extractEntry } = require('./zip_range');
const mac = require('./mac');
const { removeFile } = require('./files');

const ARCHIVE = 'https://github.com/godotengine/godot/releases/download/{version}-stable/Godot_v{version}-stable_export_templates.tpz';
// `entry`: the file in the archive's templates/ folder (and the name its checksum is kept under). `inner`: the Mac's
// is a zip again. `exe`: where the game folder gets it. `ignore`: lines for .git/info/exclude, so an update or Repair
// never takes the copy for a changed game file.
const KINDS = {
  win32: { entry: 'windows_release_x86_64.exe', file: 'release_x86_64.exe', exe: 'ClaudeZombies.exe', ignore: ['/ClaudeZombies.exe*'] },
  darwin: {
    entry: 'macos.zip', inner: 'macos_template.app/Contents/MacOS/godot_macos_release.universal', file: 'release_universal',
    exe: path.join(mac.GAME_APP, 'Contents', 'MacOS', mac.GAME_BINARY), ignore: [`/${mac.GAME_APP}*/`, `/${mac.GAME_ICON}`],
  },
};
const kindFor = (platform) => KINDS[platform] || null;

const sizeOf = (file) => { try { return fs.statSync(file).size; } catch (_) { return -1; } };
function sha256(file) {
  return new Promise((resolve, reject) => {
    const h = crypto.createHash('sha256');
    fs.createReadStream(file).on('data', (d) => h.update(d)).on('end', () => resolve(h.digest('hex'))).on('error', reject);
  });
}
/** fetch() for a file on this disk, as far as zip_range.js uses it. */
function fileFetch(file) {
  return async (_url, { headers, signal } = {}) => {
    const size = fs.statSync(file).size;
    const [, a, b] = /^bytes=(\d+)-(\d+)$/.exec(headers.Range);
    const start = Number(a); const end = Math.min(Number(b), size - 1);
    return new Response(Readable.toWeb(fs.createReadStream(file, { start, end, signal })), { status: 206, headers: { 'content-range': `bytes ${start}-${end}/${size}` } });
  };
}

/**
 * The release build for `platform` in `dir`, downloaded once per engine version. Resolves { file, size, sha256 }.
 * o: dir, version, platform, sha256 (the pinned digest), url (instead of the official archive), verify (read the whole
 * file again), signal, onProgress(got, total), log.
 */
async function fetchRelease(o) {
  const kind = kindFor(o.platform);
  const file = path.join(o.dir, kind.file);
  const note = `${file}.json`;
  let have = null;
  try { have = JSON.parse(fs.readFileSync(note, 'utf8')); } catch (_) { /* not here yet */ }
  if (have && have.version === o.version && sizeOf(file) === have.size) {
    if (!o.verify || await sha256(file) === have.sha256) return { file, size: have.size, sha256: have.sha256 };
    o.log('fast engine: the stored copy is damaged, fetching it again');
  }
  await fsp.mkdir(o.dir, { recursive: true });
  removeFile(note);
  const url = (o.url || ARCHIVE).replaceAll('{version}', o.version);
  if (!o.sha256) o.log(`fast engine: no checksum on record for ${kind.entry} of ${o.version}; only the archive's own is checked`);
  o.log(`fast engine: fetching ${kind.entry} out of ${url}`);
  const opts = { signal: o.signal, retryDelayMs: o.retryDelayMs };
  const first = kind.inner ? path.join(o.dir, kind.entry) : file;
  let got = await extractEntry(url, `templates/${kind.entry}`, first, { ...opts, sha256: o.sha256, onProgress: o.onProgress });
  if (kind.inner) {
    try { got = await extractEntry('', kind.inner, file, { ...opts, fetchImpl: fileFetch(first) }); } finally { removeFile(first); }
    fs.chmodSync(file, 0o755);
    if (await mac.makeRunnable(file, o.log)) got = { size: sizeOf(file), sha256: await sha256(file) };
  }
  fs.writeFileSync(note, JSON.stringify({ version: o.version, size: got.size, sha256: got.sha256 }));
  return { file, size: got.size, sha256: got.sha256 };
}

/** Copies the release build into the game folder. Resolves the path of the program to start. */
async function place({ platform, release, gameDir, version, icon, log }) {
  const exe = path.join(gameDir, kindFor(platform).exe);
  if (platform === 'darwin') await mac.buildGameApp({ gameDir, binary: release.file, version, icon, log });
  else {
    const tmp = `${exe}.part`;
    try {
      await fsp.copyFile(release.file, tmp);
      await fsp.rename(tmp, exe);
    } finally { removeFile(tmp); }
  }
  // an antivirus that does not like the file takes it away at once
  if (sizeOf(exe) !== release.size) throw Object.assign(new Error(`${exe} is missing or incomplete right after it was written`), { code: 'EACCES' });
  return exe;
}

// What the release build answers with an error and quits, and what it silently ignores: with one of these in the
// player's extra arguments the game starts with the editor build, as it always did.
const EDITOR_ARGS = new Set(['--path', '--scene', '--main-pack', '--remote-fs', '--remote-fs-password', '--remote-debug',
  '-s', '--script', '--main-loop', '--check-only', '-e', '--editor', '-p', '--project-manager', '--recovery-mode', '--import',
  '--debug-server', '--lsp-port', '--dap-port', '--debug-collisions', '--debug-paths', '--debug-navigation', '--debug-avoidance',
  '--debug-stringnames', '--debug-canvas-item-redraw', '--gpu-abort', '--extra-gpu-memory-tracking', '--accurate-breadcrumbs',
  '--benchmark', '--benchmark-file']);
/** The first of the engine arguments that only the editor build understands (a scene to start counts), or null. */
function editorArg(args) {
  return args.find((a) => EDITOR_ARGS.has(a) || /^--(export|dump|doctool|convert|validate|build)/.test(a) ||
    /^uid:\/\/|\.(tscn|scn|escn|tres|res)$|project\.godot$/i.test(a)) || null;
}

/** One plain sentence for the player: the fast engine is not in use, and why. */
function whyNot(e, platform) {
  const c = (e && e.code) || '';
  const rest = 'The game plays with the standard engine.';
  if (['network', 'http', 'no_ranges'].includes(c)) return `The fast engine could not be downloaded. ${rest}`;
  if (['checksum', 'corrupt', 'not_zip', 'no_entry', 'unsupported'].includes(c)) return `The fast engine did not pass its safety check. ${rest}`;
  if (c === 'ENOSPC') return `There is no room on the disk for the fast engine. ${rest}`;
  if (['EACCES', 'EPERM', 'EBUSY', 'ENOENT', 'UNKNOWN'].includes(c)) {
    return `${platform === 'darwin' ? 'macOS' : 'Your antivirus or Windows'} may have blocked the fast engine. ${rest}`;
  }
  return `The fast engine could not be set up. ${rest}`;
}

module.exports = { kindFor, fetchRelease, place, editorArg, whyNot, fileFetch, sizeOf, sha256 };
