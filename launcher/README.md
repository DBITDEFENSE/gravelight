# CLAUDE ZOMBIES Launcher

Installs the game, keeps it up to date and starts it, on Windows and on the Mac.

## What you need

| | Windows | Mac |
|---|---|---|
| System | Windows 10 or 11, 64-bit | macOS 13 (Ventura) or later |
| Processor and graphics | a graphics card with Vulkan or Direct3D 12 | Apple silicon (M1 or later). Intel Macs can try it; expect low settings |
| Memory | 8 GB, better 16 GB | the same |
| Disk | 9 GB free for the install; it takes about 7 GB | the same |

## Install on Windows

1. Run `ClaudeZombiesLauncher-Setup-<version>.exe`. The `-portable.exe` runs without installing.
2. Windows may warn, because the program is not signed: **More info**, then **Run anyway**.
3. Press **INSTALL**. Windows asks once for permission if Git has to be installed.

## Install on a Mac

1. Take the file for your Mac. Apple menu > About This Mac: "Chip: Apple M..." needs
   `ClaudeZombiesLauncher-<version>-mac-arm64.dmg`, "Processor: Intel" needs `...-mac-x64.dmg`.
2. Open it and drag the launcher onto the Applications folder.
3. Open the launcher. The first time, macOS says "Not Opened", because the launcher is not registered with Apple.
   Press **Done** (not "Move to Trash"), then open **System Settings > Privacy & Security**, scroll down and press
   **Open Anyway**. You do this once. (On macOS 13 and 14 you can also hold Control, click the launcher and choose **Open**.)

   One line in Terminal, before the first start, does the same:
   ```
   xattr -dr com.apple.quarantine "/Applications/CLAUDE ZOMBIES Launcher.app"
   ```
4. Press **INSTALL**. Nothing is installed on the system: everything goes into your own Library folder.

At your first **PLAY**, macOS asks whether the launcher may use the microphone. It is only for voice chat with your squad, and the
game plays without it too. When you play co-op it may also ask about your local network: that is for friends on the same
network. To change an answer: System Settings > Privacy & Security.

## Playing

- **PLAY** starts the game. **UPDATE** fetches a new version; **Play the installed version** beside it plays without waiting.
- If an update does not finish, the version you had is put back.
- **The fast engine.** The game runs on the Godot engine. The standard engine can also build games and checks a lot on
  every frame. The fast engine is Godot's own release build of the same version: the same game with more frames per
  second. The launcher downloads it from Godot's official release (38 MB on Windows, 124 MB on a Mac), checks it and
  puts it into the game folder. If that fails, the game plays with the standard engine and the launcher says why. You can
  switch it off in Settings. Windows may ask once whether the new program may use the network.
- **Safe mode** (Settings) starts the standard engine with fewer threads. It is slower, and meant for a game that does not start.

| Problem | What to do |
|---|---|
| The game closes right after starting | **Start in safe mode**. If that helps, keep playing that way or try another Graphics API in Settings |
| Something is missing or looks broken | Settings > **Verify & repair files** |
| "The game's download allowance at GitHub is used up" | Wait. GitHub renews it every month; the installed version still plays |
| You want to report a fault | Settings > **Open game logs** and **Open launcher logs** |

| Folder | Windows | Mac |
|---|---|---|
| The game | `%LOCALAPPDATA%\ClaudeZombies\game` | `~/Library/Application Support/ClaudeZombies/game` |
| The launcher's data and logs | `%LOCALAPPDATA%\ClaudeZombies\launcher` | `~/Library/Application Support/ClaudeZombies/launcher` |
| Your saves and game settings (Uninstall leaves them) | `%APPDATA%\Godot\app_userdata` | `~/Library/Application Support/Godot/app_userdata` |

## For the owner

### A new launcher for players
The launcher does not update itself. A new one reaches players as new files:
- Windows: `npm run dist` makes `dist/ClaudeZombiesLauncher-Setup-<version>.exe` and `...-portable.exe`.
- Mac: GitHub > Actions > **Launcher for macOS** > the newest green run > Artifacts: `launcher-mac-arm64` and
  `launcher-mac-x64`, each with a dmg and a zip. GitHub deletes them after 90 days.

Raise `version` in `package.json` first. On a Mac, `npm run dist:mac` builds both files too.

