# CLAUDE ZOMBIES Launcher

A Windows launcher in the style of the big game launchers: news carousel, patch notes, release channels, one big
button. It installs everything a new player needs and keeps them on the newest build from GitHub.

## For players
1. Run `ClaudeZombiesLauncher-Setup-<version>.exe` (installs per user, no admin) or the `-portable.exe`.
2. Press **Install**. The game downloads from the public Gravelight repository on GitHub.

Launcher 1.3.2 and newer refresh the selected game channel on startup and again when the launcher is visible and idle after five minutes. You can disable automatic checks in Settings. The progress panel shows the installed and incoming build IDs when a new build is available.

**The launcher updates itself** (1.6.0 and newer). Its own pages and code come from `launcher/` on `master`: it fetches only
the files that changed (usually well under a megabyte), checks each one, and uses them the next time it opens. A small
button says when that is ready; **Restart now** does it at once. If a new version fails to start twice, the launcher goes
back to the one before. You only need a new Setup file when the browser engine inside it changes; the launcher says so
and gives the link.

**Guide** explains the game's mechanics with pictures. News, Social and Guide come straight from GitHub within about five
minutes, whether or not the game is installed or up to date.

**Hours played** below the build number shows the time your local profile has saved in matches. It refreshes when the game saves, when you return to the launcher and when the game exits. A profile without a recorded total starts at zero.

The launcher includes the Five Words trailer. Select **Watch trailer** during setup or open **Trailers** to browse all films. The rest play from the installed game. Use **Settings** to opt into muted previews on Home. Pause the slideshow to stop moving backgrounds.

**Check for updates** works even when startup checks are disabled. **Builds** shows the recent changes on Home. Older launcher-managed installs automatically switch from the original GitHub URL to Gravelight on the next check or update. Custom remotes stay unchanged.

What INSTALL does, in order:
| Step | What | Where |
|---|---|---|
| Requirements | Git for Windows (brings Git LFS and the GitHub sign-in helper, Git Credential Manager). Installed with `winget`, or the official installer if winget is missing. Windows asks for admin approval once. | Program Files |
| GitHub | `git ls-remote` checks access to the selected channel | — |
| Game data | `git clone --filter=blob:none --no-checkout` of the channel's branch, then checkout (files from the current version only, full commit history for the patch notes) | `%LOCALAPPDATA%\ClaudeZombies\game` |
| Game assets | `git lfs pull` (about 1.5 GB of models, textures, sound) | same |
| Engine | Godot 4.7.2 win64 from the official GitHub release, checked against its `SHA512-SUMS.txt` | `%LOCALAPPDATA%\ClaudeZombies\launcher\godot\4.7.2` |
| Prepare | `godot --headless --import` builds the `.godot` import cache (not in git). Slow the first time, quick after updates | game folder |

PLAY runs `godot --path <game> res://gravelight/ui/main_menu.tscn` (the same as Play.bat)
and writes `<game>\logs\game_last.log` (the previous four starts are kept as `game_<time>.log`). Windows builds use the normal render thread and eight workers from the first launch. Other platforms keep their default worker count.

On Windows, **Safe mode** additionally ignores custom render thread options and requests two workers even on older compatible builds.
This reduces simultaneous shader compilation and may slow loading and gameplay. The launcher appends
`gl_safe_workers` to the child process's `GODOT_EDITOR_CUSTOM_FEATURES`. The bundled Godot editor binary
reads this project override before starting the game. A one-time retry leaves Settings unchanged.

- The engine's own output and its exit code go to `logs\launcher_play.log` in the launcher's folder (rotates at 2 MB).
- The launcher stays in front until the game window is up, then minimizes (or closes, once the game has run 20 s).
- The launcher reports early failures and Windows native crashes throughout the session while it stays open. It shows the reason and the last log lines, and offers recovery actions.
  **Start in safe mode** (after a native crash or a failed launch with the experimental render thread), **Repair files**, **Open the game log**.
- PLAY waits while an update, repair or setup runs, and says so when the game is already running (**Switch to it** /
  **End it and start again**). The update check when the launcher opens no longer blocks PLAY.
- A version whose LFS files or asset import did not finish shows **PREPARE** (downloads the missing files and runs the
  headless import with a progress bar) instead of starting a game that would import silently or fail.

