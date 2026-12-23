'use strict';
// The Mac half of the launcher. What is plain logic runs everywhere; the tests marked "on a Mac" use macOS's own
// programs and are skipped elsewhere.
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const mac = require('../src/mac');
const { run, Tracker } = require('../src/proc');
const { GameManager, exitWords, spawnErrorWords } = require('../src/manager');
const config = require('../config.json');

const onMac = { skip: process.platform !== 'darwin' && 'needs macOS' };
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
let tmp;
test.before(() => { tmp = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'czl-mac-')); });
test.after(() => fs.promises.rm(tmp, { recursive: true, force: true }));
const manager = (settings = {}) => new GameManager({ dataDir: path.join(tmp, 'data'), config, platform: 'darwin', getSettings: () => ({ installDir: path.join(tmp, 'game'), ...settings }) });

test('Git: Apple\'s stand-in is never called; the own copy comes first, then Homebrew, then real developer tools', async () => {
  const all = () => true;
  const tools = async () => ({ code: 0, stdout: '/Library/Developer/CommandLineTools\n' });
  assert.deepEqual(await mac.gitCandidates('/own/git', tools, all),
    ['/own/git', '/opt/homebrew/bin/git', '/usr/local/bin/git', '/opt/local/bin/git', '/Library/Developer/CommandLineTools/usr/bin/git']);
  const none = async () => ({ code: 2, stdout: '' });
  const list = await mac.gitCandidates('/own/git', none, all);
  assert.ok(!list.includes('/usr/bin/git') && list.length === 4);
  assert.deepEqual(await mac.gitCandidates('/own/git', none, () => false), []);
});

test('Git: the own copy is told where its parts are, a git of the player\'s only gets a full PATH', () => {
  const own = mac.ownGit('/Users/a b/data', '2.1').replaceAll('\\', '/');
  const env = mac.gitEnv(own, own, { PATH: '/usr/bin:/bin' });
  assert.equal(env.GIT_EXEC_PATH, '/Users/a b/data/git/2.1/libexec/git-core');
  assert.equal(env.GIT_TEMPLATE_DIR, '/Users/a b/data/git/2.1/share/git-core/templates');
  assert.equal(env.GIT_CONFIG_SYSTEM, '/Users/a b/data/git/2.1/etc/gitconfig');
  assert.ok(env.PATH.startsWith('/Users/a b/data/git/2.1/bin:/opt/homebrew/bin:') && env.PATH.endsWith(':/usr/bin:/bin'));
  assert.deepEqual(Object.keys(mac.gitEnv('/opt/homebrew/bin/git', own)), ['PATH']);
});

test('Git: both processors have a pinned download from the official releases', () => {
  assert.match(config.macGit.url, /^https:\/\/github\.com\/desktop\/dugite-native\/releases\/download\/v/);
  for (const arch of ['arm64', 'x64']) {
    assert.match(config.macGit[arch].file, new RegExp(`macOS-${arch}\\.tar\\.gz$`));
    assert.match(config.macGit[arch].sha256, /^[0-9a-f]{64}$/);
  }
});

test('the game\'s app says what it is: name, icon, a game, why it wants the microphone and the network', () => {
  const p = mac.gamePlist('4.7.2');
  for (const want of ['<key>CFBundleName</key><string>CLAUDE ZOMBIES</string>', `<key>CFBundleExecutable</key><string>${mac.GAME_BINARY}</string>`,
    '<key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>', '<key>NSMicrophoneUsageDescription</key>', '<key>NSLocalNetworkUsageDescription</key>',
    '<key>NSHighResolutionCapable</key><true/>', '<key>LSSupportsGameMode</key><true/>']) assert.ok(p.includes(want), want);
  assert.doesNotMatch(p, /gravelight(?!\.claudezombies)/i);
});

