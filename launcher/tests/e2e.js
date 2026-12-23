'use strict';
// The whole life of an install, for real: the real manager, Git, Git LFS and engine, and a game of a few KB in a
// repository made here (never the game's own: its downloads are counted). Installed, played, updated, stopped half way,
// repaired and uninstalled, in folders with spaces and accents.
//   node tests/e2e.js <work folder> [--window] [--keep]
//     --window  also with a real window: waits for it, brings it to the front, ends it
//     --keep    installs once more at the end and leaves it there (tests/packaged.js plays it with the built launcher)
// Without the variables below the engine is downloaded from its official pages, as a player's launcher does.
//   CZ_E2E_GODOT      a folder with the editor build            CZ_E2E_TEMPLATES  a folder with the release templates
//   CZ_E2E_ADDON      a folder with a native add-on (.gdextension) to put into the game
//   CZ_E2E_DRIVER     the graphics API of the window part       CZ_E2E_SHOT       where its screenshot goes (a Mac)
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { pathToFileURL } = require('node:url');
const { makeZip, serve } = require('./helpers');
const { GameManager } = require('../src/manager');
const real = require('../config.json');

const work = path.resolve(process.argv[2] || 'e2e');
const windowed = process.argv.includes('--window');
const { CZ_E2E_GODOT: GODOT, CZ_E2E_TEMPLATES: TEMPLATES, CZ_E2E_ADDON: ADDON, CZ_E2E_DRIVER: DRIVER, CZ_E2E_SHOT: SHOT } = process.env;
if (fs.existsSync(work) && fs.readdirSync(work).length) throw new Error(`${work} is not empty`);
fs.mkdirSync(work, { recursive: true });
// nothing of this may reach the player's own settings, saves or Git configuration
for (const k of ['APPDATA', 'LOCALAPPDATA']) if (process.env[k]) { process.env[`CZ_REAL_${k}`] = process.env[k]; process.env[k] = path.join(work, k); fs.mkdirSync(process.env[k]); }
process.env.GIT_CONFIG_GLOBAL = path.join(work, 'gitconfig');
fs.writeFileSync(process.env.GIT_CONFIG_GLOBAL, '[user]\n\tname = test\n\temail = test@example.org\n[init]\n\tdefaultBranch = master\n[core]\n\tautocrlf = false\n');

const src = path.join(work, 'src'); const origin = path.join(work, 'origin.git'); const gameDir = path.join(work, 'My Games', 'Zömbies');
const git = (cwd, ...a) => execFileSync('git', a, { cwd, stdio: ['ignore', 'pipe', 'pipe'] }).toString().trim();
const put = (file, text) => { fs.mkdirSync(path.dirname(path.join(src, file)), { recursive: true }); fs.writeFileSync(path.join(src, file), text); };
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
const t0 = Date.now();
const say = (s) => console.log(`${String(((Date.now() - t0) / 1000).toFixed(1)).padStart(6)} s  ${s}`);

/** A picture of random dots, `w` pixels wide. */
function png(w) {
  const chunk = (type, data) => {
    const b = Buffer.concat([Buffer.from(type), data]); const len = Buffer.alloc(4); const crc = Buffer.alloc(4);
    len.writeUInt32BE(data.length); crc.writeUInt32BE(zlib.crc32(b));
    return Buffer.concat([len, b, crc]);
  };
  const head = Buffer.alloc(13); head.writeUInt32BE(w, 0); head.writeUInt32BE(w, 4); head.set([8, 2, 0, 0, 0], 8);
  const rows = Buffer.concat(Array.from({ length: w }, () => Buffer.concat([Buffer.from([0]), crypto.randomBytes(w * 3)])));
  return Buffer.concat([Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(rows)), chunk('IEND', Buffer.alloc(0))]);
}