UPDATE fetches the channel's branch, checks it out, pulls only the new LFS files and re-imports. **Repair** resets
the tracked files, pulls every LFS file again and re-imports. UPDATE, Repair and PREPARE refuse to run while the game
is open. **Settings** has the install folder, channel, graphics API (Vulkan / D3D12 / OpenGL for older GPUs),
fullscreen, **Safe mode**, extra arguments (engine options; anything after
`--` goes to the game after the scene), what the launcher does when the game starts, "Show the start log",
"Switch GitHub account" and Uninstall. The channel and the install folder cannot change while files are being written.

## For the owner: posting news
**The quick way: double-click `launcher/Post.cmd`** (or `npm run post`). It asks for news or social, a title, the text and a
picture or clip, shows what it will post, and on "yes" puts it straight on `master`. Launchers from 1.6.0 on show it within
about five minutes; nobody updates anything. It needs the GitHub CLI (`gh`) signed in. Clips go to the GitHub release
`social` and are written `release:social/<file>.mp4` in the feed, so they play without the game installed.

By hand: news, social, the hero carousel and the channel list are `launcher/feed.json`, the guide is `launcher/guide.json`
(`{ title, note, chapters: [{ id, title, intro, parts: [{ title, text, list, image, caption }] }] }`), their pictures
`launcher/assets/news`, `assets/shorts` and `assets/guide`. Commit them to `master`: no launcher build, no version change.
A launcher older than 1.6.0 reads `feed.json` from the branch of the channel the player is on (`git show
origin/<branch>:launcher/feed.json` after each fetch). **Builds** lists commits automatically.

Posts work in launcher 1.3.2 and newer. New pictures may show the default art until the player updates the game and
reopens the launcher. Changes to the Electron interface itself require a new launcher build.

- `news[]`: `id`, `date` (YYYY-MM-DD), `tag`, `title`, `summary`, optional `body` (paragraphs split by a blank line),
  `image`, `hero: true` for the big carousel, `channels: ["preview"]` to show an item on one channel only. Newest
  first; items of one day keep their order in the file.
- `image`: `art/<file>` is bundled with the launcher (`launcher/assets/art`); `repo:<path>` is any image in the game
  repo (shown once the game is installed). **New pictures go in `launcher/assets/news/` and are written
  `repo:launcher/assets/news/<file>`**: a launcher built after the picture shows its bundled copy at once, an older
  launcher finds it in the game folder after UPDATE. A picture that cannot be loaded falls back to the key art.
- `images` (launcher 1.1.0 and newer): a gallery for the article and the strip under the carousel text, a list of
  `{ "src": ..., "caption": ... }` or plain paths. `image` leads; repeat it in `images` to give it a caption. At most
  12. Pictures are 16:9 (960x540 JPEG): add a row to `tools/news_images.py` and run it from the repo root; it cuts,
  resizes and compresses from `docs/captures/`.
- `upcoming` (launcher 1.1.0 and newer; the **Upcoming** tab and the line under the patch notes):
  `{ "title", "note", "items": [{ "id", "area", "title", "summary" }] }`. Proposals, not promises: no dates. The tab
  hides itself when the list is empty. `channels` works on an item as it does on news.
