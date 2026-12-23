'use strict';
// For one run only: what the engine does with a Mac's microphone when it was allowed, refused or never asked about.
const { spawnSync } = require('child_process');
const fs = require('fs'); const os = require('os'); const path = require('path');
const fast = require('../src/fast_engine'); const config = require('../config.json');
const work = path.resolve(process.argv[2]); const game = path.join(work, 'game'); const shots = path.join(work, 'shots');
const more = process.argv[3] === 'x64' ? ['--rendering-driver', 'opengl3'] : [];
for (const d of [game, shots]) fs.mkdirSync(d, { recursive: true });
const said = (c, ...a) => { const r = spawnSync(c, a, { encoding: 'utf8', timeout: 60000 }); return `${r.stdout}${r.stderr}`.trim(); };
const pause = (ms) => new Promise((r) => setTimeout(r, ms));
const BID = 'dev.gravelight.claudezombies';
const DB = path.join(os.homedir(), 'Library/Application Support/com.apple.TCC/TCC.db');
const sql = (q) => said('/usr/bin/sudo', '/usr/bin/sqlite3', DB, q);
const rows = () => sql(`select client, auth_value, auth_reason from access where service='kTCCServiceMicrophone' and client like '%gravelight%'`).replace(/\n/g, ' ; ') || 'none';
function permission(may) {
  said('/usr/bin/tccutil', 'reset', 'Microphone', BID);
  if (may !== 'ask') {
    const r = sql(`INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier, flags) VALUES ('kTCCServiceMicrophone', '${BID}', 0, ${may === 'yes' ? 2 : 0}, 2, 1, 0, 'UNUSED', 0)`);
    if (r) console.log(`  database: ${r}`);
  }
  said('/usr/bin/killall', 'tccd');
}
const screen = (button, how = 'click b') => said('/usr/bin/osascript', '-e', `set AppleScript's text item delimiters to " / "
set seen to ""
tell application "System Events"
  repeat with p in (get processes)
    try
      repeat with w in (get windows of p)
        set seen to seen & "[" & (name of p) & ": " & ((value of every static text of w) as text) & "] "
        if exists button "${button}" of w then
          set b to button "${button}" of w
          try
            ${how}
            set seen to seen & "(pressed) "
          on error e
            set seen to seen & "(NOT PRESSED: " & e & ") "
          end try
        end if
      end repeat
    end try
  end repeat
end tell
return seen`);
const MOUSE = `set {x, y} to position of b
            set {ww, hh} to size of b
            click at {x + ww / 2, y + hh / 2}`;
