'use strict';
// Posts to the launcher's Home (news) or Social page. Double-click launcher/Post.cmd, or:  npm run post
// It asks a few questions, shows what it will post, and on "yes" writes straight to master on GitHub with the GitHub
// CLI (gh), so nothing in this folder changes. Launchers from 1.6.0 on show it within about five minutes.
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const readline = require('readline/promises');

const REPO = 'DBITDEFENSE/gravelight';
const CLIPS = 'social';     // the GitHub release that holds the clips (release files do not use Git LFS quota)
const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
const gh = (args, input) => execFileSync('gh', args, { input, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, stdio: ['pipe', 'pipe', 'pipe'] });
const has = (exe) => { try { execFileSync(exe, ['-version'], { stdio: 'ignore' }); return true; } catch (_) { return false; } };
const ask = async (q, need) => { for (;;) { const a = (await rl.question(q + ' ')).trim().replace(/^"(.*)"$/, '$1'); if (a || !need) return a; } };
const slug = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40) || 'post';

/** Cuts and shrinks a picture with Windows' own drawing library. */
function picture(from, to, w, h) {
  const q = (s) => s.replace(/'/g, "''");
  const ps = `Add-Type -AssemblyName System.Drawing; $i=[Drawing.Image]::FromFile('${q(from)}'); $b=New-Object Drawing.Bitmap ${w},${h}; $g=[Drawing.Graphics]::FromImage($b); $g.InterpolationMode='HighQualityBicubic'; `
    + `$k=[Math]::Max(${w}/$i.Width,${h}/$i.Height); $x=$i.Width*$k; $y=$i.Height*$k; $g.DrawImage($i,(${w}-$x)/2,(${h}-$y)/2,$x,$y); `
    + `$c=[Drawing.Imaging.ImageCodecInfo]::GetImageEncoders()|?{$_.MimeType -eq 'image/jpeg'}; $p=New-Object Drawing.Imaging.EncoderParameters 1; $p.Param[0]=New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality),[long]82; $b.Save('${q(to)}',$c,$p)`;
  execFileSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', ps], { stdio: 'ignore' });
}
function readMaster(file) {
  const r = JSON.parse(gh(['api', `repos/${REPO}/contents/${file}?ref=master`]));
  return { sha: r.sha, text: Buffer.from(r.content, 'base64').toString('utf8') };
}
function writeMaster(file, buf, message, sha) {
  gh(['api', '-X', 'PUT', `repos/${REPO}/contents/${file}`, '--input', '-'], JSON.stringify({ message, branch: 'master', content: Buffer.from(buf).toString('base64'), ...(sha ? { sha } : {}) }));
}

(async () => {
  const kind = (await ask('News or social? (n/s)', true)).toLowerCase().startsWith('s') ? 'social' : 'news';
  const title = await ask('Title:', true);
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'cz-post-'));
  const stamp = new Date(); const day = `${stamp.getFullYear()}-${String(stamp.getMonth() + 1).padStart(2, '0')}-${String(stamp.getDate()).padStart(2, '0')}`;
  const id = `${day}-${slug(title)}`;
  const files = [];
  let entry; let clip = null;
  if (kind === 'news') {
    const summary = await ask('One or two sentences for Home:', true);
    const body = await ask('The full text (Enter to skip; write \\n\\n between paragraphs):');
    const pic = await ask('Picture file (drag it in here; Enter for the key art):');
    const big = /^y/i.test(await ask('Show it big on Home? (y/n)'));
    entry = { id, date: day, tag: 'NEWS', title, summary, ...(body ? { body: body.replace(/\\n/g, '\n') } : {}), ...(big ? { hero: true } : {}) };
    if (pic) { const out = path.join(tmp, `${id}.jpg`); picture(pic, out, 960, 540); files.push([`launcher/assets/news/${id}.jpg`, out]); entry.image = `repo:launcher/assets/news/${id}.jpg`; }
    else entry.image = 'art/map00_crossroads.png';
  } else {
    const url = await ask('Link to the post (https..., Enter if it is not up yet):');
    const video = await ask('Video file, upright 9:16 (drag it in here):', true);
    if (!has('ffmpeg') || !has('ffprobe')) throw new Error('This needs ffmpeg:  winget install ffmpeg');
    clip = path.join(tmp, `${id}.mp4`);
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', video, '-vf', 'scale=540:960:force_original_aspect_ratio=increase,crop=540:960,fps=30', '-c:v', 'libx264', '-crf', '25', '-preset', 'slow', '-maxrate', '2M', '-bufsize', '4M', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '112k', '-movflags', '+faststart', clip]);
    const secs = Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', clip], { encoding: 'utf8' }));
    const cover = path.join(tmp, `${id}.jpg`);
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-ss', String(Math.min(2, secs / 3)), '-i', clip, '-frames:v', '1', '-vf', 'scale=360:640', '-q:v', '4', cover]);
    files.push([`launcher/assets/shorts/${id}.jpg`, cover]);
    entry = { id, title, src: `release:${CLIPS}/${id}.mp4`, image: `repo:launcher/assets/shorts/${id}.jpg`, duration: `${Math.floor(secs / 60)}:${String(Math.round(secs % 60)).padStart(2, '0')}`, ...(url ? { url } : {}) };
  }
  console.log('\nThis goes to everyone:\n' + JSON.stringify(entry, null, 2));
  if (!/^y/i.test(await ask('\nPost it? (yes/no)', true))) { console.log('Nothing was posted.'); return; }
  if (clip) {
    try { gh(['release', 'view', CLIPS, '-R', REPO]); } catch (_) { gh(['release', 'create', CLIPS, '-R', REPO, '--title', 'Social clips', '--notes', 'The short clips the launcher plays on its Social page. Nothing to install here.', '--latest=false', '--prerelease']); }
    gh(['release', 'upload', CLIPS, clip, '-R', REPO, '--clobber']);
  }
  for (const [to, from] of files) writeMaster(to, fs.readFileSync(from), `Launcher post: picture for "${title}"`);
  const { sha, text } = readMaster('launcher/feed.json');
  const feed = JSON.parse(text);
  if (kind === 'news') feed.news.unshift(entry); else feed.social.shorts.unshift(entry);
  writeMaster('launcher/feed.json', JSON.stringify(feed, null, 2) + '\n', `Launcher post: ${title}`, sha);
  console.log('Posted. Open launchers show it within about five minutes.');
})().catch((e) => { console.error('\nNot posted: ' + (e.stderr ? String(e.stderr) : e.message)); process.exitCode = 1; }).finally(async () => { await ask('\nPress Enter to close.'); rl.close(); });
