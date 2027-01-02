'use strict';
// T-643, end to end in the real program with no window on screen:  electron tests/boot_live.js
// An installed launcher fetches a newer one from a server on this machine, the next start runs it, and its page comes up.
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { spawn } = require('child_process');
const L = require('../src/live');

const ROOT = path.join(__dirname, '..');
if (process.env.CZ_BOOT_CHILD) {
  const { app, BrowserWindow } = require('electron');
  app.setPath('userData', path.join(process.env.LOCALAPPDATA, 'user'));
  app.setAppPath(ROOT);
  for (const k of ['show', 'focus', 'restore']) BrowserWindow.prototype[k] = function () {};
  app.commandLine.appendSwitch('mute-audio');
  const t0 = Date.now();
  app.on('web-contents-created', (_e, wc) => wc.once('did-finish-load', () => {
    const timer = setInterval(async () => {
      const shown = await wc.executeJavaScript("JSON.stringify({ v: S.version, pill: $('selfUpdate').hidden ? '' : $('selfUpdate').textContent, title: (S.feed.news[0] || {}).title })");
      const s = JSON.parse(shown); const want = process.env.CZ_BOOT_CHILD;
      if (want === 'fetch' ? s.pill : Date.now() - t0 > 2500 && s.v) { clearInterval(timer); console.log('SEEN ' + shown); app.exit(0); }
      else if (Date.now() - t0 > 25000) { clearInterval(timer); console.log('SEEN ' + shown); app.exit(1); }
    }, 200);
  }));
  require('../boot.js');
} else {
  (async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'czl-boot-'));
    const site = path.join(dir, 'site', 'launcher');
    for (const f of [...L.listFiles(ROOT), 'feed.json', 'guide.json']) { fs.mkdirSync(path.dirname(path.join(site, f)), { recursive: true }); fs.copyFileSync(path.join(ROOT, f), path.join(site, f)); }
    const pkg = JSON.parse(fs.readFileSync(path.join(site, 'package.json'), 'utf8')); pkg.version = '99.0.0'; fs.writeFileSync(path.join(site, 'package.json'), JSON.stringify(pkg));
    const feed = JSON.parse(fs.readFileSync(path.join(site, 'feed.json'), 'utf8')); feed.news.unshift({ id: 'x', date: '2099-01-01', tag: 'T', title: 'Posted a minute ago', summary: 's', image: 'art/map00_crossroads.png' });
    fs.writeFileSync(path.join(site, 'feed.json'), JSON.stringify(feed));
    fs.writeFileSync(path.join(site, 'live.json'), JSON.stringify(L.manifest(site)));
    const s = http.createServer((q, r) => { const f = path.join(dir, 'site', decodeURIComponent(q.url)); if (!fs.existsSync(f)) { r.statusCode = 404; return r.end(); } r.end(fs.readFileSync(f)); });
    await new Promise((ok) => s.listen(0, '127.0.0.1', ok));
    const run = (what) => new Promise((done) => {
      const env = { ...process.env, CZ_BOOT_CHILD: what, LOCALAPPDATA: dir, CZ_LAUNCHER_BASE: `http://127.0.0.1:${s.address().port}` };
      delete env.ELECTRON_RUN_AS_NODE;
      const p = spawn(process.execPath, [__filename], { env }); let out = '';
      p.stdout.on('data', (d) => { out += d; }); p.stderr.on('data', () => {});
      p.on('exit', () => done(JSON.parse((/SEEN (.*)/.exec(out) || [0, '{}'])[1])));
    });
    const a = await run('fetch'); const b = await run('run');
    s.close();
    const st = L.readState(path.join(dir, 'ClaudeZombies', 'launcher'));
    const own = L.versionOf(ROOT);
    const ok = a.v === own && /99\.0\.0/.test(a.pill || '') && a.title === 'Posted a minute ago' && b.v === '99.0.0' && st.version === '99.0.0' && st.starts === 0;
    console.log(JSON.stringify({ first: a, second: b, state: st })); console.log(ok ? 'passed' : 'FAILED');
    try { fs.rmSync(dir, { recursive: true, force: true }); } catch (_) { /* still held */ }
    require('electron').app.exit(ok ? 0 : 1);
  })();
}
