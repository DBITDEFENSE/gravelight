'use strict';
// Godot owns the individual quality values. The launcher only requests a named group
// and a frame cap, leaving all other settings and binding overrides byte-for-byte intact. It never picks a group itself:
// without "graphics_preset" in the file the game chooses one for this computer's graphics card when it starts.
const fs = require('fs');
const path = require('path');
const os = require('os');
const { removeFile } = require('./files');

const PRESETS = ['performance', 'low', 'handheld', 'medium', 'high', 'ultra', 'web', 'custom'];
const CAPS = [-1, 0, 30, 40, 45, 60, 90, 120, 144, 165, 240, 360];

function settingsFile(appData, platform = process.platform, env = process.env) {
  // The platform-specific custom user directories come from project.godot.
  const base = platform === 'linux' ? env.XDG_DATA_HOME || path.join(os.homedir(), '.local', 'share') : appData;
  const name = platform === 'darwin' ? 'CLAUDE ZOMBIES' : 'TERMS & CONDITIONS';
  return path.join(base, 'Godot', 'app_userdata', name, 'gravelight_settings.cfg');
}

function read(file) {
  try { return fs.readFileSync(file, 'utf8'); }
  catch (error) { if (error.code === 'ENOENT') return ''; throw error; }
}

function section(source) {
  const lines = source.split(/\r?\n/);
  let start = lines.findIndex((line) => /^\s*\[settings\]\s*$/.test(line));
  if (start < 0) {
    start = lines.length;
    lines.push('[settings]', '');
  }
  let end = start + 1;
  const fields = new Map();
  for (; end < lines.length && !/^\s*\[[^\]]+\]\s*$/.test(lines[end]); end++) {
    const m = /^\s*(graphics_preset|graphics_custom|graphics_apply|gfx_fps)\s*=\s*([^;]+?)(?:\s*;.*)?$/.exec(lines[end]);
    if (m) fields.set(m[1], { index: end, raw: m[2].trim() });
  }
  return { lines, fields, end };
}

function parse(source) {
  const { fields } = section(source);
  const base = (fields.get('graphics_preset')?.raw || '').replace(/^"|"$/g, '');
  const cap = Number(fields.get('gfx_fps')?.raw);
  const preset = fields.get('graphics_custom')?.raw === 'true' ? 'custom' : base;
  return { preset: PRESETS.includes(preset) ? preset : 'auto', fps: CAPS.includes(cap) ? cap : -1 };
}

function update(source, patch) {
  const { lines, fields, end } = section(source);
  const additions = [];
  const gone = new Set();
  const set = (name, raw) => {
    const line = name + '=' + raw;
    if (fields.has(name)) lines[fields.get(name).index] = line;
    else additions.push(line);
  };
  if (!patch || typeof patch !== 'object' || Object.keys(patch).length !== 1) throw new Error('Select one graphics setting.');
  if (patch.preset === 'auto') {
    for (const name of ['graphics_preset', 'graphics_custom', 'graphics_apply']) if (fields.has(name)) gone.add(fields.get(name).index);
  } else if (PRESETS.includes(patch.preset)) {
    if (patch.preset !== 'custom') {
      set('graphics_preset', JSON.stringify(patch.preset));
      set('graphics_apply', 'true');
    }
    set('graphics_custom', String(patch.preset === 'custom'));
  } else if (CAPS.includes(patch.fps)) {
    set('gfx_fps', String(patch.fps));
  } else throw new Error('Unsupported graphics setting.');
  lines.splice(end, 0, ...additions);
  const kept = lines.filter((_, i) => !gone.has(i));
  if (kept[kept.length - 1] !== '') kept.push('');
  return kept.join(source.includes('\r\n') ? '\r\n' : '\n');
}

function save(file, patch) {
  const original = read(file);
  const updated = update(original, patch);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const temp = file + '.launcher-' + process.pid;
  const fd = fs.openSync(temp, 'wx', 0o600);
  try {
    try { fs.writeFileSync(fd, updated); } finally { fs.closeSync(fd); }
    if (read(file) !== original) throw new Error('Video settings changed. Try again after the game closes.');
    fs.renameSync(temp, file);
  } finally { removeFile(temp); }
  return parse(updated);
}

module.exports = { settingsFile, load: (file) => parse(read(file)), save, parse, update, CAPS, PRESETS };
