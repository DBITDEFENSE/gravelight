'use strict';
// The program's first file, and the only one a live update never replaces: it picks the newest launcher that is safe to
// run, the one that was installed or one downloaded since (src/live.js), and hands over to its main.js.
const path = require('path');
const live = require('./src/live');

const dataDir = process.env.CZ_LAUNCHER_DATA || path.join(process.env.LOCALAPPDATA || require('electron').app.getPath('userData'), 'ClaudeZombies', 'launcher');
const capture = process.argv.some((a) => a.startsWith('--capture=') || a.startsWith('--demo='));
const pick = capture ? { root: __dirname, version: live.versionOf(__dirname), live: false }
  : live.choose(dataDir, __dirname, process.versions.electron);
global.czLauncher = { ...pick, bundledRoot: __dirname, dataDir };
try {
  require(path.join(pick.root, 'main.js'));
} catch (e) {
  if (!pick.live) throw e;
  live.reject(dataDir, pick.version, e.message);      // a download that cannot even load never runs twice
  global.czLauncher = { root: __dirname, version: live.versionOf(__dirname), live: false, bundledRoot: __dirname, dataDir };
  require('./main.js');
}
