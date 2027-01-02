'use strict';
// Writes launcher/live.json, the list a running launcher updates itself from (src/live.js):  npm run live
// Raise "version" in package.json first. tests/check.js fails while the list is out of date.
const fs = require('fs');
const path = require('path');
const { manifest, MANIFEST } = require('../src/live');

const root = path.join(__dirname, '..');
const m = manifest(root);
fs.writeFileSync(path.join(root, MANIFEST), JSON.stringify(m, null, 1) + '\n');
console.log(`live.json: launcher ${m.version}, ${Object.keys(m.files).length} files, ${(Object.values(m.files).reduce((a, f) => a + f.size, 0) / 1024).toFixed(0)} KB`);