- A launcher older than 1.1.0 ignores `images` and `upcoming` and shows the rest.
- **Trailers** (launcher 1.2.0 and newer): a news item with `"type": "video"` and
  `"video": { "src": "repo:launcher/media/<file>.mp4", "label": "Watch the teaser", "duration": "1:07" }`. Its `image`
  is the poster. The video files live in **`launcher/media/`** (Git LFS: `.gitattributes` sends `launcher/media/**/*.mp4`
  and `*.webm` there), 720p H.264 + AAC, under 80 MB each (`tests/check.js` checks). They reach players with the game
  files, so a trailer plays once the game is installed (before that the poster shows and the button reads "Trailer:
  after install"). When enabled, muted previews play behind the text for 25 seconds. **Watch trailer**
  (on the slide, in the article, and under the tagline for the newest trailer) opens a player with sound and controls.
  `media/<file>` instead of `repo:` plays a clip bundled in the launcher (`launcher/assets/media`, short clips only).
  Example:
  ```json
  { "id": "trailer-teaser", "type": "video", "date": "2026-11-27", "tag": "TRAILER", "hero": true,
    "title": "The first trailer", "summary": "...", "image": "repo:launcher/assets/news/trailer_teaser.jpg",
    "video": { "src": "repo:launcher/media/teaser_720p.mp4", "label": "Watch the teaser", "duration": "1:07" } }
  ```
  Older launchers show a video item as an ordinary news item with its poster.
- **Social** (launcher 1.4.0 and newer; the **Social** tab): `"social": { "title", "note", "accounts", "shorts" }`.
  An account is `{ "platform": "TikTok", "handle": "@name", "url": "https://...", "text": "..." }`: add a line for each
  place, change one when a handle changes (the same link is in `links`, which older launchers show on Home). A short is
  `{ "id", "title", "src": "repo:launcher/media/shorts/<file>.mp4", "image": "repo:launcher/assets/shorts/<file>.jpg",
  "duration", "url" }`. Clips are 540x960 H.264 + AAC under 6 MB, covers 360x640 JPEG. They play in the launcher once the
  game is installed. `url` is the post itself and optional: with it the player's button opens the post, without it the
  first account. The tab hides itself when both lists are empty.
- Optional overrides: `channels` (id, name, branch, description), `godot.version`, `mainScene`, `exclude` (repo
  folders players never download).
- Patch notes need nothing: they are the branch's first-parent commit subjects.

Channels by default (`config.json`): **Stable** = `master`, **Preview** = `claude/boss-rework`. When Preview's branch
changes, put a `channels` list in master's `feed.json`.

## For developers
```
cd launcher
npm install
npm start                       # run it
npm run check:ui                # hidden-window interaction tests with simulated game operations
npm run check                   # offline unit checks (progress parsing, errors, install-folder safety, feed)
npm run shots -- <out dir>      # screenshots of every state, no window shown
npm run shots -- <out dir> upcoming article:u19:2 hero:u18   # chosen states: an article at a picture, a carousel slide
                                # CZ_CAPTURE_SIZE=1080x660 for another window size, CZ_CAPTURE_DELAY=4000 to wait longer
node tests/live.js <dir> [channel]   # real end-to-end install from GitHub into <dir> (downloads ~2 GB), then a headless boot
node tests/play_headless.js <dir> [game dir] [engine exe]   # the real PLAY code (spawn, start log, exit watch) with the
                                # real engine, headless (--quit-after 300; CZ_SAFE=1 for safe mode); default: the launcher's install
npm run shots -- <out dir> gamefail running trailer trailer:play   # the T-289 states (capture runs are muted)
npm run dist                    # dist/ClaudeZombiesLauncher-Setup-<v>.exe and -portable.exe
```
- `main.js` window + IPC, `preload.js` the renderer's fixed API, `src/manager.js` everything that touches the machine
  (plain Node, no Electron, so tests drive it directly), `src/proc.js` child processes with cancel, `renderer/` the UI.
- `launcher/.gdignore` keeps Godot from importing this folder.
- The window is frameless (`-webkit-app-region: drag` on the title bar), sandboxed, context-isolated; the renderer
  cannot reach Node. `game://` serves images from the install folder only.
- Safety: the launcher only installs into an empty folder and only resets/deletes a folder holding its
  `.launcher-managed` marker, so pointing it at a developer checkout cannot destroy work.
- Settings live in `%LOCALAPPDATA%\ClaudeZombies\launcher\settings.json`, logs in `...\launcher\logs\`
  (`launcher.log`, `import_last.log`, `launcher_play.log`). `CZ_LAUNCHER_DATA` overrides the folder (tests use it).
- **Releasing a launcher change (1.6.0 and newer):** raise `version` in `package.json`, run `npm run live` (it rewrites
  `live.json`, the list of files with their SHA-256), run the checks, and merge to `master`. Players get it by themselves:
  `boot.js` starts the newest complete copy in `%LOCALAPPDATA%\ClaudeZombies\launcher\live\<version>`, `src/live.js`
  fetches and checks the files. `npm run check` fails when `live.json` does not match the files.
- A new Setup / portable exe (`npm run dist`) is only needed for a new Electron version, `boot.js`, or an icon. Raise
  `electron` in `live.json` by building from the new version: older installs then show the download link instead.
- `tests/live_update.js` and `tests/boot_live.js` check the update, a bad download and the way back.

## Known limits
- The exe is not code-signed, so Windows SmartScreen warns on first run ("More info" > "Run anyway"). An antivirus
  that blocks or quarantines the engine now shows as "Windows refused to start the game engine" with Repair.
- Players download the selected branch of the public game repository.
- Disk: 3.6 GB after the first import (measured 2026-11-12: game files, the LFS cache in `.git\lfs`, the import
  cache). The launcher asks for 5 GB free. A full install took 5.6 minutes on the owner's PC and connection.
- Windows only (Godot win64, winget, the Git for Windows installer).

Fonts: Stardos Stencil, Special Elite and IBM Plex Sans (licences in `assets/fonts/`). Art: our own map renders and
wordmark.