const pidOf = () => Number(said('/usr/bin/pgrep', '-f', 'CLAUDE ZOMBIES.app/Contents/MacOS').split('\n')[0]) || 0;
function stuck() {
  const text = said('/usr/bin/sample', String(pidOf()), '1', '-mayDie');
  const main = text.slice(text.indexOf('Call graph:')).split(/\n    \d+ Thread_/)[1] || text.slice(0, 600);
  return main.split('\n').map((l) => l.replace(/^[\s+!:|\d]*/, '').replace(/\s+\(in ([^)]*)\).*/, ' ($1)')).filter(Boolean).slice(-26).join('\n      ');
}
const project = (on) => fs.writeFileSync(path.join(game, 'project.godot'), `config_version=5\n\n[application]\n\nconfig/name="CZ MIC"\nrun/main_scene="res://main.tscn"\nrun/flush_stdout_on_print=true\n\n[audio]\n\ndriver/enable_input=${on}\n`);
fs.writeFileSync(path.join(game, 'main.tscn'), '[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://main.gd" id="1"]\n\n[node name="Main" type="Node"]\nscript = ExtResource("1")\n');
fs.writeFileSync(path.join(game, 'main.gd'), `extends Node
func _ready() -> void:
	print("SOUND ", AudioServer.get_driver_name(), " microphone=", ProjectSettings.get_setting("audio/driver/enable_input"), " out=", AudioServer.get_output_device_list(), " in=", AudioServer.get_input_device_list())
	if ProjectSettings.get_setting("audio/driver/enable_input"):
		var r := AudioServer.set_input_device_active(true)
		await get_tree().create_timer(2.0).timeout
		print("MICROPHONE opened=", r == OK, " frames=", AudioServer.get_input_frames_available())
`);
let n = 0;
async function one(name, { on = true, may, off = false, act, wait = 25 }) {
  permission(may); project(on);
  const file = path.join(game, 'override.cfg'); fs.rmSync(file, { force: true });
  if (off) fs.writeFileSync(file, '[audio]\n\ndriver/enable_input=false\n');
  const out = path.join(shots, `${++n}.log`); fs.writeFileSync(out, '');
  const has = (re) => re.exec(fs.readFileSync(out, 'utf8'));
  let t = Date.now(); const secs = () => ((Date.now() - t) / 1000).toFixed(1);
  const until = async (re, s) => { t = Date.now(); while (Date.now() - t < s * 1000) { if (has(re)) return true; await pause(150); } return false; };
  said('/usr/bin/open', '-n', '--stdout', out, '--stderr', out, path.join(game, 'CLAUDE ZOMBIES.app'), '--args', ...more);
  console.log(`== ${n} ${name}`);
  let up = await until(/^SOUND/m, 9);
  console.log(`  ${up ? 'runs' : 'WAITS'} after ${secs()} s; permissions: ${rows()}`);
  if (!up) {
    said('/usr/sbin/screencapture', '-x', path.join(shots, `${n}_waits.png`));
    console.log(`  main thread:\n      ${stuck()}`);
    console.log(`  on the screen: ${act ? act() : screen('-')}`);
    up = await until(/^SOUND/m, wait);
    console.log(`  after that: ${up ? 'runs' : 'WAITS'} after ${secs()} s; permissions: ${rows()}`);
    if (!up) {
      console.log(`  main thread:\n      ${stuck()}`);
      console.log(`  on the screen: ${screen('Allow', MOUSE)}`);
      up = await until(/^SOUND/m, 12);
      console.log(`  after a click with the mouse: ${up ? 'runs' : 'WAITS'} after ${secs()} s; permissions: ${rows()}`);
      said('/usr/sbin/screencapture', '-x', path.join(shots, `${n}_after.png`));
    }
  }
  if (up && on && !off) await until(/^MICROPHONE/m, 6);
  console.log(`  ${fs.readFileSync(out, 'utf8').split('\n').filter((l) => /SOUND|MICROPHONE|audio|input|error/i.test(l)).join('\n  ').slice(0, 1200)}`);
  said('/usr/bin/pkill', '-9', '-f', 'CLAUDE ZOMBIES.app/Contents/MacOS'); said('/usr/bin/killall', 'UserNotificationCenter'); await pause(1200);
}
(async () => {
  const version = config.godot.version; const kind = fast.kindFor('darwin');
  const release = await fast.fetchRelease({ dir: path.join(work, 'engine'), version, platform: 'darwin', sha256: config.godot.templates[version][kind.entry], onProgress() {}, log: console.log });
  project(true);
  await fast.place({ platform: 'darwin', release, gameDir: game, version, icon: path.join(__dirname, '..', 'build', 'icon.icns'), log: console.log });
  await one('allowed before', { may: 'yes' });
  await one('refused before', { may: 'no' });
  await one('refused before, switched off by the file', { may: 'no', off: true });
  await one('asked, then Allow', { may: 'ask', act: () => screen('Allow') });
  await one('asked, then a no', { may: 'ask', act: () => screen('Don\u2019t Allow') });
  await one('asked, the question closed', { may: 'ask', act: () => said('/usr/bin/killall', 'UserNotificationCenter') || 'closed' });
  await one('asked, nobody answers', { may: 'ask', wait: 40 });
  console.log('PROBE DONE');
})().catch((e) => { console.error(e); process.exit(1); });