test('PLAY on a Mac: the app in the game folder, Metal by name, safe mode with the standard engine', () => {
  const m = manager({ renderingDriver: 'metal', fullscreen: true });
  assert.ok(m.fastExe().replaceAll('\\', '/').endsWith('/game/CLAUDE ZOMBIES.app/Contents/MacOS/CLAUDE ZOMBIES'));
  assert.ok(m.godotExe().replaceAll('\\', '/').endsWith(`/data/godot/${config.godot.version}/Godot.app/Contents/MacOS/Godot`));
  m.fastReady = () => true; m.projectScene = () => config.mainScene;
  assert.deepEqual(m.playArgs().args.slice(2), ['--rendering-driver', 'metal', '--fullscreen']);
  assert.equal(m.playArgs().exe, m.fastExe());
  assert.equal(m.playArgs({ safe: true }).exe, m.godotExe());
  assert.equal(m.playEnvironment(true, {}).GODOT_EDITOR_CUSTOM_FEATURES, 'gl_safe_workers');
  const windows = manager({ renderingDriver: 'd3d12' });
  assert.ok(!windows.playArgs().args.includes('d3d12'), 'a Windows graphics API is never asked for');
});

test('Metal is offered on Apple silicon only', async () => {
  const m = manager();
  m.translated = true;
  assert.deepEqual(await m.drivers(), ['metal', 'vulkan', 'opengl3']);
  if (process.arch !== 'arm64') { m.translated = false; assert.deepEqual(await m.drivers(), ['vulkan', 'opengl3']); }
});

test('a translated launcher asks for the real processor\'s half of the engine', async () => {
  const m = manager();
  m.translated = true;
  assert.deepEqual(await m.native('/x/Godot', ['--import']), ['/usr/bin/arch', ['-arm64', '/x/Godot', '--import']]);
  m.translated = false;
  assert.deepEqual(await m.native('/x/Godot', ['--import']), ['/x/Godot', ['--import']]);
});

test('the ends of a game in words for a Mac', () => {
  assert.match(exitWords(null, 'SIGSEGV'), /^crashed/);
  assert.match(exitWords(null, 'SIGKILL'), /ended by the system/);
  assert.match(exitWords(null, 'SIGTRAP'), /crashed \(SIGTRAP\)/);
  const refused = spawnErrorWords({ code: 'EACCES' }, '/a/Godot', 'darwin');
  assert.match(refused, /macOS refused/); assert.match(refused, /Open Anyway/);
  assert.doesNotMatch(refused, /Windows|antivirus/i);
});

test('voice chat: macOS is asked before the game starts, and without a microphone the engine is told to leave it alone', async () => {
  const gameDir = path.join(tmp, 'voice'); const file = path.join(gameDir, mac.MIC_FILE);
  const project = (more) => fs.writeFileSync(path.join(gameDir, 'project.godot'), `[audio]\n\ngeneral/text_to_speech=true\n; the microphone\n${more}\n`);
  fs.mkdirSync(path.join(gameDir, '.git', 'info'), { recursive: true }); project('driver/enable_input=true');
  const m = manager({ installDir: gameDir }); const said = []; m.emit = (e, p) => { if (e === 'game') said.push(p.state); };
  let there = true; let known = null; let answer = true; const look = mac.hasMicrophone; mac.hasMicrophone = async () => there;
  m.askMicrophone = async (asking) => { if (known == null) { asking(); known = answer; } return known; };
  try {
    assert.equal(await m.microphone(), true, 'the first time the player is asked');
    assert.deepEqual([said, fs.existsSync(file)], [['asking'], false], 'yes: the game does what it wants');
    assert.equal(await m.microphone(), false, 'and never again');
    known = null; answer = false; await m.microphone();
    assert.match(fs.readFileSync(file, 'utf8'), /^\[audio\]\n\ndriver\/enable_input=false$/m, 'no: the engine must not try, or it has no sound');
    known = true; await m.microphone(); assert.ok(!fs.existsSync(file), 'the player changed the answer in System Settings');
    there = false; known = null; said.length = 0;
    assert.deepEqual([await m.microphone(), said, fs.existsSync(file)], [false, [], true], 'a Mac without a microphone: no question');
    project('; no voice chat'); await m.microphone(); assert.ok(!fs.existsSync(file), 'a game that does not want one is left alone');
    project('driver/enable_input=true'); fs.writeFileSync(file, '; the player\'s own\n'); await m.microphone();
    assert.equal(fs.readFileSync(file, 'utf8'), '; the player\'s own\n');
    assert.match(fs.readFileSync(path.join(gameDir, '.git', 'info', 'exclude'), 'utf8'), /^\/override\.cfg$/m);
    m.platform = 'win32'; fs.rmSync(file); await m.microphone(); assert.ok(!fs.existsSync(file), 'Windows opens it only when somebody talks');
  } finally { mac.hasMicrophone = look; }
});

