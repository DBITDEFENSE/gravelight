'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');
const graphics = require('../src/graphics');
const playtime = require('../src/playtime');

test('reads the profile beside the Godot video file on every platform', () => {
  for (const [platform, base, folder] of [
    ['win32', 'roaming', 'TERMS & CONDITIONS'],
    ['darwin', 'support', 'CLAUDE ZOMBIES'],
    ['linux', 'xdg-data', 'TERMS & CONDITIONS'],
  ]) {
    const settings = graphics.settingsFile(base, platform, { XDG_DATA_HOME: 'xdg-data' });
    assert.equal(playtime.profileFile(settings),
      path.join(base, 'Godot', 'app_userdata', folder, 'gravelight_profile.json'));
  }
});

test('missing, malformed, legacy and invalid duration data are harmless and read-only', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cz-time-'));
  const file = path.join(dir, 'gravelight_profile.json');
  t.after(() => {
    fs.rmSync(file, { force: true });
    fs.rmdirSync(dir);
  });
  assert.equal(await playtime.load(file), 0);
  assert.deepEqual(fs.readdirSync(dir), []);
  for (const source of ['{', 'null', '[]', '{}', '{"playtime_seconds":1e999}',
    ...[-4, '60', false, null, []].map(playtime_seconds => JSON.stringify({ playtime_seconds }))]) {
    fs.writeFileSync(file, source);
    assert.equal(await playtime.load(file), 0, source);
    assert.equal(fs.readFileSync(file, 'utf8'), source);
  }
  for (const seconds of [0, 12.8, 3600, 1234567]) {
    fs.writeFileSync(file, JSON.stringify({ playtime_seconds: seconds, xp: 900 }));
    assert.equal(await playtime.load(file), Math.floor(seconds));
  }
});

test('summary uses personal totals and returns only counters', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cz-summary-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = path.join(dir, 'fixture.json');
  assert.equal(await playtime.summary(file), null);
  fs.writeFileSync(file, JSON.stringify({ rank: 12, friends: { code: 'private' },
    stats: { kills: 99 }, record: { kills: { total: 15 }, matches: 3 } }));
  assert.deepEqual(await playtime.summary(file), { rank: 12, kills: 15, matches: 3 });
});
