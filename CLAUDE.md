# GRAVELIGHT | Godot 4.7.2

This project now boots directly into CLAUDE ZOMBIES. See README.md for both standalone projects and docs/GRAVELIGHT_AUDIT.md for current checks. Older work orders describe the former shared repository.

## First thing in every session
1. **Read the `RESUME HERE:` lines at the top of `PROGRESS.md`** (not the whole file) and continue exactly from the one for your job. Keep that line current after every commit (a fresh session must be able to continue from it alone).
2. **In a cloud session (Linux, no screen): run `tools/cloud_setup.sh` first** (`--quick` for a short test pass, `--no-tests` to only set up). It installs Godot 4.7.2 (Linux), Blender 5.1.2, ffmpeg, Python packages, pulls Git LFS files, imports the project headless and runs the tests. It is idempotent.
3. Search `docs/DECISIONS.md` for the area you touch and read only the paragraphs that match. It is 1.3 MB: never read it through.

## Where the work orders live
- The owner writes work orders as Markdown files. Copies of every one so far are in `docs/work_orders/` (ULTIMATE_PROMPT v1/v2/v3, OVERNIGHT_RUN, UPDATE_02..06, FREE_ASSET_LIST, ASSET_SHOPPING_LIST). The originals are on the owner's PC in `C:\Users\Devin\PROJECTS\bolt-and-sprocket\` (never modify that folder).
- In a cloud session the next work order is pasted into the chat. Follow that order and this file. Open an older order only when the current one points to a specific part of it.
- Work unattended per `docs/work_orders/OVERNIGHT_RUN.md`: never stop to ask; pick the sensible option; branch per section, `master` always launches, commit often; finish with `morning/MORNING_REPORT.md` (short, phone-readable) and `morning/NEEDS_DEVIN.md` for anything only the owner can do.

## Save credits (owner, 2026-12-20)
The owner's usage is limited. Where an older order, or the standing rules in UPDATE 39 and 40, asks for more than this, this section wins. The features an order asks for, and checks written for one of those features, still count.
- **Tests:** while working, run only the tests and smokes for what you changed. Run the full unit suite once before a merge to `master`, and every smoke once at the end of a work order. After a failure, rerun only what failed. Print the failures and the totals, not whole logs.
- **Shaders:** before a push to `master` that touched a material, a shader or a model, run `tools\shader_seed\top_up.ps1` on the owner's PC (hidden window). A shader missing from the seed crashes other players' loads (T-634).
- **Trailers and wiki:** not on every merge. At most one trailer and one wiki refresh, when the whole work order is finished.
- **T-numbers:** only for calls that change design, balance, look or performance. Keep each to a few lines.
- **Bots and Easter eggs:** one completed bot run is enough, and only when that egg or the bot planner changed. No 3-of-5 soaks.
- **Agents:** do the work in one session. Start worker or reviewer agents only when the owner asks. Check the respect and content rules yourself.
- **Scoring and screenshots:** score `docs/THE_BAR.md` once, at the end, and only for map work. Take one set of screenshots, when visual work is finished.
- **Writing:** no audits, plans or design documents unless the order asks for one. The morning report is about five lines: what changed, what to try, what does not work, what needs the owner, what is next.

## Commands (run from the repo root; `tools/env.sh` picks the Godot/Blender/Python paths per OS)
- Tool paths: `. tools/env.sh` sets `GODOT`, `GODOT_W`, `BLENDER`, `PYTHON`. Override per machine in `tools/local_paths.env` (git-ignored; `cloud_setup.sh` writes it on Linux).
- Import / class cache: `"$GODOT" --headless --audio-driver Dummy --editor --quit-after 900 --path .`
- Script check: `"$GODOT" --headless --audio-driver Dummy --path . --script res://gravelight/tools_src/check_scripts.gd`
- Unit tests (GUT 9.6, vendored in `addons/gut`): `"$GODOT" --headless --audio-driver Dummy --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json [-gselect=test_name]`
- Smoke tests: `tools/run_smokes.sh [log_dir] [name_filter]` (one RESULT line each; exit code = failures). Give a log dir under `.smoke_logs/`.
- Assets: `python -I tools/assets_manifest.py [--check]` after adding anything under `assets/` (the GUT licence gate needs `LICENSE.txt` + `SOURCE.txt` in every asset folder); `docs/ART_BIBLE.md`, `docs/CHARACTER_PIPELINE.md`, `docs/WEAPON_MODELS.md`.

## What does NOT work in a cloud session
- `Play.bat` and the dev launcher's windowed buttons (Windows, needs a screen).
- Windows paths (`C:\...`, `.exe` tools). Use `tools/env.sh`; never hard-code a home path.
- The Kokoro neural TTS venv from the PC (`tools/venv`, `tools/tts`): reinstall on Linux with `tools/cloud_setup.sh --tts` if voice lines must be regenerated. The Windows OneCore voices (`gen_vo.py` fallback) never work on Linux.
- The local-LLM bot (Ollama, `bot_local_ai`): there is no Ollama in the cloud; leave it off (tests set their own settings).
- On-screen rendering. Screenshots, clips, minimap bakes, `ads_check` with shots and the FPS bench need a GPU window: in the cloud they only run under a virtual display (`xvfb-run -a -s "-screen 0 1920x1080x24" "$GODOT" --rendering-driver opengl3 ...`, software rendering), which is slow. Treat them as **optional**; prefer the headless forms (`ads_check.sh --headless --no-shots`, unit tests, smokes).

## Rules that always apply (details in docs/work_orders and DECISIONS)
- Licensing: CC0, our own work, or CC-BY with credit; never NC, editorial, NoAI, rips or anything from a commercial game. No real-world brand names in game text.
- Jakub is a person and a hero, never a joke, never a zombie. The Cousins are never sexualized.
- No real Nazi symbols (use the fictional faction emblem). Faith, real history and soldiers on every side are treated with respect; forced labourers and prisoners are never zombies. No civilian gore; weapon and rocket details stay at museum-placard level.
- Easter egg steps, items, codes and rewards change only when the owner's order says so.
- Tuning numbers live in `data/`, never in code. Nothing is sold for real money and there are no loot boxes.
- Gameplay timings, hitboxes, navmesh and prompts don't change in an art pass.
- On the owner's PC: rendered Godot windows only with the owner's OK (they pop up on screen); keep them off-screen (`--position -4000,-4000`) and silent (`--audio-driver Dummy`). Never kill Godot processes you didn't start.
- Secrets: never commit keys or tokens; read them from environment variables (e.g. `ELEVENLABS_API_KEY`). The Supabase service-role key never goes in the game, the launcher or the repo.
- Commits end with the `Co-Authored-By:` line the session gives.