### A Mac launcher without the warning
This needs an Apple Developer Program membership (paid, per year).
1. In the Apple account, create a **Developer ID Application** certificate and export it as a `.p12` file with a password.
2. In App Store Connect > Users and Access > Integrations, create an API key and download its `.p8` file.
3. Add them as secrets of the GitHub repository (never as files in it): `CSC_LINK` (the `.p12`, base64),
   `CSC_KEY_PASSWORD`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER` and the `.p8` file's text.
4. In `package.json` under `build.mac`, delete `"identity": "-"` and set `"notarize": true`. In
   `.github/workflows/launcher-mac.yml`, write the `.p8` text to a file, set `APPLE_API_KEY` to its path, and pass the
   secrets to the build step. `electron-builder` then signs the app and has Apple check it.

### News
News, the big carousel and the trailers come from **`launcher/feed.json` on `master`**. Players see a new post at their next
update check, before the game downloads, and without a new launcher.

- `news[]`: `id`, `date` (YYYY-MM-DD), `tag`, `title`, `summary`, optional `headline` (short, for the lists), `body`
  (paragraphs split by a blank line), `image`, `hero: true` for the carousel. Newest first.
- `image`: `art/<file>` is bundled with the launcher. New pictures go in `launcher/assets/news/` and are written
  `repo:launcher/assets/news/<file>`. An older launcher shows the key art until the game is updated.
- `images`: a gallery of up to 12, `{ "src": ..., "caption": ... }` or plain paths. Pictures are 16:9 (960x540 JPEG);
  `tools/news_images.py` cuts them from `docs/captures/`.
- A trailer is an item with `"type": "video"` and
  `"video": { "src": "repo:launcher/media/<file>.mp4", "label": "Watch the teaser", "duration": "1:07" }`; its `image` is the
  poster. The film goes in `launcher/media/` (Git LFS), 720p H.264 and AAC, under 80 MB. It plays once the game is installed.
- `upcoming`: `{ "title", "note", "items": [{ "id", "area", "title", "summary" }] }` fills the **Upcoming** tab. Proposals, no dates.

**Patch notes** show the news of a version, and one line for every commit whose message has a line that starts with
`Players:`, for example `Players: The cellar door opens again.` Other commit messages are never shown.

### Other keys in feed.json
- `channels`: `id`, `name`, `branch`, `description`. Stable follows `master`, so every merge is an update for every player.
  To have players follow a branch that moves only on purpose (say `release`), name it here, and keep this list the same on
  both branches: the launcher reads the feed of the branch it follows.
- `excludeFolders`: folders of the repository that players never download. Keep `exclude` in `config.json` the same. Do not
  use the old key `exclude` in the feed: launchers before 1.4.0 would fetch every file it leaves out, one by one.
- `godot`: `{ "version": "4.8", "templates": { "4.8": { "windows_release_x86_64.exe": "<sha256>", "macos.zip": "<sha256>" } } }`
  moves players to another engine version. The checksums are those of the two files in
  `%APPDATA%\Godot\export_templates\<version>.stable\` (`sha256sum <file>`).
- `mainScene`: must be the same scene as `run/main_scene` in `project.godot`; the fast engine starts only that one.

## For developers

```
cd launcher
npm install
npm start                        # run it
npm run check                    # the launcher's own checks, about half a minute, nothing on the screen
npm run check:ui                 # the page in a hidden window
npm run check:e2e -- <new dir>   # a tiny game, really installed, updated, repaired and played (headless), a few minutes
npm run shots -- <dir> [state]   # pictures of the page, no window: play update settings fresh notes gamefail article:<id>
npm run dist                     # Windows files; dist:mac on a Mac
node tests/live.js <dir>         # installs the real game from GitHub (2 GB of the month's allowance)
node tests/play_headless.js <dir> [game dir] [engine exe]
```
`tests/packaged.js` checks the built Mac app; only the workflow runs it. The workflow never downloads the game's own big files.

- `main.js` window and IPC, `preload.js` the page's fixed API, `renderer/` the page, `src/manager.js` everything that touches
  the computer (plain Node, so the tests drive it), `src/fast_engine.js` the fast engine, `src/zip_range.js` one file out of a
  zip on a web server, `src/mac.js` what is different on a Mac, `src/proc.js` child processes.
- Installing: a clone without file contents, a sparse checkout, `git lfs pull`, the engine (checked against Godot's
  `SHA512-SUMS.txt`), `godot --headless --import`, the fast engine (checked against `config.json`).
- The fast engine refuses `--path` and scene arguments. It plays the `project.godot` beside it: `ClaudeZombies.exe` in the game
  folder, or `CLAUDE ZOMBIES.app`, whose Resources folder is a link to the game folder. Extra arguments that only the
  standard engine knows (a scene, `--script`, `--debug-collisions`) start the standard engine.
- Safe mode sets `GODOT_EDITOR_CUSTOM_FEATURES=gl_safe_workers`; only the standard engine reads it.
- The launcher installs only into an empty folder, and resets or deletes only a folder with its `.launcher-managed`
  file. `CZ_LAUNCHER_DATA` moves its data folder (the tests use it).

## Known limits
- The Mac launcher is tested on GitHub's Macs with a tiny game. The full game has not been played on a Mac yet: tell us how it runs.
- Neither file is signed by a known publisher, so Windows and macOS warn once.
- An install updated from before 1.4.0 keeps about 1 GB of old documents inside `.git`. A fresh install does not have it.
- A Mac launcher built by GitHub has no trailer inside, so its films play after the install.

Fonts: Stardos Stencil, Special Elite and IBM Plex Sans (licences in `assets/fonts/`). Art: our own map renders and wordmark.