/** The next version of the tiny game, in the repository. Its picture is 60 + n pixels wide. */
function release(n) {
  put('gravelight/ui/main_menu.gd', `extends Node3D
const BUILD := ${n}
func _ready() -> void:
	var picture: Texture2D = load("res://assets/lamp.png")
	var last: Texture2D = load("res://world/last.png")
	print("E2E build=", BUILD, " engine=", "standard" if OS.has_feature("editor") else "fast", " picture=", picture.get_width() if picture else 0, " last=", last.get_width() if last else 0,
		" addon=", ClassDB.class_exists("WebRTCLibPeerConnection"), " few_workers=", OS.has_feature("gl_safe_workers"),
		" args=", OS.get_cmdline_user_args(), " arch=", Engine.get_architecture_name(), " driver=", RenderingServer.get_current_rendering_driver_name(),
		" gpu=", RenderingServer.get_video_adapter_name(), " sound=", AudioServer.get_driver_name(), " microphone=", ProjectSettings.get_setting("audio/driver/enable_input"), " user=", OS.get_user_data_dir())
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 3)
	add_child(camera)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.rotation = Vector3(0.5, 0.7, 0)
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = picture
	box.material_override = paint
	add_child(box)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.5, 0)
	add_child(sun)
	if AudioServer.get_driver_name() == "CoreAudio" and ProjectSettings.get_setting("audio/driver/enable_input"):
		var opened := AudioServer.set_input_device_active(true) == OK
		await get_tree().create_timer(2.0).timeout
		print("MIC opened=", opened, " frames=", AudioServer.get_input_frames_available())
`);
  put('assets/lamp.png', png(60 + n));
  put('launcher/feed.json', JSON.stringify({ excludeFolders: ['docs/', 'tests/'], news: Array.from({ length: n }, (_, i) => ({ id: `n${i + 1}`, date: `2026-12-0${i + 1}`, title: `Version ${i + 1}` })) }));
  git(src, 'add', '-A');
  git(src, 'commit', '-qm', `version ${n}`);
  git(src, 'push', '-q', 'origin', 'master');
  return git(src, 'rev-parse', 'HEAD');
}

