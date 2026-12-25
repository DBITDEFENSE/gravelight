'use strict';
// Only the duration and whitelisted career counters cross IPC. Godot owns and replaces the
// profile, including when a player finishes a match without quitting.
const fs = require('node:fs/promises');
const path = require('node:path');

function profileFile(graphicsFile) {
  return path.join(path.dirname(graphicsFile), 'gravelight_profile.json');
}

async function load(file) {
  try {
    const seconds = JSON.parse(await fs.readFile(file, 'utf8'))?.playtime_seconds;
    return Number.isFinite(seconds) && seconds >= 0 && seconds <= Number.MAX_SAFE_INTEGER
      ? Math.floor(seconds) : 0;
  } catch {
    return 0;
  }
}

async function summary(file) {
  try {
    const data = JSON.parse(await fs.readFile(file, 'utf8'));
    const safe = n => Number.isSafeInteger(n) && n >= 0 ? n : 0;
    return {
      rank: safe(data.rank),
      matches: safe(data.record?.matches ?? data.stats?.matches),
      kills: safe(data.record?.kills?.total ?? data.stats?.kills),
    };
  } catch {
    return null;
  }
}

module.exports = { profileFile, load, summary };
