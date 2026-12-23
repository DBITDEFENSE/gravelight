'use strict';
// The fast engine: fetching it, putting it into the game folder, starting the game with it, and every way back to the
// standard engine. A local web server plays the download site; no real process starts.
const test = require('node:test');
const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { makeZip, serve } = require('./helpers');
const { GameManager, MARKER } = require('../src/manager');
const fast = require('../src/fast_engine');
const real = require('../config.json');

const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');
const build = crypto.randomBytes(150000);                                    // stands for the release build
const macZip = makeZip([{ name: 'macos_template.app/Contents/Info.plist', data: 'x' }, { name: 'macos_template.app/Contents/MacOS/godot_macos_release.universal', data: build }]);
const archive = makeZip([{ name: 'templates/version.txt', data: '4.7.2.stable' }, { name: 'templates/windows_release_x86_64.exe', data: build }, { name: 'templates/macos.zip', data: macZip }]);
const V = real.godot.version;
let web; let tmp;
test.before(async () => { web = await serve({ [`/${V}.tpz`]: archive }); tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-engine-')); });
test.after(async () => { await web.close(); await fs.promises.rm(tmp, { recursive: true, force: true }); });
test.beforeEach(() => { for (const k of Object.keys(web.opts)) delete web.opts[k]; web.requests = 0; });

/** An installed game (its files are stand-ins) and a manager whose game processes are stand-ins too. */
function installed({ platform = 'win32', pin = sha(build), scene = real.mainScene } = {}) {
  const root = fs.mkdtempSync(path.join(tmp, 'pc-'));
  const game = path.join(root, 'My Games', 'Zömbies');
  fs.mkdirSync(path.join(game, '.git', 'info'), { recursive: true });
  fs.mkdirSync(path.join(game, '.godot', 'imported'), { recursive: true });
  fs.writeFileSync(path.join(game, 'project.godot'), `config_version=5\n\n[application]\n\nrun/main_scene="${scene}"\n`);
  fs.writeFileSync(path.join(game, MARKER), JSON.stringify({ managedBy: 'launcher', branch: 'master', sha: 'abc', lfsSha: 'abc', importedSha: 'abc' }));
  const settings = { installDir: game, channel: 'stable', renderingDriver: 'auto', extraArgs: '' };
  const config = { ...real, godot: { version: V, templatesUrl: `${web.url}/{version}.tpz`, templates: { [V]: { 'windows_release_x86_64.exe': pin, 'macos.zip': sha(macZip) } } } };
  const ev = []; const started = [];
  const m = new GameManager({
    dataDir: path.join(root, 'data'), config, getSettings: () => settings, emit: (e, p) => ev.push([e, p]), platform, earlyExitMs: 500,
    findGame: async () => [],
    spawn: (exe, args, opts) => {
      const child = new EventEmitter();
      started.push({ exe, args, opts, child });
      child.pid = 100 + started.length; child.unref = () => {};
      const code = m.refuse && m.refuse(exe);
      setImmediate(() => (code ? child.emit('error', Object.assign(new Error(code), { code })) : child.emit('spawn')));
      return child;
    },
  });
  m.git = 'git';
  m.headSha = async () => 'abc';
  fs.mkdirSync(path.dirname(m.godotExe()), { recursive: true });
  fs.writeFileSync(m.godotExe(), 'the editor build');
  return { m, settings, game, ev, started, config };
}

test('it is fetched once, checked, copied into the game folder and hidden from git', async () => {
  const { m, game, ev } = installed();
  assert.equal(m.fastReady(), false);
  assert.equal(await m.setupFastEngine(), true);
  assert.ok(fs.readFileSync(path.join(game, 'ClaudeZombies.exe')).equals(build));
  assert.deepEqual((await m.status()).fast, { wanted: true, ready: true, note: null });
  assert.match(fs.readFileSync(path.join(game, '.git', 'info', 'exclude'), 'utf8'), /^\/ClaudeZombies\.exe\*$/m);
  assert.ok(ev.some(([e, p]) => e === 'progress' && p && p.label === 'Setting up the fast engine'));
  web.requests = 0;
  await m.setupFastEngine();
  fs.unlinkSync(path.join(game, 'ClaudeZombies.exe')); // an uninstall, or an antivirus: the stored copy is still there
  assert.equal(m.fastReady(), false);
  assert.equal(await m.setupFastEngine(), true);
  assert.equal(web.requests, 0, 'nothing is downloaded twice');
  assert.equal(fs.readFileSync(path.join(game, '.git', 'info', 'exclude'), 'utf8').match(/ClaudeZombies/g).length, 1);
});

test('a new engine version fetches its own build', async () => {
  const { m, game } = installed();
  await m.setupFastEngine();
  fs.mkdirSync(path.join(game, 'launcher'));
  fs.writeFileSync(path.join(game, 'launcher', 'feed.json'), JSON.stringify({ godot: { version: '4.8', templates: { 4.8: { 'windows_release_x86_64.exe': sha(Buffer.from('newer')) } } } }));
  assert.equal(m.godotVersion(), '4.8');
  assert.equal(m.fastReady(), false);
  assert.equal(m.playArgs().fast, false, 'an engine of the wrong version never starts the game');
  web.files['/4.8.tpz'] = makeZip([{ name: 'templates/windows_release_x86_64.exe', data: 'newer' }]);
  assert.equal(await m.setupFastEngine(), true);
  assert.equal(fs.readFileSync(m.fastExe(), 'utf8'), 'newer');
});

test('Repair reads the stored copy again and replaces a damaged one', async () => {
  const { m } = installed();
  await m.setupFastEngine();
  const store = path.join(path.dirname(m.godotExe()), 'release_x86_64.exe');
  const bad = Buffer.from(build); bad[70000] ^= 1;
  fs.writeFileSync(store, bad); fs.writeFileSync(m.fastExe(), bad);
  assert.equal(await m.op('repair', () => m.ensureFast({ verify: true })), true);
  assert.ok(fs.readFileSync(store).equals(build) && fs.readFileSync(m.fastExe()).equals(build));
});

test('whatever goes wrong, the setup ends with one plain line and the game plays with the standard engine', async () => {
  const words = {
    offline: [/could not be downloaded/, (x) => { x.config.godot.templatesUrl = 'http://127.0.0.1:9/{version}'; }],
    'no partial downloads': [/could not be downloaded/, () => { web.opts.ranges = false; }],
    'the archive is gone': [/could not be downloaded/, () => { web.opts.status = 404; }],
    'another file than expected': [/did not pass its safety check/, () => {}, { pin: '0'.repeat(64) }],
    'taken away by an antivirus': [/antivirus or Windows may have blocked/, (x) => { x.copy = async (_, to) => fs.writeFileSync(to, 'cut'); }],
    'writing it is refused': [/antivirus or Windows may have blocked/, (x) => { x.copy = async () => { throw Object.assign(new Error('no'), { code: 'EPERM' }); }; }],
    'the disk is full': [/no room on the disk/, (x) => { x.copy = async () => { throw Object.assign(new Error('full'), { code: 'ENOSPC' }); }; }],
  };
  const copyFile = fs.promises.copyFile;
  const fetchRelease = fast.fetchRelease;
  fast.fetchRelease = (o) => fetchRelease({ ...o, retryDelayMs: 1 });
  try {
    for (const [name, [re, prepare, how]] of Object.entries(words)) {
      const x = installed(how);
      prepare(x);
      if (x.copy) fs.promises.copyFile = x.copy;
      assert.equal(await x.m.setupFastEngine(), false, name);
      fs.promises.copyFile = copyFile;
      delete web.opts.ranges; delete web.opts.status;
      const st = await x.m.status();
      assert.match(st.fast.note, re, name);
      assert.match(st.fast.note, /plays with the standard engine\.$/, name);
      assert.equal(st.lastError, null, `${name}: not an error of the operation`);
      assert.equal(st.fast.ready, false, name);
      await x.m.play();
      assert.equal(x.started[0].exe, x.m.godotExe(), name);
      assert.ok(!fs.readdirSync(x.game).some((f) => f.endsWith('.part')), `${name}: nothing half written stays`);
    }
  } finally { fs.promises.copyFile = copyFile; fast.fetchRelease = fetchRelease; }
});

test('PLAY: the fast engine gets no path and no scene; the player\'s other arguments stay', async () => {
  const { m, settings, started } = installed();
  await m.setupFastEngine();
  Object.assign(settings, { renderingDriver: 'd3d12', fullscreen: true, extraArgs: '--resolution 1920x1080 -- --frame-log' });
  const r = await m.play();
  assert.equal(r.fast, true);
  const log = path.join(m.gameLogDir(), 'game_last.log');
  assert.equal(started[0].exe, m.fastExe());
  assert.deepEqual(started[0].args, ['--log-file', log, '--rendering-driver', 'd3d12', '--fullscreen', '--resolution', '1920x1080', '--', '--frame-log']);
  assert.equal(started[0].opts.cwd, m.gameDir);
  assert.match(fs.readFileSync(m.playLogPath(), 'utf8'), /engine: fast/);
});

test('PLAY: what only the standard engine can do uses it, and the log says why', async () => {
  const { m, settings } = installed();
  await m.setupFastEngine();
  const std = (re) => {
    const a = m.playArgs();
    assert.equal(a.fast, false); assert.match(a.why, re);
    assert.equal(a.exe, m.godotExe());
    assert.equal(a.args[a.args.indexOf('--path') + 1], m.gameDir);
    assert.ok(a.args.includes(real.mainScene));
  };
  settings.safeMode = true; std(/safe mode/);
  settings.safeMode = false; settings.fastEngine = false; std(/is off/);
  settings.fastEngine = true;
  for (const extra of ['res://gravelight/maps/map01.tscn', 'maps/test.tscn', '--script x.gd', '--debug-collisions', '--remote-debug tcp://127.0.0.1:6007', '-e']) { settings.extraArgs = extra; std(/does not know/); }
  for (const extra of ['', '--windowed --resolution 1280x720', '--render-thread separate', '-- res://x.tscn --script']) { settings.extraArgs = extra; assert.equal(m.playArgs().fast, true, extra); }
  const other = installed({ scene: 'res://other.tscn' });
  await other.m.setupFastEngine();
  assert.match(other.m.playArgs().why, /another scene/);
  const uid = installed({ scene: 'uid://b2vbecom5x2vh' });
  await uid.m.setupFastEngine();
  assert.equal(uid.m.playArgs().fast, true);
});

test('PLAY: a fast engine that does not start is replaced by the standard one on the spot', async () => {
  const { m, started } = installed();
  await m.setupFastEngine();
  m.refuse = (exe) => (exe === m.fastExe() ? 'EPERM' : null);
  const r = await m.play();
  assert.deepEqual(started.map((s) => s.exe), [m.fastExe(), m.godotExe()]);
  assert.equal(r.fast, false);
  assert.match(r.note, /antivirus or Windows may have blocked the fast engine\. The game plays with the standard engine\./);
  const both = installed();
  await both.m.setupFastEngine();
  both.m.refuse = () => 'EPERM';
  await assert.rejects(both.m.play(), (e) => e.code === 'spawn' && /antivirus/.test(e.message));
});

test('PLAY: a fast engine that ends right after its start offers safe mode, whatever its exit code', async () => {
  const { m, ev, started } = installed();
  await m.setupFastEngine();
  await m.play();
  started[0].child.emit('exit', 1, null);
  const failed = () => ev.filter(([e, p]) => e === 'game' && p.state === 'failed').map(([, p]) => p);
  assert.equal(failed()[0].offerSafe, true);
  await m.play({ safe: true });
  assert.equal(started[1].exe, m.godotExe());
  started[1].child.emit('exit', 1, null);
  assert.equal(failed()[1].offerSafe, false);
});

test('the quiet setup never stands in the way: PLAY works meanwhile, an update takes its place', async () => {
  const { m, started } = installed();
  web.opts.slowMs = 40;
  const quiet = m.setupFastEngine();
  await new Promise((r) => setTimeout(r, 60));
  assert.equal(m.busy, 'engine');
  m.assertSettingsChange({ channel: 'x' }, { channel: 'stable' });
  await m.play();
  assert.equal(started[0].exe, m.godotExe(), 'not ready yet: the standard engine');
  const order = [];
  const update = m.op('update', async () => { order.push(m.busy); return 'updated'; });
  assert.equal(await quiet, false);
  assert.equal(await update, 'updated');
  assert.deepEqual(order, ['update']);
  await assert.rejects(Promise.all([m.op('update', () => new Promise((r) => setTimeout(r, 50))), m.setupFastEngine()]), { code: 'busy' });
});

test('Cancel during the last step skips the fast engine and keeps the finished install', async () => {
  const { m } = installed();
  web.opts.slowMs = 40;
  const op = m.op('prepare', async () => { const ok = await m.ensureFast(); return ok; });
  await new Promise((r) => setTimeout(r, 60));
  m.cancel();
  assert.equal(await op, false);
  const st = await m.status();
  assert.match(st.fast.note, /was skipped/);
  assert.equal(st.lastError, null);
});

test('a Mac\'s build comes out of the zip inside the archive', async () => {
  const dir = path.join(tmp, 'mac');
  const log = [];
  const o = { dir, version: V, platform: 'darwin', sha256: sha(macZip), url: `${web.url}/{version}.tpz`, log: (l) => log.push(l) };
  const r = await fast.fetchRelease(o);
  assert.equal(path.basename(r.file), 'release_universal');
  assert.ok(fs.readFileSync(r.file).subarray(0, build.length).equals(build));
  assert.deepEqual(fs.readdirSync(dir).sort(), ['release_universal', 'release_universal.json'], 'the inner zip is gone');
  await assert.rejects(fast.fetchRelease({ ...o, dir: path.join(tmp, 'mac2'), sha256: '0'.repeat(64) }), { code: 'checksum' });
  assert.deepEqual(fs.readdirSync(path.join(tmp, 'mac2')), []);
  assert.match(fast.whyNot({ code: 'EACCES' }, 'darwin'), /^macOS may have blocked/);
});

test('the pinned checksums are those of this engine version, one per system', () => {
  for (const platform of ['win32', 'darwin']) assert.match(real.godot.templates[V][fast.kindFor(platform).entry], /^[0-9a-f]{64}$/);
  assert.equal(real.godot.templatesUrl, undefined, 'players download from the official address');
  assert.equal(fast.kindFor('linux'), null);
});