(async () => {
  // ---------- the tiny game and its repository ----------
  git(work, 'init', '-q', '--bare', origin);
  for (const k of ['uploadpack.allowFilter', 'uploadpack.allowAnySHA1InWant']) git(origin, 'config', k, 'true');
  git(work, 'init', '-q', src);
  git(src, 'lfs', 'install', '--local');
  git(src, 'remote', 'add', 'origin', pathToFileURL(origin).href);
  put('.gitattributes', '*.png filter=lfs diff=lfs merge=lfs -text\n*.dll filter=lfs diff=lfs merge=lfs -text\n*.dylib filter=lfs diff=lfs merge=lfs -text\n* -text\n');
  put('.gitignore', '.godot/\n*.import\n*.uid\nlogs/\n');
  put('project.godot', `config_version=5\n\n[application]\n\nconfig/name="CZ E2E"\nrun/main_scene="${real.mainScene}"\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="CZ E2E"\nrun/flush_stdout_on_print=true\n\n[audio]\n\ndriver/enable_input=true\n\n[rendering]\n\nrenderer/rendering_method="forward_plus"\ntextures/vram_compression/import_etc2_astc=true\n`);
  put('gravelight/ui/main_menu.tscn', '[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://gravelight/ui/main_menu.gd" id="1"]\n\n[node name="Main" type="Node3D"]\nscript = ExtResource("1")\n');
  put('docs/picture.png', png(90)); put('docs/words.md', 'not for players'); put('tests/a.gd', 'extends Node\n');
  put('world/last.png', png(40)); // after the folders that are left out, where Git LFS once stopped looking
  // not the "~" copies of its libraries: a Godot that runs with the same add-on leaves them there
  if (ADDON) fs.cpSync(ADDON, path.join(src, 'addons', path.basename(ADDON)), { recursive: true, filter: (f) => !path.basename(f).startsWith('~') });
  const first = release(1);

  // ---------- the launcher ----------
  const config = structuredClone(real);
  config.repoUrl = pathToFileURL(origin).href;
  config.freeSpaceGB = 2;
  let web = null;
  const kind = require('../src/fast_engine').kindFor(process.platform);
  if (TEMPLATES) {
    const build = fs.readFileSync(path.join(TEMPLATES, kind.entry));
    web = await serve({ [`/${config.godot.version}.tpz`]: makeZip([{ name: `templates/${kind.entry}`, data: build, stored: true }]) });
    config.godot.templatesUrl = `${web.url}/{version}.tpz`;
  }
  const settings = { installDir: gameDir, channel: 'stable', renderingDriver: 'auto', extraArgs: '' };
  const seen = []; let onProgress = null;
  const m = new GameManager({
    dataDir: path.join(work, 'Launcher dâta'), config, getSettings: () => settings, icon: path.join(__dirname, '..', 'build', 'icon.icns'),
    emit: (e, p) => {
      if (e === 'progress' && p && seen.at(-1) !== p.label) { seen.push(p.label); say(`  ${p.label}`); }
      if (e === 'progress' && p && onProgress) onProgress(p);
      if (e === 'game') seen.push(`game ${p.state}`);
      if (e === 'log' && /crash|failed|fast engine|sign/i.test(JSON.stringify(p))) say(`  log: ${JSON.stringify(p).slice(0, 300)}`);
    },
  });
  if (GODOT) {
    fs.mkdirSync(path.dirname(m.godotExe()), { recursive: true });
    for (const f of fs.readdirSync(GODOT).filter((x) => x.includes(config.godot.version))) fs.cpSync(path.join(GODOT, f), path.join(path.dirname(m.godotExe()), f), { recursive: true });
  }
  const file = (...p) => path.join(gameDir, ...p);
  const quietArgs = '--headless --audio-driver Dummy --quit-after 40 -- --hello';

  /** PLAY, wait for the end, and what the game said about itself. */
  async function play(opts) {
    settings.extraArgs = quietArgs;
    const r = await m.play(opts);
    const g = m.game;
    const alive = setInterval(() => {}, 1000); // the game is detached and does not keep this script alive
    await g.exitPromise;
    clearInterval(alive);
    const line = /^E2E .*$/m.exec(fs.readFileSync(g.gameLog, 'utf8'));
    assert.ok(line, `the game did not reach its main scene: ${fs.readFileSync(m.playLogPath(), 'utf8').slice(-1500)}`);
    say(`  ${line[0]}`);
    assert.equal(g.code, 0);
    assert.match(line[0], / last=40 .* args=\["--hello"\]/);
    if (ADDON) assert.match(line[0], /addon=true/);
    assert.equal(r.note, undefined);
    return line[0];
  }
  async function healthy(sha) {
    const st = await m.status();
    assert.deepEqual({ head: st.head, files: st.needsFiles, assets: st.needsImport, engine: st.engineReady, fast: st.fast }, { head: sha, files: false, assets: false, engine: true, fast: { wanted: true, ready: true, note: null } });
    assert.equal(await m.gitRun(['status', '--porcelain'], { cwd: gameDir }).then((r) => r.stdout), '', 'git sees no foreign files in the game folder');
    return st;
  }

  say('requirements');
  console.log(JSON.stringify(await m.requirements()));

  say('INSTALL');
  await m.install();
  await healthy(first);
  assert.ok(!fs.existsSync(file('docs')) && !fs.existsSync(file('tests')), 'what players do not need is not there');
  assert.equal(fs.readFileSync(file('assets', 'lamp.png')).subarray(1, 4).toString(), 'PNG', 'the picture, not its LFS pointer');
  const stored = () => fs.readdirSync(file('.git', 'lfs', 'objects'), { recursive: true }).filter((f) => /[0-9a-f]{64}$/.test(f)).map((f) => path.basename(f));
  const wanted = (await m.gitRun(['lfs', 'ls-files', '--long'], { cwd: src })).stdout.split('\n').filter((l) => l && !/ docs\//.test(l)).map((l) => l.split(' ')[0]);
  assert.deepEqual(stored().sort(), [...new Set(wanted)].sort(), 'only the big files this install needs were downloaded');
  assert.equal((await m.gitRun(['rev-list', '--objects', '--all', '--missing=print'], { cwd: gameDir })).stdout.match(/^\?/gm)?.length, 3, 'nothing of the left-out folders was fetched');
  assert.match(await play(), /build=1 engine=fast picture=61 /);

  say('a game that runs is found, protects its files and can be ended');
  settings.extraArgs = '--headless --audio-driver Dummy';
  const running = await m.play();
  for (let i = 0; !/^E2E /m.test(fs.readFileSync(m.game.gameLog, { encoding: 'utf8', flag: 'a+' })); i++) {
    if (i > 300) { process.kill(m.game.pid); assert.fail('the game did not write its first line within a minute'); } // the release build writes it at once only with run/flush_stdout_on_print
    await pause(200);
  }
  assert.deepEqual(await m.findGame(), [running.pid]);
  await assert.rejects(m.update(), { code: 'running' });
  const { game } = m; m.game = null; // the launcher was closed and opened again
  await assert.rejects(m.play(), (e) => e.code === 'running' && e.pids[0] === running.pid);
  m.game = game;
  assert.equal(await m.gameAction('end', [running.pid]), true);
  await game.exitPromise;
  assert.deepEqual(await m.findGame(), []);
  assert.equal(seen.at(-1), 'game exited', 'the player ended it: not reported as a failure');

  say('SAFE MODE');
  assert.match(await play({ safe: true }), /build=1 engine=standard .*few_workers=true/);

  say('UPDATE');
  const second = release(2);
  assert.deepEqual(await m.checkForUpdate(), { available: true });
  assert.deepEqual((await m.patchNotes()).incoming.map((n) => n.title), ['Version 2']);
  assert.match(await play(), /build=1 /, 'the installed version plays while the update waits');
  await m.update();
  await healthy(second);
  assert.match(await play(), /build=2 engine=fast picture=62 /);

  say('AN UPDATE THAT IS STOPPED, AND ONE WHOSE FILES DO NOT ARRIVE');
  const third = release(3);
  onProgress = (p) => { if (p.step === 'lfs') { onProgress = null; m.cancel(); } };
  await assert.rejects(m.update(), (e) => e.cancelled);
  assert.equal((await healthy(second)).updateAvailable, true);
  assert.match(await play(), /build=2 engine=fast picture=62 /);
  const oid = /oid sha256:([0-9a-f]{64})/.exec(git(src, 'show', 'HEAD:assets/lamp.png'))[1];
  const blob = path.join(origin, 'lfs', 'objects', oid.slice(0, 2), oid.slice(2, 4), oid);
  fs.renameSync(blob, `${blob}.gone`);
  await assert.rejects(m.update(), /The installed version is still here and plays\./);
  await healthy(second);
  assert.match(await play(), /build=2 engine=fast picture=62 /);
  fs.renameSync(`${blob}.gone`, blob);
  await m.update();
  await healthy(third);
  assert.match(await play(), /build=3 engine=fast picture=63 /);

  say('REPAIR');
  fs.writeFileSync(file('gravelight', 'ui', 'main_menu.gd'), 'broken');
  fs.unlinkSync(file('assets', 'lamp.png'));
  fs.writeFileSync(file('.git', 'index.lock'), ''); // a git that was ended in the middle
  const engine = m.fastExe();
  const fd = fs.openSync(engine, 'r+'); fs.writeSync(fd, Buffer.alloc(4096, 7), 0, 4096, 65536); fs.closeSync(fd);
  await m.repair();
  await healthy(third);
  assert.match(await play(), /build=3 engine=fast picture=63 /);

  if (windowed) {
    say('A REAL WINDOW');
    settings.extraArgs = '--audio-driver Dummy --windowed --resolution 1000x640';
    if (DRIVER) settings.renderingDriver = DRIVER;
    const r = await m.play();
    const alive = setInterval(() => {}, 1000);
    assert.equal(await m.waitForWindow(r.pid), 'window');
    assert.equal(await m.gameAction('focus', [r.pid]), true);
    await pause(3000);
    if (SHOT) execFileSync('/usr/sbin/screencapture', ['-x', SHOT]);
    if (process.platform === 'darwin') say(`  in front: ${execFileSync('/bin/sh', ['-c', '/usr/bin/lsappinfo info -only name "$(/usr/bin/lsappinfo front)"'], { encoding: 'utf8' }).trim()}`);
    say(`  ${/^E2E .*$/m.exec(fs.readFileSync(m.game.gameLog, 'utf8'))[0]}`);
    const g = m.game;
    assert.equal(await m.gameAction('end', [r.pid]), true);
    await g.exitPromise; clearInterval(alive);
    settings.renderingDriver = 'auto';
  }

  say('UNINSTALL');
  await m.uninstall();
  assert.ok(!fs.existsSync(gameDir));
  assert.ok(fs.existsSync(m.godotExe()), 'the engine stays for the next install');
  assert.equal((await m.status()).installed, false);
  if (process.argv.includes('--keep')) {
    say('INSTALLED ONCE MORE, for the next test');
    await m.install();
    await healthy(third);
    assert.match(await play(), /build=3 engine=fast picture=63 /);
  }
  if (web) await web.close();
  say('done');
  console.log('E2E PASS');
  process.exit(0);
})().catch((e) => {
  console.error(e);
  const log = path.join(work, 'Launcher dâta', 'logs', 'launcher.log');
  if (fs.existsSync(log)) console.error(`--- launcher.log ---\n${fs.readFileSync(log, 'utf8').split('\n').slice(-60).join('\n')}`);
  console.log('E2E FAIL');
  process.exit(1);
});
