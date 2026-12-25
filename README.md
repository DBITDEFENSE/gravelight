# Gravelight

Gravelight is the Godot project for **CLAUDE ZOMBIES**. [Project history](https://github.com/DBITDEFENSE/gravelight) includes the earlier combined game.

[Watch the Crossroads Inn gameplay trailer](launcher/media/crossroads_gameplay_720p.mp4) (25 seconds). [Capture and editing notes](docs/CROSSROADS_REEL.md) explain how to rebuild it.

## Play locally

On this Windows setup, run `Play.bat`. Choose **Play / Solo** or **Play / Co-op** and select **Crossroads Inn**.

On an Apple silicon Mac, run `Play.command` (double-click it in Finder, or `./Play.command` in a terminal). It finds the engine, checks the Git LFS assets are real files and imports them once on a fresh checkout before opening the same menu. Intel Macs are not set up for.

For a new checkout, install Git LFS, run `git lfs pull`, import `project.godot` in Godot 4.7.2 and press F5. The Windows launcher expects the engine in `tools/dl_godot`; on macOS the launcher and `tools/env.sh` look for `Godot 4.7.2.app` in `/Applications` (then `~/Applications`, a plain `Godot.app`, and `tools/dl_godot`), and `tools/local_paths.env` overrides all of them.

The application and launcher use Gravelight. The menu keeps the CLAUDE ZOMBIES wordmark. Profiles and settings still use the original Godot user directory.

## Explore Crossroads Inn

* Open the church and look for the lantern and ladder at the organ loft. Both ends use the normal Interact control.
* The yard well and the ossuary under the church lead to the same underground network. Follow the overhead signs to the chapel. The Drowned Bell quest spans three depths and awards a wonder weapon to each survivor who completes the final interaction.
* The bell quest is optional. The lift, blast walls, Mole Rat Rum, digging and exit routes work independently.

## Project layout

* `gravelight/` holds gameplay, maps, UI and the generators for the inn and mines. `data/gravelight/` holds the gameplay tables.
* `core/` holds the engine services and map code. `data/maps/` holds baked minimaps.
* `assets/` and `audio/` contain art and sound. Keep source and licence notes beside assets.
* `tests/unit/` and `gravelight/tests/unit/` contain GUT tests. Run `./run_tests.sh` or use the commands in [the audit](docs/GRAVELIGHT_AUDIT.md).

Bolt & Sprocket now has its own Godot project in the sibling `bolt-and-sprocket-godot` folder. It includes the four planets, source extraction tools and original web reference copy. The games can run independently. Older design documents refer to their shared history.
