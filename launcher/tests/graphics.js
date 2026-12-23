'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');
const gfx = require('../src/graphics');

test('uses the Godot custom user directory on every platform', () => {
  assert.equal(gfx.settingsFile('roaming', 'win32'),
    path.join('roaming', 'Godot/app_userdata/TERMS & CONDITIONS/gravelight_settings.cfg'));
  assert.equal(gfx.settingsFile('support', 'darwin'),
    path.join('support', 'Godot/app_userdata/CLAUDE ZOMBIES/gravelight_settings.cfg'));
  assert.equal(gfx.settingsFile('unused', 'linux', { XDG_DATA_HOME: 'data' }),
    path.join('data', 'Godot/app_userdata/TERMS & CONDITIONS/gravelight_settings.cfg'));
});

test('leaves first-launch detection to Godot', () => {
  assert.deepEqual(gfx.parse(''), { preset: 'auto', fps: -1 });
  const before = '[settings]\n\ngraphics_preset="low"\ngraphics_custom=true\ngfx_fps=120\n';
  assert.deepEqual(gfx.parse(before), { preset: 'custom', fps: 120 });
});

test('preserves bindings, other sections, existing choices and CRLF', () => {
  const bindings = '[bindings]\r\noverrides={\r\n"action": ["V"]\r\n}\r\n';
  const original = '[settings]\r\n\r\ngraphics_preset="medium"\r\ngfx_ao="off"\r\nvol_music=0.35\r\n' + bindings;
  let changed = gfx.update(original, { preset: 'performance' });
  assert.deepEqual(gfx.parse(changed), { preset: 'performance', fps: -1 });
  assert.ok(changed.endsWith(bindings));
  assert.match(changed, /gfx_ao="off"\r\nvol_music=0\.35/);
  assert.match(changed, /graphics_apply=true/);
  changed = gfx.update(changed, { fps: 60 });
  assert.deepEqual(gfx.parse(changed), { preset: 'performance', fps: 60 }, 'a frame cap is no reason to call the preset custom');
  changed = gfx.update(changed, { preset: 'high' });
  assert.equal((changed.match(/graphics_preset=/g) || []).length, 1);
  assert.deepEqual(gfx.parse(changed), { preset: 'high', fps: 60 });
});

test('"Automatic" hands the choice back to the game, and nothing here ever picks a preset', () => {
  const before = '[settings]\r\n\r\ngraphics_preset="ultra"\r\ngraphics_custom=true\r\ngraphics_apply=true\r\ngfx_fps=60\r\nvol_music=0.35\r\n[bindings]\r\nx=1\r\n';
  const changed = gfx.update(before, { preset: 'auto' });
  assert.equal(changed, '[settings]\r\n\r\ngfx_fps=60\r\nvol_music=0.35\r\n[bindings]\r\nx=1\r\n');
  assert.deepEqual(gfx.parse(changed), { preset: 'auto', fps: 60 });
  assert.doesNotMatch(gfx.update('', { preset: 'auto' }), /graphics_/);
  assert.doesNotMatch(gfx.update('', { fps: 60 }), /graphics_/, 'a cap set before the first launch leaves the game its first choice');
});

test('rejects malformed renderer requests', () => {
  for (const patch of [null, {}, { preset: 'low\n[bindings]' }, { fps: '60' }, { fps: 1200 }, { preset: 'low', fps: 60 }]) {
    assert.throws(() => gfx.update('', patch));
  }
});

test('writes a new file and rereads a game edit from disk', (t) => {
  const base = fs.mkdtempSync(path.join(os.tmpdir(), 'cz-display-'));
  const file = path.join(base, 'gravelight_settings.cfg');
  t.after(() => {
    fs.rmSync(file, { force: true });
    fs.rmdirSync(base);
  });
  assert.deepEqual(gfx.load(file), { preset: 'auto', fps: -1 });
  for (const preset of gfx.PRESETS) assert.equal(gfx.save(file, { preset }).preset, preset);
  for (const fps of gfx.CAPS) assert.equal(gfx.save(file, { fps }).fps, fps);
  assert.deepEqual(fs.readdirSync(base), ['gravelight_settings.cfg']);
  fs.writeFileSync(file, '[settings]\n\ngraphics_preset="ultra"\ngfx_fps=90\n');
  assert.deepEqual(gfx.load(file), { preset: 'ultra', fps: 90 });
});
