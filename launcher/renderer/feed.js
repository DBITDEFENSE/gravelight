'use strict';
// What the launcher reads out of feed.json, as plain functions: no DOM, no Electron, so tests/check.js runs them in Node
// and the renderer loads the same file with a <script> tag (window.Feed).
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Feed = factory();
})(this, function () {
  const DEFAULT_IMAGE = '../assets/art/map00_crossroads.png';
  const MAX_GALLERY = 12;

  // A feed path is letters, digits, _ - . and / only, and never climbs out of its folder.
  function safePath(p) {
    return typeof p === 'string' && /^[\w\-./]+$/.test(p) && !p.split('/').includes('..') && !p.startsWith('/') && /\.(png|jpe?g|webp|gif)$/i.test(p);
  }

  /**
   * The URLs to try for a feed image, best first; the launcher's own key art is always last, so a missing or
   * misspelled picture never leaves a hole.
   *   art/<file>                  bundled with the launcher (launcher/assets/art)
   *   repo:launcher/assets/<file> in the game repo AND in this launcher's bundle: the bundled copy first, then the
   *                               installed game, then master itself (T-643: no update needed to see it)
   *   repo:<path>                 any other picture in the game repo (needs the game installed)
   */
  function candidates(src, installed) {
    const out = [];
    if (typeof src === 'string') {
      if (src.startsWith('art/') && safePath(src)) out.push('../assets/' + src);
      else if (src.startsWith('repo:') && safePath(src.slice(5))) {
        const rel = src.slice(5);
        if (rel.startsWith('launcher/assets/')) out.push('../assets/' + rel.slice('launcher/assets/'.length));
        if (installed || rel.startsWith('launcher/assets/')) out.push('game://img/' + rel.split('/').map(encodeURIComponent).join('/'));
      }
    }
    if (!out.includes(DEFAULT_IMAGE)) out.push(DEFAULT_IMAGE);
    return out;
  }

  /** A news item's pictures: `image` first, then `images` (strings or {src, caption}), no doubles, at most 12. */
  function gallery(item) {
    const out = [];
    const seen = new Set();
    const add = (src, caption) => {
      if (typeof src !== 'string' || !src || seen.has(src) || out.length >= MAX_GALLERY) return;
      seen.add(src);
      out.push({ src, caption: typeof caption === 'string' ? caption : '' });
    };
    if (!item || typeof item !== 'object') return out;
    const extra = Array.isArray(item.images) ? item.images : [];
    // the caption of the lead picture may be given by repeating it in `images`
    const lead = extra.find((g) => g && typeof g === 'object' && g.src === item.image);
    add(item.image, lead && lead.caption);
    for (const g of extra) {
      if (typeof g === 'string') add(g, '');
      else if (g && typeof g === 'object') add(g.src, g.caption);
    }
    return out;
  }

  function onChannel(entry, channelId) {
    return !Array.isArray(entry.channels) || entry.channels.includes(channelId);
  }

  /** News for a channel, newest first; items of one day keep the order they have in the file. */
  function visibleNews(feed, channelId) {
    const items = (feed && Array.isArray(feed.news) ? feed.news : []).filter((n) => n && typeof n === 'object' && n.title && onChannel(n, channelId));
    return items.map((n, i) => [n, i]).sort((a, b) => String(b[0].date).localeCompare(String(a[0].date)) || a[1] - b[1]).map((p) => p[0]);
  }

  /** The "Upcoming" list: { title, note, items: [{ id, area, title, summary }] }; items without a title are dropped. */
  function upcoming(feed, channelId) {
    const u = feed && feed.upcoming && typeof feed.upcoming === 'object' ? feed.upcoming : {};
    const str = (v) => (typeof v === 'string' ? v : '');
    const items = (Array.isArray(u.items) ? u.items : [])
      .filter((it) => it && typeof it === 'object' && str(it.title).trim() && onChannel(it, channelId))
      .map((it, i) => ({ id: str(it.id) || `upcoming-${i + 1}`, area: str(it.area), title: str(it.title).trim(), summary: str(it.summary) }));
    return { title: str(u.title) || 'Upcoming', note: str(u.note) || 'Proposed, not promised.', items };
  }

  // ---------- trailers (launcher 1.2.0 and newer) ----------
  function safeVideoPath(p) {
    return typeof p === 'string' && /^[\w\-./]+$/.test(p) && !p.split('/').includes('..') && !p.startsWith('/') && /\.(mp4|webm)$/i.test(p);
  }

  /** release:<tag>/<file>.mp4: a file of one of the game's GitHub releases, streamed (T-643; no install needed). */
  function clipPath(src) {
    const m = /^release:([\w\-.]+\/[\w\-.]+\.(?:mp4|webm))$/i.exec(typeof src === 'string' ? src : '');
    return m && !m[1].includes('..') ? m[1] : null;
  }

  /**
   * A news item's trailer, or null. Written in feed.json as  "type": "video", "video": { "src", "label", "duration" }
   * (or "video": "<src>"); the item's `image` is the poster (shown until it plays, and where it cannot play).
   *   repo:launcher/media/<file>.mp4   in the game repo (Git LFS); plays once the game is installed (game://media/)
   *   media/<file>.mp4                 bundled with the launcher (launcher/assets/media), for short clips only
   */
  function video(item) {
    if (!item || typeof item !== 'object') return null;
    const v = item.video;
    const o = v && typeof v === 'object' ? v : {};
    const src = typeof v === 'string' ? v : o.src;
    if (typeof src !== 'string') return null;
    const ok = (src.startsWith('media/') && safeVideoPath(src)) || (src.startsWith('repo:launcher/media/') && safeVideoPath(src.slice(5))) || clipPath(src);
    if (!ok) return null;
    const str = (x) => (typeof x === 'string' ? x.trim() : '');
    return { src, poster: typeof item.image === 'string' ? item.image : null, label: str(o.label) || 'Watch trailer', duration: str(o.duration) };
  }

  /** The URLs a trailer can play from, best first; empty when it cannot play yet (a repo trailer before install). */
  function videoCandidates(src, installed, bundledVideo) {
    if (typeof src !== 'string') return [];
    if (src.startsWith('media/') && safeVideoPath(src)) return ['../assets/' + src];
    if (clipPath(src)) return ['game://clip/' + clipPath(src)];
    if (src.startsWith('repo:launcher/media/') && safeVideoPath(src.slice(5)) && (installed || src.slice(5) === bundledVideo)) {
      return ['game://media/' + src.slice(5).split('/').map(encodeURIComponent).join('/')];
    }
    return [];
  }

  /** The channel's news items that carry a trailer, newest first. */
  function trailers(feed, channelId) { return visibleNews(feed, channelId).filter((n) => video(n)); }

  // ---------- social (launcher 1.4.0 and newer) ----------
  const httpsUrl = (u) => (typeof u === 'string' && /^https:\/\/[^\s"'<>]+$/i.test(u) ? u : '');

  /**
   * The Social tab, from feed.json "social": { title, note, accounts: [{ platform, handle, url, text }], shorts: [...] }.
   * An account needs a platform and an https link; anything else is dropped, so a half-written row never shows.
   * A short is { id, title, src, image, duration, url }: `src` is a clip under launcher/media (as a trailer's), `url` the
   * post itself once it is up (optional; the player's button opens it, and the first account until then).
   */
  function social(feed, channelId) {
    const s = feed && feed.social && typeof feed.social === 'object' ? feed.social : {};
    const str = (v) => (typeof v === 'string' ? v.trim() : '');
    const rows = (v) => (Array.isArray(v) ? v : []).filter((r) => r && typeof r === 'object' && onChannel(r, channelId));
    const accounts = rows(s.accounts).filter((a) => str(a.platform) && httpsUrl(a.url))
      .map((a) => ({ platform: str(a.platform), handle: str(a.handle), url: httpsUrl(a.url), text: str(a.text) }));
    const shorts = rows(s.shorts).filter((c) => str(c.title)).map((c, i) => {
      const v = video({ video: c.src, image: c.image });
      return v && { id: str(c.id) || `short-${i + 1}`, title: str(c.title), src: v.src, poster: v.poster, duration: str(c.duration), url: httpsUrl(c.url) };
    }).filter(Boolean);
    return { title: str(s.title) || 'Social', note: str(s.note), accounts, shorts };
  }

  // ---------- guide (launcher 1.6.0 and newer) ----------
  /**
   * launcher/guide.json: { title, note, chapters: [{ id, title, intro, parts: [{ title, text, list, image, caption }] }] }.
   * A chapter needs a title and at least one part with words in it; anything else is dropped.
   */
  function guide(g) {
    const str = (v) => (typeof v === 'string' ? v.trim() : '');
    const obj = (v) => v && typeof v === 'object';
    const src = obj(g) ? g : {};
    const chapters = (Array.isArray(src.chapters) ? src.chapters : []).filter((c) => obj(c) && str(c.title)).map((c, i) => ({
      id: str(c.id) || `chapter-${i + 1}`, title: str(c.title), intro: str(c.intro),
      parts: (Array.isArray(c.parts) ? c.parts : []).filter(obj).map((p) => ({
        title: str(p.title), text: str(p.text), list: (Array.isArray(p.list) ? p.list : []).map(str).filter(Boolean),
        image: str(p.image) || null, caption: str(p.caption),
      })).filter((p) => p.title || p.text || p.list.length || p.image),
    })).filter((c) => c.parts.length);
    return { title: str(src.title) || 'Guide', note: str(src.note), chapters };
  }

  return { clipPath, guide, DEFAULT_IMAGE, MAX_GALLERY, safePath, candidates, gallery, visibleNews, upcoming, video, videoCandidates, trailers, safeVideoPath, social };
});