test('on a Mac: a microphone is found when macOS lists one', onMac, async () => {
  const listed = (await run('/usr/sbin/system_profiler', ['SPAudioDataType'])).stdout;
  assert.equal(await mac.hasMicrophone(), /Default Input Device: Yes/.test(listed), listed);
});

test('on a Mac: the game\'s app around a real program: started, found, ended', onMac, async () => {
  const gameDir = path.join(tmp, 'Spiel für alle'); fs.mkdirSync(gameDir);
  fs.writeFileSync(path.join(gameDir, 'project.godot'), 'here');
  const icon = path.join(__dirname, '..', 'build', 'icon.icns');
  for (let i = 0; i < 2; i++) await mac.buildGameApp({ gameDir, binary: process.execPath, version: '4.7.2', icon, log: assert.fail }); // twice: it replaces itself
  const app = path.join(gameDir, mac.GAME_APP);
  assert.equal(fs.readFileSync(path.join(app, 'Contents', 'Resources', 'project.godot'), 'utf8'), 'here');
  assert.equal((await run('/usr/bin/plutil', ['-lint', path.join(app, 'Contents', 'Info.plist')])).code, 0);
  assert.deepEqual(fs.readdirSync(gameDir).sort(), [mac.GAME_APP, mac.GAME_ICON, 'project.godot'].sort());
  const exe = path.join(app, 'Contents', 'MacOS', mac.GAME_BINARY);
  const child = spawn(exe, ['-e', 'process.on("SIGTERM", () => {}); setTimeout(() => {}, 60000)'], { stdio: 'ignore' }); // one that does not listen
  await pause(700);
  assert.deepEqual(await mac.findPrograms((f) => f === exe), [{ pid: child.pid, file: exe }]);
  const m = manager({ installDir: gameDir });
  assert.deepEqual(await m.findGame(), [child.pid], 'the manager knows the game by this path');
  await assert.rejects(m.assertGameClosed(), { code: 'running' });
  assert.equal(await mac.waitForWindow(child.pid, 700), 'timeout', 'it has no window');
  assert.equal(await m.gameAction('end', [child.pid, process.pid]), true, 'and never ends anything else');
  assert.deepEqual(await m.findGame(), []);
  assert.equal(await mac.waitForWindow(child.pid, 5000), 'exited');
});

test('on a Mac: a program whose signature was lost is signed here and runs again', onMac, async () => {
  const file = path.join(tmp, 'engine');
  fs.copyFileSync(process.execPath, file); fs.chmodSync(file, 0o755);
  assert.equal(await mac.makeRunnable(file, () => {}), false, 'a valid signature is left alone');
  await run('/usr/bin/codesign', ['--remove-signature', file], { check: true });
  assert.equal(await mac.makeRunnable(file, () => {}), true);
  assert.equal((await run(file, ['--version'])).stdout.trim(), process.version);
});

test('on a Mac: free space and the processor question have answers', onMac, async () => {
  assert.ok(await mac.freeBytes(tmp) > 1e9);
  assert.equal(await mac.isTranslated(), false);
});

test('Cancel ends what a program started, too', { skip: process.platform === 'win32' && 'taskkill /T does it on Windows' }, async () => {
  const tracker = new Tracker();
  const note = path.join(tmp, 'pid');
  const p = run('/bin/sh', ['-c', `sleep 60 & echo $! > '${note}'; wait`], { tracker });
  while (!fs.existsSync(note) || !fs.readFileSync(note, 'utf8').trim()) await pause(30);
  const helper = Number(fs.readFileSync(note, 'utf8'));
  process.kill(helper, 0);
  tracker.cancel();
  await assert.rejects(p, (e) => e.cancelled);
  await pause(300);
  assert.throws(() => process.kill(helper, 0), { code: 'ESRCH' });
});
