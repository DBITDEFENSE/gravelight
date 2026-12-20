# Service Record | Build plan (UPDATE 40)

Written at master `15356a00d`, which holds UPDATE 39. Nothing in this document is built yet. Facts about the game as
it stands come from the audit in `docs/u40/audit/` (read `_critic.md` first). A number here is a target unless it
says "measured". The order is `docs/work_orders/UPDATE_40.md`; "order :NN" means line NN of it.

Contents:

1. Calls that hold for every section
2. Section by section: what exists, what is added (A5, A1, A2, A3, A4, A6, A9, A8, A7, Part B)
3. The save and sync design
4. Every unlock, level curve and cap in one table
5. The A8 ideas
6. The answer to every "you decide"
7. Proof, trailer and buttons (order sections 10 and 12)
8. What only the owner can do, and the stand-in for each

## 1. Calls that hold for every section

### 1.1 Where and in what order

- All work happens in the worktree `.wt/u40-00`. Each section gets its own branch cut from master inside that
  worktree (`u40-a5`, `u40-a1`, ...) and reaches master the way T-518 describes once its tests and smokes pass. The
  main checkout is never touched. Section 0 logs T-521 to T-544; each later section takes the next free
  T-number on master at merge time.
- Order of work: A5, A1, A2, A3, A4, A6, A9, A8, A7, Part B, the polish pass (T-519), section 10, section 12.
- UPDATE 39 is merged, so nothing has to wait for it. A7 and Part B still come late because the order's own sequence
  (order :178) puts them there. Files UPDATE 39 wrote are edited only where a section needs it, with the smallest
  change. The bell egg's data and scripts (`bell_ritual.json`, `bell_guardians.json`, `bell_guardian.gd`) are read,
  never edited.
- Every section ends with a commit, a PROGRESS.md entry and a line that starts exactly
  `RESUME HERE: UPDATE 40 (Service Record) ...`, first in PROGRESS.md. The A5 commit renames the older
  `RESUME HERE:` line (PROGRESS.md:7) to start with `Resumed:`.

### 1.2 Rule 1 as mechanisms: never overpowered

- Every bonus a player brings into a match is a row in a data file with its cap beside it. Section 4 lists them all.
- **The start kit has a value cap.** Each thing a loadout can start with has a Scrip-equivalent (the wall price of the
  gun, the bench price of fitted parts, the tonic's base price, a set value per piece of equipment and per
  consumable). The richest legal start kit may not exceed `start_kit.value_cap` in `muster.json` (target 2,500
  Scrip; a player in a four-member squad earns about 2,600 by round 3 and 8,000 by round 7,
  `docs/gravelight/ECONOMY.md:67`). A unit test builds the richest
  legal kit from the data and checks it. That is how "irrelevant by round 10" is held to a number.
- **What lasts past round 10 is small and listed:** the free parts of a saved build (each a trade-off), experimental
  parts (bought at the bench for Scrip like any other part), Maker's Notes on tonics (behaviour and presentation, with
  any number capped in data), a pack of at most three consumable slots, vehicle loadouts built as sidegrades, the
  Field Habits valued 0 (at most three, permanent for the match, at today's numbers in muster.json), the Starting
  Tonic until its holder goes down, a vow, and a loaned build.
- **Nothing a veteran brings may shrink a new player's part in the match.** No bonus scales another player's damage,
  kills or pay down, and one A8 idea (On Loan) moves a veteran's build to the new player.
- The balance soak (section 7) compares a new profile with a maximum profile on the first map with a pass rule
  written down before the run.

### 1.3 Rule 2 as mechanisms: earned by playing only

- No new currency. What exists is used: XP and rank, weapon XP, per-tonic mastery points, Coupons, Requisition
  Tokens. Nothing is random and nothing is sold for money. `StoreBackend.takes_real_money()` stays false and tested.
- **No clock pays for gameplay.** No Part A item, and no Coupon or Requisition Token, may be paid by anything that
  resets on a timer. Daily and weekly rows and their period bonuses keep paying XP, because rank is how the order
  unlocks Part A (order :50). A regular week's timed XP is logged in DECISIONS beside the rank ladder. Three
  existing knobs change for that reason, each a value in `store.json` that the owner can
  put back: the first-match-of-the-day bonus goes to 0; the weekly Featured discount goes to 0 (Featured stays as a
  showcase row); daily and weekly challenge rows keep their cosmetic rewards and stop paying Coupons (`earn.unpaid_tabs`; the
  Deployment pays none today),
  and the pay per round survived rises so a regular week earns about what it did. A fourth change is in
  `deployments.json`: tiers 19 and 40 pay a calling card instead of a Requisition Token (R16). The numbers are in
  section 2 (A1).
- Consumables and Maker's Notes are earned from career milestones, untimed challenge rows, boss defeats, Easter egg
  steps, and the Store for Coupons at a shown price. Nothing is granted for logging in, and nothing expires.

### 1.4 Rule 3 as mechanisms: Classic Rules

- **One latch.** A new pure class `ServiceRules` (`gravelight/progression/service_rules.gd`) holds
  `bonuses_on() -> bool`. It is set once at match start from the host's lobby value, which already reaches every peer
  (`net.gd:1249-1260`), and it does not move until the next match. Every Part A gameplay effect asks this one
  function. Nothing in Part A reads the setting directly.
- The pause menu can still change the setting; the change applies from the next match and the menu says so. Today a
  peer can flip it mid-match (`pause_menu.gd:672`); after UPDATE 40 that flip no longer reaches a running match.
- `data/gravelight/service_rules.json` lists every Part A bonus by id. One table test walks it and proves each bonus
  is inert when the latch says Classic. A second test plays a scripted match under Classic Rules and proves that XP,
  weapon XP, mastery, stats and the history row are all recorded. History rows carry `classic: true`.
- **Existing leaks, one call each.** The M1911 Loadout Pick is an attachment brought from the profile: it is gated.
  M1911 finishes are cosmetic: they stay. The bots' spawn kit and bonus perk, the Map 1 egg tonic slot and the weapon
  locker pre-date Part A and are earned or set inside the match: unchanged, and logged. No vehicle file reads the
  setting today: the new vehicle loadout resolver returns the stock vehicle under Classic Rules.
- Under Classic Rules the Armorer's Bench is today's bench: no saved build, no level lock, no experimental rows. The
  trade-off pass of A2 changes part numbers for every match, Classic or not, because it is a rebalance and not a
  bonus.

### 1.5 Who is believed about what

UPDATE 40 keeps the existing precedent for what a player brings and breaks from it for anything other players see
or a board stores.

- **What a player brings** (loadout, saved build, notes, pack, vehicle loadout) is claimed by that player's own
  machine, as hits are today. The host checks the shape, that every id exists, slot counts, the value cap, and that
  the claim fits the rank and weapon levels the same player claims. It cannot check the profile behind the claim,
  and the plan does not pretend it can.
- **What is recorded** (order :110) comes from the host. The host keeps one ledger row per player and sends each
  player their own row by reliable message at every round end and on every host-side way out of a match. A client
  commits the host's row for every number the host can count. Hits are among them: the host counts every hit it
  validates from `_rpc_hit` (reliable, `net.gd:1427-1430`) and its own player's hits where the trace lands
  (`weapon_holder.gd:984-990`) into row `ht`. Shots stay counted by the owner, because `_rpc_fire` is unreliable
  (`net.gd:1421-1424`); the committed accuracy is host hits over max(own shots, host hits). Shots and damage taken
  after perks are committed locally, clamped by `data/gravelight/stat_limits.json`, marked as self-reported, and
  never sent to a board.
- **Sanity limits** live in that one data file: caps per minute and per round, and cross-checks (headshots never
  above kills, time never above the wall clock, a round never reached faster than a floor per round). A breach keeps
  the match in the local history marked `suspect`, never lowers a career total, and keeps the match off every board.
- **Boards.** For a squad match the host registers the match with the service (roster, map, mode, round, length) and
  each player submits only their own row, which the service checks against that registration. A solo player
  submits an own row under the same limits and it is marked solo. No call lets one player write another player's
  row.
- The host is itself a player and can forge its own match. The plan says so in the wiki text and limits the damage:
  boards are per map and per mode, global boards are opt-in (`records_opt_in`), and every row carries the roster size.

### 1.6 The save, in one paragraph (section 3 has the design)

The profile goes to version 7 once, with A5. Every new piece of the save is its own top-level block with its own
small `v` and a pure shaper. Each shaper is called from the tail of `migrate()` that runs on every load, so a file an
older build has written to is repaired the next time a newer build opens it, and a section that merges later adds
its block without a second version bump. Nothing existing is renamed or moved. Blocks: `record`, `best_runs` and
`unseen` (A5), `loadouts` (A1), `builds` (A2), `gun_history` (A5, A8), `perk_notes` (A3), `sundries` (A4), `social`
(A6), `vehicles` (A7), `vows` (A8). The last 50 matches live in a sibling file beside the profile, not inside it.

### 1.7 Feedback: one announcer

- One data-driven announcer serves every unlock, level-up, medal and record. It is built with A5 (the `unseen` block
  and the end-of-match list), extended in A1 (in-match banner and feed), and finished in A9 (menu toasts and "new"
  marks).
- Three tiers, set per event kind in `data/gravelight/announce.json`. Tier A: a feed row and a short `ui_` sound at
  once. Tier B: a banner held until it is calm (round break with more than 1.5 s left, or nobody alive to fight; not
  downed; 10 s since the last down; no boss bar; no cinematic). Tier C: listed once in the After-Action Report and
  marked "new" in the menu until looked at, with a menu toast and its soft `ui_toast` sound. Nothing ever covers the
  centre of the screen during a fight.
- Sounds go through `AudioDirector.play_2d` with a row in `audio.json`. Progress never uses the stinger channel.
  GLVO keeps one line per group, so a story line and a squad or player line can overlap today
  (`vo_manager.gd:808-841`). UPDATE 40 starts no new line while a STORY line plays: Part B's story lines use
  `{"vo"}` and every squad beat uses `{"vo_squad"}`, which waits for the story channel (`say_story_beat`,
  `vo_manager.gd:366-380`). The polish pass logs every overlap over one scripted egg run and one match, and fixes or
  lists each one.
- Other sections call `Announcer.note(kind, id)`. They do not draw their own banners.

### 1.8 Words players see

- The ten places are named exactly as the order names them: Play, Loadouts, Gunsmith, Perks, Consumables, Vehicles,
  Challenges, Service Record, Friends, Store. "Service Record" leaves the banned-word lists on purpose.
- Plain word first, in-world name as the subtitle (the T-267 rule). Loadout slots: Starting Weapon, Starting Tonic,
  Consumables, Equipment, Starting perks (unchanged wording for Field Habits), Vow. Menu perk upgrades: Maker's
  Notes. In-match perk tiers keep their Roman numerals. Consumables in the world: Sundries. Experimental parts:
  "Experimental", subtitle "Abt. II bench piece". A gun's record: Gun History, in the world "Ammer's Card".
- Game text says "the Crucible". The order's line 72 uses a name that CANON section 10 bans.
- The game's name in anything a player sees is CLAUDE ZOMBIES. Spelling is British with -ize.
- Younger players use this: the only free text other players ever see is the display name and the four-letter squad
  tag, both through the existing filters. A gun's name stays on the owner's machine.

### 1.9 The bar every screen and effect must clear (T-519)

- Every new screen passes one shared test file, `test_u40_screens.gd`: it fits at 1920x1080, 1920x1200 and
  2580x1080 and at Small text; every control can be reached with a pad; it draws with an empty profile and with a
  maximum profile; the longest name in the data does not clip; no placeholder string and no "Gravelight"; it opens
  inside 100 ms (a list inside 50 ms) on the test machine.
- Every new model is checked for scale, materials, triangle budget and clipping beside an older model and captured
  in the gallery scene.
- Every new sound is set against `docs/AUDIO_MIX.md`, which gains a UI-sound row because it has none.
- After Part B one pass applies the same bar to what UPDATE 39 added (bell bosses, joined map, travel, tanks).

### 1.10 The routine for each section

1. Cut the branch. Build in small steps; data first, then pure rules with unit tests, then hooks, then UI.
2. Run the script check, the new and touched unit tests, and the section's smokes with their own user folder
   (T-517). Fix what fails.
3. Have the diff reviewed against this plan, the order and the three rules. Fix what the review finds.
4. Run the full unit suite once on the final code. Rerun only failures.
5. Commit, write the PROGRESS entry and the `RESUME HERE: UPDATE 40 (Service Record) ...` line (1.1), merge to
   master (T-518), push.

The full smoke pass (about nine hours) runs once, in section 10. Each smoke a section adds also carries the film
hook the trailer needs, so the trailer costs one capture pass at the end.

<!-- SECTIONS 2 TO 8 FOLLOW -->

## 2. Section by section

In build order. Each part says what exists, exactly what is added, how it is proved, the tests that change on purpose, the calls made, and the steps to build it. Every number a part owns is a row of the one table in section 4.

The designers' part keys appear in the text: p1 = A5 (2.1), p3 = A1 (2.2), p5 = A2 (2.3), p4 = A3 and A4 (2.4, 2.5), p2 = A6 (2.6), p6 = A9 (2.7), p7 = A7 (2.8), p8 = Part B (2.9), and "the lead" = sections 1 and 3 to 8. A8 is section 5.

### 2.0 Rulings where the parts disagree (logged as T-543)

The eight parts were designed at the same time against section 1. Where two of them, or a part and section 1, say
different things, the ruling below is the plan and overrides the part's text.

| # | Where | Ruling | Why |
|---|---|---|---|
| R1 | The start flag for test profiles: A5 says `--profile=<name>`, A9 says `--test-profile=max\|new` | `--qa-profile=<name>`, read before the first load of each file: in `ProfileSave._ready`, and in `GLSettings._ready` before `load_settings()` (`settings.gd:189-191`). It points the profile and the settings at `user://_qa_<name>.json` and `user://_qa_<name>.cfg`; `new` and `max` are rebuilt from the data tables on every start. Smokes set both paths in-process. | A5 owns the flag. A9's point that the settings file must move too is kept. `--profile=off` already means something to `flight_capture.gd:61`. |
| R2 | The public summary: A5 lists the calling card, A6 leaves it out | No card in the summary. | `friend_players.card` already carries it, so the summary stays integers and ids. |
| R3 | Which matches may reach a board: A5 says any way out that holds a host row | A6's rule: a squad row reaches a board only when the host registered the match; the match started at round 1; a pending row is dropped on a restart. A solo row passes the floors in `stat_limits.json`. | A row with no registration has nothing to be checked against. |
| R4 | Weapon XP per round survived: section 1 says a flat amount | One kill with the gun in that round is needed (`xp_round_min_kills: 1`, a data key). | Round XP is booked on each player's own machine; without it, standing still in co-op would level every gun held. |
| R5 | The Play.bat buttons: section 1 puts five rows in the shortcut column | One row, "Service Record tests", opens a column with the five buttons named exactly as order :183 names them. | Thirteen rows overflow the shortcut column (`main_menu.gd:26, :31, :34, :416-419`). |
| R6 | Where new code goes | Pure rules and the announcer core go in `gravelight/progression/`; menu pages and widgets stay in `gravelight/ui/` beside `MenuScreen` and `MenuKit`. `check_scripts.gd` and the web menu scan both gain `gravelight/progression`. | Pages belong beside the page framework. |
| R7 | What A5 builds for later sections | A5 builds `ServiceRules` with A1's exact signature, the announcer's tier C entry point, the "new" chip and `mark_new`. A1 takes over `ServiceRules`; A9 adds toasts and counts. | A5 comes first and needs both; pages built in A1 to A6 can mark rows from the start. |
| R8 | The vehicle picks in the kit | The kit gains an eighth key, `veh`, built by `VehicleLoadout.claim(prof)` where the kit is made (`muster.gd:294-298`), cleaned by `VehicleLoadout.clean_claim` inside `Muster.clean` and carried by `sanitize_kits` like the others. A7 adds it to A1's cleaner, as A8 adds `vow` and `loan`. | The host must learn each pilot's picks before it packs them into the match flag. |
| R9 | Requisition Tokens in the cloud: A6 says newest | Two growing counters, as section 3.2 describes. | "Newest" could drop a token earned on the other PC. |
| R10 | Easter egg step titles: A9 wanted a title key in the quest file | Titles live in `objectives.json` (`quests.map00_radio.steps.<id>.title`). | A key in the quest file changes the pinned hash of `s1_notes`. |
| R11 | Announce kind names and tiers | `announce.json` holds exactly the kinds the sections emit, each at the emitting section's tier. Where two parts named or tiered one event differently, the content owner's name and tier are used (`note_openable` B, `sundry_earned` C, `wear_unlocked`, `vehicle_unlock`, `rival_passed` B, `vehicle_level` C). The 2.7 table is that union; a kind with no emitter has no row. | One event, one row, and `note()` refuses a kind with no row. |
| R12 | A counted reward on challenge rows: section 1 calls it a reward kind | A separate `supply` key beside `reward`. | `test_challenge_board.gd:172-185` holds every `reward` to a once-only cosmetic row. |
| R13 | The first Consumables slot: A4 asks for it before rank 16 | Rank 16 stays. Sundries earned before then wait in stock; nothing expires. | The ladder keeps one new slot per stretch of ranks. |
| R14 | Function rights in migration 0006: section 7.4 said every function is security definer | Only the client functions and the sweep are security definer, with a fixed search path; helpers run with the caller's rights and are revoked from the public roles, as in 0004. | It is 0004's pattern, and the static test checks it. |
| R15 | Order :120 in a browser | The promise holds on a PC. In a browser that throws its storage away the friends secret goes too, so the game warns on the load screen instead of promising it. | It cannot be kept there, and saying so is better than hiding it. |
| R16 | The Deployment's token tiers (19 and 40) | Each pays a calling card (`card_rn_19`, `card_rn_40`, new rows in `cards.json` with `unlock.deployment` `dep01_road_north`) instead of `{"kind": "token", "count": 1}`. It is a data change in `deployments.json` the owner can put back, logged in DECISIONS. Tokens already earned stay. Prestige is the only new source of tokens. | The Deployment is a dated track that resets (`deployments.json:2`), and a token buys Part A rows (1.3). A tier pays one reward object, so it is one card. |
| R17 | What a prestige token opens | One Maker's Note step early (A3), and today's sidearm and habit rows as before. A1 adds no slot, long-gun or Starting Tonic token rows; A7 adds no token path for vehicle parts. | Every A1 row is already open to a prestige holder (`muster.gd:113-116`), and A7's host check refuses any part above the claimed level. |
| R18 | The vehicle record: A5's `{seconds, kills, flights, landings, crashes}` against A7's keys | A7's keys are the record, word for word, plus a `roles` subtree; row `vh` is `{vehicle: {key: n}}`. Time is `flight_s`, `drive_s`, `seat_s` (the Courier) and `ride_s`. The horse and the Krad add `kills`: the rider's trample and ram kills, counted in the ledger only, with weapon ids and gore unchanged. Keys counted on the pilot's machine go through `commit_self`. `seat` and `unseat` are not built. | A7 owns the data and its keys say more; order :101 asks for kills from each vehicle. |
| R19 | Free parts in the start-kit value | Free parts are sidegrades and count 0 toward `value_cap`. The fit rule puts any gain in damage, rate of fire, limb, capacity or an effect prop at the bench. Free parts fit on the kit's start weapon (`Muster.start_weapon`), sidearm or long gun. | At bench price the M1911's free parts alone reach 2,500 and would push everything else out of the kit; section 6 already says free parts add no power. |
| R20 | The part-way Sundry | Part B owns the step: one `carters_wedge` for each human present, once a tracked match, from p4's `earn.eggs` row `map00_radio:s3_valve`. The Sundry `field_dressing` becomes `dressing_roll` "Bandage Roll" (in the world still "Sister Agnieszka's Roll"). | Section 4, Part B and section 6 gave three answers, and the habit `field_dressing` "Field Dressing" already owns that id and name (`muster.json:32`). |
| R21 | Block shapers | Every `ProfileBlocks.REG` shaper is `static func shape(block: Variant) -> Dictionary`, and `shape_all` does `p[key] = shaper.call(p.get(key))`. A part whose API keeps `shape(prof)` registers a thin wrapper of this form. | In-place and returning shapers cannot share one call. |
| R22 | Cloud merge of part blocks | SyncMerge gains the kind `block`: it calls the `merge` named in the block's REG row, and REG gains a `merge` column. `service.json` `save.kinds` maps `builds`, `perk_notes`, `sundries` and `vehicles` to `block`; A2, A3, A4 and A7 each supply `merge_block(a, b)`. | No existing kind (deep, tuple, newest, best, by_id, local) fits these blocks. |
| R23 | Ledger keys from other parts | A key passed to `StatLedger.add` never carries `record.`; A2, A7 and A8 drop the prefix in their tables. Each part appends its prefixes and per-match caps to `stat_limits.json` `keys` in its own data step. Keys counted on the player's own machine (`weapon_level_ups`, `boss_weapon_xp`, the jet's pilot keys) are committed through `commit_self`. | A5 stores a key under `record.<key>` and drops any dotted key it does not list, and `StatLedger.add` is a no-op off the authority. |
| R24 | Where classes that live in a match go: 2.8 and 2.9 put Node classes under `gravelight/progression/` | Pure rules (static, no scene) go in `gravelight/progression/`. A class that extends Node, or acts on a live vehicle or map object, goes beside the system it serves: `jet_loadout_mod.gd` and `jet_plated_damage.gd` in `gravelight/world/jet/`, `sherman_loadout.gd` in `gravelight/world/sherman/`, `vehicle_stores.gd` and `vehicle_service.gd` in `gravelight/world/vehicles/` (new), and Part B's four world classes in `gravelight/world/egg/` (new). `vehicle_loadout.gd` stays in `gravelight/progression/`. This ruling wins over the file tables in 2.8. | Every object the map attaches at run time already lives in `gravelight/world/` (map_root.gd:182-192), `check_scripts.gd` already scans it, and R6 gave `gravelight/progression/` to pure rules. |

#### Open points each section settles when it is built

The review left these to the section that builds them. None changes a number in section 4 or a ruling above.

| Section | Open point | What the builder does |
|---|---|---|
| A2, A7, A8 | Per-match caps in `stat_limits.json` for the keys they add (weapon level-ups, boss weapon XP, vehicle keys, `vows`, `witnessed`, `loan`) | Set each cap from the most a real match can give (the soak's best run times two), with a test that the maximum profile's match fits under it. |
| A5, A7 | A horse trample kill reaches the zombie through the explosive push (`zombie.gd:2368-2381`), so it could count as both a vehicle kill and an explosive kill | Count a vehicle kill once, under `kills.vehicle`, and leave it out of the explosive count; a unit test covers it. |
| A5 | Host hits count each zombie hit and shots count each trigger pull, so spread weapons can read above their real accuracy | Count at most one hit per trigger pull per target for spread weapons; accuracy stays capped at 100 percent. |
| A1 | Art and names for the Deployment cards `card_rn_19` and `card_rn_40` (R16) | Made like the existing calling cards, from our own art, with names from docs/CANON.md. |
| A2 | The wear targets (rounds held 75, headshots 300, crawlers 100, boss share 50) are new numbers | Check them against the camo targets in the balance soak and log any change. |
| Section 10 | The mixed-squad soak needs two peers in bot mode on one host; `ai_soak.gd` support for that is not proven | Prove it first in a short run; if it cannot be done, run the new and maximum profiles as the human host and peer with bots, and log the change. |
| Part B | In bot mode the soak harness may lock the radio's last frequency itself (`ai_soak.gd:702-714`) | Turn that shortcut off for the egg soak, so the gate proves the player bot finishes the egg alone. |
| A1, A3, A7 | `test_bot_is_stock_under_classic` and `test_nothing_under_classic` are named by the service_rules rows | Create the tests under exactly those names. |

### 2.1 A5 Stats, profile and match history

#### What exists

- Save: `gravelight/autoload/profile_save.gd:8` is version 6. `migrate()` (:221-240) runs steps by version and always ends at :239. `_migrate_to_2` copies every `new_profile()` key into a v1 save (:244-248). `shape_error` checks top-level types only (:458-480). Import refuses a newer version (:442-443) and files of 2 MB or more (:15, :425-428).
- Commit: `cur_match` is built at :1498-1510 (map and survivor already in it). `finish_match` (:1729-1826) reads the live `GameState.map_id` (:1732) and `match_round()` (:1733), and adds squad-wide downs, Scrip, boards and doors (:1759, :1761, :1763-1764).
- `match_round()` (:1471-1478) trusts the live `Net.is_authority()`. `Net.leave` turns a client offline (`net.gd:467-470`), so an ex-client commits round 0. A campaign arrival resets `GameState` (`gravelight/maps/map_root.gd:90`) before `match_started` (:226) commits the map before it.
- Playtime: `_advance_playtime` (profile_save.gd:136-145) adds monotonic seconds while `_process` says playing (:149-151).
- Host counts: `game_state.gd:31` `PLAYER_STAT_KEYS` and `_pbump` (:292-300) ride `_rpc_game_over` (`map_root.gd:587-591`); a client takes host totals at `map_root.gd:600` before `game_over` (:608). `after_action.gd:220-229` reads one row.
- Kill sites: `zombie.gd:3824` sets `ProfileSave.last_kill_crawler`, then emits `enemy_killed` (:3825) with `kind` in hand. Bosses emit at `foreman.gd:680-681` and `homage_boss.gd:835`; the Account Manager only folds (`account_manager.gd:737-738`). `moments.json:60-127` holds 16 boss ids, two `special`.
- Hit sites: `zombie.gd:3593-3595` emits `enemy_damaged` after `hp -= amount` (overkill included). The boss-only bodies know hp before the hit: `foreman.gd:590-592`, `homage_boss.gd:737-739`, `screamer.gd:232-238`.
- Host checks: `net_match.gd:503-527` takes the client's `weapon_id` and `kind`; `validate_hit` (:531-549) has no melee reach rule (`data/gravelight/net.json:16-21`). `weapon_holder.gd:203` `find_weapon`, :59 `melee_id`, :61 `tactical_id`.
- Transport: `RELAY` (`net_match.gd:44-53`) carries at most four arguments (:953-988). `send_medal` (`net.gd:843-848`) and `_rpc_medal` (:1602-1606) are the host-to-owner pattern.
- Exits: host leave with peers (`net.gd:454-455`), `start_match` (:512-523), `travel` (:554-560), `return_to_lobby` (:564-568), a drop to a bot (:729-745, roster `bot` at :738), a late guest on a bot seat (:949-958), a bleed-out (`net_match.gd:914-928`).
- Quests: `_complete` emits both quest signals (`quest_manager.gd:852`, :856); `debug_complete` (:1071-1075) and `debug_skipto` (:1079-1086) take the same path.
- Pages and readers: `menu_stats.gd:23-75` is one long page; the tab pattern is `menu_settings.gd:8`, :54, :111. Flat stats are read by `muster.gd:126`, `card_unlocks.gd:75`, `player_identity.gd:127-141`. `launcher/src/playtime.js:11-19` reads `playtime_seconds` only. `smoke_evac_online.gd:38-39` gives each role its own `_qa_` profile.

#### What is added

##### Data

| File | Keys | Example |
|---|---|---|
| `data/gravelight/stat_limits.json` (new) | `v`, `row_max_bytes`, `tables_max`, `per_minute`, `per_round`, `per_event`, `round_floor_s`, `egg_floor_s`, `challenges_per_match`, `keys` | `"per_minute": {"k": 300, "dd": 600000, "se": 40000, "ss": 40000, "dn": 8, "rv": 15, "do": 8, "bd": 60, "shots": 1500, "taken": 30000}`, `"keys": {"sundries.used.": 3}` (each part appends its own prefixes and per-match caps, R23) |
| `data/gravelight/service_record.json` (new) | `kill_kinds`, `weapon_ok`, `history`, `gun_history`, `boards`, `budget`, `tabs`, `order_rows` | `"kill_kinds": {"melee": ["melee"], "explosive": ["explosive"]}`, `"weapon_ok": ["frag", "takedown"]`, `"history": {"keep": 50, "record_max_bytes": 16384}` |
| `data/gravelight/after_action.json` | `more_rows`, `more_rows_max`, `caps.news_max`, `caps.bests_max` | `"more_rows": [["Damage", "dd"], ["Boss kills", "bk"], ["Melee kills", "ml"], ["Deaths", "de"], ["Perks", "pk"], ["Crate pulls", "cr"]]` |
| `data/gravelight/net.json` | `hit_validate.melee_reach_m` | `8.0` |

**A breach** of `stat_limits.json` clamps the value, marks the match `suspect` with the reason id, keeps it in the local history, keeps it off every board, never lowers a career total and prints one warning. Per-minute caps scale with the row's `s` (minutes rounded up); per-round caps with rounds played this match. The host checks when it builds a row; each peer checks again when it commits.

**The `record` block** (`v` 1). Order lines on the right.

```text
record  v, seeded
  time      map{<map>: s}  char{<survivor>: s}  crew{solo, bots, squad}  classic          :95
  matches   rounds                                                                      :98
  kills     total head melee explosive vehicle  enemy{<id>: n}  boss{<id>: n}           :96
  acc       shots hits         dmg  dealt taken         downs  revives  deaths           :97
  scrip     earned spent       doors  perks  crate  crucible  boards                     :99
  bosses    {<id>: {defeats, damage}}                                                   :96
  eggs      {<quest>: {steps, done, best_s}}                                            :100
  vehicles  {<vehicle>: {<p7's key>: n}}  roles{<role>: {<key>: n}}   (R18)             :101
  sundries  used{<id>: n}      challenges                                               :102
  base      {key, row}         (the rejoin baseline: the last committed match only)
```

Kills by weapon are `gun_history.guns.<w>.k` and `.h`. Medals earned are the sum of the existing `profile.medals` (profile_save.gd:2185-2186). Other parts' keys (`vows`, `witnessed`, `loan`) sit under `record` and arrive through the same commit.

| Number | Counted by | Carried by | Sanity limit |
|---|---|---|---|
| Time per map, survivor, mode; Classic time | owner, same delta as `playtime_seconds` | local | each dimension's sum never above `playtime_seconds`; "Earlier" = the remainder, floored at 0 |
| Kills, by enemy type | host, `enemy_killed` | row `k`, `e` | `per_minute.k`; `e` never sums above `k` |
| Kills and headshots by weapon | host, weapon id verified | row `w` | inside `k`; an unverified id is `other` |
| Headshots | host count of the claimed limb | row `hs` | never above `k` |
| Melee, explosive kills | host, `StatLedger.pending_kind` | row `ml`, `ex` | sum never above `k`; melee reach in `validate_hit` |
| Kills by boss (last hit), boss defeats | host, `boss_defeated` | row `b` | a defeat needs a credited kill (`by_player > 0`) |
| Boss damage | host, boss-only `take_damage` | row `bt` | hp the hit removed; at most `max_hp` per boss instance |
| Shots | owner (`weapon_holder.gd:985`) | local, self | `per_minute.shots` |
| Hits | host: every hit `on_hit` validates (`_rpc_hit`, `net_match.gd:503-527`), and its own player's at the trace | row `ht` | never above `per_minute.shots`; accuracy is `ht` over max(own shots, `ht`) |
| Damage dealt | host, `enemy_damaged` | row `dd` | `per_event.dd`, `per_minute.dd` |
| Damage taken | owner, `player_damaged` | local, self | `per_minute.taken` |
| Downs, revives | host | row `dn`, `rv` | per minute |
| Deaths | host: a bleed-out, or down when the match ends | row `de` | one per round played, plus one |
| Rounds, matches, best runs | owner commit, round from row `r` | row `r` | `round_floor_s` per round since `round_from` |
| Scrip earned, spent | host: `scrip_changed` delta above 0 (not bank, not raw); `purchase_made` cost | row `se`, `ss` | per minute |
| Doors, perks, crate pulls, Crucible uses, boards | host, `door_opened`, `perk_bought`, `crate_opened`, `weapon_upgraded`, `board_repaired` | row `do`, `pk`, `cr`, `cu`, `bd` | per minute or per round |
| Egg steps, completions, best time | host, every present human | row `q` | a debug step voids the quest for the match; `egg_floor_s` |
| Vehicle numbers, vehicle kills | host: p7's keys (R18) with `StatLedger.add`; the pilot's own jet keys through `commit_self`; `kills.vehicle` is the sum of `vehicles.<vehicle>.kills` | row `vh`; own keys local | each time key never above row `s`; vehicle kills never above `k` |
| Consumables used | host, p4 calls `StatLedger.add` | row `x` | `keys["sundries.used."]` per match |
| Challenges | owner (profile_save.gd:1193-1201, :1284-1301) | local | `challenges_per_match` |

**The ledger row.** Host-side, one per human, cumulative for the match. `var_to_bytes` about 0.8 to 1.5 KB; hard cap 4096 B; tables cut to `tables_max`.

| Field | Holds |
|---|---|
| `v` `pid` `mk` `r` `s` | version 1; player; match key (`str(Net.match_seed)` online, equal on every peer and kept on rejoin, `net.gd:574`; the history id offline); highest round started; host seconds since match start (`GameState.elapsed_seconds`, game_state.gd:277-278) |
| `k hs ml ex ht dd dn rv de se ss do pk cr cu bd` | one int per number above |
| `w` `e` | `{weapon_id: [kills, heads]}` with `other`; `{enemy_id: kills}` |
| `b` `bt` | `{boss_id: [kills, defeats]}`; `{boss_id: [max_hp_seen, {weapon_id: damage}]}` |
| `q` `vh` `x` | `{quest: [steps, done, seconds, void]}`; `{vehicle: {key: n}}` plus `roles` (R18); `{dotted_key: n}` |
| `sus` | ids of host-side limit breaches |

**Other blocks** (each `v` 1, a pure shaper in `RecordBook`, registered in `ProfileBlocks`):

| Block | Keys | Shaper | Full, indented / compact |
|---|---|---|---|
| `record` | the tree above | `RecordBook.shape_record` | 12 KB / 9 KB (with a 4 KB baseline row) |
| `best_runs` | `{v, maps: {<map>: {solo: run, squad: run}}}`; run = `{round, secs, date, humans, bots, char, ended: {how, zone}, classic}` | `RecordBook.shape_best_runs` | 8 KB / 5 KB (12 maps) |
| `unseen` | `{v, items: [{k, id, place, tab, t}]}`, newest last | `RecordBook.shape_unseen` | 3 KB / 2 KB (64) |
| `gun_history` | `{v, guns: {<base weapon>: {k, h, bk, m, best_r, first, last, maps: [], bosses: []}}}` | `RecordBook.shape_gun_history` | 18 KB / 13 KB (33 guns, 12 maps, 16 bosses) |

A8 adds `name` and `deeds` under each gun; the shaper keeps keys it does not know. An `unseen` entry is pushed by `Announcer.note` for a kind whose `announce.json` row is tier B or C and names a `place` and `tab` (mine, all tier B: `best_run`, `egg_best`, `boss_first_defeat`), and cleared one entry at a time by `Announcer.seen`; opening a page clears nothing. `ended.how` is `down`, `evac`, `quit` or `drop`; `ended.zone` is latched at the local player's last down (`ZoneVolume.zone_at`, zone_volume.gd:63).

**History file.** `<ProfileSave.path without .json>.history.json`, so `user://gravelight_profile.history.json` for the real profile and `user://_qa_<name>.history.json` for a test one. Shape `{"v": 1, "matches": [newest first]}`, compact JSON, temp file then rename, no backups. A record: `{v, id (MatchMoments.make_match_id, match_moments.gd:89), mk, date, map, crew, humans, bots, classic, src (host or local), suspect: [], unpaid, round, secs, evac, ended, me, stats, players, ledger, summaries, humans_list, awards, self, bests, news}`. At most 50 records and 16 KB each; over 16 KB, other players' summary lists go first, then their `w`/`e`/`bt`/`x` tables, then their summaries. Not in `export_profile`, not synced (p2), kept on `import_profile`.

**Byte budget.** Measured v6 cap-filled profile 186 KB indented (audit). A5 adds at most 41 KB. Target for the full UPDATE 40 profile: 320 KB indented, export 512 KB, both enforced by `test_u40_test_profiles` on the maximum profile; the import cap stays 2 MB (profile_save.gd:15). History budget: 50 x 16 KB = 800 KB on disk, read only by the History tab.

##### Code

New, under `gravelight/progression/`:

- `record_book.gd` (`RecordBook`, pure statics):
  - `profile_defaults() -> Dictionary`: the four blocks, empty.
  - `shape_record(block)`, `shape_best_runs(block)`, `shape_unseen(block)`, `shape_gun_history(block)`, each `-> Dictionary` (R21): repair, never reset, keep unknown keys.
  - `seed_from_v6(p)`: `maxi()` of flat kills, headshots, revives, matches, rounds into `record`, and of `weapon_kills` into `gun_history.k`; sets `seeded`.
  - `add_time(p, latch, secs)`: map, survivor, crew and Classic buckets.
  - `earlier(p, dim) -> float`: `maxf(0.0, playtime_seconds - sum of that dimension)`.
  - `commit(p, row, latch, limits) -> Dictionary`: subtracts `record.base` when `base.key == row.mk`, clamps, adds, stores the new base; returns `{added, suspect}`; never lowers a total.
  - `commit_self(p, own, latch, limits)`: shots, damage taken, challenges, and `own.keys`, the keys other parts count on this machine (A2's `weapon_level_ups` and `boss_weapon_xp`, A7's jet pilot keys), clamped by `stat_limits.json` `keys` (R23).
  - `note_run(p, latch, round, secs, ended) -> Array`: new solo or squad best on the map.
  - `note_guns(p, row, carried, latch)`: kills and boss data from the row, carry data from the local inventory.
  - `unseen_push(p, kind, id, place, tab)` (dedupe by kind and id, drop oldest past 64), `unseen_seen(p, kind, id)`.
  - `career(p, key) -> int`: the flat value, plus the personal counter for the four frozen keys.
  - `board_row(latch, row) -> Dictionary`, `public_summary(p) -> Dictionary`.
- `stat_ledger.gd` (`StatLedger`, RefCounted; one instance at `ProfileSave.ledger`):
  - `static var pending_kind: StringName`: set right before `enemy_killed`, read once, cleared.
  - `static add(pid, key, n)`, `hit(pid, n)`, `skip_quest(qid)`, `boss_hit(boss, hp_before, weapon_id, pid, kind)`, `bled_out(pid)`: forward to the instance on the authority, no-op elsewhere.
  - `begin(key)`, `row(pid)`, `rows()`, `reset_row(pid)`, `flush_all()`, `on_game_over()`.
  - Handlers on the authority only, humans only (`not Net.is_bot_pid(pid)`, net.gd:234; `not GameState.is_bot(pid)`, game_state.gd:130-131).
  - `verify_weapon(pid, wid) -> StringName`: carried (`find_weapon`), `melee_id`, `tactical_id`, `weapon_ok`, or an id in `vehicle_loadouts.json` `weapon_map` (p7's data, read when present); else `other`.
  - `static merge_max(a, b)`, `static diff(a, base)`, `static check(row, limits) -> Array`, `static trim(row, limits)`.
- `boss_roster.gd` (`BossRoster`): `ids()`, `has(id)`, `row(id)`, `is_full(id)` (not `special`), `name_of(id)`, `is_boss_node(z)` (full id or `bell_stage` meta, bell_combat.gd:60), `tag_of(z)` (`boss_tag` meta, else `bell_<stage>`, else empty). The ids are moments.json's boss rows plus `totenvogel` (`bosses/totenvogel.json:4`), which moments.json lacks.
- `match_history.gd` (`MatchHistory`): `path_for(profile_path)` (refuses the real path in a headless run, as `save_profile` does at profile_save.gd:558-561), `write_own(rec)`, `complete(id, players, summaries)`, `headers() -> Array`, `record(id) -> Dictionary`, `trim(rec, max_bytes)`.
- `profile_blocks.gd` (`ProfileBlocks`): `REG` rows of block key, defaults, shaper (R21), budget bytes, merge (R22); every part adds its row here; `defaults()`, `shape_all(p)` (`p[key] = shaper.call(p.get(key))`), `sizes(p)`.
- `test_profiles.gd` (`TestProfiles`): `arg_profile(args) -> String` (only `[a-z0-9_]{1,32}`), `build(kind)`, `write(kind, path)`, `max_history(path)`.

Changed (hook sites):

| Site | Change |
|---|---|
| `profile_save.gd:8` | `CURRENT_VERSION` 7 |
| `profile_save.gd:178` | also `.merged(ProfileBlocks.defaults())` |
| `profile_save.gd:237-239` | `if version < 7: _migrate_to_7(data)` (shape blocks, `RecordBook.seed_from_v6`, version 7); then `ProfileBlocks.shape_all(data)` on every load, before :239 |
| `profile_save.gd:71-72` | `--qa-profile=<name>` sets `path = "user://_qa_<name>.json"`; `new` and `max` are rebuilt by `TestProfiles.write` first; otherwise the T-389 swap as now |
| `settings.gd:189-191` | in `_ready`, before `load_settings()`: `--qa-profile=<name>` sets `path = "user://_qa_<name>.cfg"` (R1) |
| `profile_save.gd:142` | `RecordBook.add_time(profile, cur_match, secs)` when `cur_match` is not empty |
| `profile_save.gd:1498-1510` | latch `pid`, `client`, `key`, `crew`, `humans`, `bots`, `classic` (`not ServiceRules.bonuses_on()`), `self`, `row`, `down_zone`; `ledger.begin(key)` after the commit at :1491-1492 |
| `profile_save.gd:1471-1478` | `match_round()` reads the latched `client` flag and the row's `r` |
| `profile_save.gd:1616-1618` | latch the local down's zone |
| `profile_save.gd:1611-1613` | add `self.taken` (clamped at commit); new `note_shot()` beside it adds `self.shots`, and `note_own(key, n)` adds to `self.keys` for other parts' own-machine keys (R23) |
| `profile_save.gd:1349-1356` | new `ledger_apply(row)` beside `squad_apply`: refused on the authority, key must match `cur_match.key`, whitelist, clamp, `merge_max` |
| `profile_save.gd:1729-1826` | map from the latch (:1732); round from the row (:1733); stop :1759, :1761, :1763, :1764; before :1825 `RecordBook.commit`, `commit_self`, `note_run`, `note_guns`, `MatchHistory.write_own`; `last_summary` gains `bests`, `news`, `self` |
| `profile_save.gd:1193-1201`, `:1284-1301` | `self.challenges += 1` |
| `map_root.gd:587-590` | `StatLedger.on_game_over()` then `st["ledger"] = ProfileSave.ledger.rows()` |
| `map_root.gd:600` | `ProfileSave.ledger_apply` of the own row before `game_over` |
| `event_bus.gd:24` | after it, `signal boss_defeated(boss_id: StringName, tag: StringName, weapon_id: StringName, by_player: int)` |
| `zombie.gd:3824-3825` | `StatLedger.pending_kind = kind`; after :3825 emit `boss_defeated` when `BossRoster.is_boss_node(self)` (today a bell-stage Screamer) |
| `foreman.gd:591`, `:680-681` | `StatLedger.boss_hit` after `hp -= amount`; `pending_kind` and `boss_defeated` at the death |
| `homage_boss.gd:738`, `:835` | the same two hooks |
| `screamer.gd:238` | `boss_hit` around the `super` call, bell stage only |
| `account_manager.gd:737` | `boss_defeated` before `escalate()` |
| `totenvogel_encounter.gd:316` | before `_finish(&"air")`: `GLBus.boss_defeated.emit(&"totenvogel", &"", &"", <pid that downed it or 0>)` |
| `choir_loft.gd:95` | `boss.set_meta(&"boss_tag", &"choir_foreman")` |
| `quest_manager.gd:1071-1075` | `StatLedger.skip_quest(qid)` |
| `net_match.gd:44-53` | `"boss_defeated"` joins `RELAY` |
| `net_match.gd:531-549` | refuse `kind == &"melee"` beyond `melee_reach_m` (+1.5 m when `big`) |
| `net_match.gd:503-527` | `StatLedger.hit(pid, 1)` once `on_hit` has validated a claim |
| `net_match.gd:925` | `StatLedger.bled_out(pid)` beside `hard_truth` |
| `weapon_holder.gd:985` | after the trace loop: `if player.is_local: ProfileSave.note_shot()`; `StatLedger.hit(pid, hits.size())` counts the host's own hits (a no-op elsewhere) |
| `economy.gd:83-87` | a `raw` flag around the emit, as `moving` is at :98-100, so raw grants are not earnings |
| `muster.gd:126`, `card_unlocks.gd:75`, `player_identity.gd:141` | read `RecordBook.career(p, key)` |
| `gravelight/tools_src/check_scripts.gd:6-8` | add `res://gravelight/progression` |

**The version step.** `new_profile()` gains the blocks through `ProfileBlocks.defaults()`. `migrate()` gains one step and one tail call; later sections add a `REG` row and no version. `shape_error` needs no change: it already compares top-level types with `new_profile()`, and the deep checks are the shapers. The v6 fixture is generated once, before the bump, with v6 code: `gravelight/tools_src/make_profile_v6_fixture.gd` migrates `gravelight/tests/fixtures/profile_v3.json` and fills friends, store, medals, weapon XP, the challenge board and best rounds, then writes `profile_v6.json`.

**Test profiles.** `new` = `new_profile()` with `friends.settings.online` false. `max` = every v6 key at its data cap (top rank and prestige, every unlock id in the cosmetics tables, every map, every intel row, every medal at 99, weapon XP at each curve's top, the board complete, a full friends list offline) plus every `REG` block at the maximum its owner states; mine: every counter at 9,999,999, every map, survivor, mode, enemy id, boss id and quest id present, 33 guns at their list caps, 64 unseen items, and a history file of 50 records at 16 KB.

##### Net

- `Net.send_ledger_row(pid, row)`: `_rpc_ledger_row.rpc_id(peer_of(pid), row)`; the host's own row is applied directly; bots get none.
- `_rpc_ledger_row(row)`: the same decorator and `_from_host()` guard as `_rpc_medal` (net.gd:1602-1606); a row over `row_max_bytes` is dropped.
- Sends (`StatLedger.flush_all`): every round end; `map_root._game_over` (rows also ride `st["ledger"]`); before `_rpc_to_lobby` (net.gd:567); before `_rpc_bye` (:454-455); before the new seed in `start_match` (:515) and `travel` (:557).
- A row is a cumulative snapshot. `ledger_apply` keeps the field-wise max, so a repeat or a late row adds nothing. The commit subtracts `record.base`, so a rejoin with the same `mk` adds only what is new.
- Late guest on a bot seat: `reset_row(slot)` at net.gd:954-958, before `_rejoin_peer`. A dropped human playing as a bot is `bot` in the roster (net.gd:738) and in `GameState.bot_ids` (net_match.gd:270-271): nothing counts until the return.
- A client that leaves mid-round keeps its last round-end row; the partial round is lost and the record says so (`ended.how` `quit`).
- `boss_defeated` relays with `_relay4`. Bandwidth: at most four rows of about 1.5 KB per round end; the game-over payload grows by about 6 KB.
- **Board row** (client): `{v, map, board (solo|squad), mode ("standard"), round, secs, humans, bots, classic, char, mk, date, eligible, is_host, host_code, squad}`; `squad` (host only) is `[code, round, seconds, char]` per human, the code from that player's identity and the numbers from the host ledger; `board_row(latch, row)` fills every field. Round and seconds come from the host row. It may be submitted after any exit when the match was tracked, has a host row, and is neither unpaid nor suspect. Never from practice, Egg Mode, a cheats lobby, a `_qa_` profile or a local fallback.
- **Public summary** (to p2): `{rank, prestige, hours, matches, kills, best_round, eggs, fav_weapon, card}`, ints and ids only.

##### UI

The Service Record is `MenuStats` (title `"Service Record"`, menu_stats.gd:19) with Settings-style tabs in `header` (menu_screen.gd:14, :217) and `page_key()` per tab (:187). LB/RB change tab everywhere.

| Tab | Rows | Empty state | Longest case | Pad |
|---|---|---|---|---|
| Record (default) | equipped calling card, custom ones included (`PlayerCardView`, player_card_view.gd:14); rank, prestige, Veteran, the Deployment claim (today's `_build_u22`); favourite weapon; time by mode, survivor, Classic and "Earlier"; kills; accuracy; damage; downs, revives, deaths; Scrip, doors, perks, crate pulls, Crucible uses; challenges; medals; achievements; "Earlier squad totals" | zeros and "Play a match to start your record." | 9-digit numbers with separators; all four survivors | up/down rows, A on Claim |
| Weapons | favourite on top; per gun: kills, headshots, boss kills, level, camo, first and last used, maps, bosses faced | "No kills yet." | longest name in weapons.json | up/down; A opens the gun (A8 adds the card) |
| Maps | per map in `MAP_ORDER` (menu_stats.gd:12-13): best round, best solo and squad run (round, time, squad, how and where it ended), time played, eggs (steps, completions, best time), mastery | "Not played yet." per map | longest map and quest names | up/down |
| Vehicles | per vehicle p7 lists: time (`flight_s`, `drive_s`, `seat_s`, `ride_s`), kills, and p7's other keys (R18) | "No time in vehicles yet." | longest vehicle name | up/down |
| History | 50 rows: date, map, mode, round, length, Classic mark, "Not sent to the boards" mark | "No matches yet. Your last 50 matches are kept here." | longest map name with "Squad of 4" | A opens `MenuMatchReport` (`open_over`, menu_screen.gd:337) |
| Leaderboards | map, Solo or Squad, Friends or Global; top rows and the own row (`leaderboard_view.gd`) | "No scores yet."; no service: "Leaderboards are not available yet." | longest display name with squad tag | LT/RT map, X mode, Y scope |

- End of match (`after_action.gd`): each column gets `more_rows` from `stats.ledger[pid]` under the existing five rows (:448), at most `more_rows_max`. The local column adds accuracy, damage taken, new bests and the tier C list. A dim "Not sent to the boards" line shows when the match is suspect, local or unpaid. `trim_summary` (:116-197) gains `bests`, `news`, `self`, clamped like the rest.
- Report reader: `fill_report(box, rec, live)` is split out of `show_stats` (:333-424). When not live, `summary_of` (:441-445) and `humans_now` (:318-327) read the record, and there are no buttons, no `_send_own_summary` (:433-437) and no sounds. `_exit_tree` (:427-429) calls `MatchHistory.complete`.
- Launcher: `playtime.js` gains `summary(file) -> {rank, matches, best_round}` beside `load()`; with hours that is four numbers. `main.js:204` adds `getSummary`, `preload.js:6` lists it, and `renderer/app.js:445-453` shows "Rank 37 · 412 matches · Best round 41" under the hours.

##### Sound and look

- No new sounds in A5. "New" marks are p6's widget; numbers use the page's existing `MenuKit.GOLD` and `DIM`.

#### Numbers

The rows are in section 4.

#### Tests and smokes

| Name | Asserts |
|---|---|
| `test_u40_profile_v7.gd` | v6 fixture to v7: every v6 key byte-equal, new keys exactly the `REG` keys, seed by `maxi()`; v3 and v1 paths; idempotent; a v7 file an old build saved is repaired on load; `read_import` refuses v8; `shape_error` passes the maximum profile |
| `test_u40_record.gd` | shapers repair and never reset; "Earlier" never negative, float drift included; commit subtracts the base and never lowers; dotted keys outside `keys` are dropped; `career()` for the frozen keys; best-run and gun caps |
| `test_u40_ledger.gd` | scripted bus events give the expected row; bots, away and dropped-as-bot pids not counted; late-guest reset; `pending_kind` read once; validated hits into `ht`; unverified weapon to `other`; limits clamp with reasons; `merge_max` idempotent and order-proof; a row at every table cap stays under 4,096 B; melee reach in `validate_hit` |
| `test_u40_boss_roster.gd` | roster equals moments.json plus `totenvogel`; `special` rows are not full bosses; every Foreman and HomageBoss id is in the roster; tags from `boss_tag` and `bell_stage`; `boss_defeated` is in `RELAY` with 4 arguments; tally clamped per hit and per instance; the Account Manager's fold emits once |
| `test_u40_history.gd` | path from `ProfileSave.path`; never the real path headless; 50 kept; 16 KB trim order; the second write merges; absent from `export_profile`; kept by `import_profile`; a report rebuilt from a record with no roster |
| `test_u40_test_profiles.gd` | arg whitelist; `new` equals `new_profile()` with online off; `max` fills every block and passes `shape_error`; 320 KB and 512 KB budgets |
| `test_u40_record_walk.gd` | DONE WHEN :192: every `order_rows` entry for :95-102 has a record key (or a derived one) and a row on the Service Record built from the maximum profile |
| `test_u40_screens.gd` (p6's file) | the six tabs, the History list and a report pass the shared bar; the list opens under 50 ms with 50 x 16 KB |
| `launcher/tests/playtime.js` | `summary()` returns only its three numbers, zeros on bad input, never writes, ignores every other key |
| `smoke_u40_stats` | one headless match on a `_qa_u40stats` profile set in-process: scripted bullet, melee, explosive, ram and boss kills, a down, a revive, a door, a perk, a crate pull, a Crucible use, an egg step; game over; profile and history read back from disk; each A5 key moved by the scripted amount; the Service Record shows it |
| `smoke_u40_migrate` | v3 and v6 fixtures copied to `_qa_` files and loaded through `load_profile`: version 7, old keys equal, record seeded; save, reload, export and import round trip |
| `smoke_u40_online_progress` | two processes on the per-role `_qa_` seam (smoke_evac_online.gd:38-39): the client's kills and round reach its profile from host rows; a repeated row adds nothing; the host's `return_to_lobby` commits; a client drop and rejoin is not counted twice |

#### Pinned tests and fixtures that change on purpose

| File:line | Change | Why |
|---|---|---|
| `test_u30_store.gd:315-316`, `:326`, `:339` | 6 becomes 7 | the version step |
| `test_u30_store.gd:327` | "exactly one new key" becomes `store` plus the `REG` keys | v7 adds blocks |
| `test_menu_rework.gd:7-8` | "Service Record" leaves `OLD_WORDS` | frame 1.8 |
| `test_menu_rework.gd:80` | `MenuStats` title "Stats" becomes "Service Record" | the page's name |
| `test_player_card.gd:85` | "Service Record" leaves the banned words | frame 1.8 |
| `launcher/tests/ui.js:34` | a `getSummary` handler beside `getPlaytime` | the new call |
| `gravelight/tests/fixtures/profile_v6.json` (new) | generated once with v6 code | a real v6 file to migrate |
| `test_progression_u22.gd:555-562`, `test_u30_menus.gd:280-286`, `test_playtime.gd:15-31`, `test_coop.gd:205-219`, `test_muster.gd:120` | none, on purpose | Record stays the default tab with ClaimDeployment; tabs live in `header`, so the footer stays empty; `_advance_playtime` keeps its signature and skips buckets with no match; no melee case is pinned; `career()` still reads 150 boards |

#### Calls made here (logged as T-534)

- **Kills by weapon live in `gun_history`, not `record`.** One per-weapon table; `weapon_kills` stays the local camo counter (p5's), untouched.
- **Seed once with `maxi()`.** `_migrate_to_2` copies new keys into v1 saves, so the v7 step cannot test for a missing block; `maxi()` makes a repeat harmless.
- **Frozen keys keep unlocks moving through `career()`.** `carpenters_pencil` reads `stats.boards` (muster.json:26); legacy plus the personal count keeps that path open.
- **Rows are cumulative and merged by field-wise max.** A repeated, late or reordered row cannot add twice; one stored baseline handles a rejoin.
- **Kind by side channel.** The `last_kill_crawler` pattern (zombie.gd:3824); the relay has no fifth argument.
- **Damage dealt from `enemy_damaged` on the host, clamped per hit.** It already fires for every hit; nothing is added to `Zombie.take_damage`. Boss damage is exact because boss bodies know hp before the hit.
- **An unverified weapon id becomes `other`.** The kill counts; no gun gets it.
- **Melee reach 8 m.** Reach 2.2 m plus lunge 3.5 m (weapons.json:15-27) plus lag; no legal hit is refused.
- **No round trip before a client leaves.** It keeps its last round-end row; quitting stays instant.
- **Deaths = bleed-outs plus being down when the match ends.** Solo has no bleed-out; its last down ends the match.
- **Crew.** Time: solo (one human, no bots), bots (one human with bots), squad (two or more humans), kept as `crew`. Best runs and boards: `board` solo = one human, bot count stored; the board row's `mode` is the match mode (`standard`), as p2's `boards.modes` lists.
- **A debug step voids its quest for the match.** It never counts, and neither do that quest's completion and time.
- **Practice records nothing.** The commit runs only for a tracked match (profile_save.gd:1744-1751): no stat, egg, best run or history record from Egg Mode, a cheats lobby or a test map.
- **Board rows carry the host's round.** Which exits may submit is ruling R3 (2.0): a squad row only for a match the host registered, started at round 1.
- **`new` and `max` are rebuilt on every start,** so runs repeat; other names keep their file.
- **Launcher: a second read-only function.** `load()` and its tests stay as they are.
- **Accuracy counts hitscan trigger pulls only.** Streams and projectiles return before any hit is known (weapon_holder.gd:964-977).
- **A5 ships the `ServiceRules` latch and the Announcer tier C entry point if A1 is not in yet,** to p3's and p6's signatures; the owners take the files over.

#### Build order inside the section

1. Fixture, with v6 code: `gravelight/tools_src/make_profile_v6_fixture.gd`, `gravelight/tests/fixtures/profile_v6.json`.
2. Data: `stat_limits.json`, `service_record.json`, `after_action.json`, `net.json`.
3. Pure code and tests: `record_book.gd`, `profile_blocks.gd`, `boss_roster.gd`, `match_history.gd`, `test_profiles.gd` (args and `new`), `stat_ledger.gd` statics; `check_scripts.gd:6-8`; `test_u40_record`, `test_u40_boss_roster`.
4. Version step and start flag: `profile_save.gd` :8, :71-72, :178, :237-239; `settings.gd:189-191`; `test_u30_store.gd` pins; `test_u40_profile_v7`; `smoke_u40_migrate`.
5. Bus and bosses: `event_bus.gd`, `net_match.gd:44-53`, the boss files, `choir_loft.gd`; then `test_bot_bell` and `smoke_guardian_online` (UPDATE 39 files, edits kept outside `bell_combat` branches).
6. Ledger: `stat_ledger.gd` instance, `economy.gd`, `quest_manager.gd`, `net_match.gd` (:531-549, :925), `weapon_holder.gd:985`, `profile_save.gd` latch, `ledger_apply` and `finish_match`, `net.gd` RPC and flush sites, `map_root.gd:587-600`; `test_u40_ledger`, `smoke_u40_stats`, `smoke_u40_online_progress`.
7. History and end screen: `match_history.gd` writes, `after_action.gd` split and rows; `test_u40_history`.
8. Pages and readers: `menu_stats.gd`, `menu_history.gd`, `menu_match_report.gd`, `leaderboard_view.gd`; `muster.gd`, `card_unlocks.gd`, `player_identity.gd`; `test_menu_rework.gd` pins; `test_u40_record_walk`; entries in `test_u40_screens.gd`.
9. Launcher: `playtime.js`, `main.js`, `preload.js`, `renderer/app.js`, `tests/playtime.js`, `tests/ui.js`.
10. Maximum profile: `TestProfiles.build("max")` over every `REG` block; `test_u40_test_profiles`.

#### Not built in this order, and why

- Board registration, submission and fetch: p2's service. Until it lands the tab says "Leaderboards are not available yet."
- Vehicle, consumable, vow, witness and loan numbers: keys and transport exist; p7, p4 and the lead feed them in their sections.
- Plain zone names: ids are recorded; a name shows only where the map's data has one.
- The launcher installer rebuild: the owner's step.
- Host-counted camo progress: `weapon_kills` stays local; p5's call.

### 2.2 A1 Player level and what you bring in (with the Classic Rules latch, the Store and Coupons)

#### What exists
- Kit `{pistol, habits}` per survivor in `profile.muster`. `Muster.clean` keeps known sidearms and up to `slots` habits (gravelight/player/muster.gd:198-210). `loadout_for` drops locked rows (:214-224). `sanitize_kits` cleans a peer's kits and trusts its rank (:302-309).
- `begin_match` fills `match_kits` and returns at once under Classic (muster.gd:316-329, gate :318). `start_pistol` is at :346-349, habit effects are folded by `value` (:353-366), and the start effects are `apply_match_start` (:376-386) and `apply_start_kit` (:390-401).
- Unlock rules are at muster.gd:120-134. Prestige counts as max rank (:113-116). Rank-up texts "Pistol: %s" and "Starting perk: %s" are at :179-192.
- Slot 0 comes from `Muster.start_pistol` (gravelight/weapons/weapon_holder.gd:169). The M1911 Loadout Pick and finish go on with no Classic check (:189-192). Bots get pid 0 (:181-184). The last stand hands the start pistol (:625-627).
- Match start order (gravelight/maps/map_root.gd): `Muster.begin_match` :179, spawn :180, `apply_match_start` :202, `PerkManager.reset_match` :204, Campaign :205, NetMatch :208-212, bots :215-218, `GLBus.match_started` :226.
- The lobby key `classic` is copied into the setting at each match start (gravelight/autoload/net.gd:1251-1260) and put back after (:1275-1284). A LAN host never sets the key (:281-294). Pause (gravelight/ui/pause_menu.gd:672) and Settings (gravelight/ui/menu_settings.gd:142) write the live setting mid-match.
- Kits ride the roster (net.gd:304-306), `_rpc_kits` (:1356-1363) and `send_kits` (:782-788). The lobby's Loadout button (gravelight/ui/menu_lobby.gd:742-743) opens `MenuMuster` and sends kits on close (:1074).
- `PerkManager.grant(player, id, quiet)` is host only, and quiet skips `perk_bought` (gravelight/autoload/perk_manager.gd:263-282). A down keeps only bonus, sealed and permanent tonics (:417-435).
- Bots get their spawn kit unless they arrive by campaign (gravelight/bots/bot_squad.gd:139-140). The bonus perk is gated by BotConfig only (:209-231).
- Coupons are set in store.json:14-19. `pay_match` counts every line of `cur_match["challenges"]` (gravelight/autoload/profile_save.gd:1806), and daily and weekly rows and their period bonus also add lines (:1291-1293, :1319-1320).
- Store backend: `purchase` (gravelight/progression/local_store_backend.gd:80-108) and `make_custom` (:115-147; virtual at gravelight/progression/store_backend.gd:91).
- `spend_token` takes only Muster pistol and habit ids and refuses an open one (profile_save.gd:1885-1914). Prestige adds a token (:664-678).

#### What is added

##### Data
`data/gravelight/muster.json` (extended; same row shape as today: `id`, `name`, `unlock` rule list, `desc`, `effects`):
- Any row may carry `value` (Scrip-equivalent; absent = 0). Habits: `pay_packet` 250, `boot_grenade` 250, `spare_record` 400, `full_haversack` 100. The others are 0: they act all match and are not start goods.
- `pistols` gains long guns marked `long`: `{"id": "kar98k", "long": true, "start_reserve": 15, "value": 200, "unlock": [{"rank": 27}]}`, then `mosin_nagant` r33/15/300 and `m1_carbine` r39/30/600. The key `pistols` and the kit key `pistol` keep their names. Menus say Starting Weapon.
- `equip_slot: [{"rank": 13}]` and `equipment` rows, e.g. `{"id": "frag_pouch", "name": "Frag Pouch", "unlock": [{"rank": 13}], "effects": {"start_grenades": 1}, "value": 250, "desc": "One more frag on your belt at the start."}`. Rows: frag_pouch r13 (+1 frag), siren_case r19 (1 gramophone), bandolier r29 (+2 frags), twin_records r36 (2 gramophones), field_kit r41 (+1 frag, 1 gramophone), quartermaster_case r59 (+2 frags, 1 gramophone). Gramophone rows set `start_tactical: "gramophone"` and a new additive count `start_tactical_n`. spare_record gains `start_tactical_n: 1`, so every source adds.
- `start_tonic: {"slot": [{"rank": 44}], "tier": 1, "rows": [{"id": "hawkeye_brandy", "unlock": [{"rank": 44}], "value": 1500}, {"id": "second_wind", "unlock": [{"rank": 52}], "value": 1500, "coop_only": true}, ...]}` with the ranks in the ladder below.
- `pack_slots: [{"rank": 16, "slots": 1}, {"rank": 32, "slots": 2}, {"rank": 49, "slots": 3}]`. The items and their values are p4's.
- `named: {"slots": [{"rank": 1, "n": 3}, {"rank": 23, "n": 4}, {"rank": 35, "n": 5}, {"rank": 43, "n": 6}, {"rank": 57, "n": 7}], "per_prestige": 1, "max": 10, "name_max": 20}`.
- `vow_slot: [{"rank": 15}]`: the lead's row (lead_table_a8.md:3 puts it in this file).
- `start_kit: {"value_cap": 2500, "income_by_round_3": 2608, "gramophone_value": 400, "drop_order": ["pack", "equip", "tonic", "habits", "pistol"]}`.

`data/gravelight/bots.json` gains `loadouts` (host only; each is legal for a new profile): `{"dutch": {"pistol": "m1911", "habits": ["whetstone"]}, "peg": {"pistol": "m1911", "habits": ["pay_packet"]}, "deacon": {"pistol": "m1911", "habits": ["whetstone"]}, "wren": {"pistol": "m1911", "habits": ["pay_packet"]}}`.

`data/gravelight/progression.json` `tokens` gains `kinds`: a list of script paths. Each script has a static `token_ok(id, profile) -> bool` for its own ids, and its unlock check reads `ProfileSave.token_spent_on(id)` as `Muster.token_unlocked` does today (muster.gd:149-154). A1 leaves it empty (`[]`): today's sidearm and habit ids stay in `spend_token` itself. The part that owns Maker's Notes (A3) adds its path (R17).

`data/gravelight/store.json`:
- `earn`: `per_round_survived` 6 to 9, `first_match_of_day` 30 to 0, `match_cap` 300 to 450, new `unpaid_tabs: ["daily", "weekly"]`.
- `featured.discount_pct` 10 to 0. The Featured line (store.json:54) becomes "A few picks from the shelves."
- New kind `stack`. New `stack_rules: {"min_price": 100, "per_buy_max": 3}`. A shelf `{"kind": "stack", "name": "Consumables"}` shows only when it has rows. p4 fills rows of the shape `{"id": "store_stack_<sundry id>", "kind": "stack", "name": "...", "price": 150, "sundry": "<sundry id>"}`. The carry cap is the rarity's `carry` in sundries.json, read through p4's Sundries.

| A regular week (store.json `_doc`): six matches to round 13 on three days, one challenge each | Before | After |
|---|---|---|
| Rounds survived, per match | 12 x 6 = 72 | 12 x 9 = 108 |
| The challenge, a daily or weekly row | 20 | 0 |
| First match of the day, three days | 3 x 30 = 90 | 0 |
| Week | 6 x 92 + 90 = 642 | 6 x 108 = 648 |
| Same week when the row is a map, career, sealed or squad row | 642 | 6 x 128 = 768 |
| One match to round 11 with one untimed row | 80 (110 on the day's first) | 110 |

`data/gravelight/service_rules.json` (new). Row keys: `id`, `part`, `what`, `classic` (`off` or `kept`), `asks_at` (`file::function`), `test` (`file::function`, needed when off), `why` (needed when kept). Every part adds its rows.
```json
{"id": "a1_kit", "part": "p3", "what": "Starting Weapon, Starting perks, Equipment", "classic": "off",
 "asks_at": "gravelight/player/muster.gd::begin_match", "test": "test_u40_classic_match.gd::test_classic_kit_is_plain"}
{"id": "bots_bonus_perk", "part": "p3", "what": "a bot's free bonus tonic", "classic": "kept",
 "asks_at": "gravelight/bots/bot_squad.gd::_assign_bonus_perks", "why": "pre-dates Part A and is set in the match (PLAN.md:72)"}
```
p3's rows. Off: a1_kit, a1_start_tonic, a1_bot_loadouts, m1911_pick, store_armory. Kept: m1911_finish, bots_spawn_kit, bots_bonus_perk, map1_egg_slot, weapon_locker.

Profile block `loadouts` (p3, `v` 1; the shaper `Muster.shape_loadouts` runs at the tail of `migrate()` through p1's list):
`{"v": 1, "list": [{"name": "Close work", "kit": {"pistol": "m1_carbine", "habits": ["boot_grenade"], "equip": "field_kit"}}], "last": 0}`
- `list` holds at most `named.max` (10) entries. A `name` is 1 to 20 characters: letters, digits, space, `-`, `'`, `.`. Each `kit` goes through `Muster.clean`. `last` is -1 or an index.
- Maximum: 10 entries. Each has a 20-character name of the widest glyph and a kit at the value cap (start weapon, three habits, tonic, three pack items, equipment). All four `muster` kits are also at the cap. That is about 2.6 KB, and the test allows 4 KB. The block holds nothing spendable, so it has no counters.

Rank ladder. Gameplay rows go in muster.json, and today's cosmetics stay where they are. Every rank now unlocks something.
| Rank | Today | Added |
|---|---|---|
| 1 | m1911, perk slot 1, pay_packet, whetstone; card | Named loadouts 1 to 3 |
| 2 | full_haversack; card, emblem | |
| 3 | card, chalk | |
| 4 | walther_p38; card, charm, quick chat | |
| 5 | boot_grenade; card, emblem, title | |
| 6 | carpenters_pencil; card, gesture | |
| 7 | field_dressing; card, quick chat | |
| 8 | webley; card, emblem, charm, chalk | |
| 9 | card | |
| 10 | perk slot 2, cool_head; card, emblem, title, quick chat | |
| 11 | cap style | |
| 12 | spare_record; card, charm, gesture | |
| 13 | nothing | Equipment slot, with frag_pouch |
| 14 | luger_p08; cap style, chalk | |
| 15 | quick_holster; stamp, quick chat | Vow slot (the lead's A8 row) |
| 16 | nothing | Consumables slot 1 |
| 17 | cap style | |
| 18 | long_march; charm, quick chat | |
| 19 | nothing | Equipment: siren_case |
| 20 | cap style, title | |
| 21 | scrounger; menu theme | |
| 22 | card, chalk | |
| 23 | nothing | Named loadout 4 |
| 24 | charm, gesture | |
| 25 | perk slot 3; menu theme | |
| 26 | stamp, quick chat | |
| 27 | nothing | Starting Weapon: kar98k |
| 28 | steady_hands | |
| 29 | nothing | Equipment: bandolier |
| 30 | menu theme, title, charm, quick chat | Lend a build (the lead's A8 row) |
| 31 | card | |
| 32 | nothing | Consumables slot 2 |
| 33 | nothing | Starting Weapon: mosin_nagant |
| 34 | card | |
| 35 | nothing | Named loadout 5 |
| 36 | nothing | Equipment: twin_records |
| 37 | card | |
| 38 | charm | |
| 39 | nothing | Starting Weapon: m1_carbine |
| 40 | card, title | |
| 41 | nothing | Equipment: field_kit |
| 42 | ink, stamp | |
| 43 | nothing | Named loadout 6 |
| 44 | nothing | Starting Tonic slot, with hawkeye_brandy |
| 45 | ink, stamp | |
| 46 | emblem | |
| 47 | nothing | Starting Tonic: marathon_malt |
| 48 | charm | |
| 49 | nothing | Consumables slot 3 |
| 50 | emblem, title | |
| 51 | nothing | Starting Tonic: blastproof_bock |
| 52 | nothing | Starting Tonic: second_wind (co-op only) |
| 53 | nothing | Starting Tonic: twin_barrel |
| 54 | nothing | Starting Tonic: skyhook_sekt |
| 55 | emblem | |
| 56 | nothing | Starting Tonic: overclock_cordial |
| 57 | nothing | Named loadout 7 |
| 58 | nothing | Starting Tonic: ironhide_stout |
| 59 | nothing | Equipment: quartermaster_case |
| 60 | cap style, title | |

##### Code
`gravelight/progression/service_rules.gd` (new, static):
- `latch(root: Node, keep: bool)` reads the setting once; by then it holds the host's value (net.gd:577). `keep` holds the last value on a campaign arrival. It releases on `root.tree_exiting`.
- `classic() -> bool` and `bonuses_on() -> bool` read the latch in a match and the setting outside one.
- `own() -> bool` and `set_own(on)`: outside a match it writes the setting; inside one it queues the change. `release()` applies the queue through `Net.set_own_rule` and unlatches.
- `rows() -> Array` and `row(id) -> Dictionary` read service_rules.json.

`gravelight/maps/map_root.gd`:
- Before :179: `ServiceRules.latch(self, Campaign.arriving(map_id))`.
- Between :225 and :226: `Muster.grant_start_tonics(players, not Campaign.arriving(map_id))`.

`gravelight/autoload/net.gd`:
- In `start_match` (:512-523), before `_rpc_start.rpc` (:522): `share_lobby({"classic": <own setting>})` when the lobby lacks the key (LAN).
- New `set_own_rule(key, value)` beside `restore_own_rules` (:1275). It writes `_rules_saved[key]` when a lobby value is in force, else `GLSettings.set_value`.

`gravelight/player/muster.gd`:
- `classic_rules()` (:333-334) returns `ServiceRules.classic()`, so the menu callers keep working.
- `begin_match` (:316-329) gates on `ServiceRules.bonuses_on()`. Under Classic each kit keeps only `vow` (lead_a8.md:45).
- `clean` (:198-210) keeps known ids per key and writes `tonic`, `pack` and `equip` only when set. `vow` and `loan` pass only through A8's cleaners, and `veh` only through A7's, once those sections add them; they are dropped until then. Then it calls `fit_cap`.
- New `fit_cap(kit)` drops one item at a time in `drop_order` (pack from the end, equip, tonic, habits from the end, then the weapon to the default) until `kit_value <= value_cap`. Free parts count 0 (R19).
- New `kit_value(kit, coop := true) -> int` and `row_value(kind, id) -> int`.
- `loadout_for` (:214-224) drops locked rows of every kind and fits the cap.
- `toggle_habit` (:229-242) gains the result `over`. `set_pistol` (:246-250) takes long guns too. New `set_equip`, `set_tonic` and `set_pack` return the same results (on, off, locked, over, unknown).
- `start_pistol` (:346-349) takes sidearm rows only, so the last stand (weapon_holder.gd:627) still gets a pistol. New `start_weapon(pid)`.
- `value` (:353-366) folds the `equip` row's effects after the habits.
- `apply_start_kit` (:390-401) sets a long gun's reserve to `start_reserve` before the haversack multiplier. The gramophone count is the sum of `start_tactical_n`, at least 1 when any source sets one, clamped to the max (3).
- `unlocks_at_rank` (:179-192) and `upcoming` (:263-280) cover every kind. "Pistol: %s" becomes "Starting Weapon: %s".
- New `grant_start_tonics(players, fresh)`: host only, behind `bonuses_on()`, skips `coop_only` rows offline. It calls `PerkManager.grant(pid, id, true)`, which is quiet, so profile_save.gd:1691-1695 does not count a bought perk. Each player's own machine notes `start_tonic` when the grant arrives.
- New `bot_kit(character)` (pure) and `give_bot_kit(p, fresh)`: host only, skipped under Classic and on a campaign arrival. It fills `match_kits[pid]` and pays the Pay Packet through `apply_match_start({p.player_id: p}, fresh)` (it takes a Dictionary, muster.gd:376).
- New `named_slots(prof)`, `clean_name(s, i)`, `shape_loadouts(prof)`, `save_named(name, kit) -> int`, `use_named(i, character)`, `rename_named(i, name)`, `delete_named(i)`.

`gravelight/weapons/weapon_holder.gd`: :169 calls `Muster.start_weapon(pid)` instead of `start_pistol`. At :192 the pick goes on only when `bonuses_on()`, and the finish always. p5 fits free parts at the same line. :1662 reads `Muster.mult(player.player_id if player != null and player.is_bot else _muster_pid(), "melee_damage_mult")`, so a bot's Whetstone counts (`_muster_pid()` is 0 for bots, :180-184).
`gravelight/bots/bot_squad.gd`: `Muster.give_bot_kit(p, true)` before `apply_kit(p, true)` (:139-140).
`gravelight/autoload/profile_save.gd`:
- `_complete_row` (:1291-1293) and `_check_period_bonus` (:1319-1320) add to `cur_match["timed_lines"]` for tabs in `earn.unpaid_tabs`. :1806 pays `challenges.size() - timed_lines`.
- `spend_token` (:1885-1914) also asks each script in `tokens.kinds`. The ids it takes today stay as they are.
- At :717-718: `Announcer.note(&"loadout_unlock", id, {"rank": r})` for each new row.
`gravelight/progression/store_catalog.gd`: KINDS (:10) gains `stack`, and `validate` checks stack rows. `store_backend.gd` gains the virtual `purchase_count(item_id, count, expected_price := -1)` beside :91. `local_store_backend.gd` implements it beside :115, in this order: unknown, count, cap, price, funds, unavailable. Then a debit with one ledger line `store_stack_x x2`, then p4's `credit`, then a save. `validate` requires a stack row's `sundry` to be a sundries.json id. `store_backend.gd` also gains the virtual `purchase_unlock(ref, price, expected_price := -1)`; `local_store_backend.gd` checks price and funds, debits through `StoreWallet.debit(profile, price, ref, now, ledger_max)` with one ledger line and saves; `PerkNotes.open` runs only on ok.

##### Net
- No new RPC. A kit gains at most `tonic`, `pack` (3 or fewer), `equip`, `vow` and `loan` (A8) and `veh` (A7), and rides `_rpc_kits` and the roster as today. `sanitize_kits` runs the new `clean`, cap included.
- The host decides the Classic value (the lobby key `classic`, now always present at a start), the Starting Tonic grant and the bot kits. Every peer builds each player's start weapon and equipment from the same cleaned kits.
- Trust stays as today: the host cannot see a peer's rank, and the host's `clean` holds a forged kit to 2,500.
- Named loadout names never leave the PC. Only the copied kit is sent.

##### UI
The Loadout page is MenuMuster (menu_muster.gd), extended inside p6's MenuPlace skeleton:
| Row | Shows | Locked or empty |
|---|---|---|
| Survivor tabs (:139-147) | as today | |
| Named loadouts (new, after :149) | `Close work  ·  2 / 5` with Save as new, Load, Rename, Delete | "No named loadouts yet. Set up a kit, then press Save as new." |
| Kit value (new) | `Kit value 1,750 / 2,500` | |
| Starting Weapon (:160) | four sidearms, three long guns, stat bars | "Opens at rank 27" |
| Starting perks (:231) | as today | |
| Equipment (new) | one of six | "Opens at rank 13" |
| Starting Tonic (new) | one of eight; "Tier I. Counts toward the tonic limit. Lost when you go down."; second_wind says "Co-op only" | "Opens at rank 44" |
| Consumables (new) | three slots of p4's rows | hidden while p4's table is empty |
| Vow | A8's row | A8's |
- A choice that would pass the cap says "That would bring the kit to 2,750 of 2,500. Take something off first." (`_toggle`, :433-444). The Classic note (:136-137) adds "and no loadouts".
- Names: a LineEdit, at most 20 characters. With a pad, `MenuKit.pad_keys(field, chars, 13)` (menu_kit.gd:660) is used when `MenuKit.wants_pad_keys()` (:695). A 20-character widest-glyph name must fit every row and the picker at 1920x1080 (p6's test_u40_screens).
- Controller: every action is a focusable button. Up and down move between rows, left and right move inside a row, A selects, and B closes. In the lobby, closing sends kits (menu_lobby.gd:1074).
- Picker: in the lobby (after menu_lobby.gd:743) and in solo (after menu_character.gd:281), an option button "Named loadout: Close work" sits beside the Loadout button. The mouse opens the list. On a pad, A opens it, up and down choose, and A confirms. A choice copies the kit to that survivor (`Muster.use_named`), sends kits and rebuilds. With an empty list it reads "Named loadout: none" and is disabled.
- Pause (pause_menu.gd:672) shows "This match: Classic Rules on" (or off), from the latch. Below it, the switch "Classic Rules from your next match (no character traits, no loadouts)" calls `ServiceRules.set_own`. An online client also reads "In co-op the host's setting decides." Settings (menu_settings.gd:142) calls `set_own`, with the help line "In a match, a change applies from the next match."
- Store (menu_store.gd:127-131) adds "Daily and weekly orders pay XP only." The Consumables shelf shows "You carry 2 of 6" (the rarity's carry) and refuses at the cap.
- Announcer kinds (rows in p6's announce.json): `start_tonic` (A, local player), `loadout_unlock` (C, each new row from a rank-up or a token), `classic_on` (B, once at a start when the latch says Classic and the saved kit is not empty).

#### Numbers

The rows are in section 4.

#### Tests and smokes
- `test_u40_loadouts.gd`:
  - `clean` keeps only known ids per key, drops unknown keys, writes new keys only when set, and is idempotent over 2,000 seeded random kits.
  - The richest kit the data allows comes out of `clean` at or under `value_cap`, and so does every seeded kit. `value_cap <= income_by_round_3`. Items drop one at a time in `drop_order`. Today's kit shape (any sidearm, any three habits; at most 900) is never cut, and a saved build's free parts add nothing to the value (R19).
  - Each `value` matches its source: the wall price (weapons.json), the tonic price (perks.json, second_wind's co-op price), frags x 250 + gramophones x `gramophone_value`, and pay_packet's `start_scrip`.
  - `loadout_for` drops a locked row of every kind. Prestige opens them all, and a token opens a sidearm or habit row, as today.
  - Every rank from 1 to 60 has a row. `unlocks_at_rank` has text for every new row, and rank 4 reads "Starting Weapon: Walther P38". The tonic list leaves out seven rows: the three call 12 drops (trigger_tonic, magpie_mead, packmule_porter) and the four pinned to a map (ledger_lager, rocket_man, cutthroat_kirsch, mole_rat_rum).
  - `start_pistol` gives a sidearm for a long-gun kit. `start_weapon` gives the long gun.
  - Named loadout slots by rank and prestige: 3 at rank 1, 7 at rank 57, 10 at most. `clean_name` trims to 20 allowed characters and turns an empty name into "Loadout n". `shape_loadouts` is pure and idempotent, turns garbage into an empty block and keeps at most 10. The maximum block is under 4,096 bytes.
  - Each bots.json preset comes through `loadout_for(new_profile())` unchanged.
  - `spend_token` takes today's sidearm and habit ids as before and no new A1 row (R17). It refuses an open row and refuses every A1 row at prestige 1.
  - A bot with Whetstone deals x1.25 melee damage (weapon_holder.gd:1662 reads the bot's own pid).
- `test_u40_service_rules.gd`:
  - Rows: unique ids and every key present. Each `off` row's test function exists, each `kept` row has `why`, and each `asks_at` function body contains `ServiceRules.`.
  - The latch is read once. `set_own` in a match queues and changes neither `classic()` nor the setting. `release` applies the change, online through `_rules_saved` so the restore keeps it. `latch(keep = true)` holds the value.
  - A LAN host's `start_match` with an empty lobby shares `classic` first.
- `test_u40_classic_match.gd` (scripted like test_u30_store.gd:470): a maximum profile with Classic on plays a fake match on Map 0.
  - Kits hold no bonus (only a vow when set). Slot 0 is the plain M1911 without the pick, with 2 grenades, no gramophone and no granted tonic. Bots carry no preset.
  - `finish_match` records XP, weapon XP, mastery, stats and a history row with `classic: true`.
- `test_u40_store_stack.gd`:
  - `purchase_count` refuses unknown, count (0 or above per_buy_max), cap, price, funds and unavailable (no sundry row). A good buy debits `price x count`, writes one ledger line and credits p4's counter.
  - Stack rows never enter `owned`, Featured or a bundle. `validate` refuses one below `min_price`.
  - Daily and weekly rows and their bonus lines pay no Coupons, a map row pays 20, and the week comes to 648.
- `smoke_u40_loadout_spawn` (headless, Map 0, a `_qa_` profile):
  - Classic off, kit kar98k + full_haversack + boot_grenade + frag_pouch + hawkeye_brandy (value 2,300). Slot 0 is the kar98k with reserve 15 x 1.5 (rounded as `apply_start_kit` rounds it), there are 4 grenades, hawkeye_brandy is held at tier I inside the cap, and the kit value is 2,500 or less.
  - A second kit with spare_record + twin_records + pay_packet starts with 3 gramophones and 750 Scrip.
  - A named loadout chosen with `use_named` is the kit that spawns. A solo bot carries its preset on the host.
  - With Classic set before the load: the plain M1911 without the pick, 2 grenades, no gramophone, 500 Scrip, no tonic and no bot preset. Then one RESULT line.

#### Pinned tests and fixtures that change on purpose
| File:line | Change | Why |
|---|---|---|
| test_u30_store.gd:446-451 | rounds 60 to 90; total 80 to 110; the "first-match bonus" line asserts the same 110; (13, 1) 92 to 128 | 9 a round, no day bonus |
| test_u30_store.gd:456-464 | cheapest and dearest over skin and bundle kinds only; cheapest 180 stays above one match (110) and at or under two (220) | stack rows have their own floor |
| test_u30_store.gd:465-466 | week = `6 * award(13, 0)` = 648 (was 642) | the regular week's row is a daily one |
| test_u30_store.gd:479-483, :489-491, :496 | rounds 48 to 72, daily 30 to 0, total and wallet 98 to 92; second match 24 to 36, wallet 122 to 128; the next day "pays the same", 36 to 9 | same |
| test_u30_store_pay.gd:238-256 | assert no day pays a bonus | today they read 0 from data and would pass with nothing left to test |
| smoke_store.gd:92, :95 | the "day's first match" wording goes; 80 to 110, wallet 190 to 220 | same |
| test_muster.gd:142, :146 | "Pistol: Walther P38" to "Starting Weapon: Walther P38" | the frame's slot words |
| test_menu_rework.gd:80 | `MenuMuster` title "Loadout" becomes "Loadouts" | the place's name (frame 1.8) |
| test_deployment.gd:89 | "a token or two on the road" expects 0 tokens | R16 |
| deployments.json tiers 19 and 40; cards.json | `{"kind": "token"}` becomes a calling card, `card_rn_19` and `card_rn_40` (new rows with `unlock.deployment` `dep01_road_north`, as test_deployment.gd:86-88 asks) | R16 |
| store.json `_doc`, :54; muster.json `_doc`; docs/STORE.md | arithmetic, Featured line, hook list | numbers moved |
Checked to pass unchanged: test_muster.gd:165 and :294-299 (mg42 and panzerschreck are still refused), test_u30_store.gd:591-593 (unknown keys are dropped), test_menu_rework.gd:108 (an empty kit's summary), test_u30_store.gd:522-530 (Featured at 0% equals the base price).

#### Calls made here (logged as T-535)
1. ServiceRules latches before `Muster.begin_match` (map_root.gd:179) and keeps its value on a campaign arrival: the setting already holds the host's value (net.gd:577), and a campaign is one match.
2. The pause and Settings switches queue a change until the match ends: every Classic read, old or new, then agrees for the whole match without rewriting a dozen read sites.
3. A LAN host shares `classic` before `_rpc_start` when the lobby lacks it: one line closes the gap, and both RPCs are reliable on one channel.
4. The Loadout Pick is gated at weapon_holder.gd:192 and the finish stays: these are the frame's leak calls.
5. The four logged leaks become `kept` rows in service_rules.json: the table test keeps them in view.
6. The start weapons are the four sidearms plus kar98k (rank 27), mosin_nagant (33) and m1_carbine (39), and the Garand stays out: the Garand stays worth holding to round 18 (ai/economy.json:102). The carbine (14) is held down by its 600 value and a 30-round start reserve.
7. A long gun takes slot 0, and `start_pistol` still returns a sidearm: all start code assumes one gun, and the last stand (weapon_holder.gd:627) must still hand over a pistol.
8. Long guns join `pistols` with `long: true`, and the kit key stays `pistol`: today's kits, profile and wire do not change.
9. Equipment is six rows of frags and gramophones, clamped to the existing maxima (4 and 3): this is the frame's call, valued from the frag wall price (250) and a gramophone value (400).
10. Every row carries `value` in data, pinned by a test to its source price: tuning stays in data and cannot drift.
11. `clean` holds the value cap by dropping one item at a time in a fixed order: host and clients reach the same kit, and today's kits never lose anything.
12. The Starting Tonic slot opens at rank 44 with hawkeye_brandy, and seven more follow up to rank 58. trigger_tonic, magpie_mead and packmule_porter stay out: each alone is over the cap.
13. The Starting Tonic is granted quietly on the host just before `match_started` (map_root.gd:226): after `reset_match` so it stays, after NetMatch so it reaches peers, and quiet so it never counts as a bought perk or a challenge step.
14. New kit keys are written only when set: old pins, fixtures and the wire stay as they are for a kit that uses none.
15. Named loadouts: one global list, 3 at rank 1, one more each at ranks 23, 35, 43 and 57, one per prestige, at most 10. Names are up to 20 characters and stay local: that is enough for a kit per map and squad.
16. Bot presets are the M1911 plus one rank-1 Starting perk per survivor, set on the host in `add_brain`: never above a new player, and a bot that spawns after the start still gets its Pay Packet.
17. Coupons: 9 a round, no day bonus, match cap 450, Featured 0%, and daily and weekly lines unpaid through a `timed_lines` counter. A regular week goes from 642 to 648, and the cap is still reached near round 51.
18. Deployment change: tiers 19 and 40 pay a calling card instead of a Requisition Token, because a token now buys Part A rows and the Deployment is a dated track (deployments.json:2; R16). It pays no Coupons today (Coupons come only from profile_save.gd:1806).
19. The `stack` kind credits p4's sundry counters through `purchase_count`, with the carry cap of the Sundry's rarity and a 100-Coupon floor: the same count is never stored twice, and the Store cannot be flooded with cheap stacks.
20. Tokens take today's sidearm and habit ids, plus any kind listed in `tokens.kinds` (A3's Maker's Notes): one data list, with no registration that depends on load order. A1 adds no token rows: every A1 row is already open to a prestige holder (R17).
21. Rank-up text says "Starting Weapon:" instead of "Pistol:": the frame's slot words.

#### Build order inside the section
1. Latch: service_rules.gd, service_rules.json (p3 rows), map_root.gd (latch), net.gd (`set_own_rule`, LAN share), pause_menu.gd, menu_settings.gd, muster.gd (`classic_rules`, gate), weapon_holder.gd:192, test_u40_service_rules.gd.
2. Coupons and Store: store.json, profile_save.gd (`timed_lines`, :1806), store_catalog.gd, store_backend.gd, local_store_backend.gd, menu_store.gd, test_u30_store.gd, test_u30_store_pay.gd, smoke_store.gd, test_u40_store_stack.gd.
3. Kit, cap and ladder: muster.json, muster.gd (`clean`, `fit_cap`, values, `start_weapon`, `apply_start_kit`, texts), weapon_holder.gd:169 and :1662, deployments.json tiers 19 and 40 with their cards.json rows and test_deployment.gd:89, profile_save.gd (`spend_token`, announce), progression.json `tokens.kinds`, test_muster.gd pins, test_u40_loadouts.gd.
4. Starting Tonic: muster.gd `grant_start_tonics`, map_root.gd.
5. Named loadouts: muster.gd (named functions, shaper), menu_muster.gd, menu_lobby.gd, menu_character.gd.
6. Bots: bots.json `loadouts`, muster.gd `bot_kit` and `give_bot_kit`, bot_squad.gd.
7. Proof: test_u40_classic_match.gd, smoke_u40_loadout_spawn.gd, DECISIONS, PROGRESS.

#### Not built in this order, and why
- Consumable rows and values: A4 (p4) comes after A1 (PLAN.md:25). The Consumables row stays hidden and `pack` cleans to empty.
- `vow` and `loan`: A8 adds their cleaners and rows. The keys and the Vow slot row are reserved.
- Saved-build parts on the start weapon: A2 (p5) comes after A1. Until then the start weapon carries no build parts.
- A host-side rank check of kits: the host cannot see a peer's rank, and the cap bounds a forged kit.

#### Disagreements with the frame
- lead_decide.md:8 says the token now opens a loadout slot, a start weapon or the Starting Tonic list early. For anyone with prestige above 0, `effective_rank` already returns the max rank (muster.gd:113-116), so every A1 row is open, and `spend_token` refuses open rows (profile_save.gd:1885-1914). With the Deployment paying no tokens (R16), A1 token rows would help nobody, so A1 adds none and a prestige token opens a Maker's Note step (R17).

### 2.3 A2 Weapon levels and attachments

#### What exists

- WeaponKit resolves a class table (with its `like` chain) plus per-gun overrides option by option; a slot left with no options drops out of the order (weapon_kit.gd:85-131, :123-128, :149-174). `check()` knows no_gun, wrong_weapon, unknown, installed, needs_power, refused (weapon_kit.gd:33-38, :343-356). The Crucible's drawback fade is the literal 0.6 (weapon_kit.gd:268-271).
- Data: five slots (attachments.json:3-9), `upgrade_boost` 1.35 (:32), class tables from :33, the M1911's own table with finishes and the Loadout Pick (:1964, :2312, :2390-2397), overrides (:2399-2899), wonder refusal (:2922-2923), `companion_refuses` ["nachtglas"] (:2939-2941).
- The bench: `buy()` checks, a client forwards to the host's `buy_for`, the host spends and fits (armorers_bench.gd:166, :183-217, :188, :197, :201, :206); `options_for_gun` gives one row per option with a reason (:227-240, check at :237). Bots skip any row whose reason is not "" or no_scrip (bot_mark_orders.gd:214-220; bot_economy.gd:612).
- Purchase path: `give_weapon(id, tier)` on the host's mirror forwards to the owner (weapon_holder.gd:449-471, :452, :597-602), replayed with `callv` from the INV_OPS list (net_match.gd:56-58, :746-748, :1336-1338). `give_instance` hands Jakub's gun back (weapon_holder.gd:476-489). 16 `give_weapon(` sites in 12 files (table below).
- Start pistol: `_apply_profile_kit` gives the local human the M1911 Loadout Pick and finish (weapon_holder.gd:189-192; m1911_kit.gd:237-266). Picked in the Muster and Settings (menu_muster.gd:216, :349, :429; menu_settings.gd:252-253).
- Kit on the wire: "slot:option" strings (weapon_kit.gd:431-449); the host's mirror decodes the owner's kit in `apply_net` (weapon_holder.gd:716-721).
- Effects: `WeaponKit.on_hit` (kit_slow, kit_flare, kit_ignite) runs for any kitted gun (weapon_kit.gd:570-581, called at weapon_holder.gd:1258-1260); the kill branch (weapon_holder.gd:1004-1005); zombie primitives forward a client's call to the host (zombie.gd:3301, :3412, :3467).
- Weapon levels: XP from kills only, held in `cur_match` (profile_save.gd:1529-1553, :1569-1579) and committed with a level-up list (:1831-1848); curve progress_math.gd:87-105, numbers progression.json:640-646; the round hook is empty for weapons (profile_save.gd:1604-1608).
- Models: WeaponKitModels dresses from `model` keys with primitives and a literal slot list (weapon_kit_models.gd:31-34, :49-53, :57-61); M1911KitModels hand-fits (m1911_kit_models.gd:126, :158-181); GLB guns dress, then the shared shader wraps meshes tagged "glb" (weapon_glb.gd:337, :346-347; weapon_shader.gd:65-71); the template cache never evicts (weapon_models.gd:29-42).
- Where a gun shows: first person (weapon_holder.gd:2084-2086), third person (remote_body.gd:755-760), wall buy plain (wall_buy.gd:218-225, :261-271), menus with the M1911 pick only (menu_model_view.gd:149-175).
- Menus: MenuScreen header, content, side, footer (menu_screen.gd:1-30, :206-217, :337); MenuModelView yaw drag, MSAA 2x (menu_model_view.gd:60, :291-312); ArmorersBenchUI slot list, option rows, six bars (armorers_bench_ui.gd:315-358, :371-413, :483).
- Cosmetics and the rest: challenge camos by counter (profile_save.gd:888-907; camos.json:2-63); the shader already has `wear`, `grime`, `scratches` fed from model_fit (weapon.gdshader:36-39; weapon_shader.gd:139-141); identity weapons entries {camo, charm, stamp, tally}, entries without a cosmetic erased (player_identity.gd:74-83, :98-103, :242-254); the bayonet hook is off and keyed on a weapons.json flag no gun sets (melee.json:28-37; close_quarters.gd:133-154; takedowns.gd:592-594).

#### What is added

##### Data

- `attachments.json`:
  - `slot_ids` and `slots` gain `lug` ("Bayonet Lug"); smg, rifle, bolt and shotgun `slot_order` gain it after grip (assault and sniper inherit). Guns without a bayonet show no lug slot (:123-128 rule).
  - `upgrade_drawback_keep: 0.8` beside `upgrade_boost`; `unlock_ladder` [[500,2],[600,3],[750,4],[900,6],[1000,7],[1250,9],[1500,11],[1750,12],[2250,13]], `power_level` 15; `experimental_label` {"name": "Experimental", "sub": "Abt. II bench piece"}.
  - Every row gains `fit` ("free" or "bench"); new rows carry `level` and `classic: false`; experimental rows carry `experimental: true`. Every row with no worse-direction number gets the gap note's D* cost.
  - Four oddities fixed: Dragon's Breath gets its own Crucible block; the m1919 heavy barrel regains move x0.97; the stg44 twin-pack gains ads x1.05, draw x1.1; the gewehr43 ZF4 gets its own upgraded `feel` (ads_zoom 0.31).
  - The eight "EXPERIMENTAL." descs become "Trials part." (:90, :301, :534, :640, :929, :2116, :2623, :2633). Six rows lose a maker's or brand name (:278-280, :1228-1230, :2405, :2454-2455, :2693-2694, :2713-2714, :2743).
  - New rows: nine bayonet overrides; four grip rows (pistol lanyard and board stock, assault clamp-on bipod, bolt rest bipod; ptrs41 nulls it); six experimental rows on pistol, smg, rifle, bolt, shotgun, lmg and the M1911 (own upgraded numbers there, boost 0); ptrs41 nulls `echo_spring` (no mag slot). Each new row has an upgraded name.
  - `companion_refuses` gains the six experimental ids. `loadout_pick` leaves the M1911 table.
- `weapons.json` `melee.bayonet` {name "Bayonet", damage 150, swing 0.65, lunge_range 3.5, lunge_distance 2.5, reach 2.4, arc_deg 50, targets 1}. `melee.json` `upgrade.bayonet` {enabled true, rank_after "trench_knife"}.
- `progression.json` `weapon_levels`: `xp_round` 40, `xp_round_min_kills` 1, `xp_boss_cap` 300, `xp_boss_caps` {"shield_cell": 0}, `boss_min_share` 0.05; `challenges` gain `rounds_held` and `boss_share`.
- `cosmetics/camos.json` +2 challenge rows (Long Watch on rounds_held 150; Giant's Due on boss_share 25). New `cosmetics/wear.json`: four rows {id, name, challenge, target, look {wear, grime, scratches}}, each opened by a mastery challenge counter on that gun (`challenge` and `target`, the keys camos.json uses, over the headshots, crawlers, upgraded and set_piece counters and the new rounds_held and boss_share), not by level; Cosmetics FILES and KINDS gain "wear" (cosmetics.gd:21-23).
- Profile block `builds` (p5's): `{"v": 1, "guns": {"<base>": ["slot:option", ...]}}`. Valid: a known gun the kit accepts, known parts only, one per slot (last wins), at most 48 guns and 6 parts each. Locked parts stay saved and are skipped when applied. Pure shaper `Builds.shape(raw: Variant) -> Dictionary`; cloud merge `Builds.merge_block(a, b)` (R22): the union of guns, and for a gun on both sides the newer side's build. At maximum about 3.5 KB compact (28 guns, 115 to 135 bytes each). Spendables: none (A2 adds no counter).
- Assets: `assets/ours/weapons/attachments/` (attachments.glb, textures/attachments_{albedo,normal,orm}.png, LICENSE.txt ours on the type100 pattern, SOURCE.txt with the generator command, import_preset.txt "weapon").

##### Code

- `weapon_kit.gd`: REASONS + `locked_level`, `classic_closed` (:33-38). `check(w, slot, option, power_on, companion := false, level := -1, bonuses := true)` returns `classic_closed` for a `classic: false` row when bonuses are off and `locked_level` for an experimental row above the level, both after `installed` (:343-356). Existing rows keep today's answers.
- `weapon_kit.gd` (new statics beside `option_def`): `unlock_level`, `fit_of`, `is_experimental`, `build_lock(of, slot, option, level)` (every row, for builds and the Gunsmith), `lock_text` ("Needs weapon level 25.").
- `weapon_kit.gd`: `boosted()` reads `upgrade_drawback_keep` (:270). `on_hit` gains `kit_stagger` and `kit_mark` (:570-581). New `on_kill(w, p)`: `kit_refund`, `kit_heal`. `sight_stock_builds` adds each lug part alone and with each sight (:488-503).
- `gravelight/progression/builds.gd` (new, class Builds, static): `shape`, `parts(base)`, `set_part`, `clear`, `free_parts(base, level)`, `missing(w)`, `price_of(w, parts)`, `apply_free(w, source, fill_only)`, `max_build(base)`, `migrate_pick(data)`, `merge_block(a, b)`.
- `weapon_holder.gd` `give_weapon(weapon_id, tier := 0, source := &"")`: forwards `[weapon_id, tier, source]` (:452). After create (:460) it calls `Builds.apply_free` when the source is in the apply set, the holder is not a mirror, the player is a local human (not bot, not companion) and `ServiceRules.bonuses_on()`.
- `weapon_holder.gd` `give_instance(w, source := &"")` (:476-489): `&"jakub"` fills empty slots only. It forwards `[net_entry(w), source]` (:481), and `give_net_entry(e, source := &"")` passes it on; the `apply_net` level and Classic filter is skipped when the holder has no player (the probe at :494-495). `_apply_profile_kit` uses `Builds.apply_free(w, &"start", false)` (:189-192). `apply_net` drops an experimental part above the peer's `lvl`, and every `classic: false` part under Classic (:716-721). The kill branch calls `WeaponKit.on_kill` (:1004-1005).
- `armorers_bench.gd`: `level_for(player, w)`: bot or companion 0; local player `ProfileSave.weapon_level`; a remote peer on the host reads `Net.identity(pid).weapons[base].lvl` (net.gd:808). `buy` and `options_for_gun` pass it and `ServiceRules.bonuses_on()` to `check` (:188, :237).
- `armorers_bench.gd`: `buy_build(player, w)` and host `buy_build_for(pid, weapon_id, parts)`, on the buy and buy_for pattern (:166, :183-217). The host decides: it checks each missing part with the locks, sums the prices, spends once and fits them all, or fits none (`no_scrip`). It returns {ok, reason, price, fitted, skipped}.
- `m1911_kit.gd`: `equipped_pick`, `set_loadout_pick` and `apply_start` become thin wrappers over `builds.m1911` (:237-266). Tools still call them (gravelight/tools_src/shots_t267.gd:200-219).
- `profile_save.gd`: `add_weapon_xp(base, n, why)` replaces the inline add (:1570-1572). It tracks a provisional level and sends Announcer B. Round XP and `rounds_held` go in `_on_round_ended` (:1604-1608); `round_kills` resets in `_on_round_started` (:1582).
- `profile_save.gd`: boss XP in `_commit_weapons` (:1831-1848) from this player's final host row `bt` (damage per boss and weapon, which `boss_hit` already receives), with the caps of section 4; `_commit_weapons` feeds C notes and books `weapon_level_ups` and `boss_weapon_xp` through `note_own` (R23). `camo_unlocked_on` (:888-907) notes `camo_unlocked` the first time a camo opens. `set_weapon_cosmetic` accepts "wear", locked until the wear row's counter reaches its target (:951-952).
- `player_identity.gd`: `build_local` adds `lvl` for every gun whose weapon level is at or above the lowest experimental unlock level (read from `weapon_xp`), with or without a saved build, and `wear` (:74-83). `fit_weapons` keeps an entry that has `lvl` and ranks it 1, between plain entries and charm or stamp entries (:98-120). `sanitize` clamps `lvl` to 0..max_level and picks `wear` (:242-254).
- `close_quarters.gd`: `best_melee` puts the bayonet right after `rank_after` (:133-142); `best_melee_for` checks for a fitted lug part, not the row flag (:147-154). `takedowns.gd:592-594` uses the same check.
- `weapon_kit_models.gd`: `dress` loops `WeaponKit.slot_ids()` (:61). New `_part_node(key)` loads the GLB node by path, tags its meshes "glb" (weapon_shader.gd:71) and falls back to the primitive. `look_of` carries `wear` into the look and the sig (:31-34).
- `m1911_kit_models.gd`: a default branch hands any option it does not hand-fit to the shared placer (:158-181). `weapon_glb.gd`: merges the wear row into `fit` before `WeaponShader.apply` (:346-347).
- `wall_buy.gd`: `_gun_model` builds the viewer's whole saved build, bench parts included, when the latch is on (:261-271), and the prompt adds "bench parts at the Armorer's Bench". The gun bought still arrives with its free parts only (T-522). `_mount_gun` sizes the gun from the plain model's box, so parts may overhang the chalk (:218-225).
- `menu_model_view.gd`: the stage under A9's names, `show_kit` (:149-175), `look_through`, `look_back`, `zoom` and `pitch` (:291-312), with the limits read from `ui.json` `stage` (zoom 0.7 to 1.6 of the fit distance, pitch -20° to 35°, and the new `preview_keep` 24); right-stick turn and drag-y pitch; MSAA off on Compatibility (:60). `weapon_models.gd`: `forget(keys)` (:29).
- `tools_src/web_pack_lists.gd`: GAME_DIRS + "res://assets/ours/weapons/attachments" (:34-37). New files: `gravelight/ui/kit_panel.gd` (lifted from armorers_bench_ui.gd:315-413; it draws its bars with `MenuStatBar`, which A2 creates from :483-499), `gravelight/ui/menu_gunsmith.gd`, `tools_src/blender/attachments/attachments.py`, `gravelight/tools_src/gallery_u40_attachments.gd/.tscn`.

The 16 `give_weapon` sites (all opened at HEAD 15356a00d):

| Site | Free parts | Source | Why |
|---|---|---|---|
| bots/bot_squad.gd:259, :342, :472 | no | - | bots have no saved build |
| ui/dev_console.gd:371 | no | - | a tool hands out plain guns |
| ui/front_practice.gd:92, :98, :99 | no | - | practice range hand-outs |
| world/bell_claim.gd:44 | no | - | a wonder weapon; the kit refuses it |
| world/crucible.gd:511 | never | - | the gun keeps what went in (set_kit :513-514) |
| world/dig_spot.gd:111 | yes | &"dig" | a gun found and kept (T-522) |
| world/jakub_companion.gd:853 | yes (no-op refill) | &"jakub" | T-522; the hand-over itself is give_instance at :851 |
| world/map_companion.gd:131 | no | - | the companion's own gun |
| world/mystery_crate.gd:718 | yes | &"crate" | bought in the match |
| world/wall_buy.gd:163 | yes | &"wall" | bought in the match |
| world/weapon_parcel.gd:106 | yes | &"parcel" | a wall gun a bot bought for you, or relief loot |
| world/workbench.gd:119 | no | - | buildables are wonder weapons (attachments.json:2922-2923) |

Where a kit shows:

| View | Hook | Shows |
|---|---|---|
| First person | weapon_holder.gd:2084-2086 | fitted kit + own wear |
| Third person | remote_body.gd:755-760 | the owner's kit from the mirror; wear from their identity |
| Wall buy | wall_buy.gd:261-271 | the viewer's whole saved build (local only); plain under Classic |
| Menus | menu_model_view.gd:149-175 | the full saved build + wear (Gunsmith, Muster, Customize) |
| Bench close-up | armorers_bench_ui.gd:222 | fitted kit + the previewed part |

ServiceRules ids p5 adds (each asks `ServiceRules.bonuses_on()`):

| Id | Asked at |
|---|---|
| a2_free_parts | give_weapon and give_instance apply step; `_apply_profile_kit`; wall_buy `_gun_model` |
| a2_bench_fit | `ArmorersBench.buy_build_for` (host) and the bench button |
| a2_new_parts | `WeaponKit.check` via armorers_bench.gd:188, :237 (new and experimental rows); `apply_net` filter |

Ledger keys (p1's StatLedger) and announce kinds (p6's Announcer):

| Key or kind | Fed by |
|---|---|
| weapon_level_ups | the `_commit_weapons` list at match end, on the player's own machine (`note_own`, R23) |
| parts_bought | ArmorersBench.buy ok |
| builds_fitted | buy_build_for ok |
| experimental_kills | kill branch with an experimental part fitted |
| bayonet_kills | melee kill with weapon id "bayonet" |
| boss_weapon_xp | XP paid from boss shares, on the player's own machine (`note_own`, R23) |
| weapon_level (B) | provisional level up mid-match, id `<weapon>:<level>` (for example `kar98k:25`): "Kar98k level 25. Opens next match: Tuning-Fork Muzzle." |
| attachment_unlocked (C) | one per part a committed level opened |
| camo_unlocked (C) | one per camo a counter opened (`camo_unlocked_on`) |
| wear_unlocked (C) | one per wear row a challenge counter opened |
| build_fitted (A) | fit-my-build press: parts and Scrip |

Each key above goes into `stat_limits.json` `keys` with its per-match cap in A2's data step (R23). Pages match a level kind's NEW mark by the id's prefix (`kar98k:`).

Weapon XP: kills as today. +40 to every gun in your slots at a round's end if you are standing and made at least one kill that round. A boss pays each gun `cap x (damage with it / boss max health)`, read from the player's final host row `bt`. The cap is 300 per boss id per match, all your guns together. A share under 0.05 pays nothing; shield_cell pays 0; practice maps pay 0. Classic Rules records it all. A 30-round match lands about 3,000 XP on a main gun, so level 30 takes about 25 matches.

##### Net

- `give_weapon` args `[weapon_id, tier, source]` travel by the existing forward. The owner fits; the host's mirror gets the kit through `to_net` and `apply_net`. No new op.
- `buy_build_for(pid, weapon_id, parts)`: client to host, at most 6 short strings. Registered like `buy_for`.
- Identity weapons entry: `lvl` (int) and `wear` (id). A level-only entry is about 20 bytes. Trimming by `fit_weapons` only ever locks experimental rows for that peer.
- A level reached mid-match is not sent. The bench uses the committed level, so its parts open next match.
- On Loan (lead's A8) is safe on this hook. A lent build is a free-parts list sent once in the lobby and read by `Builds.free_parts` in place of the borrower's own. It goes through `decode` and the fit rule. Experimental parts never ride a loan.

##### UI

- Gunsmith page `MenuGunsmith extends MenuPlace` (p6 places it).
  - Header: class tabs and a gun strip; each gun shows "L12" and an XP bar to the next level with "Next: L13 Drum Magazine".
  - Content: the shared KitPanel. Slots Mag, Barrel, Sights, Grip, Lug, Ammo, then a Wear row. Option rows read name (30 characters at most; test), then FREE, BENCH 1250, a lock chip "L24" (dimmed like needs_power, armorers_bench_ui.gd:338-346) or EXPERIMENTAL with "Abt. II bench piece".
  - Preview: the six bars as now and then (`WeaponKit.stats`, weapon_kit.gd:531-563), the description and a cost line.
  - Side: the MenuModelView stage with the saved build. Footer: Clear slot, Sight view, Gun history (opens the lead's Ammer's Card with `open_over`).
  - Empty state for a level-1 gun: "Level 2 opens the first part. Kills, rounds and boss damage with it all count." Picks write the block; one save when the page closes (the Customize pattern, profile_save.gd:948-950).
- Stage:
  - Mouse: drag x turns, drag y pitches, the wheel zooms.
  - Pad: left stick or D-pad up and down move through rows, A picks, X clears the slot, Y switches the sight view, LB and RB change the class tab, left and right on the D-pad move the gun strip, LT and RT zoom, the right stick turns, B goes back.
  - Reduced motion turns off the auto-spin. The sight view is a second Camera3D in the same SubViewport, at SightPoint looking through FrontSight. Its FOV is 80 x the part's ads_zoom, and a part with the "scope" meta shows the scope picture.
  - On Compatibility MSAA is off and the stage is capped at 960x600. A rebuild waits 80 ms after the last move. The stage refreshes on `MapPacks.pack_ready` (map_packs.gd:14).
  - It keeps at most `ui.json` `stage.preview_keep` (24) preview keys (LRU) and calls `WeaponModels.forget` on them when the page closes.
- Bench UI: uses KitPanel; experimental rows show the lock chip. A "FIT MY BUILD  2,350" button shows when the saved build has missing parts; it is hidden under Classic.
- The Muster and Settings pick rows (menu_muster.gd:216, :349, :429; menu_settings.gd:252-253) become a "Gunsmith" link (p6).

##### Sound and look

- Level-up banner sting: the existing vise sound (attachments.json `sounds.vise`). The fit-my-build press plays the first part's slot sound to all (the `buy` pattern, armorers_bench.gd:206-213). No new audio files.
- Experimental looks reuse what exists:
  - Pit-Lamp: flare fire, with the censer flash (attachments.json:2928).
  - Tuning-Fork: the stagger animation.
  - Glassed Bead: `SlenderEncounter.OverwatchOutline.overlay()` (gravelight/enemies/homage/slender_encounter.gd:422-428). Strength 0.25 under reduce_screen_effects (:435). It skips HomageBoss (:440) and never replaces another overlay.
- Wear: four rows feed the shader's wear, grime and scratches (weapon.gdshader:36-39; weapon_shader.gd:139-141; the material cache keys on the fit JSON, :106-107). Wear draws on GLB guns only (`WeaponGLB.wants`, weapon_glb.gd:97); the Gunsmith hides the Wear row on the others.
- Generator `tools_src/blender/attachments/attachments.py` on wonder_lib, run as type100.py is (`blender -b --factory-startup -P ... -- --out assets/ours/weapons/attachments`).
  - One node per model key in a local mount frame, with one shared 2K atlas. The existing fit code places each node on the gun's markers, and the primitive builder stays as the fallback. No image-to-3D.
  - Budgets: 1,200 triangles a part, 3,800 for the parts of one build, 25,000 for a fully fitted viewmodel (the tightest room is the Type 100's 3,856).
- The 18 blank rows: 15 get a part:
  - pistol: checkered → grip_panels.
  - aperture → peep_insert; stripper → stripper_pouch.
  - launcher: ready_rack → rocket_rack; range_sight → range_leaf; quick_sling → sling; shoulder_pad → shoulder_pad.
  - special: extra_tank → fuel_tank; quick_sling → sling; harness → harness; napalm → band amber.
  - webley speedloader → speedloader; ppsh41 and bellwether box → box_mag with hide_mag; springfield high_power → scope_bell; m1919 heavy barrel → spare_barrel.
  - Three stay blank on purpose: the Thompson's foregrip and compensator are on its own model, and the Springfield's radium reticle sits inside its own scope.
- New keys:
  - Bayonets: knife_bayonet, spike_bayonet.
  - Grips: lanyard, board_stock.
  - Experimental: echo_spring, tuning_fork, buffer_stock, pit_lamp, infirmary_sling, glass_bead.
- Gallery `gallery_u40_attachments` on the UPDATE 39 pattern: a rendered turntable per part on four hosts (pistol, smg, rifle, lmg), and a headless census branch that prints triangles and bounds per build.

#### Numbers

The rows are in section 4. Notes:

In `.smoke_logs/u40/plan_parts/p5_weapons_table.md` (240 rows): every class row, M1911 row and override with slot, option, unlock level, fit, Scrip, gives, costs, model key and Classic. Also the bayonet, grip and experimental rows, the ladder, the 0.8 keep, the curve, the four XP sources, the caps, the camos, the M1911 finishes, the folded pick and the four wear rows.

#### Tests and smokes

| Test | Asserts |
|---|---|
| test_u40_attachment_rows | every row has fit, a level (ladder or own) and a real cost; fit agrees with the numbers; experimental rows are L24+, bench and in companion_refuses; names at most 30 characters; no "EXPERIMENTAL." desc left; no maker or brand word |
| test_u40_builds | shaper drops bad guns and parts, one per slot, caps; pick migration (checkered free, extended bench); the maximum builds block stays under 4 KB |
| test_u40_build_apply | the site table: wall, crate, parcel, dig apply; Jakub fills empty slots only; crucible, bots, console, practice, companions plain; mirror never applies; Classic plain; start weapon, sidearm or long gun |
| test_u40_bench_locks | level 0 sees locked_level; the level opens it; Classic gives classic_closed on every new row and leaves existing rows as they are; buy_build_for atomic and summed; apply_net drops above lvl; bots pick no locked row |
| test_u40_weapon_xp | round XP needs standing and a kill; boss share from the host row `bt`, cap per boss id per match, min share, shield_cell 0; practice 0; provisional level sends B with id `<weapon>:<level>`; commit sends C |
| test_u40_experimental | each of the six through its hook; no boss staggered or marked; Jakub refuses all six |
| test_u40_bayonet | lug slot only on the nine guns; bayonet beats only the trench knife; gun_bayonet takedown needs the part |
| test_u40_model_budgets | per part, per build, per viewmodel triangle caps; every model key builds; the 15 former blanks draw |
| test_u40_kit_clipping | parts stay off the bore and the sight line (polish audit 5.2) |
| test_u40_gunsmith_stage | MSAA off on Compatibility, 960x600 cap, 80 ms debounce, pack_ready refresh, keys forgotten on close |
| test_u40_wear_camo | each wear row opens at its challenge counter's target on that gun, not by level; set_weapon_cosmetic "wear", distinct materials; the two camos by counter |
| test_u40_kit_tier_effects | a gun with a full build and each experimental part still rolls `CrucibleEffects.hit` at Crucible tiers 1 to 3; kit_flare or kit_ignite on a burning zombie refreshes the one burn instead of adding a second |
| test_import_presets_hold | the attachments folder keeps preset "weapon" |

Smokes (one RESULT line each, own user folder, in tools/u40_smokes.py):

- `smoke_u40_weapon_level`: a headless match with kills, rounds and a staged boss tally; checks the four XP sources, the cap, the B note, the commit list and the C notes.
- `smoke_u40_attach_seen`: a saved build, then a wall buy and a crate result. The first-person model and the mirror's third-person look carry the free parts, and the local wall display shows the whole build, a bench part included; fit-my-build fits the rest; under Classic none of it happens.
- `smoke_u40_gunsmith`: opens the page headless and walks every gun with the pad map. A locked pick is refused with its chip, a legal pick is saved, the sight view toggles, at most 24 keys are kept and all are forgotten on close.

ads_check walks every build string (gravelight/tools_src/ads_check.gd:13-16, :174-177):

- During work: `tools/ads_check.sh --headless --kits-only --fovs=65,80,110 --only=<changed builds>`.
- Once before the merge: `tools/ads_check.sh --headless --u25` (every weapon, every sight and lug build, FOV 65/80/110, Classic and Heavy).
- Tube axis: SightPicture skips scoped builds (sight_picture.gd:291-294), so `test_scopes_keep_the_sight_line` becomes data-driven over every option whose model is "scope", base and upgraded (test_weapon_kit.gd:349-376).
- Shots and the menu draw-call gate (G5) are rendered, approved by order :12: run under WSL Xvfb, one render at a time, after checking free memory. They are required; nothing headless stands in for them.

#### Pinned tests and fixtures that change on purpose

- `gravelight/tests/fixtures/m1911_attachments_t068.json` is re-frozen; `test_weapon_kit.gd:46-66` drops "loadout_pick" from its key list (:51).
- `test_m1911_kit.gd:46-55`: 17 options, not 11. `test_m1911_kit.gd:277-290`: the Loadout Pick test becomes the builds.m1911 migration test.
- `test_u25_melee.gd:140-142`: the bayonet is on and beats the trench knife. `test_u27_takedown_moves.gd:30-50`: it fits a lug part instead of setting `bayonet_lug`.
- `docs/u25/baseline/ads_check.txt` is rewritten by the merge-time walk (new builds).
- These stay green and are checked: `test_weapon_kit.gd:211-212` (0.976 > 0.97 with keep 0.8), `test_weapon_kit.gd:258-265` (no source, plain gun) and `test_weapon_kit.gd:107-129` (prices and names untouched).

#### Calls made here (logged as T-536)

- Fit is one rule: any gain in damage, rate of fire, limb, capacity or an effect prop is bench, all else is free. A test can hold it, and it is the frame's sidegrade line.
- Existing rows unlock by the price ladder in data; new rows carry `level`. Bench and builds keep one table, and the 93 existing rows need no level key.
- Rows added by UPDATE 40 carry `classic: false`. Under Classic the bench does not sell them and no build fits them, so a Classic match offers no part that did not exist before.
- Six experimental rows, all on existing hooks (stagger, refund, outline, flare, recoil pattern, heal). There is no new zombie primitive and nothing new on the wire.
- The bench uses the committed level. The host can only read the identity integer, and a mid-match level would differ between peers.
- The bayonet ranks just above the trench knife: a free part must not beat a bought Bowie or E-Tool.
- The M1911 pick folds into `builds.m1911`. Checkered arrives free; Extended Mag is now bench-fitted, because capacity is power.
- Jakub's hand-over fills empty slots only. That is T-522, and a gun handed back keeps its own parts.
- Wear is a fourth weapon cosmetic slot on uniforms the shader already has. There are two new counters with one camo each; the camo code needs no change.
- Six rows lose maker or brand names. It is the owner's rule, and it was found while listing every row.
- One GLB with a node per part, loaded by path, with primitives as the fallback. The menu closure stays out of the main web pack.
- The Gunsmith uses one SubViewport and swaps cameras for the sight view, which is Compatibility-safe. `forget()` caps the never-evicting template cache.
- `buy_build_for` is atomic and decided by the host. There are no half-fitted guns, and the client never prices its own build.

#### Build order inside the section

1. Data pass: costs, fit, ladder, 0.8 keep, oddities, renames, desc rewording, lug slot and new rows; re-freeze the fixture; test_u40_attachment_rows.
2. WeaponKit locks and helpers; bench level and Classic checks; test_u40_bench_locks.
3. Builds, the profile block (in p1's v7 chain), the pick migration and identity `lvl`/`wear`; test_u40_builds.
4. The give_weapon source at the five sites, give_instance, the start weapon (`Muster.start_weapon`), the apply_net filter and buy_build_for; test_u40_build_apply.
5. XP sources and the level-up moment, against stubs until p1's BossRoster and p6's Announcer land; test_u40_weapon_xp, smoke_u40_weapon_level.
6. Experimental effects and the bayonet melee; test_u40_experimental, test_u40_kit_tier_effects, test_u40_bayonet.
7. Generator, GLB, model wiring, budgets, clipping, GAME_DIRS; smoke_u40_attach_seen.
8. KitPanel lift, the bench button, MenuModelView changes and the Gunsmith page; test_u40_gunsmith_stage, smoke_u40_gunsmith.
9. Wear and camos; test_u40_wear_camo.
10. The full ads_check walk, then the gallery capture, approved by order :12: run under WSL Xvfb, one render at a time, after checking free memory.

#### Not built in this order, and why

- Image-to-3D models: on the owner's list.
- On Loan and the Gun History panel are the lead's A8. p5 gives the lent-parts hook, `add_weapon_xp` and the Gunsmith's History button.
- The three blank rows above stay blank by design.

#### Disagreements with the frame

- Round XP needs one kill in that round (`xp_round_min_kills` 1). Round XP is booked on each player's own machine, and rounds pass for everyone, so a player standing still in co-op would level every gun they hold. Set the key to 0 to match the frame word for word.

### 2.4 A3 Perk upgrades: Maker's Notes
#### What exists
- Fifteen tonics with tiers II to IV bought in the match. The frozen numbers sit in `upgrades`: max_tier 4, min_round 8 / 15 / 15, mastery 1 a kill and 20 a round end, tier unlocks 250 / 1,200 / 1,200 (data/gravelight/perks.json:764-790).
- Mastery is kept per profile and per tonic: `mastery`, `add_mastery`, `tier_unlocked`, `unlocked_tiers` (gravelight/autoload/perk_manager.gd:689-736). Kills and round ends add it (:755-769). A client sends its unlocks to the host with `net_by_unlocks` (gravelight/world/perk_machine.gd:120-130).
- One read point for perk numbers, `stat(player, key, default)` (perk_manager.gd:190), beside `owned(player)` (:156) and `tier_of` (:603).
- One proc funnel: `_proc` emits `perk_proc` (perk_manager.gd:51, :996-998). Other files call `note_proc` (:1003-1004): the Skyhook hop (gravelight/player/player.gd:993), the rocket jump (player.gd:3895).
- `_open_window` replaces a window's end time (perk_manager.gd:992-993) and `_boost` replaces the speed multiplier (:1196-1200). A second writer would cut a tier effect short.
- The moments are already in hand at `filter_hit` (:1161-1193; the owner's machine, bots on the host, doc :1158), `shot_mult` (:1210-1231), `on_bullet_kill` (:1254-1263), `reload_finished` (:1290-1297), `blast_heal` (:1311-1316; tier I returns at :1312-1314), `blast_jump` (:1351-1364), `_overclock_burst` (:520-558) and the Magpie drop and pick on the host (:1086-1139).
- Named speed multipliers: `Player.set_move_mult(key, k)` and their product (player.gd:538-549). `status_move_mult` takes the minimum, so a status can never speed anyone (:2677-2683).
- The HUD draws each held tonic as a cap with its tier mark: gravelight/ui/perk_hud.gd:31-32 (signals), :105 (`PerkCap.draw_cap`), gravelight/ui/perk_cap.gd:112.
- Each tonic has a maker and a colour: perk_lore.json (for example :8 Otto Kessler, :160 Fw. Gustl Ammer) and perks.json `neon` (for example :722-723).
- Perk sounds are made in code: gravelight/tools_src/gen_audio.py `emit` (:578-595) and `gen_map4_perks` (:2824-2850). The files sit in gravelight/audio/sfx/world/perks/, which has no SOURCE.txt today.
- Pooled, code-made particles exist: `Effects.shatter` (gravelight/autoload/effects.gd:1127) builds CPUParticles3D (:1076).
- Mole Rat's "below ground" is the Deep's own test, `y < deep_ground.crawl_below_y` (gravelight/world/inn_deep.gd:596; data/gravelight/map00.json:10, -2.0).
#### What is added
##### Data
`data/gravelight/perk_notes.json` (new):
- `_doc`, `v` 1.
- `gates` `{"1": 100, "2": 600, "3": 2000}`: tonic mastery, checked and never spent. Gate 3 sits past tier IV's 1,200.
- `prices` `{"1": 60, "2": 120, "3": 180}` Coupons: 360 a tonic, 5,400 for all 45.
- `caps` `{"mend_fire": 15, "mend_round": 25, "stride_mult": 1.10, "stride_s": 3.0, "ward_s": 0.3, "refund_mag": 2, "refund_reserve_frac": 0.25, "scrip_fire": 25}`.
- `relay_per_s` 2, `mask_per_s` 1, `others_db` -6.
- `tonics`: 15 rows `{look, sound}`. `looks`: CPUParticles3D presets `{shape, amount, life, size, speed, at}`; the colour is the tonic's perks.json `neon`.
- `order`: the 45 ids, append-only. A note's index is its bit in the mask.
- `notes`: 45 rows keyed `<perk_id>_n1` to `_n3`: `tonic`, `n`, `name`, `line` (one sentence in the maker's voice, at most 90 characters, written from perk_lore.json), `does` (one plain line for the menu), `moment`, `side` (owner or host), `verb`, `args`, `per_round`, `per_match`, `cooldown_s`.
- Verbs: `tell` (look and sound only), `mark` (a HUD marker or ring), `mend`, `refund`, `stride`, `ward`, `grenade`, `scrip` (host only). No verb hurts, staggers or moves the dead, and none only makes a number bigger (order :79).
- Moments: low_hit, sprint_hit, kill_low, kill_knife, kill_below, kill_air, kill_far, head_kill_nth, nth_kill, kills_burst, last_round_kill, empty_reserve_kill, reload_done, reload_kill, aimed_gap, revive_given, squad_down, round_start, round_start_below, round_end, blast_reach, blast_jump, blast_jump_first, burst, burst_big, rocket_jump, hop, magpie_drop, magpie_pick.

```json
"ironhide_stout_n2": {"tonic": "ironhide_stout", "n": 2, "name": "Pioneers' Soup", "line": "...", "does": "A hit that leaves you under 30% gives back 15 health, once a round.", "moment": "low_hit", "side": "owner", "verb": "mend", "args": {"hp": 15, "under": 0.3}, "per_round": 1, "cooldown_s": 0},
"magpie_mead_n3": {"tonic": "magpie_mead", "n": 3, "name": "Until I Say It Is", "line": "...", "does": "Your Magpie's drops pulse and ping their place to the squad for 5 s.", "moment": "magpie_drop", "side": "host", "verb": "mark", "args": {"s": 5.0, "squad": true}}, "looks": {"rust_hoops": {"shape": "ring", "amount": 16, "life": 0.6, "size": 0.05, "speed": 1.2, "at": "waist"}}
```

Profile block `perk_notes` (a row in p1's ProfileBlocks): `{"v": 1, "owned": [ids], "off": [ids]}`. Shaper `PerkNotes.shape`: drops unknown ids and repeats, keeps `off` inside `owned`, never drops a known owned id. Cloud merge `PerkNotes.merge_block(a, b)` (R22): the union of `owned`, and `off` from the newer side. Full: about 2.8 KB indented, 2.5 KB compact. Maximum for p1's generator: all 45 owned and all 45 off (the largest bytes); the soak turns them on with the switch.
##### Code
New:
- `gravelight/progression/perk_notes.gd`, `PerkNotes` (pure statics): `rows()`, `row(id)`, `idx_of(id)`, `id_at(i)`, `for_tonic(perk_id)`, `gate(n)`, `price(n)`, `owned(prof, id)` (the block, or a token through `Muster.token_unlocked`, gravelight/player/muster.gd:149-154), `is_on(prof, id)`, `can_open(prof, id, mastery, coupons) -> String` (ok, owned, mastery, funds, unknown), `open(prof, id)`, `set_on(prof, id, on)`, `mask_of(prof) -> int`, `clean_mask(m) -> int` (45 bits), `token_ok(id, prof)` (p3's `tokens.kinds`), `gates_crossed(before, after) -> Array`, `shape(prof)`, `merge_block(a, b)`.
- `gravelight/progression/note_desk.gd`, `NoteDesk`, one per match (`attach` and `of` as gravelight/net/squad_social.gd:54-64):
  - `moment(pid, moment, ctx)` evaluates the on notes of that tonic with per-round and per-match counters and cooldowns; owner notes run only for a local pid, host notes only on the host; one look and sound per tonic per moment. `_apply(pid, note, ctx)` runs the verb under `caps`; speed notes share the key `perk_note` and keep the larger multiplier and the later end, so they never pass x1.10.
  - Listens to GLBus `round_started`, `round_ended`, `enemy_killed`, `enemy_killed_at`, `player_downed`, `player_revived`, `scrip_changed` (gravelight/autoload/event_bus.gd:7-8, :15-16, :31-32, :38). `net_callable()`, `net_by_notes`, `net_by_note_fx`, `_net_note`; an `events` log as squad_social.gd:497-500.
- `gravelight/ui/note_presenter.gd`, `NotePresenter`: `of(tree)`, `show(look, colour, body_or_pos, sound, own)`; a pool of 8 CPUParticles3D and no lights; `AudioDirector.play_2d` for the owner and `play_3d` at -6 dB for the others (gravelight/autoload/audio_director.gd:489, :342); an `events` log `{look, sound, pid}`. Sundries use it too.
- `gravelight/ui/menu_perks.gd`: the Perks page.

Changed, `perk_manager.gd`:
- `signal note_fired(player, perk_id, note_id)` after :51.
- `var notes_override := -1` (-1 the profile, 1 every note for every player and bot). Set by `--u40-notes=all` or the console command `notes all`; honoured only headless or in a Cheats lobby.
- `note_on(pid, note_id) -> bool` beside `stat` (:190): `ServiceRules.bonuses_on()` (bonus id `makers_notes`), the tonic in `owned(pid)` (:156), then the mask (own profile, or the desk's copy on the host) or the override.
- `_note_moment(pid, moment, ctx := {})`: hands off to `NoteDesk.of(tree)` when one exists.
- `filter_hit`: at :1165 `sprint_hit` when `p.sprinting`, and the `note_ward` window joins the `invuln` check; before :1193 `low_hit` when the hit leaves 0 < hp < 30%.
- `shot_mult` :1216 `aimed_gap`. `on_bullet_kill` at :1255, before its non-head return: head, last round, empty reserve, airborne, within 1 s of a reload. `reload_finished` :1290 `reload_done`.
- `blast_heal` :1312, before the tier-I return, `blast_reach`. `blast_jump` :1363. `_overclock_burst` :537 `burst` with the count in range.
- `spawn_magpie_drop` :1133 `magpie_drop`; `magpie_taken` :1138 `magpie_pick`; `_proc` :996 `proc:hop` and `proc:rocket_jump`.
- `add_mastery` (:693-698): `PerkNotes.gates_crossed`, then `Announcer.note(&"note_openable", note_id)` for the local profile.

Changed elsewhere:
- `perk_hud.gd`: connect `note_fired` beside :32 to swing the cap's paper tag; pass the count of on notes at :105.
- `perk_cap.gd`: `draw_cap` (:112) gains a trailing `notes := 0`, drawn as one to three small paper tags on the rim's upper left. Tier marks stay where they are.
- `gravelight/maps/map_root.gd`: `NoteDesk.attach(self)` after `SquadSocial.attach` (:221).
- Read where they live: knife kills by `Cutthroat.is_melee(weapon_id)` (gravelight/player/cutthroat.gd:71) on `enemy_killed`; below ground as inn_deep.gd:596 (maps without `deep_ground` never fire the Mole Rat notes); Ledger Scrip through `Economy.grant_raw` (gravelight/autoload/economy.gd:83-87, host only).
##### Net
- `net_by_notes(mask)`, client to host, when the desk is ready, so again after a rejoin. Copied from `net_by_unlocks` (perk_machine.gd:120-130). The host keeps `PerkNotes.clean_mask(mask)`, at most 1 a second.
- `net_by_note_fx(idx, pos)`, client to host, after an owner note fired; the owner has already applied and shown it. The host checks the bit, the tonic in `owned(pid)`, `bonuses_on()` and 2 a second, then relays `_net_note(pid, idx, pos)` to the others with `world_call` (as `_relay`, squad_social.gd:489-492).
- Host notes (Magpie, Ledger Scrip): the host decides from its copy of the mask, applies its part (Scrip) and relays `_net_note` to everyone. The owner applies its part (mend, mark) when `pid` is local; a squad mark (Magpie Mead n3) draws on every machine.
- Everyone sees the look on the owner's body and hears the sound placed there at -6 dB. The owner hears it full, in 2D.
- No snapshot key: a note keeps no state past a few seconds. About 24 bytes a relay, at most 8 a second for four players.
- Bots get no notes. The override gives every player and bot all 45, so a soak drives the host paths.
- Announce kind: `note_openable` (B, page Perks). No ledger key.
##### UI
- Perks page (`menu_perks.gd`, in p6's MenuPlace):
  - Left: 15 rows. The cap with its paper tags, the tonic, the maker (perk_lore.json), a mastery bar to the next gate ("410 / 600") and "Notes 1 of 3". A tonic never drunk shows "Not tasted yet".
  - Right: "In the match" (the base line and tiers II to IV, read-only, in Roman numerals). Below it "Maker's Notes": three cards with the name, the maker's line, what it does and its state: "Needs 600 mastery (you have 410)", "Open for 120 Coupons", or Owned with On and Off.
  - Buttons: Open (a confirm with the price and the balance), On/Off, Hear it (the sound, and the look on the cap preview), Use a Requisition Token (shown when the player holds one and the note is locked).
  - Classic line at the top: "Classic Rules is on. Maker's Notes stay off in matches." Empty state: "Drink a tonic in a match to start its Maker's Notes."
  - Controller: stick or D-pad moves, A opens or toggles, X uses a token, Y hears it, B goes back. Mouse: the same buttons; hover shows the card.
- In a match: the cap carries one paper tag per on note, and the tag swings when its note fires. Tier marks are unchanged, so the two systems read apart. No new text on screen.
##### Sound and look
| Tonic | Look | What it looks like | Sound | Made from gen_audio.py helpers |
|---|---|---|---|---|
| ironhide_stout | rust_hoops | two rust rings rise from the waist | perk_note_ironhide_stout | `kick` and a short `bell`: a mallet on a hoop |
| second_wind | breath_plume | a pale breath at the mouth | perk_note_second_wind | three soft band-passed breaths |
| trigger_tonic | brass_flick | brass flecks at the hands | perk_note_trigger_tonic | a short rising `hz` whistle |
| twin_barrel | two_curls | two thin smoke curls | perk_note_twin_barrel | two short heel clicks (`kick`) |
| marathon_malt | heel_dust | dust from the heels | perk_note_marathon_malt | a door creak (noise sweep) and a latch click |
| hawkeye_brandy | feather_glint | one glint at the eye | perk_note_hawkeye_brandy | two falling sine glides: one owl call |
| packmule_porter | chalk_strokes | chalk tally strokes float up | perk_note_packmule_porter | a stamp thud and a paper flick |
| blastproof_bock | blast_cloth | grey cloth fibres puff out | perk_note_blastproof_bock | a far thump: low `kick`, long low-pass tail |
| overclock_cordial | tape_sparks | sparks in a ring of punched tape | perk_note_overclock_cordial | two high-passed relay clicks |
| skyhook_sekt | wing_streaks | two streaks off the shoulders | perk_note_skyhook_sekt | wind over a wing: a band-passed swell |
| magpie_mead | coin_glint | coin glints | perk_note_magpie_mead | a low hum with a `music_box` clink |
| ledger_lager | penny_stack | copper flecks stack upward | perk_note_ledger_lager | ratchet clicks and a small `bell` |
| rocket_man | exhaust_ring | an exhaust ring at the feet | perk_note_rocket_man | a hiss and a hose-coupling clunk |
| cutthroat_kirsch | cherry_arc | a cherry arc along the blade, never blood red | perk_note_cutthroat_kirsch | steel on a whetstone: a short scrape |
| mole_rat_rum | falling_grit | grit falls from above | perk_note_mole_rat_rum | a pebble click, then a far plop through `reverb` |

- A new `gen_perk_notes()` beside `gen_map4_perks` (:2824), called from `main` (:2864-2877), writes `gravelight/audio/sfx/world/perks/notes/<perk_id>_01.wav` with a fixed `rng_for` seed each. Helpers: `hz` :367, `bell` :403, `music_box` :427, `kick` :482. Rerun with `ONLY` (:47) set to `perk_note_`.
- `emit` writes audio.json rows in the shape of `perk_magpie_drop` (data/gravelight/audio.json:2916; `files`, bus SFX, volume_db -6, max_voices 2, pitch [0.97, 1.03], attenuation "quiet"). `SOURCE.txt` and `LICENSE.txt` in the new folder say "Ours (original work, in-house)" and name the generator only. Looks are code and data: no image, mesh or bought file.
#### Numbers

The rows are in section 4.

#### Tests and smokes
- `test_u40_perk_notes_data.gd`: 45 rows, three for each perks.json tonic, ids `<perk_id>_n1` to `_n3`; `order` holds all 45 once and starts with the pinned list (append-only); every verb and moment is known; every number is under `caps`; gates rise and gate 3 is above 1,200; prices are positive whole numbers; every tonic has a look in `looks` and a sound with an audio.json row and a WAV; perks.json holds no `note_` key; `line` and `does` are at most 90 characters and name no real brand and no Jakub.
- `test_u40_perk_notes_buy.gd`: `can_open` gives unknown, owned, mastery, funds and ok; opening twice is one open; a token opens a locked note with no gate and no price; the shaper repairs and never drops a known owned id; `mask_of` and `clean_mask` round trip and clamp to 45 bits; `gates_crossed(90, 610)` is [1, 2].
- `test_u40_note_hooks.gd`: with a tier-I tonic and its notes owned, each hook site raises its moment; `note_ward` leaves Second Wind's `invuln` end time alone; speed notes write `set_move_mult(&"perk_note")` and never `_boost`; `refund` never fills a wonder weapon; per-round caps hold over a scripted round; Classic, a tonic not held, or a note set off fires nothing.
- `test_u40_note_net.gd`: `net_callable` is exactly the three methods; `net_by_note_fx` is refused for a bit not in the mask, a tonic not held, Classic, and a third call in one second; an accepted one relays `_net_note` once; a host note reaches everyone and only the owner mends.
- `smoke_u40_perk_note.gd` (headless, Map 0, a p1 test profile owning `ironhide_stout_n2`): Ironhide Stout at tier I; a hit that leaves 25% gives back 15 health; `note_fired` is emitted; the presenter log holds look `rust_hoops` and sound `perk_note_ironhide_stout`, and that key is in audio.json; a second such hit in the round gives nothing; after the next `round_started` it gives 15 again; with the Classic latch it gives nothing. One RESULT line.
- The soak row (lead_proof.md:47) runs the maximum profile with `--u40-notes=all`.
#### Pinned tests and fixtures that change on purpose
None. Checked and unchanged:
- test_u25_perk_hooks.gd:9-55 and :106-142 read perks.json only; notes live in their own file.
- test_t320_flame_coop.gd:163-170 pins PerkMachine's `net_callable`; the desk has its own list.
- `draw_cap` keeps its arguments; `notes` is a trailing default.
#### Calls made here (logged as T-537)
1. Notes live in perk_notes.json and are read through `note_on` beside `stat()`: perks.json and its frozen tests stay as they are.
2. Note 1 is a tell (the tonic's own look and sound at a moment); notes 2 and 3 are small behaviours under data caps: the order asks for a behaviour or a visible effect, not a bigger number.
3. Gates 100 / 600 / 2,000 mastery, never spent, then 60 / 120 / 180 Coupons: knowing the tonic opens a note and the menu currency pays for it; 2,000 is past tier IV's 1,200, so the last note is a long goal.
4. A Requisition Token opens one note with no gate and no price, through p3's `tokens.kinds`: the lead's answer for prestige (lead_decide.md:8).
5. Notes keep their own window (`note_ward`) and speed key (`perk_note`): `_open_window` and `_boost` overwrite, so sharing would cut tier effects short.
6. A note runs where its moment already lives: the owner for hits, shots, reloads, blasts, hops and relayed kills; the host for Magpie and Ledger Scrip. No new authority.
7. No snapshot key; a rejoining client sends its mask again: notes hold no lasting state.
8. Bots get no notes; `--u40-notes=all` turns all 45 on for everyone, bots included, only headless or in a Cheats lobby: the soak needs every path and real matches stay as they are.
9. One look and one sound per tonic, shared by its three notes; looks are CPUParticles3D presets in data and sounds come from gen_audio.py: no art files and no licence risk.
10. Under Classic Rules notes are off; mastery still grows and notes can still be opened: Classic turns off bonuses, not progress.
11. A Starting Tonic (p3, tier I) carries its notes like a bought one: notes apply from tier I.
12. Mole Rat's "below ground" is the Deep's own test (inn_deep.gd:596): no second number to drift.
#### Build order inside the section
1. perk_notes.json, perk_notes.gd, test_u40_perk_notes_data.gd, test_u40_perk_notes_buy.gd; then the `perk_notes` row in p1's ProfileBlocks and the path in p3's `tokens.kinds`.
2. perk_manager.gd (signal, `note_on`, `_note_moment`, the hook calls, `note_ward`, the override), note_desk.gd (owner side), map_root.gd (:221), test_u40_note_hooks.gd.
3. note_desk.gd net and host notes, test_u40_note_net.gd.
4. note_presenter.gd and the `looks` presets.
5. gen_audio.py `gen_perk_notes`, audio.json rows, the 15 WAVs, SOURCE.txt and LICENSE.txt.
6. perk_hud.gd and perk_cap.gd paper tags.
7. menu_perks.gd, after p6's MenuPlace; Open needs p3's `purchase_unlock`.
8. The console `notes` command and smoke_u40_perk_note.gd.
#### Not built in this order, and why
- Notes for bots: bots keep no profile; the soak switch covers their code paths.
- A sound for each of the 45 notes: one per tonic is what the order asks, and 45 would crowd the mix.
- Notes that hurt, stagger or push the dead: that power belongs to the in-match tiers.

### 2.5 A4 Consumables: Sundries
#### What exists
- No consumables yet. The nearest thing is the Gramophone tactical (Q or LB, data/gravelight/input_defaults.json:108-111): it lures for 8 s, then explodes (gravelight/weapons/gramophone.gd:78-87), and the dead follow only that class (gravelight/enemies/zombie.gd:3291-3296).
- A board restore that pays nothing: `Barricade.fortify` (gravelight/world/barricade.gd:172-180, mirrored at :174). Scrip and the board challenge move only on a player's repair (`board_repaired`, :141).
- A stun that refuses bosses: `Zombie.stun` (zombie.gd:3388-3396) through `_can_interrupt` (:3382-3385: authority, not a puppet, not `CloseQuarters.is_boss`, gravelight/player/close_quarters.gd:217-218).
- Holder gifts that forward to a remote owner: `gift_grenade` (gravelight/weapons/weapon_holder.gd:502-507), `gift_mag` (:511-517), `refill_weapon` (:564-568), `_forward_op` (:597-602); `grenade_max` (:331); `weapon_class` (weapon_instance.gd:179-180).
- The per-match, host-judged node to copy: SquadSocial `attach` and `of` (squad_social.gd:54-64), `block_reason` and `state_of` (:101-122), `_send` (:391), `net_callable` (:400), `_accepts` (:471), `_relay` (:489-492), `_net_gesture` (:503-510).
- Snapshot and owner ops: `_send_state` (gravelight/net/net_match.gd:1014-1044; `r` :1016-1017, `ss` :1030), `on_state` (:1391; `ss` applied at :1474), `_apply_op` (:1318-1359; `deny` :1339-1341; `takedown` :1357-1358), `notify_player` (:1363-1367).
- A rejoin keeps its player id and is resynced (`resync_peer`, net_match.gd:300-350).
- Campaign carry per player: `serialize_player` (gravelight/world/campaign.gd:197-216), `arrival_companion` (:27-28), `arriving` (:378-379).
- Inputs: keys 7 and 8 are free; every pad button is taken (input_defaults.json:2); View is `ui_scoreboard` (:151-154). A View plus D-pad chord read in code exists (gravelight/ui/extraction_ballot.gd:52-67), and so does a pad chord helper (close_quarters.gd:486-501).
- Actions zeroed while blocked: the body shield (player.gd:636-639) and the last stand (:3619-3621). `_gather_intent` (:655-689) runs before `close_quarters_tick` (:742).
- The weapon bar's model and its tactical cell (gravelight/ui/weapon_bar.gd:96-127, :124-126); a spectator sees the watched teammate's bar (:80-91).
- Earn hooks: once-only challenge rewards (gravelight/progression/challenge_board.gd:337-347; gravelight/autoload/profile_save.gd:1284-1301), `practice` and `cur_match` (profile_save.gd:1497-1510), `finish_match` (:1729; stats :1755-1764), the Store contract (gravelight/progression/store_backend.gd:68-75), quest signals relayed to every peer (event_bus.gd:78-79; net_match.gd:44-53).
#### What is added
##### Data
`data/gravelight/sundries.json` (new):
- `_doc`, `v` 1.
- `families`: `tins` ("Ammer's tins": small tactical helpers), `pipes` ("Glasmacher's pitch pipes and shared kit": squad-wide plays), `preserves` ("Käthe's preserves and parcels": comfort and the silly ones). Each has `name`, `fiction`, `look`, `sound`, `outline`.
- `rarities`: `common` {name "Common", mark "Logged", pips 1, carry 6, value 100, price 100}; `scarce` {"Scarce", "Late entry", 2, 4, 150, 150}; `rare` {"Rare", "Under the counter", 3, 3, 250, 250}; `one_of_a_kind` {"One of a Kind", "Never logged", 4, 1, 300, not sold}. `value` is the Scrip worth p3's kit cap counts.
- `limits`: `shared_cd_s` 20, `use_per_s` 2, `reason_s` 1.5, `reveal_max` 24, `stun_max` 10, `stun_s_max` 2.0, `stride_max` 1.15, `stride_s_max` 15, `fortify_max` 6.
- `ammo_refuse`: ["wonder", "launcher", "special"].
- `order`: the 20 ids, append-only; the snapshot sends indices.
- `items`: 20 rows with `name`, `world`, `family`, `rarity`, `abbr` (two letters for the glyph), `verb`, `args`, `dur_s`, `cd_s`, `sold`, `sound`, `does` (one plain line), `quip` (a feed line, optional).
- `earn`: `milestones` ({id, stat, at, give}, once per profile), `rounds` (round reached in a match, once a match), `bosses` (boss id or group, once a match), `eggs` ({key "quest" or "quest:step", give, once}).

```json
"carters_wedge": {"name": "Window Wedge", "world": "Carter's Wedge", "family": "tins", "rarity": "common", "abbr": "CW", "verb": "fortify", "args": {"windows": 1, "r": 4.0}, "dur_s": 0, "cd_s": 60, "sold": true, "sound": "sundry_tin", "does": "Every board back on the nearest window within 4 m."},
"pierogi": {"name": "Pierogi", "world": "Babcia's Pierogi", "family": "preserves", "rarity": "scarce", "abbr": "PI", "verb": "stun", "args": {"r": 5.0, "s": 2.0, "max": 10}, "dur_s": 2, "cd_s": 90, "sold": true, "sound": "sundry_jar", "does": "The dead within 5 m stop to sniff for 2 s. Not the big ones.", "quip": "Dutch: Babcia's recipe. Do not tell her what I did with it."},
"eggs": [{"key": "map00_radio", "give": {"inns_last_jar": 1}, "once": true}, {"key": "map00_radio:s3_valve", "give": {"carters_wedge": 1}, "once": false}, {"key": "map01_requiem:s6_bells", "give": {"hold_fast": 1}, "once": true}]
```

Other files:
- Profile block `sundries` (a row in p1's ProfileBlocks): `{"v": 1, "earned": {id: n}, "used": {id: n}, "paid": [keys], "seen": [ids]}`; stock is `max(0, earned - used)`. Shaper `Sundries.shape`: whole counters at 0 or more, unknown ids kept, lists deduped. Full: about 3 KB indented, 2.4 KB compact. Maximum for p1's generator: every id earned 9,999,999 and used 9,999,999 less its carry cap, every `paid` key, every id seen. Cloud merge `Sundries.merge_block(a, b)` (R22): per id the larger `earned` and the larger `used` (both only grow), and the union of `paid` and `seen`.
- challenges.json: `"supply": {"id": "carters_wedge", "n": 3}` on 16 career and sealed rows (Numbers). Daily and weekly rows never carry one.
- store.json: 18 rows of p3's `stack` kind (every item but the postcard and the Inn's Last Jar), naming the item in a `sundry` key and leaving `grants` out: `{"id": "store_stack_carters_wedge", "kind": "stack", "name": "Window Wedge", "price": 100, "sundry": "carters_wedge"}`. A row's `name` is the item's plain name; the Store shows its `world` name ("Carter's Wedge") as the subtitle.
- input_defaults.json: `"sundry_use": {"key": "7"}`, `"sundry_next": {"key": "8"}`, no pad key, and a new `_u40_doc` line.
##### Code
New:
- `gravelight/progression/sundries.gd`, `Sundries` (pure statics): `rows()`, `row(id)`, `idx_of(id)`, `id_at(i)`, `stock(prof, id)`, `room(prof, id)`, `credit(prof, id, n) -> int` (what fitted), `debit(prof, id) -> bool`, `usable_pack(prof, pack, slots) -> Array` (for p3's `clean`), `value(id)`, `price(id)`, `pay(prof, key, give, once) -> Dictionary` (idempotent through `paid`), `milestones_due(prof)`, `match_grants(cur_match) -> Array`, `supply_of(row)`, `shape(prof)`, `merge_block(a, b)`.
- `gravelight/progression/sundry_pack.gd`, `SundryPack`, one per match (as SquadSocial):
  - State `_packs[pid] = {s: [ids], u: used bits, cd: shared end, ic: {id: end}}`; `fill(pid, pack)`; `press_local(intent)`; static `chord_held()` and `pad_chord(intent)` (as close_quarters.gd:486-501, View held).
  - Static `judge(st, slot, now) -> String`, `can_apply(row, ctx) -> String`, `pick_targets(row, at, bodies) -> Array` (never a boss).
  - `net_callable()`, `net_by_use(slot)`, `host_use(pid, slot)` (the one entry point; bots can use it later), `_net_used(pid, slot, idx, targets, pos)`; `to_net()` and `apply_net(d)` for `sp`; `carry(pid)` for the campaign; an `events` log.
- `gravelight/ui/sundry_glyph.gd`: `SundryGlyph.draw(ci, rect, id, state)` draws the family outline, two letters and rarity pips; no image files.
- `gravelight/ui/sundry_marks.gd`: reveal markers placed with `Camera3D.unproject_position`, at most 24, built once per use (no per-frame scan).
- `gravelight/ui/menu_sundries.gd`: the Consumables page.

Changed:
- map_root.gd: `SundryPack.attach(self)` after :221.
- net_match.gd: `"sp": pack.to_net()` beside `ss` (:1030), only while a pack exists; `apply_net` beside :1474; a `sundry_no` branch in `_apply_op` beside `deny` (:1339-1341): the deny sound and the reason in the cell.
- player.gd: `sundry_use` and `sundry_next` in `_gather_intent` (:655-689) with `SundryPack.pad_chord(intent)`; `press_local` after `close_quarters_tick` (:742); both in the zero lists (:636-639, :3619-3621); `alt_fire` (:676) and the rocket-jump press (:3847) wait while `SundryPack.chord_held()`.
- ui/map/minimap.gd:232-233: the zoom waits on the chord too, beside `RocketJump.local_armed`.
- weapon_bar.gd: a `sundry` cell after the tactical cell (:124-126), drawn by `SundryGlyph` beside the name fallback (:261-264).
- gravelight/ui/menu_settings.gd: two `ACTION_NAMES` rows (:11-24).
- campaign.gd: `"sp"` in `serialize_player` (:197-216); `arrival_pack(pid)` beside `arrival_companion` (:27-28).
- profile_save.gd: `cur_match["sundry_earn"]` in `_on_match_started` (:1498-1510); listeners on `quest_step_completed` and `quest_completed` (event_bus.gd:78-79) and p1's `boss_defeated`; `Sundries.pay` after the stats update in `finish_match` (:1755-1764), with milestones and `match_round()` (:1733); `_complete_row` pays `supply` beside the reward (:1288-1290).
- challenge_board.gd: `supply_of(r)` beside `reward_of` (:337-339); `reward_text` (:343-347) adds "+3 Carter's Wedge".

| Verb | Runs on | Primitive | Guard |
|---|---|---|---|
| fortify | host | `Barricade.fortify` on the nearest N of the `barricades` group within r (loop as powerup_manager.gd:392-396) | a window must be missing a board; no Scrip, no `board_repaired` |
| stun | host | `Zombie.stun` (zombie.gd:3388-3396) | `_can_interrupt` (:3382-3385) and p1's `BossRoster.is_boss_node`; at most `max` and 2 s; no damage |
| stride | owner | `set_move_mult(&"sundry", k)` (player.gd:538-542), reset after t | k at most 1.15, t at most 15 s |
| mend | owner; host for a bot | an hp write, as perk_manager.gd:1315 | never while downed; never above max |
| ammo | owner | `gift_mag` (weapon_holder.gd:511-517) | the gun in hand is not in `ammo_refuse` |
| refill | owner | `refill_weapon` (weapon_holder.gd:564-568) | as ammo |
| grenade | owner | `gift_grenade` (weapon_holder.gd:502-507) | under `grenade_max` (:331) |
| reveal | each peer | `SundryMarks` over the dead within r | never a boss; at most 24 |
| salute | host, then all | `_net_gesture` with the default gesture (squad_social.gd:503-510; gravelight/progression/cosmetics.gd:108-111) | bots only; presentation |
| none | all | a feed line and `sundry_postcard` | nothing in the world |

No verb calls PowerupManager.apply, kill_all, QuestManager, give_item, a flag or an explosion, and none deals damage. A step completes only through `complete_step` (gravelight/autoload/quest_manager.gd:656-658), so no item can finish one, and no boss loses any health.
##### Net
- Request: `net_by_use(slot)`, client to host, through `_send` (squad_social.gd:391). The client checks its own copy first (uses, cooldowns) and answers at once.
- The host judges in this order: rate (2 a second, `_accepts` as :471), `bonuses_on()` (bonus id `sundry_pack`), `block_reason` (:101-110: out when dead or spectating, downed, busy in a vehicle, on a ladder or mantling), the slot exists and is unused, the shared cooldown, the item cooldown, `can_apply`. A refusal is `notify_player(pid, &"sundry_no", [reason])` and costs nothing.
- Accept: the host sets the used bit and both cooldowns, runs the host verbs, calls `StatLedger.add(pid, "sundries.used." + id, 1)` (p1), and relays `_net_used(pid, slot, idx, targets, pos)` to everyone (`_relay`, :489-492). About 48 bytes.
- Every peer shows the look and plays the sound. Owners run the owner verbs for their own pids in `targets`; the host runs them for bots; the user's machine debits.
- Snapshot `sp`: `{pid: [[item indices], used bits]}`, about 15 bytes a player, sent like `ss` only while a pack exists. Cooldowns are not sent: each peer times them from the relay.
- Down: the pack is on the node, not the holder (`reset_loadout`, weapon_holder.gd:671), so a down or a respawn keeps it; a use while down is refused.
- Rejoin: the id stays (net_match.gd:300-350), the host still holds `_packs[pid]`, and the client reads `sp` from the next snapshot.
- Host drop: debits already made stay; nothing is refunded or granted again.
- Map change: `sp` rides `serialize_player`; on arrival the pack comes from `Campaign.arrival_pack(pid)`, never from the kit, so it never refills.
- Classic: no fill, no cell. Bots: no pack, but squad items reach them.
- The debit, end to end:
  1. Loadouts: p3's `set_pack` keeps up to the rank's slots (16 / 32 / 49), each id with stock (`Sundries.usable_pack`), repeats allowed up to stock. At match start the kit rides `_rpc_kits` (p3) and the host fills `_packs[pid]`, not on a campaign arrival and not under Classic.
  2. An accepted use reaches the user's machine as `_net_used`. There `Sundries.debit(ProfileSave.profile, id)` adds 1 to `used`, never past `earned`, unless `ProfileSave.practice` (Practice, Egg Mode and Cheats lobbies, profile_save.gd:1497).
  3. `finish_match` (:1729) saves it with the rest of the match.
- Announce kinds: `sundry_used` (A), `sundry_earned` (C, page Consumables), `sundry_shelf_full` (C, page Consumables), `sundry_postcard` (C). Ledger key: `sundries.used.<id>`, at most 3 a match; A4's data step appends `"sundries.used.": 3` to `stat_limits.json` `keys` (R23).
##### UI
- HUD cell after the tactical cell: the selected slot's glyph, "x2" for the unused slots left, grey while cooling (a sweep shows the time) or blocked, the refusal for 1.5 s ("Ready in 12 s", "Nothing for it here", "Not while down", "Hands full", "Already used"), and the key hint (`binding_label`, gravelight/autoload/settings.gd:335; on a pad "View + right"). Hidden without a pack. A spectator sees the watched teammate's pack from `sp`.
- Keys: 7 uses the selected slot, 8 selects the next unused one. Pad: hold View, then D-pad right uses and D-pad left selects. While View is held, alt fire, the rocket jump and the minimap zoom wait. In a vehicle the chord is off, so D-pad right stays the jet gear.
- Feed: "Peg used Carter's Wedge" (`sundry_used`), and the silly items' line in the squad's voice. No new voice lines; Jakub is never named.
- Consumables page (`menu_sundries.gd`, in p6's MenuPlace):
  - Header: "Consumables", the subtitle "Sundries · Fw. Ammer's off-ledger issue", the Coupon balance, "Set your pack in Loadouts (from rank 16)".
  - Groups Tins, Pitch Pipes, Preserves. Each row: glyph, plain and in-world names, rarity and ledger mark ("Rare, under the counter") with pips, stock "3 / 6", what it does, how to get it ("Reach round 10; the board challenge; the Store"), and Buy (price) or "Not sold". A "new" mark from `seen`.
  - Classic line: "Classic Rules is on. Your pack stays at home." Empty state: "Nothing on Ammer's shelf yet. Finish a match and he will find you something."
  - Controller: A buys (a confirm with price and balance; left and right pick 1 to 3), B goes back. Mouse: the same buttons.
##### Sound and look
- A new `gen_sundries()` beside :2824, called from `main` (:2864-2877), writes `gravelight/audio/sfx/world/sundries/`: `sundry_tin` (a lid pop), `sundry_jar` (a lid twist and pop), `sundry_pipe_g`, `sundry_pipe_d`, `sundry_pipe_a` (reedy `hz` notes), `sundry_flare` (a pop and a fizz), `sundry_kettle` (a lid rattle), `sundry_whistle` (a two-tone drill whistle), `sundry_paper` (a postcard rustle). Rows as the note sounds; SOURCE.txt and LICENSE.txt "Ours". A refusal reuses `deny` (net_match.gd:1340).
- Looks: NotePresenter presets `sundry_tin`, `sundry_jar`, `sundry_pipe` (small puffs in the family colour). Reveal marks are 2D rings. No image files.
#### Numbers

The rows are in section 4.

#### Tests and smokes
- `test_u40_sundries_data.gd`: 20 rows in `order` once each; families, rarities and verbs are known; every number is under `limits`; carry caps 6 / 4 / 3 / 1; the postcard and the One of a Kind are not sold; every sold row has a store.json `stack` row at its rarity price (100 or more) naming it in `sundry`; every sound has an audio.json row; no `does` or `quip` names Jakub or a real brand; every item has at least one earn source.
- `test_u40_sundry_judge.gd`: `judge` gives rate, classic, out, downed, busy, missing, used, cooling (shared), cooling (item), nothing and ok in that order; ok sets the used bit and both cooldowns; `can_apply` refuses full health, full grenades, a wonder or a launcher in hand, no window missing a board in reach, no dead in reach.
- `test_u40_sundry_life.gd`: the pack survives `down`, `revive` and `respawn_at` (player.gd:3555, :3644, :3689); `apply_net` restores it after a rejoin; `carry` and `arrival_pack` round trip and an arrival never refills; the debit lands only on the user's machine and only after an accept; a practice match uses without a debit; `used` never passes `earned`.
- `test_u40_sundry_bindings.gd`: `sundry_use` is key 7 and `sundry_next` key 8, with no pad key; nothing else is on 7 or 8; `_doc` is unchanged and `_u40_doc` is present; both `ACTION_NAMES` rows exist; both are in the two zero lists (source scan); alt fire, the rocket jump and minimap.gd wait on `chord_held()` (source scan; minimap.gd still holds `RocketJump.local_armed`); the chord is off in a vehicle.
- `test_u40_sundry_hud.gd`: the cell comes after the tactical cell and only with a pack; "x2"; grey while cooling; the refusal shows for 1.5 s; a spectator sees the watched pack.
- `test_u40_sundry_store.gd`: p3's `purchase_count` credits `earned`, refuses past the carry cap, never sells the Inn's Last Jar, and writes one ledger line a buy.
- `test_u40_sundry_rewards.gd`: milestones pay once per profile; round grants pay once a match at `finish_match`; bosses once per id per match, never shield_cell; egg rows once or every time as set; the jar once ever; `supply` pays once and leaves `reward` alone; Classic still earns; a practice or untracked match earns nothing; a grant past the cap is dropped and announced.
- `test_u40_sundry_quest_guard.gd`: every verb run on a test map leaves `hash([QuestManager._state, QuestManager.checkpoints])` (net_match.gd:1033) and `GameState.flags` (gravelight/autoload/game_state.gd:27) unchanged; a scan of sundries.gd, sundry_pack.gd and sundry_marks.gd finds none of `QuestManager.`, `PowerupManager.apply`, `kill_all`, `give_item`, `set_flag`, `Explosion.`, `take_damage`, `apply_damage`.
- `test_u40_sundry_boss_guard.gd`: `pick_targets` never returns a node that `CloseQuarters.is_boss` or `BossRoster.is_boss_node` accepts; `Zombie.stun` on a Foreman is refused; every verb leaves a boss's hp as it was.
- `smoke_u40_consumable.gd` (headless, Map 0, a p1 test profile at rank 49 with stock, pack [dressing_roll, dressing_roll, carters_wedge]): at 40 health slot 1 gives 50, sets the used bit and adds 1 to `used`; slot 2 at once is refused "cooling" and `used` does not move; after 20 s it is still refused by the item cooldown; the wedge far from a window is refused "nothing" with no debit, then next to a window with two boards off it puts them back and debits; downed, every slot is refused "downed"; a used slot is refused "used"; with the practice flag a use debits nothing. One RESULT line.
#### Pinned tests and fixtures that change on purpose
None. Checked and unchanged:
- test_challenge_board.gd:172-185 reads `reward` only, and :191-197 checks only `filter` keys; `supply` is a new key.
- test_u30_store.gd:78-91 counts skins and bundles only; :102-108 reads every row's `grants`, which stack rows leave out; :456-464 is p3's change (skin and bundle kinds only).
- test_t294_rocket_man.gd:220-228, test_mark_orders.gd:342-352, test_u27_assist.gd:555-569: the new actions have no pad key.
- test_t350_review_fixes.gd:140-143: the `_doc` sentence is untouched.
- test_snapshot_budget.gd: it has no pack, so no `sp`.
#### Calls made here (logged as T-538)
1. Twenty items in three families on ten verbs, each on a primitive already in the tree; nothing deals damage, is thrown, lures or explodes: the egg and boss guards become structural, and the only lure is hard-typed to the Gramophone.
2. Ten audit candidates kept in spirit and rebuilt on checked primitives (T1, T2, T10, S3, S9, S10, Y1, Y7, Y9, Y10); ten are new: the rest of the audit list needs AI, revive or economy hooks not yet read.
3. A slot holds one use, repeats allowed up to stock, slots by p3's ranks: "a limited pack per match", and the item cooldown then matters.
4. Shared cooldown 20 s, item cooldowns 30 to 120 s, requests 2 a second: two items never land in the same breath, a pack can still be spent in one bad round, and a held key cannot flood the host.
5. Carry caps 6 / 4 / 3 / 1; a grant past the cap is dropped and announced: no hoarding and no silent loss.
6. Every earn is paid on the player's own profile at `finish_match` from events gathered in the match: one save, nothing in Practice, no new message.
7. Boss and egg earns go to each human present, from the relayed signals: playing together pays everyone.
8. Store: p3's stack rows at 100 / 150 / 250 by rarity, the item named in a `sundry` key; the postcard and the One of a Kind are not sold.
9. Keys 7 and 8; the pad chord is View plus D-pad right or left, read in code, with no pad binding: every pad button is taken and four binding pins stay green.
10. Classic: no pack in matches; earning, buying and the page go on: Classic turns off bonuses, not progress.
11. No item that counts the dead: the HUD already shows them (gravelight/ui/hud.gd:445-457).
12. Squad items reach bots; bots carry no pack; `host_use(pid, slot)` is the one entry point for later.
13. The debit happens on the user's machine after the host accepts; Practice, Egg Mode and Cheats lobbies use without a debit; a save lost before `finish_match` favours the player.
14. Silly items get feed lines in the squad's voice and no recorded lines: no recording session, and Jakub is never named.
#### Build order inside the section
1. sundries.json, sundries.gd, test_u40_sundries_data.gd; the `sundries` row in p1's ProfileBlocks.
2. sundry_pack.gd (state, judge, relay), map_root.gd (:221), net_match.gd (`sp`, `sundry_no`), test_u40_sundry_judge.gd, test_u40_sundry_life.gd.
3. The verbs in sundry_pack.gd, sundry_marks.gd, test_u40_sundry_quest_guard.gd, test_u40_sundry_boss_guard.gd.
4. input_defaults.json, menu_settings.gd, player.gd, ui/map/minimap.gd, test_u40_sundry_bindings.gd.
5. weapon_bar.gd, sundry_glyph.gd, test_u40_sundry_hud.gd.
6. campaign.gd (`sp`, `arrival_pack`).
7. profile_save.gd, challenge_board.gd, challenges.json, test_u40_sundry_rewards.gd.
8. store.json stack rows (after p3's `stack` kind), test_u40_sundry_store.gd.
9. gen_audio.py `gen_sundries`, audio.json rows, the WAVs, SOURCE.txt and LICENSE.txt, the presenter presets.
10. menu_sundries.gd (after p6's MenuPlace).
11. smoke_u40_consumable.gd.
#### Not built in this order, and why
- S1's bleed pause and S8 The Wake: they change the down and lose rules.
- S2 Dinner Gong, T5 Blackout Cloth, a thrown Y7: they steer the dead, and the only lure is hard-typed (zombie.gd:3291-3296).
- S4, T4, Y4, Y5, Y6: economy hooks not read.
- S5, S6, T3, T6, T7, T8, T9, Y2: weak-point, revive, trap, spawn or knife hooks not read.
- S7 Timetable: the HUD already shows the dead left.
- Y3 Sunday Hats needs a mesh on every enemy; Y8 Sugar Lump meets horses that are also bosses.
- Bot packs and recorded voice lines.
#### Disagreements with the frame
- The counted challenge reward is a `supply` key beside `reward`, not a new `reward` kind: test_challenge_board.gd:172-185 holds every `reward` to a once-only cosmetic row.

### 2.6 A6 Friends and playing together (with boards, compare, cloud save and the security pass)

#### What exists

- **Hub.** `gravelight/net/friends_service.gd`: `_ready` wiring (:88-96); backend choice with the headless guard (:194-210, guard :203-204); `_call` and `_auth` (:214-227); `_stale` (:276-278); `wants_calls` (:286-291); `_my_name` sends the display name without the word filter (:400-401); `forget` (:955-969).
- **Service.** `supabase/migrations/0004_friends.sql`: five tables (:41-128); RLS on, no policy, every grant revoked (:130-139); `friends_auth` returns the caller's row or raises (:269-290); `friends_sweep` counts only links and blocks as attached (:352-372, test at :363-365); helper revokes (:374-387). 0005 re-creates six client functions and leaves the sweep, `friends_auth` and the name helpers alone.
- **Transport.** `supabase_friends_backend.gd`: RPC table (:21-33), POST with apikey and Bearer (:60-92), PGRST202 or 404 becomes `not_applied` (:105-117). Mock: `mock_friends_backend.gd` `_tx` (:139-150), `_drop` (:692-698), `sweep` (:703-715); relay op "friends" in `mock_signal_server.gd:101-105`.
- **Friends page.** `gravelight/ui/menu_friends.gd`: four tabs (:17); redraw signature (:100-103); friend rows with Join, Invite, Remove, Block (:268-295); Recent (:321-358); Add tab with the code field, three switches and Forget (:361-410). `friend_row.gd:9-43` clips text with an ellipsis (:26-27).
- **Names.** `lobby_service.gd:249-250` returns `Net.clean_name` (length and characters only). `player_identity.gd:343-350` `clean_name` adds the word filter; `:60` the friend code travels only while online features are on; `:148-152` `lobby_card` holds no code.
- **Lobby.** `net.gd:654-657` `_broadcast_roster` emits `roster_changed` on the host; `:1342-1352` `_rpc_identity` (lobby only) re-broadcasts; `:1069-1087` `kick` (lobby only, 30 s token block), called through `lobby_service.gd:659-660`. `menu_lobby.gd:693-696` slot chips, `:709-714` Kick. Play Again keeps squad and code (`net.gd:1168-1199`).
- **Recent squad.** `lobby_service.gd:703-719` records once per online match; `lobby_rules.gd:175-199`.
- **Squad social.** The host relays (`squad_social.gd:489-492`); each peer shows gestures (:503-510), chalk (:519-529, also on rejoin :273) and quick chat (:532-539). Map pings stay local (`mark_ping.gd:136`); `net_match.gd:1029-1030` relays only "rt" and "ss".
- **Profile.** `profile_save.gd:178` `new_profile` chain; `:203` `records_opt_in` (read nowhere); `:221-240` `migrate`; `:374-394` export through `FriendsRules.export_view`; `:496-511` import replaces the profile; `:557-577` atomic save; `:25` `load_note`; `:84` `load_profile()` in `_ready`. `settings.gd:590-591` `is_web()`.
- **Seam pattern.** `store_backend.gd:27-35` `current()` and `use()`; `:40-41` `takes_real_money()` is false.
- **Pins.** `test_u30_friends.gd:15` (SQL_FILES = 0004, 0005), `:620-735` (SQL against data, grants, RLS, counted tries), `:1171-1181` (headless never live), `:1558-1599` (40 friends give 41 children; presses `Friend_<code>/Remove`). `test_online.gd:281-299` (only the anon key).
- **Gap.** `lobby_service.gd:89-92` picks the live backend in a headless run without `--mock-online`.

#### What is added

##### Data

**`data/gravelight/service.json`** (new). `limits` must equal `svc_cfg()` in 0006 (compared like `test_u30_friends.gd:620-635`). `round_floor_s` must equal p1's `stat_limits.json` `round_floor_s`; `boards.modes` holds p1's mode ids.

```json
{"limits": {"save_max_bytes": 32768, "saves_max": 5000, "saves_per_hour": 12, "summary_max_bytes": 1024, "summary_keys_max": 32,
   "summary_int_max": 2000000000, "summaries_per_hour": 12, "summaries_gap_s": 60, "read_gap_s": 2, "matches_per_hour": 6,
   "match_ttl_min": 60, "squad_max": 8, "boards_per_hour": 12, "boards_max": 32, "board_top_max": 50, "listing_per_hour": 6,
   "round_max": 999, "round_floor_s": 20, "match_max_s": 43200, "tags_max": 9},
 "sync": {"budget_bytes": 30000, "upload_gap_s": 300, "check_s": 60, "pull_gap_s": 3600, "retry_s": [10, 30, 90, 300],
   "pending_max_min": 240, "cut_order": ["gun_history:deeds", "record:kills.enemy"]},
 "save": {"format": 1, "kinds": {"prestige": "tuple", "xp": "tuple", "rank": "tuple", "stats": "deep", "equipped": "newest",
   "builds": "block", "perk_notes": "block", "sundries": "block", "vehicles": "block"},
   "local": ["version", "friends", "recent_squad", "online_session", "display_name", "custom_cosmetics", "unseen", "social.cloud", "store.ledger", "gun_history.*.name"]},
 "boards": {"min_round": 5, "modes": ["standard"], "cache_s": 60}, "social": {"muted_max": 100}, "steam": {"stats": []},
 "compare": {"keys": ["rank", "prestige", "hours", "matches", "kills", "best_round", "eggs", "fav_weapon"]},
 "rivals": {"stats": ["kills", "best_round", "eggs"], "gap_max_frac": 0.25, "min_value": 1, "xp": 250, "done_max": 50}}
```

**Profile block `social`** (p2). Pure shaper `SocialRules.shape(prof)` in `gravelight/progression/social_rules.gd`, entered in p1's registry. About 3 KB when full. No spendables.

```json
"social": {"v": 1, "muted": ["DFGHJKMNP"], "rivals": {"active": {"code": "DFGHJKMNP", "stat": "kills", "target": 1204, "from": 1150}, "done": ["DFGHJKMNP|kills"]},
  "cloud": {"on": true, "rev": 3, "hash": "", "choice_hash": "", "choice_at": 0, "pushed_at": 0, "pulled_at": 0, "cut": [], "state": "saved"}}
```
`muted` holds at most 100 codes, `rivals.done` 50, `cloud.cut` 3 names. `export_view` keeps `muted`, `rivals`, `cloud.on` and `cloud.choice_at` and clears the rest of `cloud`.

**Tables in `supabase/migrations/0006_service_record.sql`.** Every `player` and `host` column `references public.friend_players(id) on delete cascade`. Keys are uuids, so there is no sequence.

| Table | Columns | Checks | Size cap |
|---|---|---|---|
| `svc_players` | `player` pk, `listed bool` default false, `read_at`, `sum_at` | | one row a player |
| `svc_counts` | `player`, `kind`, `n int`, `w timestamptz`; pk (player, kind) | `kind in ('save','summary','match','board','listing')` | 5 rows a player |
| `svc_saves` | `player` pk, `rev bigint`, `z text`, `at` | `z ~ '^[A-Za-z0-9+/]*={0,2}$'`, `octet_length(z) <= 32768` | 5,000 rows |
| `svc_summaries` | `player` pk, `doc jsonb`, `at` | an object, `octet_length(doc::text) <= 1024` | one a player |
| `svc_matches` | `id uuid` pk, `host`, `key`, `map`, `mode`, `classic bool`, `humans`, `bots`, `squad jsonb`, `at`; unique (host, key) | `key ~ '^-?[0-9]{1,20}$'`, `map ~ '^[a-z0-9_]{1,40}$'`, `mode ~ '^[a-z0-9_]{1,24}$'`, humans 2..8, bots 0..8 | 6 an hour a host, kept 60 min |
| `svc_board` | `player`, `map`, `board`, `mode`, `classic`, `round`, `seconds`, `humans`, `bots`, `char`, `match` (`on delete set null`), `listed`, `at`; pk (player, map, board, mode); index (map, board, mode, round desc, seconds) `where listed` | `board in ('solo','squad')`, round 1..999, seconds 0..43200, humans 1..8, `char ~ '^[a-z0-9_]{1,24}$'` | 32 rows a player |

**Cloud doc.** `{"format": 1, "profile_version": 7, "saved_at": unix, "choice_at": unix, "cut": [], "p": {listed keys}}`, written as compact JSON, gzipped, base64 into `svc_saves.z`. Never the whole profile and never the history file. The budget is 30,000 characters on the client and 32,768 on the service. Over budget, `cut_order` drops gun history deed lists, then the per-enemy detail in `record` (`kills.enemy`), and names them in `cloud.cut`. Best runs are not cut: one run is kept per map and board. Spendables and unlocks are never cut. Still over: no upload, and the page says so.

**Merge kinds** (`SyncMerge`):
- `deep`: numbers take the larger, lists are unioned, flags are OR-ed, text takes the newer side, recursively. A derived value (the store's `wallet`) is recomputed by its shaper afterwards.
- `tuple`: prestige, then xp, compared as one; the winner's prestige, xp and rank move together (today: prestige, xp, rank).
- `newest`: the side with the later `choice_at`. `best`: per key the row with the higher round, then the shorter time.
- `by_id`: records unioned by `id`, the later `at` per id. `local`: never sent (the `save.local` list and every key not listed).
- `block`: the part's own `merge_block(a, b)`, named in the block's `ProfileBlocks.REG` `merge` column (R22): `builds` (A2), `perk_notes` (A3), `sundries` (A4), `vehicles` (A7).

p2's defaults for today's keys (each owner confirms its own):
- deep: playtime_seconds, xp_lifetime, veteran_xp, dossiers, weapon_kills, maps_unlocked, best_round, intel, stats, egg_rewards, unlocked, challenge_career, challenges_done, medals, map_mastery, weapon_xp, weapon_challenges, store, eggs_done, endings_seen, fernflug_beaten, perk_mastery, hints_seen, cutscenes_seen, prologue_seen, seen_kuendigung, seen_london_window.
- newest: equipped, muster, card, outfits, weapon_cosmetics, gestures, chalk, quick_chat, tokens, deployment, challenges, challenge_board, records_opt_in, bank, watch_book, citations, slip_bag, social.muted, social.rivals.

##### Code

New, under `gravelight/progression/`:

| File | Class | Functions |
|---|---|---|
| `profile_sync.gd` | `ProfileSync` (RefCounted). The base class is the local one: no cloud, "Saved on this PC." | static `current()`, `use(s)`; `available()`; `mark_dirty()`; `sync_now()`; `drop(cb)`; `state()` |
| `service_client.gd` | `ServiceClient` (Node, child `Service` of the Friends autoload, read as `Friends.service`); inner `CloudSync extends ProfileSync`, installed with `ProfileSync.use` | `after_match(row)`; `sync_now()`; `drop_cloud()`; `set_cloud_on(on)`; `set_listed(on)`; `cloud_state()`; `board_top(map, board, mode, cb)`; `board_friends(map, board, mode, cb)`; `summary_of(code)`; `refresh_summaries(force)`; `friendly(key)`; `_tick()`; `_pull()`; `_push()`; `_apply(cloud)`; `_sync_backend()` (as `friends_service.gd:194-210`: headless gives `SupabaseServiceBackend.new("", "")`); signals `cloud_changed`, `summaries_changed` |
| `sync_merge.gd` | `SyncMerge` (pure) | `cloud_doc(prof, cfg)`; `pack(doc)`; `unpack(z)`; `cut(doc, budget, order)`; `merge(local, cloud, kinds)` returns `{profile, from_cloud}`; `kind_of(key, kinds)` |
| `supabase_service_backend.gd` | `SupabaseServiceBackend extends SupabaseFriendsBackend` | `SVC_RPC` (the ten functions); `rpc_table()`; `error_keys()` (ERRORS plus the nine svc refusal keys) |
| `mock_service_backend.gd` | `MockServiceBackend` | 0006's rules; `FUNCTIONS`; `call_fn(fn, args, now)`; `has_rows(id)`; `drop_player(id)`; its own `calls` list |
| `social_rules.gd` | `SocialRules` (pure) | `KEY`; `defaults()`; `shape(prof)`; `is_muted(prof, code)`; `kick_list(codes_by_pid, blocked)` |
| `rival_rules.gd` | `RivalRules` (pure) | `pick(mine, friends, cfg, done)`; `passed(active, mine)` |
| `platform_identity.gd`, `platform_friends.gd`, `platform_stats.gd` | the Steam seam (below) | |

ProfileSync implementations: local (the base), live (`CloudSync` over `SupabaseServiceBackend`), mock (`CloudSync` over `MockServiceBackend`, in process for unit tests, relay op "service" for smokes). Changed:

| Site | Change |
|---|---|
| `friends_service.gd:88-96` | add the `Service` child; outside tests connect `Net.roster_changed` to `_on_roster_changed` and `Lobbies.left` to clear this match's mutes |
| `friends_service.gd:400-401` | `_my_name` returns `PlayerIdentity.clean_name(...)` |
| `friends_service.gd` (new) | `is_muted(pid)`: this match's set, `social.muted`, or relation "blocked" (`:726-734`); `set_muted(pid, on)`; `_on_roster_changed()`: on the host, in the lobby only, `Lobbies.kick(pid)` for each pid in `SocialRules.kick_list` |
| `friends_service.gd:969`, `menu_friends.gd:397` | the Forget words name the cloud copy and board rows too |
| `friends_rules.gd:175-188` | `export_view` treats `social.cloud` as above |
| `supabase_friends_backend.gd:51-117` | `request`, `body_for`, `returned_error` and `error_key` read two instance methods, `rpc_table()` (returns `RPC`) and `error_keys()` (returns `MockFriendsBackend.ERRORS`). Static wrappers keep test_u30_friends.gd:778-791 working. SupabaseServiceBackend overrides both: `SVC_RPC`, and ERRORS plus the nine svc refusal keys (bad_args, too_big, too_fast, stale, cloud_full, no_match, not_in_roster, mismatch, boards_full). A returned refusal passes its answer to the callback (stale's `rev`). test_u40_service_sql.gd asserts `body_for` for every SVC_RPC entry and the mapping of every refusal key |
| `mock_friends_backend.gd:709-713`, `:692-698` | attached also when `svc != null and svc.has_rows(id)`; `_drop` calls `svc.drop_player(id)`; `svc` is null by default |
| `mock_friends_service.gd`, `mock_signal_server.gd:101-105` | the relay op name is a field; a "service" op answers "service_reply" |
| `lobby_service.gd:89-92` | headless without mock: `SupabaseLobbyBackend.new("", "")` and a `Net.signaling_factory` that builds `SupabaseSignaling.new("", "")` (`use_supabase` sets both, :109-114), as `friends_service.gd:203-204` |
| `squad_social.gd:503-510`, `:519-529`, `:532-539` | return before showing when `Friends.is_muted(pid)`; the relay is unchanged |
| `menu_lobby.gd:693-696`, `:709-714` | a "Blocked" chip (this screen only); Mute / Unmute after Kick |
| `pause_menu.gd:672` | the Squad block after the Classic Rules check |
| `menu_friends.gd:100-103` and pages | the signature adds the service state; UI below |
| `profile_save.gd:84` | after `load_profile()`: when `GLSettings.is_web()` and not `OS.is_userfs_persistent()`, `load_note` = "This browser is not keeping your files, so progress lasts only until this page is closed." |
| p1's commit tail in `finish_match` | p1 adds one line: `Friends.service.after_match(row)` |

**`after_match(row)`.** `row` is p1's board row plus `eligible`, `is_host`, `host_code` and, on the host, `squad`: `[code, round, seconds, char]` for each human with a code, from the host ledger. Not eligible, or under `boards.min_round`: only the summary and the upload check. One human: a solo submit. Squad: the host registers, then submits its own row; a client submits, and on `no_match` retries on `retry_s`, then every 300 s for up to `pending_max_min` while the game runs. Pending rows are not kept across a restart. A kept row better than the last one notes `board_best`.

**Upload.** Every `check_s` in the menus (never in a match), when registered, online on and the cloud copy on: if the profile file changed, build the doc; if its hash differs from `cloud.hash` and `upload_gap_s` has passed, push with `base_rev = cloud.rev`. `after_match` and Sync now skip the gap but not the hourly count. The local file is always written first. A failed push keeps the old hash, so the next check retries with backoff.

**Pull.** After a register or a ticket claim on this PC, when the Friends page opens and `pulled_at` is older than `pull_gap_s`, on `stale`, and on Sync now. A doc of a newer format or profile version is left alone ("Update the game to use your cloud copy."). Otherwise: merge, `ProfileSave.migrate` (the shapers), and `shape_error` must be empty or the doc is left alone. Then save locally, then push on the pulled rev. Anything gained from the cloud notes `cloud_restored`. **Service answers.** `not_applied`: "not switched on", asked once a session. `bad_secret`: the hub's MOVED (`friends_service.gd:369-397`); sync stops. `no_player`: the hub registers a new code and this PC's profile becomes the new cloud copy ("Your old friend code lapsed after 90 days away. Progress on this PC is safe and has a new cloud copy.").

**Moving to a new PC.**
1. PC A exports: a one-use ticket, never the secret. PC B imports and claims: same id, new secret. A's next call gets `bad_secret` and A stops syncing.
2. B pulls rev N, which may hold matches A uploaded after the export.
3. B merges: counters take the larger, lists union, flags OR, choices from the later `choice_at` (the export carries A's). B saves, then pushes on base N.
4. What A played after its last upload stays on A. Moving back the same way merges it in.
5. An old backup or import on one PC: its first push is `stale`, it pulls, and the newer cloud numbers come back.
6. A lost PC with no export cannot be recovered: there is no account.
7. Boards take numbers only from match rows, never from a merged save.

**Steam seam.** No SDK. Each class has `current()` and `use()`, and its base class is the local one.
- `platform_identity.gd` `PlatformIdentity`: `kind()` is "local"; `display_name()`; `account_key()` (the friends id or "", never the secret); `signed_in()` (registered and online on).
- `platform_friends.gd` `PlatformFriends`: `friends()` (cleaned people with presence); `invite(code)`; `can_join(code)`; signal `changed`. The local one wraps the Friends hub.
- `platform_stats.gd` `PlatformStats`: `set_stat(key, value)`; `unlock(id)`; `flush()`. The local one records calls and sends nothing; `after_match` calls it for `steam.stats` (empty in U40).

**Rivalries.** `RivalRules.pick(mine, friends, cfg, done) -> Dictionary`, pure. Over friends with a summary (never one blocked either way) and each stat in `rivals.stats`, a candidate needs theirs > mine >= `min_value`, theirs - mine <= `gap_max_frac` x theirs, and "code|stat" not in `done`. The smallest fraction wins; ties go by stat order, then code. It returns `{code, stat, target, from}` or `{}`. One rivalry is active; the target is their number when it was set. It is checked after the summaries refresh and after `after_match`. Passing it gives `rivals.xp` through p1's `add_xp`, notes `rival_passed` and adds "code|stat" to `done`. The friend is never told and nothing expires.

**Fallen tags (design only, the lead's A8 call).** A summary may carry `tags`: at most 9 lists of 6 integers (map index, x, y, z in decimetres, round, zone index), about 300 bytes inside the 1,024 cap. 0006 already accepts exactly this shape, so A8 needs no new migration. A match reads friends' tags from the summaries held in memory and never waits for the service. The reward is XP only. Latch, spawner and ground check are A8's.

##### Net

**Who decides.**
- Squad (two or more humans): at its exit with a host row, the host registers key `str(Net.match_seed)`, map, mode, classic, humans, bots and `squad`. Each player submits only its own row. The service stores that code's entry from the registration; the submitted round must equal it.
- Solo (one human, bots allowed): the player submits its own row under the floors, stored as solo.
- No call writes another player's row. A host can forge its own match (frame 1.5); every row carries humans and bots. LAN counts like online.
- Only rows p1 marks eligible are sent: tracked, a host row, not unpaid, not suspect, started at round 1; never practice, Egg Mode, cheats or a `_qa_` profile.
- Party: the private lobby is the party (invites, Join, Play Again: "again" keeps squad and code, "lobby" brings everyone back). No server table and no new message.

**RPCs.** All take `p_id uuid, p_secret text` first. `friends_auth` raises `bad_secret` or `no_player` before any write. A counted call then runs `svc_count` (one upsert into `svc_counts` over a fixed hour). After it nothing raises; a refusal returns `{"error": key}`. Reads stamp a gap instead of counting.

| RPC | More arguments | Checks, in order | Limit |
|---|---|---|---|
| `svc_save_get` | | read gap; returns `{rev, z, at}` or `{rev: 0}` | `read_gap_s` 2 |
| `svc_save_put` | `p_base_rev bigint, p_z text` | count; base64 (`bad_args`); size (`too_big`); a new row past `saves_max` (`cloud_full`); `p_base_rev` equals the stored rev (`stale`, with `rev`) | 12 an hour (save) |
| `svc_save_drop` | | count; deletes the caller's save | save |
| `svc_summary_put` | `p_doc jsonb` | count; an object of at most 32 keys `^[a-z0-9_.]{1,64}$`, values integers 0..2,000,000,000 or ids `^[a-z0-9_]{1,40}$`, optional `tags`; at most 1,024 bytes | 12 an hour (summary) |
| `svc_summaries` | `p_since timestamptz` | summaries gap; accepted friends, not blocked either way, `at > p_since`; returns `{code, doc, at}` | `summaries_gap_s` 60 |
| `svc_match_register` | `p_key, p_map, p_mode text, p_classic boolean, p_humans, p_bots integer, p_squad jsonb` | count; shapes (`bad_args`); 1..8 entries `[code, round, seconds, char]` with distinct codes in the code pattern and the caller's own code among them; humans 2..8; each `seconds >= (round - 1) x round_floor_s` and `<= match_max_s` (`too_fast`); the same (host, key) returns the stored id | 6 an hour (match) |
| `svc_board_submit` | `p_map, p_board, p_mode text, p_classic boolean, p_round, p_seconds, p_humans, p_bots integer, p_char, p_host_code, p_key text` | count; shapes. Squad: the registration by host code and key, younger than `match_ttl_min` (`no_match`); same map, mode and classic (`mismatch`); the caller's code in it (`not_in_roster`); `p_round` equal to its entry (`mismatch`); the entry's numbers are stored. Solo: empty host code and key, humans 1, the floors. A new combination past 32 rows (`boards_full`). Keeps the better row | 12 an hour (board) |
| `svc_board_top` | `p_map, p_board, p_mode text, p_limit integer` | read gap; listed rows only, players blocked either way left out, at most 50; returns `{rank, name, card, round, seconds, humans, bots, classic, char, me}` and the caller's own rank; never a code | `read_gap_s` |
| `svc_board_friends` | `p_map, p_board, p_mode text` | read gap; the caller and accepted friends, listed or not; returns `{code, name, round, seconds, humans, bots, classic, char, at, me}` | `read_gap_s` |
| `svc_board_listing` | `p_on boolean` | count; sets `svc_players.listed` and every own board row | 6 an hour (listing) |

Refusal keys: `bad_args`, `too_big`, `too_fast`, `stale`, `cloud_full`, `no_match`, `not_in_roster`, `mismatch`, `boards_full`, `rate_limited`, `slow_down`, plus `bad_secret`, `no_player` and the client's own `not_applied`. Each has a sentence in `ServiceClient.friendly`.

**RLS and grants, exactly.** Each table: `alter table public.svc_<t> enable row level security;`. Then `revoke all on public.svc_players, public.svc_counts, public.svc_saves, public.svc_summaries, public.svc_matches, public.svc_board from public, anon, authenticated;`. No policy, no table grant, no sequence. Each client function: `revoke all on function public.svc_save_put(uuid, text, bigint, text) from public;` then `grant execute on function public.svc_save_put(uuid, text, bigint, text) to anon, authenticated;`, the same form for all ten. Helpers `svc_cfg()`, `svc_lim(text)`, `svc_count(uuid, text)`, `svc_gap(uuid, text)` and `friends_sweep()`: `revoke all on function ... from public, anon, authenticated;`. Client functions and the sweep are `security definer`; helpers run with the caller's rights. Every function pins `set search_path = public, pg_temp`. The file ends with `notify pgrst, 'reload schema';`.

**0006 beside 0004 and 0005.** It calls only `friends_auth` and reads `friend_players`, `friend_links` and `friend_blocks`, which 0005 leaves alone, so it works with or without 0005. It stores no address. It re-creates one older function, `friends_sweep()`: 0004's four deletes, a cloud copy or a board row added to the attached test (such players keep the 90-day rule), and deletes of registrations past `match_ttl_min` and of counter rows older than two hours. Running 0004 again would bring the old sweep back, so the README says to run 0006 again afterwards, and check 6 below catches it. The removal block for 0006 puts 0004's sweep back first; the README's 0004 removal gains "remove 0006 first".

**Summary row.** p1's fields `rank, prestige, hours, matches, kills, best_round, eggs, fav_weapon`, and `tags` later. The card already comes from `friend_players.card`. At most 1,024 bytes. Only accepted friends, not blocked either way, read it, through `svc_summaries`. It is never on a board and never public. It is sent after each committed match while online features are on, whether or not the cloud copy is on.

**Names.** No `svc_` call takes a name. Reads join `friend_players.name`, which only register and beat write. The client now sends `PlayerIdentity.clean_name(...)` (word filter, 24 characters), and `friends_name` (0004:185-192) strips control characters, trims and cuts to 24. Readers filter again (`clean_person`, `MenuKit.one_line`). Global rows carry no code; friends rows carry it for the Compare button and never draw it. Gun names are stripped from the cloud doc; loadout names travel only inside the owner's own save.

**Free plan.** Worst case, compression not counted; 500 MB database, 5 GB egress a month.

| Store | Worst row | Rows | Worst |
|---|---|---|---|
| 0004 friends tables | (t398_friends.md:32-34) | 5,000 players | 130 MB |
| `svc_saves` | 32 KiB plus about 1 KiB | 5,000 | 169 MB |
| `svc_board`, two indexes | about 300 B | 5,000 x 32 | 48 MB |
| `svc_matches` | about 500 B (8 entries) | 5,000 x 6 | 15 MB |
| `svc_summaries` | about 1.1 KB | 5,000 | 6 MB |
| `svc_counts`, `svc_players` | about 100 B | 5,000 x 6 | 3 MB |
| Total | | | about 370 MB |

Typical: 50 players with 10 KB saves need about 1 MB. Egress is about 100 KB a player an evening (a pull, two pushes, summaries, board pages): 5 MB for 50 players, about 0.5 GB a month with 0004's traffic. A reader in a loop can still spend egress, as with 0004's heartbeat; the gaps bound it per code, and the free plan has no bill to run up.

##### UI

**Friends page** (`menu_friends.gd`, still a MenuScreen on MenuKit):

| Place | Addition | Nodes |
|---|---|---|
| Friends rows (:268-295) | a friend in my lobby reads "In your party"; "Compare" when the friend has a summary (at most five buttons a row); my rival's row gets "Your rival: pass 1,204 kills (you: 1,150)" | `Compare` |
| Recent rows (:321-358) | Mute / Unmute on rows with a code | `Mute` |
| Add tab (:361-410), after Settings | "Cloud copy": switch "Keep a cloud copy of my progress"; a status line; "Sync now"; "Remove my cloud copy" (asks in place: "Remove the cloud copy of your progress? Progress on this PC stays." Yes / No); then switch "Show me on global leaderboards" | `CloudCopy`, `CloudLine`, `SyncNow`, `CloudDrop`, `GlobalBoards` |
| Add tab help | "Only the PC that holds your friend code saves to the cloud. Moving with an export brings the cloud copy along." / "The cloud copy keeps your progress, not your match history or other players' names. It is removed with your friend code after 90 days without playing online." / "On: anyone can see your display name, card and best rounds on the global boards, never your friend code. Friends always see your rows." | |
| Good to know (:394) | adds "Friends also see a few numbers from your service record so you can compare." | |
| Compare view (`tab = "compare"`, not in TABS) | "You and NAME"; up to 12 rows of Stat, You, NAME from `compare.keys`, the higher number in gold, an unknown weapon id left out; foot "Updated DATE"; Back returns to Friends | `Compare_<code>` |
| Empty states | the lines at :276, :301, :309 and :325, and Compare's "NAME hasn't shared a service record yet. It appears after their next match with online features on.", use p6's `empty_state` with one action each | |

Status lines: "Saved to the cloud 5 minutes ago." / "Saved, without old best-run details." / "Waiting: you're offline. Progress is safe on this PC." / "Off: progress is saved on this PC only." / "Too large for the cloud, even without old details." / "Your friend code moved to another PC, so this PC no longer saves to the cloud." / "The cloud copy isn't switched on yet on the service." / "Open this page with online features on to start a cloud copy."

Pad: LB / RB switch tabs (in Compare: the previous or next friend with a summary); A presses; B steps back (a confirm, then Compare, then the page). The first focus is the first button of the open tab's first row, or the empty state's action. A hint "LB / RB: tabs" shows only with a pad. Longest name: 24 characters through `one_line`; the screens test runs 100 rows with five buttons each.

**Lobby slot** (`menu_lobby.gd:693-714`): a "Blocked" chip on a player I blocked (my screen only); Mute / Unmute after Kick for each other human.

**Pause > Settings > Squad** (`pause_menu.gd` after :672; only in a match with other humans): one row a human with the name, Mute / Unmute, and Block when they share a code and online features are on (asks in place "Block NAME? Yes / No"). Below: "Mute hides their gestures, chalk and quick chat on your screen only. Block also stops their requests and invites, and your lobbies remove them." Pad: up and down between rows, left and right between buttons.

**Leaderboards** stay on p1's page (`leaderboard_view.gd`). p2 supplies `board_top`, `board_friends`, the refusal sentences and, when I am not listed, the global list's first line "You are not on the global boards. Change it under Friends > Add a friend."

##### Sound and look

Four kinds for p6's `announce.json`, using the tier defaults and no new sound file:

| Kind | Tier | Text |
|---|---|---|
| `cloud_restored` | C | "Progress from your cloud copy was added." |
| `rival_set` | C | "New rival: pass NAME's N STAT." |
| `rival_passed` | B | "You passed NAME on STAT. +250 XP" |
| `board_best` | C | "New best on the MAP board: round N." |

#### Numbers

The rows are in section 4.

#### Tests and smokes

- `gravelight/tests/unit/test_u40_service_sql.gd`, static, in the style of `test_u30_friends.gd:620-735`: six tables, six `enable row level security`, no `create policy`, no table grant, the revoke line; `security definer` count is 10 plus 1; every function pins its search path; each client function starts with `friends_auth(p_id, p_secret)`; argument names are `p_` plus `SVC_RPC`; grants as above and helpers never granted; nothing raised after `svc_count(`; no `execute` and no `format(`; no address column and no `friends_client_ip`; `svc_cfg()` equals `service.json` limits; the code pattern matches `FriendsRules.alphabet()` and `code_len()`; of older functions only `friends_sweep` is re-created, and the newest sweep across 0004 to 0006 keeps 0004's four deletes and adds the two attached tests; `SVC_RPC` equals `MockServiceBackend.FUNCTIONS`; every refusal key has a sentence; `round_floor_s` equals `stat_limits.json`.
- `test_u40_service_security.gd`, attacks on the mock: A reads or writes B's save, summary or board row (impossible: every call acts on the caller); a wrong secret on all ten (`bad_secret`, nothing written); a registration as another host; a summary read by a non-friend and after a block; an oversize or non-base64 save (refused, counted, nothing stored); `stale`; the 13th submit in an hour; a squad row not listed (`not_in_roster`) or with another round (`mismatch`); a solo row under the floor; global rows hold no code and leave out opted-out and blocked players; Forget removes every `svc_` row; the sweep keeps an idle player with a cloud copy at 15 days and removes it at 91. Also the key scan: no `sb_secret_`, and every JWT in `res://` text files (`.gd`, `.json`, `.cfg`, `.godot`, `.tscn`, `.tres`, `.html`, `.js`; skipping `.godot/` and `addons/`) decodes to role `anon`. Also: no log line in the new client files can hold the secret, and a headless `ServiceClient` never gets the live URL.
- `test_u40_sync.gd`: each merge kind; pack and unpack; the budget and cut order; every `new_profile()` key and every known ad hoc key is in `save.kinds` or `save.local`; no friends data and no gun name in a doc; uploads wait while offline; `stale`; move steps 1 to 5 on two hubs; the local file is written before every push; a newer-version doc and a doc failing `shape_error` are left alone.
- `test_u40_records_service.gd`: solo and squad over the mock; the late-registration retry; the kept-better rule; Classic marked; global opt-in; the friends board; own rank; `boards_full`.
- `test_u40_social.gd`: `SocialRules.shape` (empty, maximum, damaged); mute hides gesture, chalk and quick chat on this peer while the host still relays; blocked means muted; `kick_list`; the host's lobby kick; names filtered before register and beat; Forget's words.
- `test_u40_rivals.gd`: pick rules, ties, `done`, blocked friends dropped, passing, the XP also under Classic.
- `test_u40_platform_seams.gd`: the three seams and `ProfileSync` (current, use, local behaviour); loads every new script under `gravelight/progression/`.
- Entries in p6's `test_u40_screens.gd`: Friends with 100 friends, 24-character names and five buttons; Compare full and empty; the Add tab with Cloud copy; the pause Squad block with three others; a lobby slot with Mute and the Blocked chip.
- `gravelight/tools_src/smoke_u40_friends_party.gd` and `.tscn`: two headless processes on the mock relay, started like `smoke_coop.gd` (`OS.create_process`), each with its own `_qa_` profile and user folder. Both register; A blocks a third code; A and B become friends; A hosts a private lobby and invites; B joins from the invite; B's slot shows Mute on A's screen; a forced game over at round 5 (round and clock set by a test seam): A registers, both submit, and both friends boards hold two squad rows; Play Again "lobby" brings both back to the same lobby; B rejoins with the blocked code in its identity (test seam) and A's lobby removes it within 2 s; A opens Compare on B; A's Sync now stores rev 1, and a local counter set lower comes back from the cloud. One RESULT line.
- Throwaway PostgreSQL (lead's 7.4 item 4): roles `anon` and `authenticated` (nologin); 0001, 0003, 0004, 0005 and 0006 in order with `ON_ERROR_STOP=1`, then 0006 again; as `anon`, a direct `select` from each `svc_` table and a helper call are refused; the attack list above in SQL. If no server can be started, this is reported as not done and stays with the owner.

**The owner's steps** (exact text for `morning/NEEDS_DEVIN.md` and `supabase/README.md` "After 0006"):
1. Decide on 0005 first. 0006 works with or without it.
2. Dashboard > SQL Editor > New query: paste all of `supabase/migrations/0006_service_record.sql` and press Run. Expect "Success. No rows returned". Run it once more: the same.
3. Table Editor: `svc_players`, `svc_counts`, `svc_saves`, `svc_summaries`, `svc_matches` and `svc_board` each show "RLS enabled" and no policy.
4. Run `select routine_name, grantee from information_schema.routine_privileges where routine_schema = 'public' and routine_name like 'svc\_%' and grantee in ('anon', 'authenticated', 'PUBLIC') order by 1, 2;`. Expect the ten client functions, each twice (anon, authenticated), and nothing else.
5. Run `select proname from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'svc\_%' or proname = 'friends_sweep') and (proconfig is null or not proconfig::text like '%search_path=public, pg_temp%');`. Expect no row.
6. Run `select pg_get_functiondef('public.friends_sweep()'::regprocedure) like '%svc_saves%';`. Expect `true`. After any later run of 0004, run 0006 again.
7. In a terminal, with `URL` and `ANON` taken from `data/gravelight/online.json` (never the service key) and every call carrying `-H "apikey: $ANON" -H "Authorization: Bearer $ANON" -H "Content-Type: application/json"`: `GET $URL/rest/v1/svc_saves?select=*` gives 42501; `POST $URL/rest/v1/rpc/svc_count` gives 404 or PGRST202. With two throwaway players made with `friends_register` as in the 0004 checks: B's `svc_save_get` after A's `svc_save_put` gives rev 0; a wrong secret gives `bad_secret`; `svc_board_top` returns no `code` key.
8. Remove the throwaway players with `friends_forget`; their `svc_` rows go with them.
9. Advisors > Security: nothing new beyond 0004's notes.
10. One windowed match on two PCs to round 5: both rows on the Friends boards; Sync now on each.
If 3 to 7 fails, remove 0006 with the block in `supabase/README.md`, which puts 0004's sweep back first.

#### Pinned tests and fixtures that change on purpose

None. These stay unchanged on purpose:
- `test_u30_friends.gd:15` keeps SQL_FILES at 0004 and 0005, so `:692` and `:718-719` hold; 0006 and the newest sweep are checked by `test_u40_service_sql.gd`.
- `test_u30_friends.gd:557-577`: the mock's `svc` is null there. `:1568-1599`: no summaries in that cache, so no Compare button; 41 children and `Friend_<code>/Remove` stay. `:1589` and the call-count tests: the service mock keeps its own `calls`.
- `test_online.gd:281-299`: the new key scan lives in the new file.

#### Calls made here (logged as T-539)

1. A new 0006 with the `svc_` prefix and its own config, backend, mock and tests: 0004 and 0005 stay as they are, and 0006 runs with or without 0005.
2. Hourly counters in `svc_counts` instead of rate-log rows: at most five small rows a player, no address stored, one atomic upsert.
3. The cloud copy is gzip plus base64 text with gun names stripped: the service never reads it, a maximum profile fits in 32 KiB, and frame 1.8 keeps a gun's name on the owner's machine.
4. One budget on both sides and a fixed cut order: a maximum profile still syncs, and spendables and unlocks are never cut.
5. Squad numbers come from the host's registration, per player, and LAN counts like online: recorded numbers come from the host (frame 1.5), a client only confirms its round, and trust rests on registration, not transport.
6. Classic Rules is a mark on the row, not a board of its own: p1 marks it, and Part A bonuses are small by the rounds boards rank.
7. Boards take round 5 and up from p1's eligible rows: short matches would spend the hourly counts for nothing.
8. The summary goes to friends whatever the cloud switch says, and holds integers and ids only: compare and rivals need it, and no free text travels.
9. Friends board rows carry the code and global rows never do: the caller already has friends' codes; strangers never get one.
10. The host removes a blocked joiner in the lobby; in a match it is mute: kicks are lobby only and the code is self-declared, so this is best effort and the wiki says so.
11. Mute is local and hides gestures, chalk and quick chat on this peer only; blocked means muted; pings need nothing: they are not networked today.
12. The word filter runs before the name is sent: today only length and characters are cleaned on the way out.
13. Sync runs only in the menus, at most every 300 s, and pulls on first use, hourly on the Friends page and on `stale`: no work in a match and few calls.
14. One rival at a time, target fixed when set, 250 XP also under Classic: a private challenge with no clock; XP records under Classic.
15. 0006 re-creates `friends_sweep` with the attached rule, guarded by the README and check 6: the order wants a cloud copy to count as attached.
16. Compare is a view inside the Friends page, and the cloud panel sits on the Add tab: extend what exists.
17. The lobby gets the same headless guard as friends: a headless run must never call the live project.

#### Build order inside the section

0. In A5's branch, with p1: `profile_sync.gd`, and a `service_client.gd` whose `after_match(row)` only keeps rows in memory; p1 adds the call. Files: `gravelight/progression/profile_sync.gd`, `gravelight/progression/service_client.gd`.
1. Data: `data/gravelight/service.json`; `gravelight/progression/social_rules.gd` and its registry entry. Test: the shaper part of `test_u40_social.gd`.
2. SQL: `supabase/migrations/0006_service_record.sql`; `supabase/README.md` (apply, check, remove, and the 0004 removal note). Test: `test_u40_service_sql.gd`.
3. Mock: `gravelight/progression/mock_service_backend.gd`; `gravelight/net/mock_friends_backend.gd`, `mock_friends_service.gd`, `mock_signal_server.gd`. Tests: `test_u40_service_security.gd`, `test_u40_records_service.gd`.
4. REST and guards: `gravelight/progression/supabase_service_backend.gd`; `gravelight/net/supabase_friends_backend.gd`; `gravelight/net/lobby_service.gd`.
5. Sync and the client: `gravelight/progression/sync_merge.gd`; `service_client.gd` in full; `gravelight/net/friends_service.gd`, `friends_rules.gd`. Test: `test_u40_sync.gd`.
6. Safety in play: `gravelight/net/squad_social.gd`; `gravelight/ui/menu_lobby.gd`, `pause_menu.gd`. Test: the rest of `test_u40_social.gd`.
7. Rivals and seams: `gravelight/progression/rival_rules.gd`, `platform_identity.gd`, `platform_friends.gd`, `platform_stats.gd`. Tests: `test_u40_rivals.gd`, `test_u40_platform_seams.gd`.
8. Pages: `gravelight/ui/menu_friends.gd`; p1's `leaderboard_view.gd` switches to `ServiceClient`; `gravelight/autoload/profile_save.gd` (web note). Entries in `test_u40_screens.gd`.
9. Smoke: `gravelight/tools_src/smoke_u40_friends_party.gd` and `.tscn`.
10. Security pass: the throwaway PostgreSQL run; a section in `docs/ONLINE.md`; the owner's steps into `morning/NEEDS_DEVIN.md`.

#### Not built in this order, and why

- Fallen tags in a match: design only. It is the lead's A8 call and needs A5's latch, a spawner and the applied migration.
- A recovery code for a lost PC: there is no account, and a code the player must keep is a separate decision.
- Pending board rows kept across a restart: the save and the summary are rebuilt from the profile; a lost row costs one board entry.
- Hiding lobbies whose host I blocked in Find a Game: lobby rows carry no code (0001); the Blocked chip covers it.
- A party that survives its host leaving: that needs host migration.
- Export and import in a browser: that needs a download path through `JavaScriptBridge`.
- The Steam SDK (order :119), and applying 0006 to the live project (the owner's).

#### Disagreements with the frame

- Order :120 says playing offline never loses progress. In a browser whose storage is not kept, that cannot hold: losing the files also loses the friends secret, so the cloud copy is out of reach too. The game says so through `load_note` instead of promising it.

### 2.7 A9 The menus (with the announcer, the screen bar, the Play.bat buttons and the polish checklist)

#### What exists

- Main menu: `column_rows` in `gravelight/ui/main_menu.gd:351-391` (main column :385-390, One Front :353-361, Extras with Stats and Challenges :374-377); `show_column` :394-457 sizes the links so nine rows fit (:416-419); `LINK_HINTS` :47-75; the shortcut flag :79, set by `Play.bat:9`.
- Masthead: the wordmark plus a `GAME_TITLE` line at `main_menu.gd:119-128`; the window title joins both names at :107; `config/name` is "GRAVELIGHT" (`project.godot:8`) while saves use the custom user dir (:11-13).
- Page frame: `MenuScreen` in `gravelight/ui/menu_screen.gd:41-147` (header :97-102, side :107-118, footer :132-136, key hints :137-139); the right stick scrolls every page (:166-182).
- `MenuKit`: `HINT_KEYS` `menu_kit.gd:1024-1025`, `primary` :800-820, `chip` :914-929, `one_line` :776-781, `empty_state` :981-998, `bar` :428-440.
- Shoulder-button tabs exist only in Challenges (`menu_challenges.gd:89-106`). The Store (`menu_store.gd:142-161`) and Friends (`menu_friends.gd:140-143`, :202) mark the open tab with "> " and ignore LB and RB.
- A stat bar that shows before and after exists only inside the bench (`armorers_bench_ui.gd:483-499`).
- `MenuModelView`: its own world and three shadowless lights (`menu_model_view.gd:48-94`); `show_weapon` :149-175 skips a rebuild on the same key (:151-154); a drag turns yaw only (:304-312).
- Progress is drawn in four places: the rank banner from `profile_save.gd:2132-2161` (guarded only by the phase, :2159) into `RankUpBanner` at layer 60 (`rank_up_banner.gd:9-11`, top 0.16 at :45-46); the medal feed row (`squad_feed.gd:95-99`); the citation slip (`citations.gd:85`); the After-Action lines (`after_action.gd:546-565`, capped by `after_action.json:19`).
- Calm signals exist: `RoundManager` state, alive and break_left (`round_manager.gd:5-22`, `remaining()` :441-442; a client mirrors state, to_spawn and alive but not break_left, `net_match.gd:1398-1404`); `GLVO.cinema_hold` (`vo_manager.gd:47`), `current_line` and `queued_count` (:455-467), the banter rule "break_left < 1.5" (:1705); `BossHud.has_bar` (`boss_hud.gd:203-204`); `Player.downed` (`player.gd:84`); the card toast (`coop_hud.gd:632-633`) drawn at the top centre (:647).
- UI sounds: nine `ui_` keys in `audio.json` (`ui_back` :3942 to `ui_rank_up` :4026) made by `gen_audio.py:2111-2132`; `ui_rank_up` doubles as a purchase sound (`menu_store.gd:614`, :1100; `menu_stats.gd:151`; `menu_muster.gd:297`); `docs/AUDIO_MIX.md` has no UI row (its last table is :182-204); the web build looks for menu sounds only in `res://ui`, `res://gravelight/ui` and one data file (`tools_src/web_pack_lists.gd:47-49`).
- Deep links and tools: `MenuLobby.consume_open_request` at `main_menu.gd:166`; `InviteToast` added once at :181 (layer 20, top right: `invite_toast.gd:13`, :116-122); the dev launcher's rows and spawner (`ui/dev_launcher.gd:104-116`, :351-360, :510-514); `FrontPractice.launch` (`front_practice.gd:30-39`); `QuestManager.debug_skipto` (`quest_manager.gd:1079-1086`).
- Screen tests: fit and pad reach for Co-op only (`test_u30_menus.gd:62-68`, :130-143, :147-169); `smoke_menus.gd:195` and `smoke_menus_pad.gd:340` open ten screens.

#### What is added

##### Data

- `data/gravelight/announce.json` (new). The top level and two kind rows:

```json
{"unseen_max": 64, "merge_s": 1.0, "badge_max": 9,
 "calm": {"break_left_s": 1.5, "since_down_s": 10.0, "since_round_end_s": 3.0},
 "banner": {"hold_s": 2.6, "fade_s": 0.5, "gap_s": 0.8, "per_break": 2, "layer": 13, "top": 0.16},
 "sound": {"min_gap_s": 0.5}, "toast": {"per_visit": 3, "show_s": 3.0, "sound": "ui_toast"},
 "kinds": {
  "weapon_level": {"tier": "B", "title": "{weapon}", "line": "Weapon level {n}", "icon": "progress_level",
   "sound": "ui_level", "place": "gunsmith", "tab": "levels", "merge": false, "draw": true, "report": false},
  "attachment_unlocked": {"tier": "C", "title": "{name} unlocked", "merged": "{count} attachments unlocked",
   "icon": "progress_unlock", "place": "gunsmith", "tab": "attachments", "merge": true, "draw": true, "report": true}}}
```

- Field rules: `tier` is A, B or C. A and B rows name a `sound`; C rows use `toast.sound`. `draw: false` means an existing path already draws it (the medal feed row, the citation slip), so the announcer adds only the sound and the "new" mark. `report: false` means the After-Action summary already lists it (rank, veteran level, challenge, weapon level, unlock). Every `{field}` comes from the caller's `data` and is a name, never an id. Tab ids belong to the page owner.
- The kinds. Owners emit them with `Announcer.note`; each kind keeps the emitting section's name and tier (R11), and this table is their union:

| Owner | Kinds (tier) |
|---|---|
| existing, routed by p6 | rank_up B, veteran_level B, medal A (draw false, own medal only), citation A (draw false), challenge_done A, cosmetic_unlocked C (place: Customize, under Extras) |
| p1 | best_run B, egg_best B, boss_first_defeat B |
| p3 | start_tonic A, loadout_unlock C (merge), classic_on B |
| p4 | note_openable B, sundry_used A, sundry_earned C (merge), sundry_shelf_full C, sundry_postcard C |
| p5 | weapon_level B, attachment_unlocked C (merge), camo_unlocked C (merge), wear_unlocked C, build_fitted A |
| p7 | vehicle_level C, vehicle_unlock C (merge), role_held A |
| p2 | cloud_restored C, rival_set C, rival_passed B, board_best C |
| lead (A8) | vow_kept C, vow_broken A, engraving_earned C |
| p8 | egg_reward B |

- `data/gravelight/ui.json`, beside `menu` (:69-74): `stage` (`max_px` [960, 600], `zoom` [0.7, 1.6], `pitch_deg` [-20, 35], `pad_turn` 2.4, `debounce_ms` 80, `preview_keep` 24) and `screens` (`sizes` [[1920, 1080], [1920, 1200], [2580, 1080]], `small_text` 18, `open_ms` 100, `list_ms` 50).
- `data/gravelight/squad_social.json:32`: `feed.events` gains "progress".
- `data/gravelight/audio.json`: six rows (see Sound and look). `data/gravelight/icons.json`: six `progress_*` icons in a new category "progress".
- `data/gravelight/objectives.json`: `quests.map00_radio.steps.<id>.title` for s1_notes and s2_tune (R10); without one the step page says "Step N".
- `GLSettings` default `progress_banners: true`, beside `squad_feed` (`settings.gd:171`).

##### Code

New files:
- `gravelight/progression/announcer.gd`, `class_name Announcer extends RefCounted`, all static, no autoload:
  - `note(kind: StringName, id: String, data := {})`: refuses an unknown kind and a repeat of (kind, id) in one match; notes nothing in practice (`ProfileSave.practice`, `profile_save.gd:37`).
  - `cfg()`, `row(kind)`, `pop_ready(calm: bool, now: float) -> Array`, `merged(queue: Array) -> Array`.
  - `is_calm(s: Dictionary, c: Dictionary) -> bool`, pure. Calm means: phase PLAYING; `cinema_hold` 0; no boss bar; not downed; 10 s since this player's last down; no story line playing or queued; 3 s since the round ended; no card toast; and either a BREAK with more than 1.5 s left or `to_spawn + alive` at 0.
  - `seen(kind, id)`, `is_new(kind, id)`, `unseen_count(place, tab := "")`. Entries live in p1's `unseen` block; past `unseen_max` the oldest go.
  - `match_list() -> PackedStringArray`, `end_match()` (tier B leftovers become C), `reset_match()`, `shown_log()` for smokes.
- `gravelight/ui/announce_layer.gd`, `AnnounceLayer extends CanvasLayer`, the in-match presenter:
  - `static attach(map)`, called after `SquadSocial.attach(self)` at `map_root.gd:221`.
  - `calm_snapshot() -> Dictionary` reads `round_manager.gd:9`, :15, :22 and :441; `player.gd:84`; `vo_manager.gd:47`, :455, :466 (`GROUP_STORY` :17); `BossHud.bars_up()`; `CoopHud.card_toast_showing()`.
  - A client times its own break from `GLBus.round_ended` (`event_bus.gd:8`) against `break_seconds.min` (`round_manager.gd:447`), because break_left is not mirrored.
  - Tier A: a row in `SquadSocial.of(tree).feed` (`squad_social.gd:63-64`, :75-78) as event "progress". With the feed off: the HUD slip through `GLBus.bonus_awarded`, kind &"progress", amount 0 (as `citations.gd:85` does; drawn by `hud.gd:725-745`).
  - Tier B: `RankUpBanner.show_on` when calm, with `progress_banners` and `ProfileSave.live_banner` (`profile_save.gd:62`) on. Otherwise it waits.
  - Connects `GLBus.match_started` (`event_bus.gd:6`) to `reset_match`, `player_downed` (:31) and `round_ended` (:8) to its clocks, and `game_over` (:10) to `end_match`.
- `gravelight/ui/menu_toast.gd`, `MenuToast extends CanvasLayer` (layer 19): `may_show()` as `invite_toast.gd:35-36`; waits while `InviteToast.current` (:16) is set; passive; marks an entry toasted, not seen.
- `gravelight/ui/menu_places.gd`, `MenuPlaces`: `PLACES` rows [id, label, column, page path]; `rows_of(column)` keeps the rows whose page exists; `page_of(id)`; `route(id)`. A7's row is `["vehicles", "Vehicles", "gear", "res://gravelight/ui/menu_vehicles.gd"]`.
- `gravelight/ui/menu_tabs.gd`, `MenuTabs extends HBoxContainer`: `select(id)`; `handle(event) -> bool` (Q and E by physical key, LB and RB, lifted from `menu_challenges.gd:89-106`); `set_count(id, n)`; signal `tab_changed(id)`.
- `gravelight/ui/menu_stat_bar.gd`, `MenuStatBar`: moved from `armorers_bench_ui.gd:483-499`; adds the value and a signed difference ("+4"). The bench keeps `class StatBar extends MenuStatBar`.
- `gravelight/ui/menu_slot_row.gd`, `MenuSlotRow extends Button`: states empty, filled, locked and new; one line through `MenuKit.one_line`.
- `gravelight/ui/menu_place.gd`, `MenuPlace extends MenuScreen`, the page skeleton: virtuals `tabs()`, `rows(tab)`, `build_row(r)`, `build_detail(r, panel)`, `empty_line(tab)`, `pick(r)`, `primary_action(r)`; fields `place_id`, `open_id` (deep link), `uses_stage`. It builds only the open tab. A focused or hovered row calls `Announcer.seen`.
- `gravelight/ui/u40_shortcuts.gd`, `U40Shortcuts`: `parse(args)`, `profile_args(kind)`, `egg_args(step)`, `spawn(args)` (the call of `dev_launcher.gd:510-514`; refused on the web; `dry_run` records instead), `consume(menu)`, `start_egg_step(tree, step)` (the shape of `front_practice.gd:30-39`, then `debug_skipto` four physics frames after `match_started`, as `front_practice.gd:55-56` waits).
- `gravelight/ui/menu_egg_steps.gd`, `MenuEggSteps extends MenuScreen`: one row per step of the quest file's `steps`, each with Start.

Changed files:
- `menu_screen.gd`: `stick_scrolls` checked at :167; a page's `tabs` gets shoulder and Q/E events first in `_unhandled_input` (:238-241).
- `menu_kit.gd`: `HINT_KEYS` (:1024-1025) gains turn (DRAG, R STICK), zoom (WHEEL, LT / RT) and alt (R, X); new `new_chip()`, `lock_chip(rule)`, `mark_new(c, kind, id)` and `link_badge(b, n)`, which is an internal child so `b.text` and `main_menu.link` (:498-504) are unchanged.
- `menu_model_view.gd`: `show_kit(weapon_id, kit, finish, cosmetics)` beside :149-175; `look_through(marker, fov)` and `look_back()`; `set_backdrop(n)`; `zoom(f)`, `pitch(rad)`, `pad_turn(x, y, delta)`; signal `swapped`; `_init` (:48-94) caps the size and drops MSAA when `GLSettings.is_compat()` (`settings.gd:599-602`); an 80 ms debounce; `MapPacks.pack_ready` (`map_packs.gd:14`) clears the key and rebuilds.
- `rank_up_banner.gd`: `show_on(root, title, line, sound := "ui_rank_up")` (:22-32); hold, fade, layer and top from data (:9-11, :45-46).
- `profile_save.gd:2158-2161`: `_banner` notes `rank_up` or `veteran_level` instead of drawing.
- The other existing kinds are noted at their source: `challenge_done` in `_complete_challenge` (`profile_save.gd:1193-1202`), `cosmetic_unlocked` in `_grant_unlock` (:730-735), `citation` in `Citations.award` after the save (`citations.gd:84`), and your own `medal` from `ProfileSave.medal_awarded` (`profile_save.gd:51`) inside AnnounceLayer.
- `boss_hud.gd`: joins the group "boss_hud" in `_init` (:25-27); `bars_up()` counts rows not struck. `coop_hud.gd`: `card_toast_showing()` returns `_toast.showing()` (:42, :632-633).
- `after_action.gd:555-557`: the local column adds `Announcer.match_list()`; "+N more" becomes "+N more in the menus" (:565).
- `main_menu.gd`: the rows and hints below; the title at :107; the line at :122-128 and its place in :134 go; `U40Shortcuts.consume` after :166-168; `add_child(MenuToast.new())` after :181; `link_badge` on each link in :440-452.
- `menu_store.gd`: tabs on `MenuTabs` (:142-161); a shelf with nothing in it gets no tab (:147, :232-236); `ui_purchase` at :614 and :1100, as in `menu_stats.gd:151` and `menu_muster.gd:297`.
- `menu_challenges.gd:28-106` moves onto `MenuTabs` with the same keys and `last_tab`.
- `menu_settings.gd:201`: the switch "Progress banners in a match" under the squad feed switch.
- `tools_src/web_pack_lists.gd`: `MENU_SCRIPT_DIRS` (:47) adds `res://gravelight/progression`; `MENU_SOUND_DATA` (:48) adds `announce.json`.
- `ui/dev_launcher.gd`: `U40_BUTTONS`, `_add_u40_buttons` and `_press_u40` after the U27 block (:257-258). `project.godot:8`: `config/name="CLAUDE ZOMBIES"`.

##### UI

| Column | Rows (the web drops Quit) |
|---|---|
| main | Play, Gear, Challenges, Service Record, Friends, Store, Extras, Settings, Quit |
| play | Solo, Co-op, Campaign, Back (unchanged) |
| gear | Loadouts, Gunsmith, Perks, Consumables, Vehicles, Back |
| extras | Customize, Collection, Cutscenes, Characters, Credits, Shooting Range, Back |
| One Front | today's eight rows, with "Service Record tests" after "Air travel test" |
| Service Record tests | Gunsmith, Service record, Max-level test profile, New-player test profile, First map Easter egg - step select, Back |

- Reach: Play, Challenges, Service Record, Friends and the Store take one accept or click; the five Gear places take two.
- New hint lines: Gear "Loadouts, the Gunsmith, Perks, Consumables and Vehicles: what you take into a match."; Service Record "Your rank, records, best runs, medals and the history of your guns."; Service Record tests "Developer tools: the Gunsmith, the Service Record, two test profiles and the first map's Easter egg steps."; the profile rows "Opens a second window on a generated test profile. Your own profile is not touched."; step select "Start the first map at a chosen Easter egg step, as practice, on the new-player test profile." The verb at :50 becomes "Practise".
- Counts: a link shows the unseen entries behind it ("GEAR 3"), a tab shows its own, and a row shows a NEW chip until it is focused or hovered.
- Page skeleton: tabs in the header, the list on the left, the detail and the stage on the right, one primary in the footer, and key hints for the device in hand.
  - Mouse: click a tab or a row; drag to turn; the wheel zooms.
  - Pad: the D-pad moves, A picks, B goes back, LB and RB change tab, the right stick turns the stage (the list then follows focus), LT and RT zoom, X is the second action.
- Menu toast: top right, "NEW  Gunsmith: 5 attachments unlocked", 3 s, three a visit, never over an invite, never takes focus.
- In a match: tier A is a feed row with your card; tier B is today's banner in the top band, under the subtitles and the pause page. Nothing sits in the middle third.
- Settings > Gameplay: "Progress banners in a match", on. Off sends tier B to the report and the marks.
- Step select: one row per step ("1  Find the three radio notes") with Start; Back returns to the tests column.

##### Sound and look

| Key | Played at | Made from (gen_audio helpers) | Target vs a footstep |
|---|---|---|---|
| ui_level | weapon level (tier B) | music_box rising third, bell tail | +2 dB |
| ui_unlock | unlock rows and merged bursts | mech_click latch, short bell | 0 dB |
| ui_medal | own medal, best run | stamp thump, bell | -2 dB |
| ui_purchase | Store purchase, Deployment claim, token use | stamp, soft organ | -2 dB |
| ui_toast | menu toast | paper slide, one tick | -6 dB |
| ui_glance | small tier A rows (sundry, citation) | felt mech_click | -8 dB |

- `gravelight/tools_src/gen_audio_u40_ui.py` imports `gen_audio as A` (the pattern of `gen_audio_u25_brass.py:26-35`) and writes OGG through `emit_ogg` (as `gen_audio_jet.py:68`) into `gravelight/audio/sfx/ui/u40/`, with `SOURCE.txt` and `LICENSE.txt` (our own synthesis, owned, as the header of `gen_audio.py:1-25` says).
- `gravelight/tools_src/u40_sound_levels.py [--apply]`: the method of `u25_sound_levels.py` against the footstep (-33.0 LUFS), within 1 dB. `ui_rank_up` and `ui_challenge` are measured as anchors and not moved; `ui_level` stays under `ui_rank_up`.
- `docs/AUDIO_MIX.md` gains "UPDATE 40: UI and progress sounds" with this table and the rule: one progress sound per 0.5 s, the SFX bus, never the stinger channel, no voice.
- Six icons, `assets/ours/ui/icons/progress_{rank,level,unlock,medal,record,friend}.svg`, drawn by hand in the set's line weight. The folder already has `LICENSE.txt` and `SOURCE.txt`; rerun `tools/assets_manifest.py`.
- Chips: NEW in `GOLD`; a lock in `DIM` with the rule in words ("Rank 12"). No new fonts. Colour is never the only sign.

#### Numbers

The rows are in section 4.

#### Tests and smokes

- `gravelight/tests/unit/test_u40_announcer.gd`: the table loads; every kind has a tier, a known place, placeholders the caller fills, and (for A and B) a sound that `AudioDirector.has_sound` knows; an unknown kind is refused; (kind, id) twice is one entry; bursts merge inside `merge_s`; tier A shows at once; tier B waits on each calm rule in turn (break time, `to_spawn + alive`, down, 10 s, boss bar, cinema hold, story line, card toast); the client's break clock; leftovers become C at `end_match`; unseen entries persist, trim at 64 and clear on `seen`; practice notes nothing; the sound gap holds; reduce motion still shows and plays; the banner layer is under the pause page (`pause_menu.gd:72`) and the subtitles (`subtitles.gd:30`) and its rect misses the middle third; a scan of `Announcer.note(` call sites finds no id passed as display text.
- `gravelight/tests/unit/test_u40_widgets.gd`: `MenuTabs` (Q/E, LB/RB, counts, wrap); `MenuStatBar` (value, "+4", lower is better); `MenuSlotRow` states; `link_badge` leaves `text` alone; the `MenuModelView` clamps and size cap; `MenuPlaces` routes; `U40Shortcuts.parse` and both args lists.
- `gravelight/tests/unit/test_u40_menu_toast.gd`: three a visit; never with an invite; never in a match; toasted is not seen.
- `gravelight/tests/unit/test_u40_screens.gd`, with `gravelight/tests/unit/screen_bar.gd` holding the stage, fit and reach helpers of `test_u30_menus.gd:62-68` and :130-169 as static functions. `PAGES` lists the ten places and every page another part adds. For each page and each tab:
  - S0 the place map: every place within two accepts; no "gravelight" on the main menu; the window title is `GAME_MODE_NAME`.
  - S1 inside its parent. S2 nothing wider than its box. S3 at the three sizes and at Small text 18.
  - S4 every control reached with the D-pad from the start focus. S5 Back closes and the focus returns to the link.
  - S6 draws with p1's empty and maximum profiles, in memory, on a `_test_` path.
  - S7 the longest name in each data table on its row does not clip.
  - S8 opens inside 100 ms (a list in 50 ms), the median of five after one warm open.
  - S9 no "Gravelight", "coming soon", "TODO", "(place kept)" or "placeholder". S10 no snake_case id in a label.
  - S11 the hints are honest: "tab" means RB changes the tab, "turn" means the stick turns the stage.
  - S12 at most one primary. S13 NEW chips sit on the seeded rows and clear on focus. S14 every focusable control takes a click.
- Smokes, each a `.gd` and `.tscn` in `gravelight/tools_src/` (run_smokes.sh passes no user arguments), with a RESULT line, `quit(1)` on any failure and a `_qa_` profile:
  - `smoke_u40_menus`: the mouse only, through `Viewport.push_input`: each place in two clicks, its page class, Back by click; seeded unseen entries show counts that clear.
  - `smoke_u40_menus_pad`: joypad events (the `_pad` and `_stick` helpers of `smoke_menus_pad.gd:46-63`): each place, every tab by LB and RB, the stage turns while the list holds still, B returns the focus.
  - `smoke_u40_buttons`: sets `_shortcuts` before `add_child` (as `smoke_front_shortcuts.gd:31-33`); the new row at index 6; the five labels; Gunsmith and Service record open their pages; `dry_run` records the spawn args, so no window opens; the step page lists the quest file's steps; one in-process Map 0 start at `s2_tune` on a `_qa_` profile ends with `s1_notes` complete; the real profile's modified time is unchanged; `DevLauncher.U40_BUTTONS` matches.
- `smoke_launcher.gd`: a U40 block after :171-178 (the five labels; every args list parses).
- Polish pass checklist (T-519). The owner's text, pasted from UPDATE 41 section 2, is the bar:

> Go through everything UPDATE 39 and UPDATE 40 added and bring it up to the standard of the best parts of the game.
> The bell bosses: arrival, sound, animation blending, hit reactions, readability of attacks and weak points, deaths.
> Each one should be frightening and fair. The new models: bosses, perk machines, attachments, tanks. Check scale,
> materials, LODs, clipping and how they look next to the older models. Capture each in the gallery scene. The joined
> map: lighting, landmarks, sight lines, dead space, pacing of the walk between the halves, door prices, where the
> horde comes from. Air and rail travel: boarding, the ride, landing, camera, controls on mouse and on controller, what
> bots do. The tanks: warnings, fairness, how the fight ends. The menus: gunsmith, loadouts, perks, consumables,
> service record, friends. Check every screen for alignment, wording, empty states, long names, controller navigation
> and loading times. Feedback: every unlock, level-up, medal and stat has a clear sound and visual, and none of them
> gets in the way during a fight. Audio mix against docs/AUDIO_MIX.md. Voice lines never talk over each other.
> Player-visible text: spelling, consistent names, no leftover "Gravelight" and no placeholder strings.

| Area | Check | How | Done when |
|---|---|---|---|
| Every menu page | S1 to S14 | add the older pages to `PAGES` | all pass; "(coming soon)" gone from `menu_customize.gd:35` |
| Feedback | every kind fires once | the announcer log in `smoke_u40_menus` and one scripted match | a row or banner, a sound and a mark for every kind, tier C included, and none during a fight |
| Audio mix | every sound key UPDATE 39 and 40 added, not only ui_ keys | `u40_sound_levels.py` over those keys | within 1 dB of `AUDIO_MIX.md` |
| Player-visible text | Gravelight, placeholders, US spellings, raw ids | S9, S10 and a scan of data text | none left; leftovers listed in `docs/u36/GRAVELIGHT_LEFTOVERS.md` |
| UPDATE 39 additions (bell bosses, joined map, air and rail travel, tanks) | text, HUD overlap, the banner clear of the boss bar | headless probes; one WSL capture at a time | no overlap, no raw ids |
| Models (U39 and U40: bosses, perk machines, attachments, tanks) | scale, materials, triangles, LODs, clipping beside an older model | the gallery scene, one capture per model | every model captured and passed |
| Bell bosses (U39) | arrival, sound, animation blending, hit reactions, readable attacks and weak points, deaths; frightening and fair | each boss smoke plus one WSL capture per boss (arrival, a telegraphed attack, a hit reaction, the death) | each passes, or its gap is in NEEDS_DEVIN.md |
| Joined map (U39) | lighting, landmarks, sight lines, dead space, walk pacing between the halves, door prices, horde sources | a timed bot walk between the halves, door prices against economy.json, a spawn-source census, WSL captures at each landmark | each checked and logged |
| Air and rail travel (U39) | boarding, ride, landing, camera, mouse and pad controls, what bots do | the travel smokes plus a pad-input smoke and a bot-boarding smoke | all pass |
| Tanks (U39) | warnings, fairness, how the fight ends | the tank smokes, with the warning lead time measured | every attack warns before it hurts; every fight ends cleanly |
| Voice | no two lines heard at once | a GLVO log over one scripted egg run and one match | no overlap, or each one listed and fixed |

#### Pinned tests and fixtures that change on purpose

| File:line | What changes | Why | In |
|---|---|---|---|
| `test_menu_rework.gd:7-8` | "Service Record" leaves `OLD_WORDS` | the frame names the place | A5 (p1) |
| `test_player_card.gd:85` | "Service Record" leaves the banned names | the same | A5 (p1) |
| `test_menu_rework.gd:80` | MenuStats "Service Record"; MenuMuster "Loadouts" | titles move with their page | A5, A1 |
| `test_menu_rework.gd:94` | also walks "gear" and "Service Record tests" | every new link needs a hint line | A9 |
| `test_menu_rework.gd:101`, :103 | focuses "Service Record", not "Loadout" | Loadout leaves the main column | A9 |
| `test_menu_scene.gd:152-154` | the new main and extras lists, plus a gear list | the regroup | A9; A7 adds VEHICLES |
| `smoke_menus.gd:166-168`, :175-178 | Loadouts through Gear, Collection through Extras, Service Record and Challenges from main; the count at :195 stays 10 | the regroup | A9 |
| `smoke_menus_pad.gd:273-274`, :317-331 | the same routes; the stick scroll check stays on the Service Record | the regroup | A9 |
| `test_game_mode_name.gd:12` | `config/name` equals `GAME_MODE_NAME` | the masthead call | A9 |
| `smoke_launcher.gd:171-178` | a U40 block follows | the mirror | A9 |

Unchanged on purpose: `smoke_front_shortcuts.gd:40-42` (rows 2 and 3 keep their place); `test_core.gd:6` (GAME_TITLE stays); `test_menu_dread.gd:117`, :121 (Masthead and Tagline stay); `test_progression_u22.gd:478-491` (the three-argument `show_on` still works); `test_citations.gd:33-35` (the citation slip stays); `test_u30_menus.gd:267-279` (the default hints).

#### Calls made here (logged as T-540)

- Main column Play, Gear, Challenges, Service Record, Friends, Store, Extras, Settings, Quit: nine rows fit (`main_menu.gd:416-419`) and every place is within two accepts.
- The group is called "Gear": a plain word, not another game's menu name, and its hint names the five places.
- Customize and Collection move to Extras; Stats and Challenges leave it: room for the ten places.
- A place shows only when its page script exists: Vehicles (A7) lands after A9 and needs no menu edit.
- Titles move with their page (A5 Service Record, A1 Loadouts): no section ships a page that a pinned test still calls by its old title.
- Masthead: the "GRAVELIGHT" line goes, the window title and `config/name` become CLAUDE ZOMBIES, `GAME_TITLE` stays internal: players never see the old name, and saves stay put through the custom user dir (`project.godot:11-13`).
- The announcer is a static class, not an autoload: no new autoload; its state lives in the profile and a static match queue.
- Tier B reuses `RankUpBanner` at layer 13 from data: one banner look; layer 60 drew over the pause page (`pause_menu.gd:72`).
- A client keeps its own break clock: break_left is not mirrored (`net_match.gd:1398-1404`), and this needs no net change.
- Calm also waits for the card toast: both draw at the top centre (`coop_hud.gd:647`, `rank_up_banner.gd:45-46`).
- Tier A uses the squad feed, with the HUD slip when the feed is off: both exist, so nothing new sits on the HUD.
- Medal rows and citation slips keep their own paths (`draw: false`): no double rows, and `test_citations.gd` stays as it is.
- Kinds the summary already lists carry `report: false`: no double lines in the After-Action Report.
- No voice for progress: it is not story, and the frame keeps voice to the GLVO queue.
- Practice notes nothing: `ProfileSave.practice` already means no progress.
- The five buttons sit behind one "Service Record tests" row at index 6: thirteen rows overflow the column (COL_Y 372, FOOT_UP 78 at `main_menu.gd:26`, :34), and index 6 keeps `smoke_front_shortcuts.gd:40-42` valid.
- Test profiles and step select open a second window: the owner's window and profile are never swapped at runtime.
- Step select runs Easter Egg Mode "sparse" on the new-player test profile: practice, no progress (`egg_mode.gd:15-16`).
- Step names come from a `title` in objectives.json, else "Step N": S10 bans raw ids.
- An empty Store shelf gets no tab, in place of "Weapons: coming soon" (`menu_store.gd:233`): S9 bans placeholder text.
- Menu files stay in `gravelight/ui` and `progression/` joins the web menu scan: the web pack finds menu sounds only in scanned folders (`web_pack_lists.gd:47-48`).
- Purchases, claims and tokens play `ui_purchase`: a rank-up sound for a purchase misreports progress.
- `MenuStatBar` shows a number and a signed difference: colour is never the only sign.
- On a stage page the right stick turns the stage and focus scrolls the list: one meaning per stick per page.
- `screen_bar.gd` is new and `test_u30_menus.gd` keeps its own helpers: no churn in a pinned test.

#### Build order inside the section

1. A5, with p1 (the core). `data/gravelight/announce.json`; `gravelight/progression/announcer.gd`; `MenuKit.new_chip` and `mark_new`; `menu_tabs.gd`, `menu_place.gd`, `menu_places.gd`; the `menu_screen.gd` tabs hook and `stick_scrolls`; `after_action.gd:555-557` and :565; `screen_bar.gd` and `test_u40_screens.gd` with the Service Record row; `test_u40_announcer.gd` (core cases).
2. A1, with p3 (in a match). `announce_layer.gd` and the `map_root.gd:221` hook; `rank_up_banner.gd`; the `profile_save.gd:2158-2161` route; `squad_social.json:32`; `boss_hud.gd` and `coop_hud.gd` helpers; the setting (`settings.gd:171`, `menu_settings.gd:201`); `gen_audio_u40_ui.py`, `u40_sound_levels.py`, the six `audio.json` rows, `sfx/ui/u40/` with SOURCE and LICENSE, the AUDIO_MIX section; the six icons; `menu_slot_row.gd`, `lock_chip`, the new `HINT_KEYS`; the calm and layer cases of `test_u40_announcer.gd`; `test_u40_widgets.gd`.
3. A2, with p5 (the stage). `menu_model_view.gd`; `menu_stat_bar.gd` and the bench subclass; the `ui.json` `stage` and `screens` blocks; the clamp cases in `test_u40_widgets.gd`.
4. A9 (the menus). `menu_places.gd` rows; `main_menu.gd` (columns, hints, masthead, badges, toast); `project.godot:8`; `menu_toast.gd` and its test; Store and Challenges on `MenuTabs`, the empty shelf, `ui_purchase` (`menu_store.gd`, `menu_stats.gd:151`, `menu_muster.gd:297`); `web_pack_lists.gd:47-48`; every page row in `test_u40_screens.gd`; the pinned updates above; `docs/u36/GRAVELIGHT_LEFTOVERS.md`.
5. A9 (the buttons). `u40_shortcuts.gd`, `menu_egg_steps.gd`, the objectives.json titles, the One Front row and its column, `dev_launcher.gd` rows, the `smoke_launcher.gd` block, the comment at `Play.bat:1-5` (the launch line :9 is unchanged).
6. A9 (proof and words). `smoke_u40_menus`, `smoke_u40_menus_pad`, `smoke_u40_buttons`. `docs/u40/wiki.md` outline: the ten places and where each sits; one short section per place, written by its owner at merge; how progress is announced (tiers, calm, marks, the setting); Classic Rules (what turns off, what still records); mouse and pad controls; the Play.bat tools; nothing costs money and nothing is random for pay; the trailer's launcher feed item.
7. T-519 (the polish pass): the checklist above, after Part B.

#### Not built in this order, and why

- Store weapons: U40 adds none, so the shelf stays hidden rather than promised.
- Clicking a menu toast to jump to its place: toasts stay passive so they never steal focus from a pad; the link counts already lead there.
- Voice lines for progress: see the calls.
- Rendered captures of every page: optional, one WSL render at a time, in the polish pass.

#### Disagreements with the frame

- The frame puts the five buttons in the shortcut column itself. Thirteen rows do not fit above the key hints, so one row there opens them.
- The task places new code under `gravelight/progression/`. The announcer core goes there; the menu pages and widgets stay in `gravelight/ui/` next to `MenuScreen` and `MenuKit`, and the web scan gains `progression/` so pages placed there by other parts still get their sounds.
- The frame finishes "new" marks in A9. The chip and `mark_new` land in A5 so every page built in A1 to A6 marks its rows from the start; A9 adds the toasts and the link and tab counts.

### 2.8 A7 Vehicle loadouts (with crew roles)

#### What exists

- JetMods makes one module per table named in `TABLES` (`gravelight/world/jet/jet_mods.gd:25`), sets `flight.mods`, then runs every `jet_start` in that order (`:28-55`).
- JetFlight reads its tables once. `_fc`, `_cc`, `_bc` are references into GLData's `jet` table (`jet_flight.gd:209-213`); `fm` comes from `JetRules.cfg` and `JetAssist.apply` (`:220-224`); `ammo` and `bombs` from `_cc`, `_bc` (`:226-227`). The HUD exists before `JetMods.attach` (`:279-284`). Module input runs before the airframe steps (`:342`, `:345-353`), module step at `:381`.
- `JetAssist.apply` rebuilds `fm` from the global table (`jet_assist.gd:114-126`). `cfg_for` caches by table hash and its level overrides touch only engine start, fuel burn, g limit and hurt switches (`:146-170`, `jet_assist.json` "model"). It runs mid-flight from the cockpit key (`jet_assist.gd:188-192` via `jet_assist_mod.gd:36-40`), the escorts (`front_wing.gd:106`, `:207`) and bot mode (`player_bot.gd:367`, `:404`).
- Copies kept past the start: JetWeapons `wc` and `_rocket_load` (`jet_weapons.gd:68-71`), refilled by `rearm()` and `take_load()` from `wc` and `flight._cc`, `_bc` (`:204-211`, `:298-301`); JetBombsight `bombs_c` (`jet_bombsight.gd:59`); JetGunnery `cc` (`jet_gunnery.gd:56`); JetBotPilot `_cannon`, `_bombs_cfg` (`jet_bot_pilot.gd:92-93`), read only for `range_m` and `drag` (`:535`, `:578`). Zero Irrlicht reads as "out, go rearm" (`jet_weapons.gd:269-272`, `:285-287`).
- JetDamage splits `health.max` over seven parts from the table it is given (`jet_damage.gd:27-54`); every hit goes through `hit()` (`:107-119`). The HUD's health reads the global `health.max` (`jet_flight.gd:1616`).
- A tailing Nachtmahr (`St.TAIL`, `nachtmahr.gd:331-349`) is sent off by the public `begin_break()` (`:448-456`). Nothing tails on Easy (`jet.json:281`). TotenvogelJetMod adds 2 Irrlicht (`totenvogel_jet_mod.gd:28-46`) and refunds fuel with a hard cap of 100 (`:54-59`).
- ShermanTank holds `cfg`, `acfg`, `dcfg` from the event's dictionaries (`sherman_tank.gd:37-39`, `:340-346`; `sherman_event.gd:319`, `:337`). Swipes `:591-601`; bail and lockout `:607-624`; the 75 mm and its hostile-armour call `:794-819`; board and exit run on every machine (`:998-1019`, `:1040-1068`, `:1071-1114`); the driver's reload `:1438-1441`. Its kills go to player 0, so no Scrip (`:778`, `:818`, `:1522`, `:1544`).
- The Courier has four gun seats (`front_bomber.json:12-17`). A seat is the boarding order (`front_bomber.gd:242-245`, `:252-271`); its state is a match flag (`:112-115`). Its kills use the player gun id `m1919` (`front_bomber_guns.gd:103`), which ProfileSave counts as that gun's kills (`profile_save.gd:1543-1550`).
- Match flags ride the 5 Hz state (`net_match.gd:1022`); a client takes a dictionary flag without the flag signal (`:1382-1388`, `:1454-1460`). Kits are cleaned on the host (`muster.gd:198-210`, `:302-309`, refused in a match at `net.gd:1356-1363`) and read by `Muster.begin_match` (`muster.gd:316-329`) at `map_root.gd:179`.
- Things to poll: the hub's `flights` by pid (`jet_hub.gd:17`, filled at `:172-185`), `JetFollower.paid` (`:495`) and its model (`:510`); groups `sherman` (`sherman_tank.gd:142`), `front_bomber` (`front_bomber.gd:30`), `horses` (`horse.gd:112`), `motorcycles` (`motorcycle.gd:113`). The Krad's ram kill has weapon id `""` (`motorcycle.gd:754`), which effects treat as "no weapon" (`gore_fx.gd:387`).
- Ho229Model has anchors `Hardpoint_L/_R`, `TailCentre` (`ho229_model.gd:32-33`, `part()` at `:150-151`) and racks under them (`tools_src/blender/world/ho229.py:728-736`, `:1577-1578`). `lod_triangles()` counts every mesh under the model (`ho229_model.gd:534-549`).
- `front_metal.export_lods` builds three LOD files under budget (default 3,000 / 1,500 / 600) and leaves SOURCE and LICENSE to the generator (`tools_src/blender/front_metal.py:202-235`). Reusable sounds exist: `war_flare_pop` (`audio.json:4125`), `jet_gear_thunk`, `sherman_clang`.

#### What is added

##### Data

`data/gravelight/vehicle_loadouts.json`, new, `_doc` in every block. Added to `GLData.TABLES` (`gravelight/autoload/data.gd:6`) and last in `JetMods.TABLES` (`jet_mods.gd:25`).

| Key | What it holds | Example |
|---|---|---|
| `jet_mod` | the module, or `""` to switch it off (the T-380 caution) | `"res://gravelight/progression/jet_loadout_mod.gd"` |
| `jet.slots` | slot ids in page order | `["guns","rails","bombs","tanks","flares","armour"]` |
| `jet.weight` | budget and curves | `{"min":-10,"max":12,"per_w":0.01,"roll_per_w":0.012,"thrust_mult":[0.88,1.1],"roll_mult":[0.86,1.12],"cd0_add":[-0.004,0.008]}` |
| `jet.allowed` | the only keys a row may set | `{"cannon":["ammo","rpm","damage_frac","damage_min","demon_damage","spread_deg"],"bombs":["count","radius","damage_frac","damage_min"],"missile":["count"],"rocket":["count"]}` |
| `jet.rows[]` | id, slot, name, text, unlock, `w` (load), `cd0`, then `jet`, `weapons`, `tanks`, `flares` or `plate` | `{"id":"gun_heavy","slot":"guns","name":"Heavy rounds","unlock":6,"w":2,"cd0":0.0,"jet":{"cannon":{"ammo":240,"rpm":600,"damage_frac":0.8,"damage_min":200,"demon_damage":90,"spread_deg":0.5}}}` |
| | | `{"id":"rails_hunter","slot":"rails","name":"Six Irrlicht","unlock":4,"w":-1,"cd0":0.0,"weapons":{"missile":{"count":6},"rocket":{"count":0}}}` |
| | | `{"id":"tanks_pair","slot":"tanks","name":"Wing tanks","unlock":5,"w":5,"cd0":0.004,"tanks":{"fuel":45}}` |
| | | `{"id":"flares_box","slot":"flares","name":"Flare box","unlock":3,"w":1,"flares":{"count":6,"range_m":120,"tail_s":0.4,"gap_s":2.0,"burn_s":3.0}}` |
| | | `{"id":"armour_plate","slot":"armour","name":"Engine plating","unlock":9,"w":6,"plate":{"engine_l":0.7,"engine_r":0.7,"controls":0.7}}` |
| `sherman.slots`, `sherman.rows[]` | as the jet; `assist` and `drive` overrides, `swipe_mult` | `{"id":"shell_ap","slot":"shell","name":"Armour piercing","unlock":5,"assist":{"gun_radius":3.0,"gun_inner_m":1.0,"gun_damage_frac":1.3,"gun_damage_edge_frac":0.3,"armour_mult":2.0}}` |
| `sherman.caps` | floors a row may not pass | `{"swipe_mult_min":0.5,"reload_min_s":4.5,"lockout_min_s":10.0,"speed_mult_min":0.85}` |
| `xp.<vehicle>` | sources, caps, curve (jet, sherman, courier, horse, krad) | `"jet":{"step":400,"cap":10,"per_10s":2,"time_cap":120,"kill":5,"demon":10,"fight_cap":300,"home":100,"home_min_s":60,"match_cap":1500}` |
| `xp.role` | the held-role share | `{"bonus_frac":0.25,"match_cap":150,"roles":["pilot","driver","gunner"]}` |
| `weapon_map` | kill id to vehicle | `{"jet_cannon":"jet","jet_bomb":"jet","jet_missile":"jet","jet_rocket":"jet","jet_crash":"jet","sherman_75":"sherman","sherman_mg":"sherman","sherman_tracks":"sherman","courier_gun":"courier"}` |
| `art` | parts per row, anchor or point, LOD metres | `"jet":{"lod_m":[70,260],"bombs_six":[{"part":"bomb_rack_small","at":"Hardpoint_L"},{"part":"bomb_rack_small","at":"Hardpoint_R"}]}` |
| `page` | stat bars and the fixed lines | `{"jet_bars":["top_speed","climb","stall","roll","endurance","toughness"]}` |

`data/gravelight/vehicle_bots.json` gains `"loadout": {"jet": {"guns":"gun_mixed","rails":"rails_hunter","bombs":"bombs_six","tanks":"tanks_none","flares":"flares_box","armour":"armour_none"}, "sherman": {"shell":"shell_he","armour":"armour_skirts","crew":"crew_loader"}}` with a `_doc`. No edit to jet.json, jet_weapons.json, sherman.json or front_bomber.json.

Profile block `vehicles` (p1 registers it; shaper `VehicleLoadout.shape_block(raw: Variant) -> Dictionary`, the R21 form; merge `VehicleLoadout.merge_block`, through SyncMerge's `block` kind, R22):

```json
{"v": 1,
 "xp": {"jet": 0, "sherman": 0, "courier": 0, "horse": 0, "krad": 0},
 "pick": {"jet": {"guns": "gun_mixed", "rails": "rails_mixed", "bombs": "bombs_six", "tanks": "tanks_none", "flares": "flares_none", "armour": "armour_none"},
          "sherman": {"shell": "shell_he", "armour": "armour_none", "crew": "crew_none"}},
 "seen": {"jet": 1, "sherman": 1}}
```

- `xp` only grows; a level is read from it. `seen` is the highest level whose unlocks the page has shown (the "new" mark). No spendable lives here, so no earned and used pair.
- The shaper drops unknown keys, clamps each XP to its cap's total, puts the stock id in any slot whose id is unknown or in the wrong slot, and sets `v`. Merge: the larger XP and `seen`, the local picks.
- Maximum: every vehicle at its level cap (jet 18,000, Sherman 2,500, Courier 2,000, horse 1,500, Krad 1,500 XP), every row unlocked, each slot holding its longest id, `seen` at the cap. About 420 bytes; the test holds it under 512.

##### Code

New (R24: the Node classes below go under `gravelight/world/`, `vehicle_loadout.gd` stays in `gravelight/progression/`):

| File | Functions |
|---|---|
| `vehicle_loadout.gd` (VehicleLoadout, static, pure) | `rows(veh)`, `stock(veh)`, `bot_pick(veh)` (the `vehicle_bots.json` preset, or `stock(veh)` when `not ServiceRules.bonuses_on()`), `flag_pick(pid, veh)` |
| | `resolve(veh, pick, level, on) -> {slot: row}`: stock when `on` is false, and slot by slot for an unknown id, a wrong slot, a locked row, or a load outside the budget |
| | `load_of(rows)`; `jet_tables(rows) -> {jet, weapons}`: deep copies with the rows laid on, then `engine.thrust_static` and `aero.wing_k` x clamp(1/(1+0.01 W)), `handling.roll_peak_deg` x clamp(1/(1+0.012 W)), `aero.cd0` + clamp(sum of `cd0`) |
| | `jet_stats(rows)` and `sherman_stats(rows)` for the page; `sherman_cfgs(rows, acfg, dcfg) -> {acfg, dcfg, swipe_mult}` (copies) |
| | `pack(veh, pick) -> int` (3 bits a slot, row order within the slot), `unpack(veh, v)`; `claim(prof) -> Dictionary` (the `vehicles` block as the kit key `veh`); `clean_claim(raw)` |
| | `level_of(veh, xp)`, `xp_at(veh, level)`, `unlocks(veh, level)`; `shape_block(raw)`, `merge_block(a, b)` |
| | `begin_match(online)`: host and solo; asks `ServiceRules.bonuses_on()`; writes the flag |
| `jet_loadout_mod.gd` (JetLoadoutMod extends Node) | `jet_start(f)`: bot pilot reads `bot_pick` (stock under Classic), a human `flag_pick`; stock returns at once. Else: `f._cc`, `f._bc` become the merged copies; `f.fm = JetAssist.cfg_for(f.assist_level, jet)`; `f.ammo`, `f.bombs`; `f.guns().cc`; on `JetMods.find(f, &"JetWeapons")`: `wc`, `_rocket_load`, `rearm()` (keeps `missile_bonus`), `sight.bombs_c`; plating: `f.damage = JetPlatedDamage.new(jet, plate)`; hangs the stores; adds its line to `f.hud` |
| | `jet_input(f, inp, d)`: when `f.fm` is not its own Cfg, `cfg_for(f.assist_level, jet)` again (catches all five `apply` callers before the airframe steps) |
| | `jet_step(f, inp, d)`: the tanks give back the fuel burnt since the last step; the flare dispenser; hides spent stores; refills flares when `JetWeapons.passes` grows |
| | `jet_end(f, landed)`: the pilot's own record keys (landings, crashes, bails, flares) through `ProfileSave.note_own` (R23) |
| `jet_plated_damage.gd` (JetPlatedDamage extends JetDamage) | `hit(amount, part)`: `super.hit(amount * plate.get(part, 1.0), part)`; fire burns through `_take` and is not softened |
| `sherman_loadout.gd` (ShermanLoadout, static) | `on_board(tank, p)`: keeps the event's dictionaries in meta (only when no meta is set), sets `tank.acfg`, `tank.dcfg` to `sherman_cfgs`, fits the kit; a bot driver's rows come from `bot_pick`; `on_leave(tank)`: puts them back, takes the kit off; `swipe_mult(tank)`: the row's value while driven and not `attackable`, else 1.0 |
| `vehicle_stores.gd` (VehicleStores, static) | `hang_jet(model, holder, rows)`: each part's three LOD scenes under `holder/Stores` (top level), moved by a RemoteTransform3D under `model.part(anchor)`; none on a model without `part()` |
| | `fit_sherman(tank, rows)` under `tank.body`; `lod(node, lod_m)`; `clear(holder)` |
| `vehicle_service.gd` (VehicleService extends Node, `attach(map)`) | every peer: hangs stores on new JetFollowers. Host: polls every 0.5 s, listens to `GLBus.enemy_killed`, feeds p1's ledger, tracks role runs, works out `xp_seen` at the match end. Every machine: adds its own XP to the block, sends the notes |
| `gravelight/ui/menu_vehicles.gd` (MenuVehicles extends MenuPlace; a page, so under `gravelight/ui/`) | the page below |

Changed lines (every one opened in this run):

| File:line | Change |
|---|---|
| `gravelight/world/jet/jet_mods.gd:25` | append `"vehicle_loadouts"` |
| `gravelight/autoload/data.gd:6` | add `"vehicle_loadouts"` to `TABLES` |
| `gravelight/maps/map_root.gd:179` | after it: `VehicleLoadout.begin_match(_online)` |
| `gravelight/maps/map_root.gd:255` | after it: `VehicleService.attach(self)` |
| `gravelight/world/sherman/sherman_tank.gd:595` | `* ShermanLoadout.swipe_mult(self)` |
| `sherman_tank.gd:801` | pass `float(acfg.get("armour_mult", 1.0))` to `main_gun` |
| `sherman_tank.gd:1068` | end of `_board`: `ShermanLoadout.on_board(self, p)` |
| `sherman_tank.gd:1073`, `:1093`, `:1128`, `:1197` | `ShermanLoadout.on_leave(self)` before `driver = null` (a leave, a put-out with a freed driver, a driver gone in `_driver_step`) |
| `gravelight/player/muster.gd:294-298` | `profile_kits`: each kit gains `veh = VehicleLoadout.claim(ProfileSave.profile)` (R8) |
| `muster.gd:198-210` | `clean` keeps `veh` through `VehicleLoadout.clean_claim` |
| `gravelight/world/front_armour.gd:447-449` | `main_gun(at, by_player, mult := 1.0)`, damage x `mult` |
| `gravelight/world/front_bomber_guns.gd:103` | `&"m1919"` becomes `&"courier_gun"` |

No edit to jet_flight.gd, jet_hub.gd, jet_weapons.gd or nachtmahr.gd.

##### Net

- One match flag, `veh_loadouts` = `{pid: [jet_packed, sherman_packed]}`. The host writes it straight into `GameState.flags` in `begin_match`, as the Courier does (`front_bomber.gd:115`), so no quest hook fires (`game_state.gd:233-237`). Clients get it in the 5 Hz state: about 150 bytes for four players before compression. Absent or 0 means stock.
- The claim is kit key `veh` = `{"jet": {"lv": int, "pick": {slot: id}}, "sherman": {...}}`, under 300 bytes, sent with the kits and cleaned on the host by `VehicleLoadout.clean_claim` inside p3's `Muster.clean`.
- Bots carry no flag: every machine reads the `loadout` block of `vehicle_bots.json` through `bot_pick` when the flight starts or the bot climbs in, so a bot is stock under Classic Rules. Bot mode keeps its human's flag. Late joiners fly stock (kits are refused in a match).
- No new RPC. The Sherman overlay runs inside `_board` on every machine, so the host's `plausible_move` (`sherman_tank.gd:1470`) and the driver's machine read the same `dcfg`. Sherman kills stay with player 0.
- Bonus ids for p3's `service_rules.json`: `vehicle_loadout_jet`, `vehicle_loadout_sherman` and `vehicle_loadout_bots` (`off`; asks_at `gravelight/progression/vehicle_loadout.gd::bot_pick`, which `jet_start` and `on_board` call; test `test_u40_sherman_loadout.gd::test_bot_is_stock_under_classic`, with the same case in `test_u40_jet_loadout_mod.gd`). They ask `ServiceRules.bonuses_on()` in `begin_match` (human flag; off writes every pick as 0) and in `bot_pick` (bots, at `jet_start` and `on_board`). The page reads the latch only for its Classic line. XP and records never ask it.

| Number | Who knows it | How the host checks it | Limit |
|---|---|---|---|
| The pick | the player | shape, ids, slot of each id, the load budget, each unlock against the claimed level | a failed slot is stock |
| The claimed vehicle level | the player's profile | cannot; trusted as rank is (`muster.gd:301`) | at most the cap (10 or 5) |
| Jet flights, flight seconds | host, `hub.flights` | seen | 20 flights a match |
| Jet kills, demons | host, `enemy_killed`; `JetFollower.paid` or `JetFlight.demon_kills` | seen | 300 XP a flight |
| Jet landings | the pilot (`jet_flight.gd:620`) | at most one per host-seen flight of 60 s or more | as checked |
| Crashes, bails, flares | the pilot | crashes + bails + landings at most flights; flares cannot be checked | local only; flares 60 a match |
| Sherman drive seconds, kills, put-outs | host: `tank.driver`, the kill ids, `bailed` | seen | XP caps |
| Courier trips, seat seconds, kills | host: Courier state and `riders`, `courier_gun` | seen | XP caps |
| Horse and Krad ride seconds, kills | host: `rider`; the rider's trample and ram kills | seen | 150 XP a match each |

Record keys for p1's ledger (VehicleService feeds them with `StatLedger.add`; "local" keys come from the pilot's own `jet_end` and are committed through `commit_self`, R23). A7's data step appends each prefix and its per-match cap to `stat_limits.json` `keys`:

| Key | Fed by | Seen by |
|---|---|---|
| `vehicles.jet.flights`, `.flight_s`, `.long_flights` | a pid in `hub.flights`, its seconds there, flights of 60 s or more | host |
| `vehicles.jet.kills` | `GLBus.enemy_killed` with a `weapon_map` id that maps to `jet` | host |
| `vehicles.jet.demons` | `JetFollower.paid`, or `JetFlight.demon_kills` for the host's own flights, at the flight's end | host |
| `vehicles.jet.landings`, `.crashes`, `.bails` | `jet_end`: `landed`, `crashed`, `bailed` | local, fitted (`note_own`) |
| `vehicles.jet.flares` | the module's count | local (`note_own`) |
| `vehicles.sherman.drive_s`, `.kills`, `.put_out` | `tank.driver` each poll; Sherman kill ids while that pid drives; `bailed` (`sherman_tank.gd:27`) to the last driver | host |
| `vehicles.courier.trips`, `.seat_s`, `.kills` | Courier `ride` to `cooldown` with the pid in `riders`; its seconds in a seat during `ride`; `courier_gun` kills | host |
| `vehicles.horse.ride_s`, `.kills`; `vehicles.krad.ride_s`, `.kills` | `rider` each poll; `GLBus.enemy_killed` with weapon id `""` by the pid riding (the trample, `horse.gd:693`; the ram, `motorcycle.gd:754`), ledger only | host |
| `vehicles.<veh>.xp_seen` | VehicleXp at the match end, every cap applied | host |
| `roles.pilot.s`, `.driver.s`, `.gunner.s` | the seconds above, by role | host |
| `roles.gunner.dorsal_s`, `.tail_s`, `.port_s`, `.starboard_s` | seat index in `riders` during `ride` (`front_bomber.json:12-17`) | host |
| `roles.<role>.held_best` | the longest run of sorties, drives or trips in one role in a match | host |

Crew roles (the A8 start): the jobs are pilot (the Ho 229), driver (the Sherman's hatch, both guns) and gunner (a Courier seat). A run is one sortie, one drive of 60 s or more, or one trip. From the second run in the same role in a match, with no other role between, the run's vehicle XP gains 25%, at most 150 a match. Under Classic Rules it still pays: it is XP, not a play bonus. The vehicle's XP goes to the profile as `xp_seen` plus the home XP for local landings that fit host-seen long flights, clamped by the match cap.

##### UI

MenuVehicles (MenuPlace; p6 places it). Tabs: HO 229, SHERMAN, COURIER, HORSE AND KRAD.

| Area | Content |
|---|---|
| Header | name, "LEVEL 4 OF 10", XP bar "2,380 / 4,000 XP", "Next: Wing tanks at level 5" |
| Ho 229 rows | Guns, Rails, Bombs, Wing tanks, Flares, Armour: the option's name, its load (+3), or "Level 6" when locked |
| Load bar (jet) | -10 to +12 with a marker: "Load +7 of 12"; a pick that would pass it is refused with `ui_deny` |
| Stat bars against stock | top speed, climb, stall speed, roll, endurance, toughness; counts of rounds, Irrlicht, Hagel, bombs, flares |
| Sherman rows | Shell, Armour, Crew; lines for blast, reload, hull damage while driving, speed, lockout |
| Courier | level, trips, seat time for Dorsal, Tail, Port waist, Starboard, kills, best held run; "The Courier's guns are the same for every crew. Its record is yours." |
| Horse and Krad | level, ride time and kills each; "Their upgrades are bought in the match." |
| Empty state | level 1, stock rows: "Fly, drive, crew or ride to earn vehicle XP." |
| Classic Rules on | top line: "CLASSIC RULES: EVERY VEHICLE IS STOCK IN A MATCH. XP STILL COUNTS." Rows still editable |
| Longest name | "Irrlicht and Hagel" in a row, "HORSE AND KRAD" as a tab, at the three shared sizes of 1.9 |

Controller: LB and RB tabs; up and down rows; left and right browse options (the bars preview); A fits; X resets the vehicle to stock; Y opens the record; B back (a browsed option not fitted is dropped). Mouse: tabs and row arrows click; hover shows the option's text and its numbers against stock; the wheel scrolls.

Notes to p6's `Announcer.note(kind, id, data)`:

| Kind | Tier | When, where | id and data |
|---|---|---|---|
| `vehicle_level` | C | match end, each level crossed, on the player's own machine | id `jet:5` (`<vehicle>:<level>`, so two levels in one match are two entries); `{"level": 5, "unlocks": ["tanks_pair"]}` |
| `vehicle_unlock` | C | match end, each row unlocked (the page's "new" mark until `seen` passes it) | id `tanks_pair`; `{"vehicle": "jet"}` |
| `role_held` | A | in the match, once a role a match, when the second run in it starts | id `gunner`; `{"runs": 2}` |

##### Sound and look

- No new sound files. A flare plays `war_flare_pop`; wing tanks running dry `jet_gear_thunk`; the Sherman kit going on `sherman_clang`.
- A flare is one of six pooled emissive spheres falling for `burn_s`, with one shadowless OmniLight3D on the newest, drawn on the pilot's machine where the demons live.
- Generator `tools_src/blender/world/u40_vehicle_parts.py` through `front_metal.export_lods`; plain paint, no markings, no insignia. It writes SOURCE.txt and LICENSE.txt (our own work, CC0) in `assets/ours/world/u40_vehicle_parts/` and in each part folder, then `python -I tools/assets_manifest.py`.

| Part | Triangles LOD0 / 1 / 2 | Where it hangs |
|---|---|---|
| `pylon` | 300 / 150 / 60 | under each wing at the Irrlicht and Hagel rail points (`jet_weapons.json:19`, `:36`) |
| `irrlicht` | 400 / 200 / 80 | on a pylon, one per loaded missile |
| `hagel_rack` | 500 / 250 / 100 | on a pylon, one a side while Hagel are loaded |
| `bomb_rack_small` | 600 / 300 / 120 | three bombs on `Hardpoint_L/_R` (the existing racks) |
| `bomb_heavy` | 400 / 200 / 80 | one on each hardpoint |
| `wing_tank` | 500 / 250 / 100 | outboard under each wing at a point in `art` |
| `flare_box` | 200 / 100 / 40 | `TailCentre` |
| `sherman_skirts` | 1,600 / 800 / 300 | both track runs, under `tank.body` |
| `sherman_plates` | 800 / 400 / 160 | hull sides, under `tank.body` (not the turret) |

- Jet stores at most 6,000 triangles near; they swap at 70 m and 260 m (`jet.json:445`). The kit swaps at 38 m (`sherman_mesh.gd:55`) and 120 m. The parked airframe shows no stores: it belongs to nobody yet. Followers show the load as it took off; the pilot's machine hides spent stores.
- About 1 MB for the nine sets, all in the deferred world pack; the main pack gains only JSON.
- Gallery `gravelight/tools_src/gallery_u40_vehicle_parts.gd` and `.tscn`, after `gallery_front_armour.gd`: a headless census branch (triangles and surfaces per LOD, fails over budget). Captures are approved by order :12: run under WSL Xvfb, one render at a time, after checking free memory.

#### Numbers

The rows are in section 4.

#### Tests and smokes

| Name | Asserts |
|---|---|
| `test_u40_vehicle_loadout.gd` | unique ids, known slots, one stock row a slot (load 0, unlock 1, nothing set); rows set only `jet.allowed` keys; `resolve` gives stock under Classic, and slot by slot for an unknown id, a wrong slot, a locked row, a load past -10..+12; `pack`/`unpack` round trip for every legal pick; `clean_claim` drops junk and oversize input; `shape_block` clamps XP and mends picks; maximum block under 512 bytes; `merge_block`; the curve (L2 400, L10 18,000); both bot presets resolve and fit |
| `test_u40_jet_loadout_mod.gd` | a flight from `JetFlight.spawn_local` as `test_u27_weapons.gd:78-79` builds it. Stock: `fm`, `_cc`, `_bc`, `damage` and JetWeapons are the same objects. A pick: ammo, bombs, missiles (Totenvogel +2 kept), rockets, `_rocket_load`, `sight.bombs_c.radius`, `guns().cc`; GLData's `jet` and `jet_weapons` hash the same after. `JetAssist.cycle` then one input tick restores the loadout's Cfg. `take_load` refills to the loadout. A bot pilot flies the preset, and stock under Classic. Tanks hold the fuel level until 45 units are used. A TAIL demon within 120 m for 0.4 s gets BREAK with its health unchanged, one flare used, none within 2 s, none on Easy. Plating: 10 on `engine_l` takes 7; `hp_pct` stays right |
| `test_u40_jet_tradeoffs.gd` | top speed, stall and roll from the Cfg for stock, the lightest and the heaviest legal loads: heavier is slower and stalls higher, lighter is faster, all inside the clamps; every gun row inside its two caps; heavy bombs inside the bomb cap; no row sets `range_m`, `muzzles`, `muzzle_mps`, `converge_m`, `drag`, `health` or `fuel` |
| `test_u40_sherman_loadout.gd` | a tank built as `test_sherman.gd` builds it: boarding with each row puts the row's values in `acfg`/`dcfg`; the event's dictionaries are unchanged; leaving gives the same dictionaries back, by each of the four `driver = null` sites; boarding again after a lost driver keeps the event's dictionaries; with skirts a swipe takes 18 while driven outside the assault and 30 in it; AP passes 2.0 to `main_gun`; a bot gets the preset; Classic is stock |
| `test_u40_vehicle_xp.gd` | from scripted events: per-flight caps, home XP only with a host-seen flight of 60 s or more, match caps, the held-role share from the second run and its cap, levels and unlocks crossed, the notes sent with their kinds, XP still recorded under Classic |
| `test_u40_vehicle_parts_art.gd` | each part folder has three GLBs, `front_metal.json` under budget, SOURCE.txt and LICENSE.txt; stores hung on a Ho229Model leave `lod_triangles()` unchanged; the kit adds nothing to ShermanMesh's parts |
| `test_u40_screens.gd` (p6; rows added) | the Vehicles page with an empty and a maximum profile, the longest names at the three shared sizes, the Classic line, the controller map |
| `smoke_u40_vehicle_loadout` | headless Map 0 with its own user folder. (1) Jet at level 10 with Heavy rounds, Six Irrlicht, Two heavy bombs, Wing tanks, Flare box; Sherman at 5 with AP, skirts, loader: the flag decodes to the picks. (2) The flight carries 240 rounds, 2 bombs, 6 Irrlicht, 0 Hagel, its Cfg is the loaded one, the HUD line shows; JetTestPilot flies 60 s; a level cycle keeps the Cfg. (3) It lands: local landings 1; the next flight carries the same. (4) The Sherman boarded holds the three rows; climbing out gives stock back. (5) Classic Rules: flag 0, both stock, `record.vehicles.jet.flight_s` still grows. One RESULT line |

#### Pinned tests and fixtures that change on purpose

| File:line | What changes | Why |
|---|---|---|
| `gravelight/tests/unit/data/u25_magic_scope.json` | one line per new script and per touched file | the rule at `test_u25_no_magic_numbers.gd:4` |
| `docs/ASSETS.md`, `data/credits_art.json` (`tools/assets_manifest.py:27-28`) | the nine part folders | the licence gate |
| `tools/u40_smokes.py` (the lead's list) | `smoke_u40_vehicle_loadout` | the proof list |
| `test_menu_scene.gd:152-154` | the gear list gains VEHICLES | the Vehicles place (A9 makes the other list changes) |
| none of the jet, Sherman, Courier or model pins | nothing | the stock path returns before touching anything (guarded by `test_u27_weapons`, `test_u27_assist`, `test_u27b_perf`, `test_u23_jet_damage`, `test_sherman`); stores sit outside the model (`test_u23_ho229_model.gd:247-262`); the kit sits outside ShermanMesh (`test_u19_models.gd:13-41`); no test pins `m1919` on the Courier |

#### Calls made here (logged as T-541)

| Decision | Reason |
|---|---|
| One flight module, last in `JetMods.TABLES` | it runs after JetWeapons made its copies and after the Totenvogel bonus; no edit to jet_flight.gd or jet_hub.gd is needed |
| Stock and Classic return at once from `jet_start` | every existing jet test keeps flying the same objects |
| Replace `_cc`, `_bc`, `fm` and each copy with new objects; never mutate | GLData's tables and the Cfg caches are shared by every flight |
| Re-assert `fm` in `jet_input` | five callers rebuild `fm` from the global table mid-flight; input runs before the airframe steps |
| Rows may set only `jet.allowed` keys | stale readers: the bot pilot (`range_m`, `drag`), gunnery's muzzle flashes, the HUD's `health.max`, the Totenvogel's fuel cap |
| No rails row with 0 Irrlicht | JetWeapons reads 0 Irrlicht as "out" and prompts a rearm forever |
| Weight is fixed for the flight; wing tanks are never let go | the frame; it keeps the Cfg one object a flight |
| Wing tanks are a reservoir that gives back burnt fuel | `fuel.max` has a hard 100 in the Totenvogel module and the fuel bar reads `_fc.max` |
| Flares fire by themselves | every pad button is taken in the jet (`input_defaults.json` `_t363_doc`) |
| Flares call `begin_break()` on tailing demons only, with no damage | the frame; nothing tails on Easy, and the page says so |
| Engine plating as a JetDamage subclass on `hit()` | `health.max` stays 100 so the HUD stays right; fire still burns |
| One dictionary flag written straight into `GameState.flags` | one key, not eight; no quest hook; the Courier's way |
| Late joiners fly stock | kits are refused in a match |
| The Sherman overlay is swapped at board and leave on every machine | both ends of the drive check read the same `dcfg`; the event's dictionaries stay untouched |
| Sherman armour softens swipes only when driven outside the assault | the assault's health is the boss bar |
| AP's plate bonus by a default argument on `front_armour.main_gun` | one line there; plates are what AP is for |
| Sherman kills stay with player 0; the ledger credits the driver | no Scrip from the tank, as today |
| The Courier's gun id becomes `courier_gun` | its kills grew the m1919's kills and camo; its gore now uses the rifle profile (`effects.gd:860-874`) |
| Horse and Krad kills count in the ledger only; their weapon ids and gore are unchanged | order :101 asks for kills from each vehicle; the kill id stays `""`, which effects treat as "no weapon" (`gore_fx.gd:387`), so gore does not change |
| Roles are pilot, driver and gunner; the held share pays from the second run in one role | a Courier seat is the boarding order, so the job is the role, not the seat |
| Jet facts are host-seen; landings, crashes, bails and flares stay local and fitted | the hub only hears the client's word for a landing |
| Courier, horse and Krad levels unlock nothing | the frame gives them XP and stats only |
| Bot jet preset carries Six Irrlicht and a flare box | bots never fire the Hagel (`jet_bot_pilot.gd:541-543`); bot mode keeps its human's loadout |
| Stores live outside the model, moved by RemoteTransform3D under the anchors | `lod_triangles()` counts every mesh under the model |
| No new sound files and no jet armour model | existing sounds fit; the plating is inside the airframe |

#### Build order inside the section

1. Data and resolver: `data/gravelight/vehicle_loadouts.json`, `gravelight/autoload/data.gd:6`, `gravelight/progression/vehicle_loadout.gd`, `test_u40_vehicle_loadout.gd`, the u25 scope line.
2. Jet module, numbers only: `jet_loadout_mod.gd` (start and input), `jet_plated_damage.gd`, `jet_mods.gd:25`, `test_u40_jet_loadout_mod.gd`, `test_u40_jet_tradeoffs.gd`.
3. Tanks, flares and the HUD line inside `jet_loadout_mod.gd` (step and end), with their tests.
4. Sherman: `sherman_loadout.gd`, the seven `sherman_tank.gd` lines, `front_armour.gd:447-449`, `test_u40_sherman_loadout.gd`.
5. The match flag: `VehicleLoadout.begin_match`, `map_root.gd:179`; the kit key `veh`: `VehicleLoadout.claim` and the two `muster.gd` lines (`profile_kits`, `clean`). A7 adds the key itself (R8), so online works with solo.
6. Bots: the `loadout` block in `vehicle_bots.json`; the module and `on_board` read it through `bot_pick`; the `vehicle_loadout_bots` row.
7. XP and records: `vehicle_service.gd`, `map_root.gd:255`, `front_bomber_guns.gd:103`, `test_u40_vehicle_xp.gd`. Needs p1's ledger.
8. The block and the notes: shaper and merge registered by p1, the match-end write, the three announce rows with p6.
9. The page: `gravelight/ui/menu_vehicles.gd`, rows in `test_u40_screens.gd`, VEHICLES in `test_menu_scene.gd:152-154`.
10. Models: `tools_src/blender/world/u40_vehicle_parts.py`, `assets/ours/world/u40_vehicle_parts/`, `vehicle_stores.gd`, the gallery, `test_u40_vehicle_parts_art.gd`, the manifest.
11. Proof: `gravelight/tools_src/smoke_u40_vehicle_loadout.gd` and `.tscn`, listed in `tools/u40_smokes.py`.

#### Not built in this order, and why

- The flak gun as a crew role: its manned mode lives in the airship fight's station (`flak_emplacement.gd:13`, `:33`); it has no loadout and would be a second gunner path for little.
- The evacuation courier (`evac_bomber.gd`): it carries people out; nobody crews a gun or a job there.
- Letting the wing tanks go: the frame fixes the weight for the whole flight.
- Flares on other machines: the demons they break are the pilot's own (`jet_flight.gd:1053-1089`).
- Any change to horse or Krad upgrades (see the calls).
- Choosing a loadout in a match: the flag is written once at the start.

### 2.9 Part B The longer Easter egg on the first map

#### What exists
- `data/gravelight/quests/map00_radio.json:9-57`: two steps, `s1_notes` (collect 3) and `s2_tune` (3 locks, reset on a wrong lock). The final reward sits in `s2_tune.on_complete` (:50-56) and the quest `on_complete` (:59-63).
- `gravelight/autoload/quest_manager.gd`: `fail()` :522-531 runs `fail[reason]`; holdouts tick in `_process` :685-721 and spawn waves with a solo/co-op split :724-740; `_refresh` :803-824 opens every step whose `requires` are done; `debug_skipto` :1079-1086 completes the `requires` chain; `net_state` :1104-1111.
- `gravelight/tools_src/egg_guard.gd:33-60` hashes `_file`, each top-level key and each step; fixture `gravelight/tests/fixtures/u11_egg_guard.json:5-15` (this quest) and :2-4 (bell block).
- `gravelight/world/field_radio.gd:81-93` opens the dial once the notes are done; `lock_frequency` :96-123 forwards a client's call with `request_call` (:98-100).
- `gravelight/world/map04/carry_object.gd:74-133`: one carrier, the `ballast` status each frame, `drop()` on a down; `carry_cradle.gd:33-75`: `_take` delivers and sets `delivered_flag`.
- `gravelight/world/choir_loft.gd:44-105`: the loft Foreman, summoned at the organ once a match (`choir_awakened`), moved to the aisle when stranded (:71-79).
- `gravelight/enemies/zombie_director.gd:925-935` summons a Foreman at `foreman_health(round, players)`; `foreman.gd:655-685` `_die` knows `by_player`; `zombie.gd:3996-3999` `kill_silently` kills outright; `homage_boss.gd:800-803` takes 25% instead.
- `gravelight/world/horse/horse.gd:158-178`: the host sees a remote rider only through `mount.rider`; bots, bot-driven players and companions never mount (:178).
- `gravelight/world/quest_note.gd:14-18, :55-63` prints seeded digits from a quest `random` key; `switchboard.gd:35-68` takes digits for its `target` only while its own step is active.
- `gravelight/bots/bot_crossroads.gd:200-231` walks a bot between the Deep's floors and buys a route (`deep_passage.gd:43-50`); `bot_ee.gd:1549-1569` walks egg tasks and opens doors.
- `gravelight/bots/bot_ee_hub.gd:406-424` learns knowledge `on_flag` and `on_seen`; `bot_ee_catalog.gd:340-389` resolves a target class with its subclasses.
- `tools_src/ai_soak.gd:288-291` stops ee_full at round 12; :702-714 locks the last frequency as the player.

#### What is added

| Step | Kind | What the player does | Hint in the world | Fails, retries | Solo values, squad scaling | Bot task | Tone |
|---|---|---|---|---|---|---|---|
| s1_notes | find | unchanged: three notes | unchanged | unchanged | 3 notes | collect (kept) | serious |
| s3_valve | carry | lift the spare valve from the wreck's wireless rack, walk it to the bar radio, fit it | FAS line at the start; the radio's missing row; the rack glows; the pilot speaks on the lift | carrier downed: the valve breaks, another waits on the rack (`broken`) | 1 valve, half speed, about 55 m; no scaling | carry to FieldRadio | silly, light |
| s4_aerial | ride | lift the wire drum by the horse, ride the horse or the Krad to the church tower's foot | "KIRCHTURM" painted on the drum; amber lamp at the tower foot; squad lines | carrier downed: the drum drops there; a human on foot at the tower is told to ride | 1 drum, about 80 m; no scaling | carry; bots walk it in | silly |
| s5_choir | shoot | work the bellows under the choir loft, kill the Foreman that answers; the knob goes to the killer | an organ drone from the churchyard; squad: the dead keep their habits | no kill: the organ re-arms after 20 s; stranded boss back to the aisle after 45 s | 1 Foreman at the existing round and player scaling; one alive | hold_zone at the organ | silly (the monocle) |
| s6_knob | time | run the knob to the radio before the clock runs out | the clock on the objective line; the radio's missing row | timeout: the knob is back on the organ bench (`timeout`); carrier downed: it drops there, the clock runs on | 90 s; -8 s each extra human, -4 s each bot, floor 60 s | carry to FieldRadio | silly, urgent |
| s7_line | solve, seeded | read the line card in the crypt, plug its 3 digits at the pit board in the Deep's tally room | FAS line; the card's glint; the board's sign | wrong digit: the board resets; the card stays readable | 3 digits; no scaling | interact_sequence, needs `line` | serious |
| s8_stand | defend | close the junction box in the crypt, hold the crypt for 75 s | FAS line; the box hums; the radio's missing row | everyone out of the crypt 12 s: `abandoned`, close the box again | 75 s, a wave every 10 s: 1+2 solo, 3+2 co-op | hold_zone while holdout | serious |
| s2_tune | solve | unchanged: three locks | unchanged | unchanged | 3 locks | interact_sequence (kept) | serious |

- Threads: after s3, thread A (s4 then s7) and thread B (s5 then s6) are open together; s8 needs both; s2 needs s8.
- Seeded: `random.line`, 3 digits from the match seed, printed on the card through `QuestNote.random_key` and checked through `inputs_from: "line"`.
- The ride: the classic map's yard horse at the stable rail, or the Krad. `RideArrival` polls on the host every 0.1 s. A human carrier counts only when a mount in `horses` or `motorcycles` has them as `rider` and the mount stands in the box (horse.gd:165-168; ChoirLoft's `p.carry` test at choir_loft.gd:58 misses a remote rider on the host). Bots, bot-driven players and companions count on foot: they cannot mount.
- The boss: `EggOrgan` summons `foreman` at the aisle (zombie_director.gd:925-935), sets metas `boss_tag` = `choir_foreman` and `blackout_resist` = 0.25, calls `ambush` (foreman.gd:134) and sets `choir_awakened` (choir_loft.gd:7) so the loft adds no second Foreman. A live loft Foreman (p1 tags it `choir_foreman`) gets the resist meta instead. On p1's `boss_defeated` with that tag while s5 is active, InnEgg puts the knob at the death spot (the aisle when above y 3.4), lifts it for `by_player`, then sets `egg_knob_won`. With no killer it lies there. A squad of four fights a Foreman with more health (existing scaling), one player carries, and the clock is 66 s.
- Part-way reward: InnEgg, on `quest_step_completed(map00_radio, s3_valve)`, pays 500 Scrip to every player once a match (flag `egg_partway_paid`). The Common Sundry is p4's own listener: a row in `sundries.json` `earn.eggs`.

##### Data
`data/gravelight/quests/map00_radio.json`, version 3, same id, one file. Top level: `version` 3; new `random`: `{"line": {"type": "digits", "count": 3}}`; `bot_knowledge` gains `"line": {"label": "read the line card in the crypt", "on_flag": ["egg_line_read"], "on_seen": {"group": "egg_line_card", "count": 1}}`; `_story` rewritten (not hashed). `s1_notes` is unchanged; `s2_tune` changes only `"requires": ["s8_stand"]`. Array order: s1, s3, s4, s5, s6, s7, s8, s2. No `title` keys and no `save_point` (audit H16). Every key below sits inside its hashed `step:<id>`:
```json
{"id": "s3_valve", "type": "flag", "params": {"flag": "egg_valve_fitted"}, "requires": ["s1_notes"],
 "bot_task": {"type": "carry", "pickups": {"group": "egg_carry", "where": {"carry_id": "valve"}}, "deliver": {"class": "FieldRadio", "where": {"quest_target": "radio_m0"}}, "what": "the wreck's spare valve", "ping": "VALVE"},
 "on_start": [{"vo": "FAS_M0_VALVE_01", "delay": 4.0}],
 "fail": {"broken": [{"banner": "THE VALVE BROKE\nThe wreck's rack has another.", "banner_s": 4.0}, {"vo_squad": "M0_EGG_VALVE_BROKE", "delay": 0.8}]},
 "on_complete": [{"vo_squad": "M0_EGG_VALVE_DONE", "delay": 1.5}], "debug_skip": "flag egg_valve_fitted"},
{"id": "s4_aerial", "type": "flag", "params": {"flag": "egg_aerial_up"}, "requires": ["s3_valve"],
 "bot_task": {"type": "carry", "pickups": {"group": "egg_carry", "where": {"carry_id": "drum"}}, "deliver": {"group": "egg_arrivals"}, "what": "the wire drum to the church tower", "ping": "DRUM"},
 "on_complete": [{"banner": "THE AERIAL IS UP\nWire from the inn roof to the church tower.", "banner_s": 4.0}], "debug_skip": "flag egg_aerial_up"},
{"id": "s5_choir", "type": "flag", "params": {"flag": "egg_knob_won"}, "requires": ["s3_valve"],
 "bot_task": {"type": "hold_zone", "anchors": {"group": "egg_organ"}, "start": "interact", "start_needs_player_m": 25.0, "radius": 8.0, "what": "the organ's caller", "ping": "ORGAN"},
 "on_start": [{"vo_squad": "M0_EGG_KNOB", "delay": 6.0}],
 "on_complete": [{"vo_squad": "M0_EGG_MONOCLE", "delay": 0.8}], "debug_skip": "flag egg_knob_won"},
{"id": "s6_knob", "type": "flag", "params": {"flag": "egg_knob_fitted", "time_limit": {"s": 90, "per_extra_s": -8, "bot_weight": 0.5, "min_s": 60, "while_flag": "egg_knob_out"}}, "requires": ["s5_choir"],
 "bot_task": {"type": "carry", "pickups": {"group": "egg_carry", "where": {"carry_id": "knob"}}, "deliver": {"class": "FieldRadio", "where": {"quest_target": "radio_m0"}}, "what": "the tuning knob, before the church takes it back", "ping": "KNOB"},
 "fail": {"timeout": [{"banner": "THE KNOB WENT HOME\nIt is back on the organ bench.", "banner_s": 4.0}, {"vo_squad": "M0_EGG_KNOB_GONE", "delay": 0.5}]},
 "on_complete": [{"banner": "THE KNOB IS ON\nThe set can tune again.", "banner_s": 3.5}], "debug_skip": "flag egg_knob_fitted"},
{"id": "s7_line", "type": "sequence", "params": {"target": "pit_board", "inputs_from": "line"}, "requires": ["s4_aerial"],
 "bot_task": {"type": "interact_sequence", "target": {"class": "Switchboard", "where": {"target": "pit_board"}}, "input": {"method": "plug", "arg": "int"}, "needs": ["line"], "what": "the pit board", "ping": "BOARD"},
 "on_start": [{"vo": "FAS_M0_LINE_01", "delay": 3.0}],
 "reset": {"on": "wrong_input", "actions": [{"banner": "WRONG LINE\nThe board drops it. Read the card again.", "banner_s": 3.0}]},
 "on_complete": [{"banner": "THE LINE IS PATCHED\nThe inn talks to the pit.", "banner_s": 3.5}], "debug_skip": "sequence pit_board"},
{"id": "s8_stand", "type": "holdout", "params": {"zone": "KRYPTA", "start_target": "egg_junction", "duration": 75, "abort_after": 12, "wave_every": 10, "wave_special_solo": 1, "wave_special_coop": 3, "wave_gangers": 2, "points": [[25.0, -3.2, -46.8], [28.6, -3.2, -50.8], [19.8, -3.2, -50.6]]}, "requires": ["s6_knob", "s7_line"],
 "bot_task": {"type": "hold_zone", "while": "holdout", "start": "player", "radius": 5.0, "target": {"group": "egg_junction"}, "what": "the crypt", "ping": "JUNCTION"},
 "on_start": [{"vo": "FAS_M0_STAND_01", "delay": 2.0}], "on_holdout_start": [{"vo_squad": "M0_EGG_STAND"}],
 "fail": {"abandoned": [{"banner": "THE LINE WENT COLD\nClose the junction box again.", "banner_s": 4.0}]},
 "on_complete": [{"vo_squad": "M0_EGG_STAND_DONE", "delay": 1.0}], "debug_skip": "holdout complete"}
```
`data/gravelight/map00_egg.json` (new; InnEgg's only data file; world metres; the first two spawn points are the crypt's own, gen_map00_church.gd:2025):
```json
{"parts": {"valve": {"label": "the spare valve", "at": [43.4, 1.2, 2.6], "step": "s3_valve", "deliver_to": "radio_m0", "status": "ballast", "on_down": "home", "fail": "broken", "fitted_flag": "egg_valve_fitted", "lift_vo": "SEL_M0_VALVE_01"},
  "drum": {"label": "the wire drum", "at": [22.4, 0.0, 34.6], "step": "s4_aerial", "deliver_to": "tower_foot", "status": "ballast", "on_down": "here", "tag": "KIRCHTURM"},
  "knob": {"label": "the tuning knob", "at": [11.2, 0.9, -45.2], "step": "s6_knob", "deliver_to": "radio_m0", "status": "", "on_down": "here", "fitted_flag": "egg_knob_fitted", "out_flag": "egg_knob_out"}},
 "arrival": {"id": "tower_foot", "accepts": "drum", "center": [4.7, 1.2, -41.0], "size": [4.0, 3.0, 4.0], "flag": "egg_aerial_up", "foot_prompt": "Too heavy to string from the ground. Ride it in."},
 "organ": {"at": [11.2, 0.05, -45.2], "summon_at": [12.35, 0.05, -46.8], "boss": "foreman", "tag": "choir_foreman", "blackout_resist": 0.25, "rearm_s": 20.0, "leash_s": 45.0, "loft_y": 3.4, "loop": "organ_drone"},
 "card": {"at": [29.6, -2.2, -46.8], "random_key": "map00_radio:line", "digits": 3, "flag": "egg_line_read", "group": "egg_line_card"},
 "pit_board": {"at": [3.4, -10.0, 16.6], "yaw": 90, "target": "pit_board", "sign": "STOLLEN  ·  VERMITTLUNG", "prompt": "patch the inn's line"},
 "junction": {"at": [19.4, -3.2, -45.5], "yaw": 90, "target": "egg_junction", "prompt": "close the junction box"},
 "wire": {"from": [4.7, 20.0, -46.8], "to": [5.0, 7.5, 4.9], "sag_m": 2.5, "segments": 8},
 "partway": {"after": "s3_valve", "scrip": 500, "flag": "egg_partway_paid"},
 "radio_missing": [["s3_valve", "The set is dead. It wants a valve."], ["s4_aerial", "It cannot reach. It wants a high aerial."], ["s6_knob", "The tuning knob is gone."], ["s7_line", "The line is dead. Patch it at the pit board."], ["s8_stand", "The line is cold. Close the junction box in the crypt."]],
 "practice": {"scrip": 3000, "doors": ["Door_Front", "Door_Gate", "Door_Krypta"], "zones": ["KIRCHE", "KRYPTA", "GALLERIES"], "deep_routes": ["well"],
  "spawn": {"s3_valve": [40.5, 0.2, 7.0], "s4_aerial": [23.5, 0.0, 33.0], "s5_choir": [14.0, 0.05, -43.5], "s6_knob": [12.0, 0.05, -44.5], "s7_line": [27.0, -3.2, -45.0], "s8_stand": [22.0, -3.2, -46.0]}}}
```
`data/gravelight/objectives.json` (`quests.map00_radio.steps`, :872-910): six rows with s1's keys (story, said, done, hint, guide, where, nodes); s3 and s6 copy s2's `inn_destroyed` alternate with "Inn ruins · Shelf by the old stairs". `said` is a line id (:874). `nodes`: the InnEgg child names. Step titles for p6 go here as `title`: the six below, and s1_notes and s2_tune gain one each, "Find the three radio notes" and "Tune the field radio" (R10).

| Step | title | said | hint | where | done |
|---|---|---|---|---|---|
| s3_valve | Carry the valve from the wreck | FAS_M0_VALVE_01 | The wreck's wireless rack, behind the pilot's seat. Walk it back: it is glass. | The wreck, east of the inn | The valve is in. The set is warm. |
| s4_aerial | Ride the wire to the church tower | PEG_SQ7_M0_EGG_VALVE_DONE_01 | The drum is by the horse in the stable yard. On foot the wire drags, so ride. | Stable yard, then the church tower | The aerial runs from the inn to the tower. |
| s5_choir | Answer the organ | DUT_SQ7_M0_EGG_KNOB_01 | Follow the drone into the church. Work the bellows under the choir loft. | The church nave | The knob is yours. |
| s6_knob | Run the knob to the radio | PEG_SQ7_M0_EGG_MONOCLE_01 | Watch the clock. If it runs out, the knob is back on the organ bench. | From the church to the inn bar | The knob is on. |
| s7_line | Patch the line at the pit board | FAS_M0_LINE_01 | The line card is in the crypt. The pit board is in the Deep's tally room. | The crypt, then the Deep | The line is patched. |
| s8_stand | Hold the crypt | FAS_M0_STAND_01 | The box is on the crypt's west wall. Leave the crypt and the line goes cold. | The crypt | The line is warm. To the radio. |

Stories (each over 80 characters; `guide` = the hint plus the exact spot):
- s3: "The notes gave three frequencies, but the set behind the bar is dead. The wrecked plane's wireless still holds a spare valve. It is glass, so whoever carries it walks."
- s4: "A warm set still cannot hear Kaltenbrunn from a cellar bar. It needs a long aerial strung high, from the inn roof to the church tower, and the wire only stays off the ground from the saddle."
- s5: "The tuning knob is missing. At night the church organ plays with nobody at the keys, and whatever answers it has the knob. The dead here keep their habits."
- s6: "The knob does not stay away from the organ for long. Carry it too slowly and it is back on the organ bench, as it always was. Run it to the radio and fit it."
- s7: "Fasbender's relay runs through the old mine telephone. The smugglers kept a line from the inn to the pit board below, and their card with the line number lies in the crypt."
- s8: "The line under the church has been cold for years. Closing the junction box in the crypt wakes it, and everything down there hears it wake. Hold the crypt until it is warm."

Voice, `data/gravelight/vo/lines.json` rows `{speaker, category, text}`, cast codes from `data/voice/cast.json` (FAS :335, SEL :1289; DUT, PEG, DEA, WRN). One line a beat, two for the drum joke; no Jakub line. 24 takes:

| Id (squad ids `<SPK>_SQ7_M0_EGG_<CAT>_01`) | Speaker | Text | Beat |
|---|---|---|---|
| FAS_M0_VALVE_01 | FAS | Your set is starving. The plane carried a wireless. Take its valve. | s3 start |
| SEL_M0_VALVE_01 | SEL | Do walk with that. It's glass. | valve lifted, once |
| FAS_M0_LINE_01 | FAS | Now I hear you. The smugglers ran a line to the pit board. Their card is in the crypt. | s7 start |
| FAS_M0_STAND_01 | FAS | Close the junction in the crypt. They will hear it wake. Hold until it is warm. | s8 start |
| VALVE_DONE: DUT / PEG / DEA / WRN | squad | "Set's warm. Now it wants height. And a knob somebody walked off with." / "Valve's in. It wants an aerial somewhere high, and its knob back." / "She's breathing. Needs a tall aerial and her knob." / "The set lives. It needs height. And the knob." | s3 done |
| KNOB: DUT / PEG / DEA / WRN | squad | "Somebody's playing the organ. Nobody should be playing the organ." / "The organ. Of course it's the organ." / "That organ's playing itself. The dead keep their habits." / "The organ. The dead here keep their habits." | s5 start |
| VALVE_BROKE: DEA / PEG | squad | "Glass is glass. The rack's got another." / "That was the valve. Fetch another and mind your feet." | s3 broken |
| DRUM: DUT / WRN | squad | "Ride it? I'm from Pittsburgh. We have streetcars." / "On foot the wire drags. Take the horse." | human on foot at the tower, once |
| MONOCLE: PEG / DEA | squad | "It was wearing the knob. As a monocle. I'd rather not discuss it." / "Wore it like a gentleman. Grab it before the church wants it back." | s5 done |
| KNOB_GONE: WRN / DUT | squad | "The knob is gone. Back to the organ." / "It walked home. Course it did. Back to the church." | s6 timeout |
| STAND: DUT / PEG | squad | "Box is shut. Here they come." / "The line's waking. Hold the crypt." | holdout start |
| STAND_DONE: DEA / WRN | squad | "Line's warm. Let's get to that radio." / "It is warm. To the radio." | s8 done |

- Bake: `tools/voice.sh bake --ids=<24 ids> --dry-run`, then without `--dry-run` (about 1,300 characters of the 131,000 a month). The key comes from `ELEVENLABS_API_KEY` or the git-ignored `.env.local`, never from a file in the repo. FAS takes are recorded clean; the radio effect is added after (cast.json:338).
- Lip-sync: `tools/mocap.sh lipsync --ids=<24 ids>` writes `data/gravelight/vo/lipsync/<ID>.json`; then `tools/voice.sh reimport` and `tools/voice.sh test`.
- Stand-in without a key or quota: subtitles play; the 24 ids go to the audio manifest's `missing` with "U40 Part B: not baked yet (key or quota)"; `tools/voice.sh plan` writes the NEEDS_DEVIN line.

Docs:
- `docs/gravelight/EASTER_EGGS.md` §4 (:226-240): the steps table becomes the eight rows above plus a "Part-way" row (500 Scrip after the valve); the Payoff row stays word for word; "Solo/co-op: identical" becomes the scaling line. §5: a row after :256, `| **Map 0 line card** | 000 to 999 | Uniform per match seed (map00_radio random "line") |`.
- Wiki text for the lead's `docs/u40/wiki.md`: "Glasmacher Calling now has eight steps. Find the three notes. The bar radio is dead: carry a spare valve from the wreck, and walk, because it is glass. Two jobs then run side by side. Ride the wire drum from the stable yard to the church tower, then read the line card in the crypt and patch the line at the pit board in the Deep. Work the organ's bellows in the church, beat what answers, and run the tuning knob to the radio before the clock runs out. With both done, close the junction box in the crypt and hold it for 75 seconds, then tune the radio as before. The line number changes every match. Bots carry, hold, ride in and patch the line. A player, or the player in bot mode, starts the organ, closes the junction box and locks the last frequency. Each step can be practised from step select."

##### Code
Engine:
- `quest_manager.gd` `_process` :689: after `_tick_pending()`, `_tick_timers(delta)` arms `params.time_limit` while the step is active and its `while_flag` is set; at 0 it calls `fail(qid, sid, &"timeout")`.
- `quest_manager.gd`: new `static time_limit_now(tl, humans, bots) -> float` and `time_left(qid, sid) -> float` (-1 = no clock).
- `quest_manager.gd`: `fail` :522-531 and `_complete` :844-856 clear the clock; `net_state`/`apply_net_state` :1104-1111 carry it as "t"; `validate` :1187-1214 wants `s` > 0 and `min_s` <= `s`.
- `gravelight/ui/objective_snapshot.gd:44-58` `step_progress`: a step with a running clock returns `Vector2i(int(left), int(limit))`; a new `static func step_clock(qid, sid, st) -> bool` tells the objective line to draw it as m:ss.
World, new in `gravelight/world/egg/` (R24):
- `inn_egg.gd` `InnEgg` (Node3D): builds every object from map00_egg.json one frame after the quests load (map_root.gd:256-258); listens to `quest_step_completed`, `quest_completed`, `quest_step_failed` (event_bus.gd:78-80) and p1's `boss_defeated`; pays the part-way Scrip; draws the wire; `resync_peer(peer)`; `practice(sid)`; static `radio_missing(qid)`.
- `egg_carry.gd` `EggCarry extends CarryObject`: `step`, `on_down`, `fitted_flag`, `out_flag`; lifts only while its step is active; `_on_player_downed` override (carry_object.gd:130-133) breaks home and calls `fail(..., broken)` or drops at the carrier's feet.
- `ride_arrival.gd` `RideArrival extends CarryCradle`: the host poll above calls `_take` (carry_cradle.gd:68-75); `get_prompt` and `can_interact` overrides (:38-48) refuse a walking human.
- `egg_organ.gd` `EggOrgan extends Interactable`: `interact` summons and tags; `is_holding()` while the tagged boss lives (read at bot_ee.gd:1734); re-arm and leash timers as choir_loft.gd:71-79; the drone loop as field_radio.gd:19.
Changed:
- `gravelight/maps/map_root.gd` after :188: attach `InnEgg` when `map_id` is `map00_crossroads`, `Ladders/ChoirFoot` exists and `skip_deep` is off (One Front included).
- `gravelight/world/field_radio.gd`: export `tune_step` (:6-8); `get_prompt` (:62-65) offers "fit <part>" or "check the radio"; `interact` (:81-93) fits a carried part, else shows up to two missing rows while `tune_step` is closed, else opens the dial; new host `fit_part(pid)`, forwarded like :98-100; `net_callable` (:77-78) adds it.
- `gravelight/world/map04/carry_object.gd:33, :86`: call a new `make_art(parent, at)` that defaults to `_core_art`; Map 4 looks the same.
- `gravelight/world/quest_note.gd`: kind "card" (prompt :70-77, banner :81-89) and export `keep` (:96-113: no hide, no `intel_found`, the flag on each read).
- `gravelight/world/quest_interact.gd:59-64`: export `repeat`: a holdout start leaves `_done` false, so an abandoned stand restarts.
- `gravelight/enemies/foreman.gd` beside `take_damage` :565: `kill_silently()` takes `max_hp * blackout_resist` when that meta is set, else `super()` (zombie.gd:3996-3999).
- `gravelight/net/net_match.gd` beside :320-322: `InnEgg.resync_peer(peer)`.
- `gravelight/bots/bot_ee.gd` `_walk` :1549-1556: a goal on another floor (`floor_id`, bot_crossroads.gd:39-40) goes through `brain.crossroads.cross_to(goal)`.
- `gravelight/bots/bot_crossroads.gd`: new public `cross_to(goal) -> bool` over `_change_floor` (:200-231) and `run` (:294).
- `gravelight/bots/bot_ee_catalog.gd:340-360` `resolve`: optional `quest`; skips nodes whose `quest` property names another quest. One Front loads both quests (smoke_front_session.gd:69) and map01's board task names only the class.
- `tools_src/ai_soak.gd`: :288-291 ee_full to round 20; `_tick_ee` :702-714 also works the organ (s5) and closes the junction box (s8) as the player once a bot is within 25 m or in the crypt; extras :856-862 add steps done and fails per reason.
Bots per step (existing types only; files: bot_ee.gd, bot_crossroads.gd, bot_ee_catalog.gd and the quest rows):

| Step | Bot | Jakub (collect, hold_zone, carry, escort) |
|---|---|---|
| s3, s4, s6 | carry; the bot walks at half speed with the valve or drum; RideArrival takes a walking bot | may carry |
| s5 | hold_zone anchored on the organ; starts it only with a human within 25 m or as the player-bot; holds while the boss lives | may hold |
| s7 | interact_sequence once `line` is known (a read card or a seen card); crosses floors through `cross_to` | never (bot_ee_catalog.gd:110-151) |
| s8 | hold_zone while holdout; the player or the player-bot closes the box, others escort | may hold |

Interfaces:
- `ServiceRules.bonuses_on()`: no bonus id. The Scrip is egg content like the `scrip_all` action (quest_manager.gd:958-960); the Sundry is p4's earn row, earned under Classic as p4 rules.
- `Announcer.note`: `egg_reward` (B) once, when the part-way Scrip lands: `note(&"egg_reward", "map00_radio:s3_valve", {"name": "Glasmacher Calling", "reward": "500 Scrip"})`.
- StatLedger: no new `record.*` key. p1's `eggs.map00_radio` row (steps, done, best_s) already counts this egg from the quest signals.
- BossRoster: `GLBus.boss_defeated(boss_id, tag, weapon_id, by_player)` with tag `choir_foreman` from the `boss_tag` meta (p1's `tag_of`).
- Test profiles: no new block. Maximum for this part: `eggs_done.map00_radio` true, flag `egg_map00_radio` true, p1's `eggs.map00_radio` at its cap.

##### Net
| Message | Path | Decides | Cap |
|---|---|---|---|
| lift, drop, deliver | host to all, `Net.mirror` (carry_object.gd:70, :133; carry_cradle.gd:71) | host | one carrier a part |
| `fit_part(pid)` | client to host, `request_call` as field_radio.gd:98-100 | host checks the part and its step | one fit a part |
| `_net_wire()`, `_net_tag(net_id)`, `_net_knob(at)` | host to all, `Net.mirror` | host | one tagged boss |
| step clock | `net_state` "t" (quest_manager.gd:1104-1111) | host | one clock a timed step |
| late join | `InnEgg.resync_peer` from net_match.gd beside :320-322: parts, carriers, wire, tag | host | once a join |
| part-way Scrip | host only, `Economy.grant` per id as quest_manager.gd:958-960 | host | once a match |

##### UI
- Objective line: the knob clock ("0:47") from `step_progress`; p6 styles it.
- Radio prompts: "Hold [E] to fit the valve", "to fit the tuning knob", and "to check the radio", which shows up to two missing rows as a local banner with a static burst.
- Tower foot: a human on foot with the drum reads "Too heavy to string from the ground. Ride it in."
- Pit board and card: the existing Switchboard UI (switchboard.gd:48-54) and note banner (quest_note.gd:81-89).
- Step select (p6's button): p6's `start_egg_step` runs `debug_skipto`, then `InnEgg.practice(sid)` opens the doors, zones and Deep route, gives Scrip, places the knob for s6 and moves the local player to `practice.spawn`. Rows are the quest's steps in array order with the objectives titles; mouse and controller come from p6's list.

##### Sound and look
- New loop `organ_drone`: `gravelight/audio/sfx/world/egg/organ_drone_01.wav`, 8 s seamless, made by a new `tools/synth_organ_drone.py` (three sine stops at 65.4, 98 and 130.8 Hz, a 0.6 Hz bellows swell, soft breath noise). Own work, CC0, with `LICENSE.txt` and `SOURCE.txt` in the folder; an audio.json row shaped like `wire_buzz` (:4206-4218), looped.
- Reused: `wire_buzz` (aerial up, junction hum), `glass_break` (:2065), `boss_stomp`, `amb_church_bell_far`, `buy`, `deny`, `radio_static`, `bolt_cycle`.
- Look, all procedural, shadowless lights with fade as choir_loft.gd:36-40: a glass valve with an amber glow on an iron rack; a wooden cable drum with copper wire and "KIRCHTURM" painted on; a brass knob the tagged Foreman wears at the eye on a short chain (head bone if found, else an offset); the aerial as 8 `Props.pipe` segments (the call at inn_deep.gd:380) with two white insulators; an iron junction box with a lever; the pit board is the Switchboard greybox. No models, no insignia, no brand names.

#### Numbers

The rows are in section 4.

#### Tests and smokes
Smokes (headless, Dummy audio, one RESULT line, `quit(1)` on a failed check; `tools/run_smokes.sh .smoke_logs/u40/egg smoke_u40_egg_`):
- `smoke_u40_egg_s3_valve`: skip to s3; a lift puts `ballast` on the carrier; a down puts the valve back on the rack with fail `broken`; a second lift and the radio fit set `egg_valve_fitted`; s4 and s5 are both active; every player has +500 Scrip once.
- `smoke_u40_egg_s4_aerial`: a walking human in the box is refused; the same human mounted on the yard horse (`on_use`) and moved in is taken, `egg_aerial_up` is set and the wire shows; a walking bot carrier is taken.
- `smoke_u40_egg_s5_choir`: the organ summons one tagged Foreman and refuses a second; `kill_silently()` costs 25% and it lives; a kill by player 1 leaves the knob carried by player 1, s5 done, s6 active; a boss freed with no kill re-arms the organ after 20 s.
- `smoke_u40_egg_s6_knob`: clock 90 (1 human), 78 (1 + 3 bots), 66 (4 humans); past the limit: fail `timeout`, knob on the bench, `egg_knob_out` false; a new lift re-arms; the fit completes s6.
- `smoke_u40_egg_s7_line`: the card shows `random_value(line)`; a read sets `egg_line_read` and the bots learn `line`; a wrong plug resets; the right digits complete; a second seed gives another code.
- `smoke_u40_egg_s8_stand`: the box starts the holdout; 12 s with nobody in KRYPTA fails `abandoned`; the box works again; 75 s held completes s8 and opens s2.
Unit tests:
- `test_u40_egg_guard_scope.gd` (the guard diff check): the map00 block holds exactly the 15 expected parts; `key:on_complete`, `key:id`, `key:display_name`, `key:map`, `step:s1_notes` and the bell block keep their pre-U40 hashes; `s2_tune.on_complete` and the quest `on_complete` equal pinned copies; two files.
- `test_u40_egg_graph.gd`: `validate()` is clean; s3 alone after s1; s4 and s5 together after s3; s8 needs s6 and s7; s2 needs s8; `line` has 3 digits and moves with the seed.
- `test_u40_egg_time_limit.gd`: `time_limit_now` rows; the clock arms only with its flag; `timeout` runs the fail list; complete clears it; `net_state` carries it; bad rows fail `validate`.
- `test_u40_egg_carry.gd`: home and in-place drops; `out_flag`; `fit_part` takes only the active step's part; RideArrival takes a mounted human and a walking bot, refuses a walking human; `kill_silently` with and without the meta.
- `test_u40_egg_data.gd`: every map00_egg.json point inside its zone; the 24 ids in lines.json and in the manifest `files` or `missing`; eight objectives rows with a story over 80 characters; missing rows and practice spawns for s3 to s8.
- `test_bot_ee.gd:49-57` already validates every quest's bot tasks, so the six new tasks must pass `BotEECatalog.validate`.
Soak: `tools/ai_soak.sh --scenario=ee_full --runs=3 --until-egg` passes when 2 of 3 runs complete by round 20; the log names each step done or failed (ai_soak.gd:294-299). `--scenario=botmode --runs=3 --until-egg --max-round=25` is the solo run (the player-bot alone) and is gated too: it passes when 2 of 3 runs complete.
Acceptance: a seeded solve (s7 smoke, two seeds); a boss whose drop is the knob (s5); a timed stand and a timed carry (s8, s6); two threads open at once (graph test); a payoff (s2 unchanged, part-way Scrip); a smoke per step; the guard diff limited to the map00 block; the soak rule; the 24 lines baked or listed `missing`; One Front still loads both quests (smoke_front_session.gd:69).

#### Pinned tests and fixtures that change on purpose
| File:line | Change | Why |
|---|---|---|
| gravelight/tests/fixtures/u11_egg_guard.json:5-15 | regenerated: `_file`, `key:version`, `key:bot_knowledge`, `step:s2_tune` change; `key:random` and six steps added | the egg grows in place (_critic.md:571-577) |
| gravelight/tests/unit/test_quest_graph.gd:44-52 | after the notes, s3 active and s2 locked; `debug_skipto` s2 before the locks | s2 waits for s8 |
| gravelight/tests/unit/test_quest_graph.gd:81-134 | skip to s2 and clear the queued new lines before the checks at :115-117 | new on_start lines queue first |
| gravelight/tests/unit/test_bot_ee.gd:197-199, :415-418, :507-510 | `debug_skipto` s2 for `debug_complete` s1 | s2 is not next after s1 |
| gravelight/tests/unit/test_objective_log.gd:334 | loop over all eight steps | every step needs a story and a setup line |
| gravelight/tools_src/smoke_front_quests.gd:47-64 | `debug_skipto(INN, s2_tune)` after :48 | the short One Front flow stays; new steps have own smokes |
| gravelight/tools_src/smoke_m2.gd:258-264 | the same after :258 | same |
| gravelight/tools_src/smoke_ee_bots.gd:119-139, :186-204 | skip s3 to s8 once s1 is done | a boss and a stand do not fit the 300 s budget (:36); the soak covers them |
| gravelight/tools_src/smoke_bot_ai.gd:137-149 | the same before the 2-of-3 check | :149 keeps its meaning |
| gravelight/tools_src/shots_objectives.gd:70 | `debug_skipto` s2 before the first submit | the dial stays closed until s2 |
| tools_src/ai_soak.gd:288-291, :702-714, :856-862 | round 20; organ and box commits; step counters | the soak proves eight steps |

#### Calls made here (logged as T-542)
- The radio is repaired before it is tuned (valve, aerial, knob, line, warm junction): every new step feeds the payoff that exists.
- Thread A is s4 then s7, thread B is s5 then s6, both after s3, joined at s8: one easy step, two threads at once, one stand to close.
- 500 Scrip after s3, paid by InnEgg; the Common Sundry is p4's `earn.eggs` row `{"key": "map00_radio:s3_valve", "give": {"carters_wedge": 1}, "once": false}`: no reward key enters the hashed quest file (T-526).
- No ServiceRules bonus id: the Scrip is egg content and p4 keeps Sundries earned under Classic.
- Step titles live in objectives.json, not in the quest file: a `title` in `s1_notes` would change its pinned hash.
- The ride takes the yard horse or the Krad; humans must be mounted, bots, bot-driven players and companions may walk: they cannot mount (horse.gd:178).
- Arrival reads each mount's `rider` on the host: `p.carry` is set only for the local rider (horse.gd:158).
- The organ summons at the aisle and spends the loft ambush; a live loft Foreman is used instead: two Foremen at once is too much for the first map.
- Blackout resistance is a meta read by a new `Foreman.kill_silently`: untagged Foremen keep today's behaviour.
- The knob goes to the killer, lands at the aisle from the loft and lies at the death spot without a killer: nobody climbs or searches for it.
- The clock is 90 s, 8 s less per extra human and 4 s per bot, never under 60; a timeout sends the knob home: a retry is a walk, never a second boss.
- The valve breaks home on a down; the drum and knob drop where the carrier fell: the glass valve is the step's joke.
- The seed is a 3-digit line code on a card that stays readable: existing `random` and `random_key`, and every player can read it.
- BotEE target lookup skips another quest's nodes: One Front loads both quests and map01's board task names only the class.
- The stand is a KRYPTA holdout with the engine's split: crypt kills sit above y -6.5, so the bell egg's echoes ignore them (deep_bell.gd:108).
- s5 and s8 bring their own enemies: Egg Mode suppresses boss rounds (audit H19), so step select still works.
- Objects attach at run time from one script and one data file: no map00.tscn regeneration, no navmesh change.
- No new bot task type; one leg through BotCrossroads: the Deep's floor-change code already works.
- No `save_point` on new steps: it stores the quest id only (audit H16).
- Step XP stays 500 a step and one Inn run may finish `w_eggstep_5`: eight real steps earn it.
- Soak gate 2 of 3 by round 20 for ee_full, and 2 of 3 by round 25 for the solo botmode run: in ee_full the harness acts as the player, so only botmode shows that the player in bot mode can finish the egg.
- 24 takes, no Jakub lines, the Pittsburgh and monocle jokes go to the squad, and the dead only keep habits.

#### Build order inside the section
1. After A7 and p1's `boss_defeated`: run `test_u11_egg_guard` green; copy the pre-U40 hashes into `test_u40_egg_guard_scope.gd`.
2. The clock: `quest_manager.gd`, `objective_snapshot.gd`, `test_u40_egg_time_limit.gd`.
3. The world kit: `carry_object.gd`, `quest_note.gd`, `quest_interact.gd`, `foreman.gd`, `field_radio.gd`, `gravelight/world/egg/*.gd`, `data/gravelight/map00_egg.json`, `map_root.gd`, `net_match.gd`, `test_u40_egg_carry.gd`.
4. One commit: `map00_radio.json` v3, `objectives.json`, the snapshot (`egg_guard_snapshot.gd`) and a `git diff` showing only :5-15 moved, every pinned file in the table above, `test_u40_egg_graph.gd`, `test_u40_egg_data.gd`.
5. Bots: `bot_ee.gd`, `bot_crossroads.gd`, `bot_ee_catalog.gd`.
6. Smokes: six `smoke_u40_egg_*.gd` with their `.tscn`.
7. Voice: `lines.json`, the audio manifest, lip-sync files; bake or stand-in.
8. Sound and look: `tools/synth_organ_drone.py`, `gravelight/audio/sfx/world/egg/`, `audio.json`.
9. Step select: add `InnEgg.practice(step)` to `U40Shortcuts.start_egg_step` right after `debug_skipto` (u40_shortcuts.gd), and extend `smoke_u40_buttons` to start at `s6_knob`.
10. Soak: `ai_soak.gd`; three ee_full runs and three botmode runs, results in the run log.
11. Docs: `EASTER_EGGS.md` §4 and §5; the wiki text to the lead.

#### Not built in this order, and why
- A generic shootable target: the boss is the shoot step.
- The `m0_glasmacher_calling` cutscene: it stays unwired.
- A new bot task type, bot weight in holdout waves, a new status row (the valve and drum reuse `ballast`, enemies.json:540-543).
- FrontPractice lessons: p6's step select covers practice.
- A map00.tscn regeneration, a navmesh change, a second quest file, a new profile block.

#### Disagreements with the frame
- Code location. The frame puts new code under `gravelight/progression/`, Every object the map attaches at run time lives in `gravelight/world/` (map_root.gd:182, :186, :190-192), so ruling R24 puts the four world classes in `gravelight/world/egg/`.
- Squad scaling against the engine limit. The frame asks for humans plus weighted bots, but also limits the engine to a clock, an arrival sensor and maybe a target. Holdout waves count humans only (`GameState.is_solo()`, quest_manager.gd:732-734); weighting bots there would be a fourth engine change. The stand keeps the split and only the new clock weights bots.

## 3. The save and sync design

This section puts the design in one place. The detail is in section 2: A5 (2.1) owns the local save, A6 (2.6) owns
the cloud. A row here and a part's text should never disagree; if they do, this section wins.

### 3.1 The local save

- **One version step.** The profile goes from 6 to 7 once, with A5. A version 6 fixture is made with version 6 code
  before the bump (`make_profile_v6_fixture.gd`, from the version 3 fixture with every block filled), because no
  real save is read.
- **Blocks, not renames.** Everything new is a top-level block with its own `v` and a pure shaper. `ProfileBlocks`
  holds one registry row per block (key, defaults, shaper, byte estimate, merge kind, the builder of its maximum).
  The shapers run from the tail of `migrate()` that runs on every load, import and cloud pull, and from each block's
  accessor. A section that merges after A5 adds its registry row and no version step.
- **Old numbers.** Personal counters in `record` are seeded once from the version 6 keys with `maxi()`, so a repeat
  run is harmless. The squad-wide flat totals (downs, Scrip, doors, boards) stay frozen as they are and are shown as
  "before UPDATE 40". Readers that unlock things from them go through `RecordBook.career()`, which adds the frozen
  total and the personal one, so no unlock path closes.
- **Time.** Per map, survivor and mode buckets start at zero; "earlier" is the total minus the buckets and can never
  go below zero, so the sum test holds on a migrated save.
- **An older build.** A build that is one or more sections behind keeps a newer file's version and the keys it does
  not know (`profile_save.gd:221-227`), and advances only the totals it knows. The next newer build repairs the
  blocks through the shapers on load. Nothing a newer build wrote is lost.
- **Writing.** Today's write order stays (temporary file, three rolling backups, rename). The headless guard covers
  every new file. Test runs use `--qa-profile=<name>`, which points the profile and the settings at `user://_qa_<name>`
  files, and every run in this update also has its own user folder (T-517).
- **History.** The last 50 matches live in one sibling file, `<profile path>.history.json`: compact JSON, temporary
  file then rename, no backups, at most 16 KB a match (other players' lists are cut first), about 800 KB at most. It
  is written twice a match: the player's own record in `finish_match`, so a quit keeps it, and the other columns
  when the report screen closes. It is not exported, not synced, and kept as this PC's matches on an import, because
  it holds other players' names.
- **Size.** The maximum profile must stay under 320 KB indented and 512 KB exported. A test builds the maximum
  profile from every block's own maximum and checks both. The import cap stays 2 MB.

| Block | Section | Holds | Full size, indented | Merge kind in the cloud |
|---|---|---|---|---|
| `record` | A5 | every counter of order :95-102, personal from version 7 on | 12 KB | deep (per-enemy detail can be cut) |
| `best_runs` | A5 | per map, solo and squad: round, time, squad, survivor, where it ended, Classic flag | 8 KB | best |
| `unseen` | A5 | the announcer's "new" queue, at most 64 | 3 KB | not sent |
| `gun_history` | A5, A8 | per gun: kills, headshots, boss kills, maps, bosses faced, best round, first and last use; A8 adds deeds and a name | 18 KB | deep (deed lists can be cut; the name is never sent) |
| `loadouts` | A1 | named loadouts (3 to 10) | 4 KB | not sent (the names stay on this PC) |
| `builds` | A2 | one saved build per gun | 3.5 KB | block: `Builds.merge_block` (newest build per gun) |
| `perk_notes` | A3 | Maker's Notes owned and switched off | 2.8 KB | block: `PerkNotes.merge_block` (union of owned; off from the newer side) |
| `sundries` | A4 | earned and used per item, items paid for and seen | 3 KB | block: `Sundries.merge_block` (larger of each counter; unions) |
| `social` | A6 | muted codes, rivals done | 3 KB | newest |
| `vehicles` | A7 | vehicle XP, picks and seen (unlocks come from the level) | 0.5 KB | block: `VehicleLoadout.merge_block` (the larger XP and `seen`, the local picks) |
| `vows` | A8 | vows kept and broken, career | 1 KB | deep |

### 3.2 The cloud copy and sync

- **Signed in** means registered with the friends service (the friends id and this PC's secret) with online features
  on. There are no accounts, no Supabase Auth, no email and nothing personal on the service.
- **What the cloud holds.** A capped progression subset, never the whole profile and never the history: compact
  JSON, gzipped, base64, at most 30,000 characters on the client and 32,768 on the service. When over, it cuts in
  order (deed lists, then per-enemy detail) and says what was cut.
  Spendables and unlocks are never cut. Loadout names, gun names and the history never leave the PC.
- **When.** The local file is always written first. Uploads happen in the menus only, never in a match, when the
  file has changed, with a revision number so a stale copy cannot overwrite a newer one. A failed upload is retried
  later. That is how playing offline never loses progress on a PC that keeps its files.
- **Merge.** Larger counter wins, lists are unioned, flags are OR-ed, choices come from the side chosen later, best
  runs keep the better row. Rank moves as one unit (prestige, then XP). Requisition Tokens are merged as two growing
  counters: earned is `available + spent.size()`, the larger earned and the union of `spent` are kept, and
  `available` is worked out again. Boards never read a merged save; they take numbers only from match rows.
- **One device.** One PC holds a working secret at a time. Moving to another PC uses today's one-use ticket: the new
  PC claims it, pulls the cloud copy, merges it with its own file and uploads. The old PC's next call fails and it
  stops syncing; what it played after its last upload stays on it until the player moves back the same way. A PC
  that is lost without a ticket cannot be recovered, because there is no account. The wiki and the Friends page say
  this plainly.
- **Kept alive.** The service's idle sweep deletes a player with nothing attached after 14 days and any player after
  90 days away. From migration 0006 a cloud copy or a board row counts as attached, so a solo player's cloud copy is
  kept for 90 days, and the game says so when a code lapses and a new one is made.
- **The browser.** A browser that throws its storage away loses the friends secret too, so the cloud copy is out of
  reach and order :120 cannot be promised there. The game checks whether the browser keeps files and says so on
  the load screen. Export, import and the move ticket do not work in a browser.
- **Steam later.** Three small interfaces (identity, friends, stats), each with a local implementation and no SDK,
  so a Steam version can replace them without touching the callers.
- **Nothing live yet.** Migration 0006 and the sync are written and tested against the mock backends and, if it can
  be started here, a throwaway local PostgreSQL. Until the owner applies 0006, the game says cloud copy, boards and
  compare are "not switched on" and keeps working locally.

## 4. Every unlock, level curve and cap in one table

Every row a part owns, existing ones included, in build order. "Plan" names the part in section 2 that builds it (A8 is section 5). 644 rows. In the A2 rows, "L7 build" is the weapon level that opens a part for a saved build, "bench" is the in-match Scrip price, "(new)" marks a row or key UPDATE 40 adds, and line numbers are those of `data/gravelight/weapons/attachments.json` at master `15356a00d`.

| Kind | Item | Unlocks at or source | Gives | Cap or limit | Under Classic Rules | Data file | Plan |
|---|---|---|---|---|---|---|---|
| Cap | Ledger row | host, one per human per match | the recorded numbers | 4,096 B; tables w 24, e 48, b 16, bt 16, q 16, vh 8, x 48 | recorded | stat_limits.json | A5 |
| Limit | Kills | host `enemy_killed` | `record.kills`, gun kills | 300 per minute | recorded | stat_limits.json | A5 |
| Limit | Damage dealt | host `enemy_damaged` | `dmg.dealt` | 20,000 per hit; 600,000 per minute | recorded | stat_limits.json | A5 |
| Limit | Scrip earned, spent | host | `scrip.*` | 40,000 per minute each | recorded | stat_limits.json | A5 |
| Limit | Downs, revives, doors, boards | host | counters | 8, 15, 8, 60 per minute | recorded | stat_limits.json | A5 |
| Limit | Perks, crate pulls, Crucible uses | host | counters | 12, 15, 8 per round | recorded | stat_limits.json | A5 |
| Limit | Deaths | host | `deaths` | 1 per round played, plus 1 | recorded | stat_limits.json | A5 |
| Limit | Shots (self) and hits (host) | shots: own machine; hits: host, row `ht` | accuracy: `ht` over max(own shots, `ht`) | 1,500 per minute | recorded, never on a board | stat_limits.json | A5 |
| Limit | Damage taken (self) | own machine | `dmg.taken` | 30,000 per minute | recorded, never on a board | stat_limits.json | A5 |
| Limit | Round floor | host round | best runs, boards | 20 s per round since `round_from` | recorded | stat_limits.json | A5 |
| Limit | Egg best time | host `quest_completed` | `eggs.<q>.best_s` | not under 60 s; void after any debug step | recorded | stat_limits.json | A5 |
| Cap | Challenges counted | own commit | `record.challenges` | 20 per match | recorded | stat_limits.json | A5 |
| Cap | Other parts' keys | `StatLedger.add` (host) or `ProfileSave.note_own` (own machine, committed by `commit_self`), called with `<key>`, never `record.<key>` (R23) | stored as `record.<key>` | per key row per match, each part appending its own to `keys`; unknown keys dropped | recorded | stat_limits.json | A5 |
| Limit | Boss damage tally | boss `take_damage` | `bosses.<id>.damage`, row `bt` | hp the hit removed; `max_hp` per instance | recorded | none (rule) | A5 |
| Limit | Melee reach | `validate_hit` | hit accepted | 8.0 m, +1.5 m for a big target | same | net.json | A5 |
| Limit | Damage per claimed hit (existing) | `on_hit` | clamp | 200,000 | same | net.json | A5 |
| Cap | Match history | `finish_match` | 50 reports | 16 KB a record; 800 KB a file | recorded, `classic: true` | service_record.json | A5 |
| Cap | Unseen queue | Announcer tier B or C with a page | "new" marks | 64, oldest dropped | same | announce.json | A5 |
| Cap | Gun history lists | host row and own carry | per gun maps, bosses faced | 12 maps, 16 bosses; a boss counts at 10 % damage share | same | service_record.json | A5 |
| Cap | Best runs | `finish_match` | best solo and squad run per map | 2 per map | kept, marked Classic | service_record.json | A5 |
| Cap | Profile size | maximum test profile | - | 320 KB indented, export 512 KB; import 2 MB (existing) | - | service_record.json; profile_save.gd:15 | A5 |
| Cap | Shared summary (existing) | `trim_summary` | per-peer summary | 8,192 B; ints to 100,000,000; lists 12; news 12; bests 6 | same | after_action.json | A5 |
| Cap | Report rows | ledger row | extra lines per column | 6 | same | after_action.json | A5 |
| Curve | Playtime checkpoint (existing) | `_advance_playtime` | a save | every 120 s | same | progression.json | A5 |
| Source | Launcher line | profile file | hours, rank, matches, best round | those 4 numbers only | same | launcher/src/playtime.js | A5 |
| Source | Board row | a host-registered match, started at round 1 (R3) | one row per map and mode | tracked, not unpaid, not suspect | marked Classic | service_record.json | A5 |
| Source | Squad awards (existing) | `AfterAction.awards` | five awards | 2 or more humans | same | after_action.json | A5 |
| Curve | Rank XP | XP from play | xp_to_next = 800 + 120(n-1) + 6(n-1)^2; rank 40 at 234,234, rank 60 at 652,894 | rank 60 | records as normal | progression.json | A1 |
| Cap | Prestige | rank 60 | emblem, 1 Requisition Token, +1 named loadout | 10 | records as normal | progression.json | A1 |
| Cap | Veteran Level | after prestige 10, 20,000 XP each | badges and cosmetics | 1,000 | records as normal | progression.json | A1 |
| Unlock | Requisition Token | each prestige | opens one Maker's Note step early (A3's path in `tokens.kinds`), or a sidearm or habit row as today | 1 per prestige | may be spent; what it opened is off in the match | progression.json | A1 |
| Cap | Starting perk slots | rank 1 / 10 / 25 | 1 / 2 / 3 habits | 3 | off | muster.json | A1 |
| Unlock | Starting Weapon: m1911 | rank 1 | the default sidearm | value 0 | the only start weapon, no pick | muster.json | A1 |
| Unlock | Starting Weapon: walther_p38 | rank 4 | sidearm | value 0 | off | muster.json | A1 |
| Unlock | Starting Weapon: webley | rank 8 or survivor level 4 | sidearm | value 0 | off | muster.json | A1 |
| Unlock | Starting Weapon: luger_p08 | rank 14 or 4 challenges | sidearm | value 0 | off | muster.json | A1 |
| Unlock | Starting Weapon: kar98k | rank 27 | long gun in slot 0, 15 spare rounds | value 200 (wall) | off | muster.json | A1 |
| Unlock | Starting Weapon: mosin_nagant | rank 33 | long gun, 15 spare rounds | value 300 (wall) | off | muster.json | A1 |
| Unlock | Starting Weapon: m1_carbine | rank 39 | long gun, 30 spare rounds | value 600 (wall) | off | muster.json | A1 |
| Unlock | Starting perk: pay_packet | rank 1 | +250 Scrip at the start | value 250 | off | muster.json | A1 |
| Unlock | Starting perk: whetstone | rank 1 | melee x1.25 | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: full_haversack | rank 2 | start reserve x1.5 | value 100 | off | muster.json | A1 |
| Unlock | Starting perk: boot_grenade | rank 5 | +1 frag at the start | value 250; frags max 4 | off | muster.json | A1 |
| Unlock | Starting perk: carpenters_pencil | rank 6 or 150 boards | +5 Scrip a board | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: field_dressing | rank 7 or 25 revives | +15 s bleedout | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: cool_head | rank 10 | regen delay x0.75 | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: spare_record | rank 12 or 3 challenges | 1 gramophone at the start | value 400 | off | muster.json | A1 |
| Unlock | Starting perk: quick_holster | rank 15 | pistol draw x0.65 | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: long_march | rank 18 or 300 rounds | sprint x1.25 | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: scrounger | rank 21 | ammo price x0.85 | value 0 | off | muster.json | A1 |
| Unlock | Starting perk: steady_hands | rank 28 or 100 revives | revive time x0.8 | value 0 | off | muster.json | A1 |
| Unlock | Equipment slot | rank 13 | one Equipment pick | 1 | off | muster.json | A1 |
| Unlock | Equipment: frag_pouch | rank 13 | +1 frag | value 250; frags max 4 | off | muster.json | A1 |
| Unlock | Equipment: siren_case | rank 19 | 1 gramophone | value 400; gramophones max 3 | off | muster.json | A1 |
| Unlock | Equipment: bandolier | rank 29 | +2 frags | value 500 | off | muster.json | A1 |
| Unlock | Equipment: twin_records | rank 36 | 2 gramophones | value 800 | off | muster.json | A1 |
| Unlock | Equipment: field_kit | rank 41 | +1 frag, 1 gramophone | value 650 | off | muster.json | A1 |
| Unlock | Equipment: quartermaster_case | rank 59 | +2 frags, 1 gramophone | value 900 | off | muster.json | A1 |
| Unlock | Consumables slots 1 / 2 / 3 | rank 16 / 32 / 49 | one pack item each (p4's rows) | 3; p4's values count toward the cap | off | muster.json | A1 |
| Unlock | Starting Tonic slot | rank 44 | one tonic at tier I; counts toward the tonic limit; lost on a down | 1 | off | muster.json | A1 |
| Unlock | Starting Tonic: hawkeye_brandy | rank 44 | tier I | value 1,500 | off | muster.json | A1 |
| Unlock | Starting Tonic: marathon_malt | rank 47 | tier I | value 2,000 | off | muster.json | A1 |
| Unlock | Starting Tonic: blastproof_bock | rank 51 | tier I | value 2,000 | off | muster.json | A1 |
| Unlock | Starting Tonic: second_wind | rank 52 | tier I, co-op only | value 1,500 (co-op price) | off | muster.json | A1 |
| Unlock | Starting Tonic: twin_barrel | rank 53 | tier I | value 2,000 | off | muster.json | A1 |
| Unlock | Starting Tonic: skyhook_sekt | rank 54 | tier I | value 2,500 | off | muster.json | A1 |
| Unlock | Starting Tonic: overclock_cordial | rank 56 | tier I | value 2,500 | off | muster.json | A1 |
| Unlock | Starting Tonic: ironhide_stout | rank 58 | tier I | value 2,500 | off | muster.json | A1 |
| Cap | Starting Tonic list | data | leaves out ledger_lager, rocket_man, cutthroat_kirsch, mole_rat_rum (map-pinned), trigger_tonic, magpie_mead, packmule_porter (over the cap alone) | 8 rows | off | muster.json | A1 |
| Unlock | Named loadouts | rank 1 / 23 / 35 / 43 / 57; +1 per prestige | 3 / 4 / 5 / 6 / 7 saved kits | 10 | kept; a picked kit is not applied | muster.json | A1 |
| Cap | Named loadout name | typed on the PC | 1 to 20 characters, never sent | 20 | no change | muster.json | A1 |
| Cap | Start kit value | every kit | sum of row values; free parts count 0 (R19) | 2,500 (income by round 3 in a squad: 2,608) | no kit | muster.json | A1 |
| Kept | M1911 finish | M1911 kills | cosmetic | none | kept | attachments.json | A1 |
| Cap | Tonics held | perks.json | 6 | 6; the Starting Tonic counts | 4 | perks.json | A1 |
| Cap | Tonic tier | perks.json | tiers II to IV bought in a match | 4; the Starting Tonic is tier I | unchanged | perks.json | A1 |
| Kept | Map 1 egg tonic slot | Requiem egg done | +1 tonic slot on map01 | 7 (Classic 5) | kept, logged | progression.json | A1 |
| Cap | Grenades | player.json, weapons.json | start 2, +2 a round | max 4; habits and Equipment clamp to it | start 2 | player.json | A1 |
| Cap | Gramophones | weapons.json | +1 a round, 2 a pickup | max 3; Equipment clamps to it | start 0 | weapons.json | A1 |
| Cap | Weapon slots | player.json | 2 | 3 with packmule_porter | unchanged | player.json | A1 |
| Kept | Weapon locker | weapon_locker.json | 1 gun kept, 500 Scrip to store | 1 | kept, logged | weapon_locker.json | A1 |
| Cap | Long gun start reserve | muster.json | 15 / 15 / 30 rounds | at most the gun's reserve_max | no long gun | muster.json | A1 |
| Cap | Starting Scrip | economy.json | 500 | +250 pay_packet | 500 | economy.json | A1 |
| Cap | Bleedout | player.json | 45 s; 3 solo self-revives | +15 s field_dressing | 45 s | player.json | A1 |
| Cap | Attachment slots | attachments.json | 5 ids, 3 to 5 shown | 5 | p5's call | attachments.json | A1 |
| Cap | Crucible | economy.json | tier II 7,500, tier III 10,000 | 3 | unchanged | economy.json | A1 |
| Cap | Bank | bank.json | interest 1% a round | 1,000,000 | unchanged | bank.json | A1 |
| Cap | Squad Bonus XP | progression.json | 5% per other human, +10% same squad | 25% (others capped at 15%, +10% same squad) | records as normal | progression.json | A1 |
| Cap | Weapon level | progression.json | XP per kill | 30 | records as normal | progression.json | A1 |
| Cap | Survivor dossier | dossiers.json | 10 levels | 130,000 XP | records as normal | dossiers.json | A1 |
| Cap | Challenges shown | challenges.json | 3 daily, 5 weekly, 3 per map | as shown | records as normal | challenges.json | A1 |
| Cap | Deployment | deployments.json | 50 tiers, cosmetics only, no Coupons, no tokens (R16) | 50 | records as normal | deployments.json | A1 |
| Cap | Identity blob | player_identity.gd | profile card on the wire | 4,096 bytes | no change | player_identity.gd | A1 |
| Cap | Hit damage the host accepts | net.json | per hit | 200,000 | no change | net.json | A1 |
| Curve | Coupons per round survived | each match | 9 (was 6) | match cap 450 (was 300), still reached near round 51 | paid as normal | store.json | A1 |
| Curve | Coupons per challenge | map, career, sealed and squad rows | 20 | inside the match cap | paid as normal | store.json | A1 |
| Curve | Coupons for daily and weekly rows and their bonus | daily and weekly boards | 0 (was 20 a row); XP and cosmetics stay | none | no change | store.json | A1 |
| Curve | First match of the day | none | 0 (was 30) | none | no change | store.json | A1 |
| Cap | Featured discount | Featured shelf | 0% (was 10%); the shelf stays as a showcase | 0 to 50 | no change | store.json | A1 |
| Cap | Bundle discount | bundles | 20% | 0 to 50 | no change | store.json | A1 |
| Cap | One-time Coupon grant | existing profiles | 15 per rank + 400 per prestige | 3,000 | no change | store.json | A1 |
| Cap | Custom moments | Store | card 500, emblem 300 | 24 kept | no change | store.json | A1 |
| Cap | Store stack carry | stack rows | consumables for Coupons at a shown price | the item's rarity `carry` in sundries.json (6 / 4 / 3 / 1); at most 3 a buy; price at least 100 | buying allowed; the pack is off | store.json | A1 |
| Cap | Store ledger | Store | one line a buy | 100 lines | no change | store.json | A1 |
| Unlock | Bot loadout: dutch, deacon | host, each bot | M1911 + whetstone | no more than a new player | off | bots.json | A1 |
| Unlock | Bot loadout: peg, wren | host, each bot | M1911 + pay_packet | no more than a new player | off | bots.json | A1 |
| Kept | Bots' spawn kit | bots.json | Thompson, ironhide_stout, second_wind | none | kept, logged | bots.json | A1 |
| Kept | Bots' bonus perk | bots.json | one free tonic outside the cap | 1 a bot | kept, logged | bots.json | A1 |
| part, bench | `pistol.mag.extended` Extended Mag [model mag_ext] | L4 build; bench 750 Scrip | mag x1.5, reserve x1.2 | costs: reload x1.08 (new) | bench sale only (no fit-my-build) | attachments.json:45 | A2 |
| part, free | `pistol.barrel.compensator` Compensator [model comp] | L7 build; bench 1000 Scrip | recoil v0.7 h0.75 sw0.75 p0.8 rcv1.2 [flash x2.2] | costs: ads x1.05 (new) | bench sale only (no free fit) | attachments.json:66 | A2 |
| part, free | `pistol.barrel.suppressor` Suppressor [model can] | L7 build; bench 1000 Scrip | suppressed [flash x0.25, -9dB] | costs: dmg x0.9; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:87 | A2 |
| part, free | `pistol.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.8 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:125 | A2 |
| part, free | `pistol.grip.checkered` Checkered Grips [model none: gets a generated part] | L2 build; bench 500 Scrip | hip x0.7, draw x0.75 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:150 | A2 |
| part, bench | `pistol.ammo.hollow_points` Hollow-Points [model band] | L9 build; bench 1200 Scrip | head x1.3 | costs: arms x0.85, legs x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:165 | A2 |
| part, bench | `pistol.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 2000 Scrip | dmg x1.2, slow 5%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:183 | A2 |
| part, bench | `smg.mag.extended` Extended Mag [model mag_ext] | L9 build; bench 1250 Scrip | mag x1.5, reserve x1.2 | costs: reload x1.1 | bench sale only (no fit-my-build) | attachments.json:233 | A2 |
| part, bench | `smg.mag.drum` Drum Magazine [model drum] | L13 build; bench 2250 Scrip | mag x2.2, reserve x1.4 | costs: reload x1.4, ads x1.25, move x0.96, draw x1.15 | bench sale only (no fit-my-build) | attachments.json:252 | A2 |
| part, free | `smg.barrel.compensator` Slotted Compensator (renamed: maker's name, :278-280) [model comp] | L7 build; bench 1000 Scrip | recoil v0.7 h0.75 sw0.75 p0.8 rcv1.2 [flash x2.2] | costs: ads x1.05 (new) | bench sale only (no free fit) | attachments.json:277 | A2 |
| part, free | `smg.barrel.suppressor` Suppressor [model can] | L11 build; bench 1500 Scrip | suppressed [flash x0.25, -9dB] | costs: dmg x0.9; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:298 | A2 |
| part, bench | `smg.barrel.long_barrel` Long Barrel [model barrel_ext] | L7 build; bench 1000 Scrip | range x1.4, dmg x1.08 | costs: ads x1.08 | bench sale only (no fit-my-build) | attachments.json:334 | A2 |
| part, free | `smg.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.8 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:355 | A2 |
| part, free | `smg.sights.aperture` Peep Sight Insert [model none: gets a generated part] | L4 build; bench 750 Scrip | aim x0.65 | costs: ads x1.05 | bench sale only (no free fit) | attachments.json:378 | A2 |
| part, free | `smg.grip.foregrip` Vertical Foregrip [model foregrip] | L6 build; bench 900 Scrip | hip x0.75, recoil h0.75 sw0.75 | costs: ads x1.05 (new) | bench sale only (no free fit) | attachments.json:393 | A2 |
| part, free | `smg.grip.sling` Leather Sling [model sling] | L3 build; bench 600 Scrip | sway x0.6, draw x0.85 | costs: reload x1.05 (new) | bench sale only (no free fit) | attachments.json:410 | A2 |
| part, bench | `smg.ammo.hollow_points` Hollow-Points [model band] | L9 build; bench 1200 Scrip | head x1.3 | costs: arms x0.85, legs x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:426 | A2 |
| part, bench | `smg.ammo.ap` Armour-Piercing [model band] | L9 build; bench 1200 Scrip | dmg x1.05, pen +1 | costs: reserve x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:444 | A2 |
| part, bench | `smg.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 2500 Scrip | dmg x1.2, slow 5%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:464 | A2 |
| part, free | `assault.grip.quick_sling` Paratrooper Sling [model sling] | L7 build; bench 1000 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:512 | A2 |
| part, removed | `assault.mag.drum` | - | removed for this class (the smg row does not apply) | - | - | attachments.json:528 | A2 |
| part, free | `assault.sights.scope` ZG 1229 'Vampir' Scope [model scope] | L13 build; bench 2000 Scrip | range x1.25, aim x0.4, sway x0.85 [zoom 0.5] | costs: ads x1.3; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:531 | A2 |
| part, bench | `rifle.mag.extended` Extended Magazine [model mag_ext] | L9 build; bench 1250 Scrip | mag x1.6, reserve x1.2 | costs: reload x1.1 | bench sale only (no fit-my-build) | attachments.json:580 | A2 |
| part, free | `rifle.barrel.flash_hider` Flash Hider [model hider] | L6 build; bench 900 Scrip | recoil v0.85 h0.85 [flash x0.5] | costs: ads x1.04 (new) | bench sale only (no free fit) | attachments.json:601 | A2 |
| part, bench | `rifle.barrel.match` National Match Barrel [model barrel_band] | L7 build; bench 1000 Scrip | range x1.35, dmg x1.1 | costs: ads x1.08 (new) | bench sale only (no fit-my-build) | attachments.json:619 | A2 |
| part, free | `rifle.barrel.suppressor` Suppressor [model can] | L11 build; bench 1500 Scrip | suppressed [flash x0.25, -9dB] | costs: dmg x0.9; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:637 | A2 |
| part, free | `rifle.sights.scope` Rifle Scope [model scope] | L11 build; bench 1500 Scrip | range x1.25, aim x0.4, sway x0.85 [zoom 0.45] | costs: ads x1.3 | bench sale only (no free fit) | attachments.json:675 | A2 |
| part, free | `rifle.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.82 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:701 | A2 |
| part, free | `rifle.grip.quick_sling` Paratrooper Sling [model sling] | L7 build; bench 1000 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:726 | A2 |
| part, free | `rifle.grip.sling` Leather Sling [model sling] | L3 build; bench 600 Scrip | sway x0.6, draw x0.85 | costs: reload x1.05 (new) | bench sale only (no free fit) | attachments.json:740 | A2 |
| part, free | `rifle.grip.cheek_pad` Cheek Pad [model cheek_pad] | L4 build; bench 700 Scrip | aim x0.7, recoil v0.85 | costs: draw x1.08 (new) | bench sale only (no free fit) | attachments.json:754 | A2 |
| part, bench | `rifle.ammo.ap` Armour-Piercing [model band] | L9 build; bench 1200 Scrip | dmg x1.05, pen +1 | costs: reserve x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:772 | A2 |
| part, bench | `rifle.ammo.incendiary` Incendiary Rounds [model band] | L11 build; bench 1500 Scrip | ignite 12%/60dps/3s | costs: dmg x0.95 (new) | bench sale only (no fit-my-build) | attachments.json:792 | A2 |
| part, bench | `rifle.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 2500 Scrip | dmg x1.2, slow 5%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:817 | A2 |
| part, free | `bolt.mag.stripper` Stripper Clip Pouch [model none: gets a generated part] | L4 build; bench 750 Scrip | reload-part x0.75, reload-empty x0.8 | costs: reserve x0.9 (new) | bench sale only (no free fit) | attachments.json:875 | A2 |
| part, bench | `bolt.barrel.match` Match Barrel [model barrel_band] | L7 build; bench 1000 Scrip | range x1.35, dmg x1.1 | costs: ads x1.08 (new) | bench sale only (no fit-my-build) | attachments.json:890 | A2 |
| part, free | `bolt.barrel.flash_hider` Flash Hider [model hider] | L6 build; bench 900 Scrip | recoil v0.85 h0.85 [flash x0.5] | costs: ads x1.04 (new) | bench sale only (no free fit) | attachments.json:908 | A2 |
| part, free | `bolt.barrel.suppressor` Suppressor [model can] | L11 build; bench 1500 Scrip | suppressed [flash x0.25, -9dB] | costs: dmg x0.9; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:926 | A2 |
| part, free | `bolt.sights.scope` Rifle Scope [model scope] | L11 build; bench 1500 Scrip | range x1.25, aim x0.4, sway x0.85 [zoom 0.32] | costs: ads x1.3 | bench sale only (no free fit) | attachments.json:964 | A2 |
| part, free | `bolt.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.82 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:990 | A2 |
| part, free | `bolt.grip.quick_sling` Paratrooper Sling [model sling] | L7 build; bench 1000 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:1015 | A2 |
| part, free | `bolt.grip.sling` Leather Sling [model sling] | L3 build; bench 600 Scrip | sway x0.6, draw x0.85 | costs: reload x1.05 (new) | bench sale only (no free fit) | attachments.json:1029 | A2 |
| part, free | `bolt.grip.cheek_pad` Cheek Pad [model cheek_pad] | L4 build; bench 700 Scrip | aim x0.7, sway x0.85, recoil v0.85 rcv1.2 | costs: draw x1.08 (new) | bench sale only (no free fit) | attachments.json:1043 | A2 |
| part, bench | `bolt.ammo.ap` Armour-Piercing [model band] | L9 build; bench 1200 Scrip | dmg x1.05, pen +1 | costs: reserve x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:1063 | A2 |
| part, bench | `bolt.ammo.incendiary` Incendiary Rounds [model band] | L11 build; bench 1500 Scrip | ignite 12%/60dps/3s | costs: dmg x0.95 (new) | bench sale only (no fit-my-build) | attachments.json:1083 | A2 |
| part, bench | `bolt.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 2500 Scrip | dmg x1.25, slow 8%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:1108 | A2 |
| part, free | `shotgun.mag.bandolier` Shell Bandolier [model shell_belt] | L4 build; bench 750 Scrip | reload x0.78 | costs: move x0.98 (new) | bench sale only (no free fit) | attachments.json:1176 | A2 |
| part, bench | `shotgun.mag.extended` Extended Tube [model tube_ext] | L9 build; bench 1250 Scrip | mag x1.35, reserve x1.2 | costs: reload x1.08 (new) | bench sale only (no fit-my-build) | attachments.json:1190 | A2 |
| part, free | `shotgun.barrel.choke` Full Choke [model choke] | L6 build; bench 900 Scrip | range x1.35, hip x0.7, aim x0.62 | costs: ads x1.05 (new) | bench sale only (no free fit) | attachments.json:1211 | A2 |
| part, free | `shotgun.barrel.compensator` Spreader Compensator (renamed: maker's name, :1228-1230) [model comp] | L7 build; bench 1000 Scrip | recoil v0.7 h0.75 sw0.75 p0.8 rcv1.2 [flash x2.2] | costs: ads x1.05 (new) | bench sale only (no free fit) | attachments.json:1227 | A2 |
| part, free | `shotgun.sights.bead` Ivory Bead & Rib [model bead] | L2 build; bench 500 Scrip | ads x0.85, aim x0.85 | costs: hip x1.06 (new) | bench sale only (no free fit) | attachments.json:1250 | A2 |
| part, free | `shotgun.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.8 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:1264 | A2 |
| part, free | `shotgun.grip.quick_sling` Paratrooper Sling [model sling] | L7 build; bench 1000 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:1289 | A2 |
| part, free | `shotgun.grip.recoil_pad` Rubber Recoil Pad [model recoil_pad] | L4 build; bench 700 Scrip | recoil v0.8 p0.75 rcv1.2 | costs: draw x1.08 (new) | bench sale only (no free fit) | attachments.json:1303 | A2 |
| part, free | `shotgun.grip.sling` Leather Sling [model sling] | L3 build; bench 600 Scrip | sway x0.6, draw x0.85 | costs: reload x1.05 (new) | bench sale only (no free fit) | attachments.json:1318 | A2 |
| part, bench | `shotgun.ammo.magnum` Magnum Buckshot [model band] | L9 build; bench 1250 Scrip | dmg x1.2 | costs: recoil v1.15 p1.15 | bench sale only (no fit-my-build) | attachments.json:1334 | A2 |
| part, bench | `shotgun.ammo.dragons_breath` Dragon's Breath [model band] | L12 build; bench 1750 Scrip | ignite 30%/50dps/3s | costs: range x0.8 (new); own Crucible block 'Ember Litany': ignite 40%/68dps/3.5s (fix, was the incendiary block) | bench sale only (no fit-my-build) | attachments.json:1352 | A2 |
| part, bench | `shotgun.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 2500 Scrip | dmg x1.2, slow 5%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:1377 | A2 |
| part, bench | `lmg.mag.extended` Extended Belt [model mag_ext] | L12 build; bench 1750 Scrip | mag x1.6, reserve x1.2 | costs: reload x1.15 | bench sale only (no fit-my-build) | attachments.json:1435 | A2 |
| part, free | `lmg.barrel.flash_hider` Flash Hider [model hider] | L7 build; bench 1000 Scrip | recoil v0.85 h0.85 [flash x0.5] | costs: ads x1.04 (new) | bench sale only (no free fit) | attachments.json:1456 | A2 |
| part, free | `lmg.barrel.heavy_barrel` Heavy Barrel [model barrel_ext] | L9 build; bench 1250 Scrip | range x1.25, hip x0.85, aim x0.75, heat-time x1.4 | costs: move x0.97 | bench sale only (no free fit) | attachments.json:1474 | A2 |
| part, free | `lmg.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.8 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:1494 | A2 |
| part, free | `lmg.sights.aa_sight` Spider-Web AA Sight [model aa_ring] | L6 build; bench 900 Scrip | aim x0.75, ads x0.85 | costs: hip x1.1 (new) | bench sale only (no free fit) | attachments.json:1517 | A2 |
| part, free | `lmg.grip.quick_sling` Paratrooper Sling [model sling] | L9 build; bench 1250 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:1533 | A2 |
| part, free | `lmg.grip.bipod` Bipod [model bipod] | L9 build; bench 1250 Scrip | sway x0.5, aim x0.75, recoil v0.75 h0.75 sw0.75 | costs: move x0.97, draw x1.1 | bench sale only (no free fit) | attachments.json:1547 | A2 |
| part, free | `lmg.grip.sling` Assault Sling [model sling] | L6 build; bench 900 Scrip | move x1.05, hip x0.85, draw x0.8 | costs: reload x1.05 (new) | bench sale only (no free fit) | attachments.json:1568 | A2 |
| part, free | `lmg.ammo.tracer` Tracer Belt [model band] | L7 build; bench 1000 Scrip | aim x0.8, hip x0.9 | costs: reserve x0.9 (new) | bench sale only (no free fit) | attachments.json:1585 | A2 |
| part, bench | `lmg.ammo.ap` Armour-Piercing [model band] | L9 build; bench 1250 Scrip | dmg x1.05, pen +1 | costs: reserve x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:1600 | A2 |
| part, bench | `lmg.ammo.incendiary` Incendiary Rounds [model band] | L12 build; bench 1750 Scrip | ignite 12%/60dps/3s | costs: dmg x0.95 (new) | bench sale only (no fit-my-build) | attachments.json:1620 | A2 |
| part, bench | `lmg.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 3000 Scrip | dmg x1.2, slow 5%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:1645 | A2 |
| part, bench | `launcher.mag.ready_rack` Rocket Ready-Rack [model none: gets a generated part] | L11 build; bench 1500 Scrip | reserve x1.5 | costs: move x0.97 | bench sale only (no fit-my-build) | attachments.json:1704 | A2 |
| part, free | `launcher.barrel.muzzle_ring` Muzzle Ring (54/1) [model barrel_band] | L7 build; bench 1000 Scrip | sway x0.78, ads x0.88, move x1.03 | costs: draw x1.08 (new) | bench sale only (no free fit) | attachments.json:1721 | A2 |
| part, free | `launcher.sights.range_sight` Ranging Sight [model none: gets a generated part] | L4 build; bench 750 Scrip | aim x0.55, hip x0.8 | costs: ads x1.1 (new) | bench sale only (no free fit) | attachments.json:1738 | A2 |
| part, free | `launcher.sights.radium` Radium Night Sights [model radium] | L3 build; bench 600 Scrip | ads x0.8 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:1751 | A2 |
| part, free | `launcher.grip.quick_sling` Paratrooper Sling [model none: gets a generated part] | L7 build; bench 1000 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:1776 | A2 |
| part, free | `launcher.grip.shoulder_pad` Padded Shoulder Rest [model none: gets a generated part] | L3 build; bench 600 Scrip | move x1.04, draw x0.8 | costs: sway x1.1 (new) | bench sale only (no free fit) | attachments.json:1789 | A2 |
| part, bench | `launcher.ammo.heat` Hollow-Charge Rockets [model band] | L13 build; bench 2000 Scrip | dmg x1.25 | costs: reserve x0.8 (new) | bench sale only (no fit-my-build) | attachments.json:1804 | A2 |
| part, bench | `launcher.ammo.nachtglas` Nachtglas-Tipped [model band] | L15 build; bench 3000 Scrip | dmg x1.2, slow 5%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:1818 | A2 |
| part, bench | `special.mag.extra_tank` Third Fuel Tank [model none: gets a generated part] | L12 build; bench 1750 Scrip | mag x1.5, reserve x1.25 | costs: move x0.96 | bench sale only (no fit-my-build) | attachments.json:1877 | A2 |
| part, free | `special.barrel.long_nozzle` Long Nozzle [model nozzle] | L9 build; bench 1250 Scrip | reach 9m | costs: move x0.98 (new) | bench sale only (no free fit) | attachments.json:1895 | A2 |
| part, free | `special.grip.quick_sling` Paratrooper Harness [model none: gets a generated part] | L7 build; bench 1000 Scrip | draw x0.92, sprint-reload | costs: sway x1.12 (new) | bench sale only (no free fit) | attachments.json:1913 | A2 |
| part, free | `special.grip.harness` Pack Harness [model none: gets a generated part] | L4 build; bench 750 Scrip | move x1.05, draw x0.8 | costs: sway x1.1 (new) | bench sale only (no free fit) | attachments.json:1926 | A2 |
| part, bench | `special.ammo.napalm` Thickened Fuel [model none: gets a generated part] | L13 build; bench 2000 Scrip | dmg x1.25 | costs: mag x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:1941 | A2 |
| part, bench | `m1911.mag.extended` Extended Mag [hand-fitted M1911KitModels] | L4 build; bench 750 Scrip | mag=12 (base 8), reserve=96 (base 80) | costs: reload x1.08 (new); was the Loadout Pick, now bench-fitted (capacity) | bench sale only (no fit-my-build) | attachments.json:1997 | A2 |
| part, bench | `m1911.mag.drum` Drum Mag [hand-fitted M1911KitModels] | L11 build; bench 1500 Scrip | mag=30 (base 8), reserve=150 (base 80) | costs: reload x1.45, ads x1.35, move x0.97, draw x1.15 | bench sale only (no fit-my-build) | attachments.json:2014 | A2 |
| part, bench | `m1911.barrel.match` Match Barrel [hand-fitted M1911KitModels] | L7 build; bench 1000 Scrip | range x1.5, dmg x1.15 | costs: ads x1.08 (new) | bench sale only (no fit-my-build) | attachments.json:2047 | A2 |
| part, bench | `m1911.barrel.compensator` Compensator [hand-fitted M1911KitModels] | L7 build; bench 1000 Scrip | rpm x1.1, recoil v0.6 h0.6 sw0.6 p0.6 rcv1.25 [flash x2.6] | costs: ads x1.05 (new); bench by the fit rule (rate of fire) | bench sale only (no fit-my-build) | attachments.json:2069 | A2 |
| part, free | `m1911.barrel.suppressor` Suppressor [hand-fitted M1911KitModels] | L7 build; bench 1000 Scrip | suppressed [flash x0.25, -9dB] | costs: dmg x0.9; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:2113 | A2 |
| part, free | `m1911.sights.radium` Radium Night Sights [hand-fitted M1911KitModels] | L3 build; bench 600 Scrip | ads x0.75 | costs: sway x1.08 (new) | bench sale only (no free fit) | attachments.json:2149 | A2 |
| part, free | `m1911.sights.raised_target` Raised Target Sight [hand-fitted M1911KitModels] | L3 build; bench 600 Scrip | aim x0.5 [zoom 0.86] | costs: ads x1.1 (new) | bench sale only (no free fit) | attachments.json:2175 | A2 |
| part, free | `m1911.grip.stock` Detachable Shoulder Stock [hand-fitted M1911KitModels] | L6 build; bench 900 Scrip | sway x0.4, aim x0.85, recoil v0.8 h0.75 sw0.75 | costs: move x0.98, draw x1.25 | bench sale only (no free fit) | attachments.json:2199 | A2 |
| part, free | `m1911.grip.checkered` Checkered Grips [hand-fitted M1911KitModels] | L2 build; bench 500 Scrip | hip x0.7, draw x0.75 | costs: sway x1.08 (new); was the Loadout Pick (75 kills), now arrives free | bench sale only (no free fit) | attachments.json:2230 | A2 |
| part, bench | `m1911.ammo.hollow_points` Hollow-Points [hand-fitted M1911KitModels] | L9 build; bench 1200 Scrip | head x1.35 | costs: arms x0.85, legs x0.85 (new) | bench sale only (no fit-my-build) | attachments.json:2250 | A2 |
| part, bench | `m1911.ammo.nachtglas` Nachtglas-Tipped [hand-fitted M1911KitModels] | L15 build; bench 2000 Scrip | dmg x1.2, slow 6%/0.3/1.5s | costs: reserve x0.8 (new); power gate | bench sale only (no fit-my-build) | attachments.json:2268 | A2 |
| override, removed | `webley.mag.extended` | - | row removed for this gun | - | - | attachments.json:2403 | A2 |
| override, free | `webley.mag.speedloader` Six-Shot Speedloader (renamed: inventor's name, :2405) (added) [model none: gets a generated part] | L4 build; bench 750 Scrip | reload x0.65 | costs: reserve x0.9 (new) | bench sale only (no free fit) | attachments.json:2404 | A2 |
| override, bench | `thompson.mag.drum` 50-Round L Drum (changed: set,scale,r,w,hide_mag,upgraded) [model drum r=0.068 w=0.052 hide_mag=true] | L13 build; bench 2250 Scrip | mag=50 (base 30), reserve=250 (base 210) | costs: reload x1.4, ads x1.25, move x0.96, draw x1.15 | bench sale only (no fit-my-build) | attachments.json:2424 | A2 |
| override, free | `thompson.grip.foregrip` Grooved Foregrip (changed: model) [model blank on purpose: on the gun's own model] | L6 build; bench 900 Scrip | hip x0.75, recoil h0.75 sw0.75 | costs: ads x1.05 (class D*) | bench sale only (no free fit) | attachments.json:2446 | A2 |
| override, free | `thompson.barrel.compensator` Recut Compensator (renamed: maker's name, :2454-2455) (changed: model) [model blank on purpose: on the gun's own model] | L7 build; bench 1000 Scrip | recoil v0.7 h0.75 sw0.75 p0.8 rcv1.2 [flash x2.2] | costs: ads x1.05 (class D*) | bench sale only (no free fit) | attachments.json:2453 | A2 |
| override, bench | `mp40.mag.drum` Twin-Mag Slide (MP40/II) (changed: scale,model,upgraded) [model twin_mag r=0.06 w=0.05] | L13 build; bench 2250 Scrip | mag x2, reserve x1.4 | costs: reload x1.4, ads x1.25, move x0.96, draw x1.15 | bench sale only (no fit-my-build) | attachments.json:2464 | A2 |
| override, removed | `ppsh41.mag.drum` | - | row removed for this gun | - | - | attachments.json:2483 | A2 |
| override, free | `ppsh41.mag.extended` Sectional Box Magazine (changed: price,set,scale,stats,model,upgraded) [model none: gets a generated part] | L4 build; bench 750 Scrip | reload x0.7, ads x0.88, move x1.03 | costs: mag=35 (base 71), reserve=245 (base 284) | bench sale only (no free fit) | attachments.json:2484 | A2 |
| override, removed | `bellwether.mag.drum` | - | row removed for this gun | - | - | attachments.json:2515 | A2 |
| override, free | `bellwether.mag.extended` Sectional Box Magazine (changed: price,set,scale,stats,model,upgraded) [model none: gets a generated part] | L4 build; bench 750 Scrip | reload x0.7, ads x0.88, move x1.03 | costs: mag=35 (base 71), reserve=245 (base 284) | bench sale only (no free fit) | attachments.json:2516 | A2 |
| override, removed | `type100.mag.drum` | - | row removed for this gun | - | - | attachments.json:2547 | A2 |
| override, removed | `fg42.mag.drum` | - | row removed for this gun | - | - | attachments.json:2554 | A2 |
| override, free | `mosin_nagant.sights.scope` PU Scope (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2561 | A2 |
| override, bench | `bren.mag.extended` Long Box Magazine (changed: upgraded) [model mag_ext ext=0.5] | L12 build; bench 1750 Scrip | mag x1.6, reserve x1.2 | costs: reload x1.15 | bench sale only (no fit-my-build) | attachments.json:2571 | A2 |
| override, removed | `sten.mag.drum` | - | row removed for this gun | - | - | attachments.json:2585 | A2 |
| override, bench | `kar98k.mag.trench` Trench Magazine (added) [model trench_mag] | L11 build; bench 1500 Scrip | mag=25 (base 5), reserve=150 (base 50) | costs: ads x1.15, move x0.97 | bench sale only (no fit-my-build) | attachments.json:2592 | A2 |
| override, free | `kar98k.sights.scope` ZF39 Scope (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2616 | A2 |
| override, free | `kar98k.barrel.suppressor` text (name or text only) | as its class row | as its class row | as its class row; desc reworded 'Trials part.' | bench sale only (no free fit) | attachments.json:2622 | A2 |
| override, bench | `m1_garand.mag.extended` T20 Box Conversion (changed: set,scale,model,upgraded) [model trench_mag ext=0.4] | L9 build; bench 1250 Scrip | mag=20 (base 8), reserve=160 (base 96) | costs: reload x1.1; desc reworded 'Trials part.' | bench sale only (no fit-my-build) | attachments.json:2631 | A2 |
| override, free | `m1_garand.sights.scope` M84 Scope (M1C) (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2651 | A2 |
| override, free | `gewehr43.sights.scope` ZF4 Scope (changed: scope,feel) [model scope scope=4.0] | L11 build; bench 1500 Scrip | range x1.25, aim x0.4, sway x0.85 [zoom 0.34] | costs: ads x1.3; own Crucible feel ads_zoom 0.31 (fix: the upgraded scope zoomed less) | bench sale only (no free fit) | attachments.json:2661 | A2 |
| override, bench | `gewehr43.mag.extended` Twenty-Round Box (name or text only) | as its class row | as its class row | as its class row | bench sale only (no fit-my-build) | attachments.json:2672 | A2 |
| override, bench | `m1_carbine.mag.extended` 30-Round Banana Mag (changed: scale) [model mag_ext ext=0.4] | L9 build; bench 1250 Scrip | mag x2, reserve x1.4 | costs: reload x1.1 | bench sale only (no fit-my-build) | attachments.json:2682 | A2 |
| override, free | `m1_carbine.sights.scope` 2.5x Side-Mount Scope (renamed: brand, :2693-2694, :2713-2714) (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2692 | A2 |
| override, bench | `lamplighter.mag.extended` 30-Round Banana Mag (changed: scale) [model mag_ext ext=0.4] | L9 build; bench 1250 Scrip | mag x2, reserve x1.4 | costs: reload x1.1 | bench sale only (no fit-my-build) | attachments.json:2702 | A2 |
| override, free | `lamplighter.sights.scope` 2.5x Side-Mount Scope (renamed: brand, :2693-2694, :2713-2714) (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2712 | A2 |
| override, bench | `stg44.mag.extended` Twin-Pack Magazines (changed: scale,stats,model) [model twin_mag ext=0.4] | L9 build; bench 1250 Scrip | reload-part x0.7, reload-empty x0.8, reserve x1.3 | costs: ads x1.05, draw x1.1 (new; fix: it kept no cost) | bench sale only (no fit-my-build) | attachments.json:2722 | A2 |
| override, removed | `springfield.sights.scope` | - | row removed for this gun | - | - | attachments.json:2741 | A2 |
| override, free | `springfield.sights.high_power` 8x Target Glass (renamed: brand, :2743) (added) [model none: gets a generated part] | L9 build; bench 1250 Scrip | aim x0.6 [zoom 0.2] | costs: sway x1.1, ads x1.1 | bench sale only (no free fit) | attachments.json:2742 | A2 |
| override, free | `springfield.sights.radium` Radium Reticle (changed: model) [model blank on purpose: inside its own scope] | L3 build; bench 600 Scrip | ads x0.82 | costs: sway x1.08 (class D*) | bench sale only (no free fit) | attachments.json:2762 | A2 |
| override, free | `ptrs41.sights.scope` PE Scope (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2773 | A2 |
| override, removed | `ptrs41.barrel.suppressor` | - | row removed for this gun | - | - | attachments.json:2779 | A2 |
| override, removed | `ptrs41.barrel.flash_hider` | - | row removed for this gun | - | - | attachments.json:2780 | A2 |
| override, free | `ptrs41.barrel.muzzle_brake` Muzzle Brake (added) [model brake] | L9 build; bench 1250 Scrip | recoil v0.65 p0.7 rcv1.25 | costs: ads x1.05 (new) | bench sale only (no free fit) | attachments.json:2781 | A2 |
| override, removed | `ptrs41.mag.stripper` | - | row removed for this gun | - | - | attachments.json:2798 | A2 |
| override, removed | `sawed_off.mag.extended` | - | row removed for this gun | - | - | attachments.json:2805 | A2 |
| override, removed | `sawed_off.barrel.compensator` | - | row removed for this gun | - | - | attachments.json:2808 | A2 |
| override, free | `sawed_off.grip.recoil_pad` text (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2811 | A2 |
| override, bench | `bar.mag.extended` 40-Round Magazine (changed: scale) [model mag_ext ext=0.5] | L12 build; bench 1750 Scrip | mag x2, reserve x1.3 | costs: reload x1.15 | bench sale only (no fit-my-build) | attachments.json:2820 | A2 |
| override, free | `bar.grip.bipod` M1918A2 Bipod (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2830 | A2 |
| override, bench | `mg42.mag.extended` 250-Round Belt Box (changed: scale,model) [model belt_box ext=0.5] | L12 build; bench 1750 Scrip | mag x2, reserve x1.3 | costs: reload x1.15 | bench sale only (no fit-my-build) | attachments.json:2840 | A2 |
| override, free | `mg42.grip.bipod` Heavy Zweibein (changed: replace_legs) [model bipod replace_legs=true] | L9 build; bench 1250 Scrip | sway x0.5, aim x0.75, recoil v0.75 h0.75 sw0.75 | costs: move x0.97, draw x1.1 | bench sale only (no free fit) | attachments.json:2851 | A2 |
| override, free | `mg42.barrel.flash_hider` Mündungsfeuerdämpfer (name or text only) | as its class row | as its class row | as its class row | bench sale only (no free fit) | attachments.json:2858 | A2 |
| override, bench | `m1919.mag.extended` 250-Round Belt Box (changed: scale,model) [model belt_box ext=0.5] | L12 build; bench 1750 Scrip | mag x2, reserve x1.3 | costs: reload x1.15 | bench sale only (no fit-my-build) | attachments.json:2868 | A2 |
| override, free | `m1919.grip.bipod` M2 Bipod (changed: replace_legs) [model bipod replace_legs=true] | L9 build; bench 1250 Scrip | sway x0.5, aim x0.75, recoil v0.75 h0.75 sw0.75 | costs: move x0.97, draw x1.1 | bench sale only (no free fit) | attachments.json:2879 | A2 |
| override, free | `m1919.barrel.heavy_barrel` Spare Barrel & Asbestos Mitt (changed: stats,model) [model none: gets a generated part] | L9 build; bench 1250 Scrip | heat-time x1.6, aim x0.8 | costs: move x0.97 restored (fix: the override replaced the stats group) | bench sale only (no free fit) | attachments.json:2886 | A2 |
| override | `panzerschreck` (empty entry) | - | uses its class table whole | - | - | attachments.json:2898 | A2 |
| override | `flamethrower` (empty entry) | - | uses its class table whole | - | - | attachments.json:2899 | A2 |
| part, free (new) | `kar98k.lug.knife_bayonet` Knife Bayonet [model knife_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.kar98k.options.lug (new) | A2 |
| part, free (new) | `mosin_nagant.lug.spike_bayonet` Spike Bayonet [model spike_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.mosin_nagant.options.lug (new) | A2 |
| part, free (new) | `m1_garand.lug.knife_bayonet` Knife Bayonet [model knife_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.m1_garand.options.lug (new) | A2 |
| part, free (new) | `springfield.lug.knife_bayonet` Knife Bayonet [model knife_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.springfield.options.lug (new) | A2 |
| part, free (new) | `m1_carbine.lug.knife_bayonet` Knife Bayonet [model knife_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.m1_carbine.options.lug (new) | A2 |
| part, free (new) | `trench_gun.lug.knife_bayonet` Knife Bayonet [model knife_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.trench_gun.options.lug (new) | A2 |
| part, free (new) | `type100.lug.knife_bayonet` Knife Bayonet [model knife_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.type100.options.lug (new) | A2 |
| part, free (new) | `sten.lug.spike_bayonet` Spike Bayonet [model spike_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.sten.options.lug (new) | A2 |
| part, free (new) | `fg42.lug.spike_bayonet` Folding Spike Bayonet [model spike_bayonet] | L16 build; bench 500 Scrip | melee becomes the bayonet (weapons.json melee.bayonet: 150 dmg, reach 2.4 m, swing 0.65 s, arc 50 deg); ranks just above the trench knife, so a bought Bowie or E-Tool still wins | costs: ads x1.05, sway x1.05; one lug per gun | not sold (new row, classic false) | attachments.json weapons.fg42.options.lug (new) | A2 |
| part, free (new) | `pistol.grip.lanyard` Lanyard Ring [model lanyard] | L17 build; bench 500 Scrip | draw x0.8, sway x0.9 | costs: reload x1.05 | not sold (new row, classic false) | attachments.json classes.pistol.options.grip (new) | A2 |
| part, free (new) | `pistol.grip.board_stock` Board Stock [model board_stock] | L18 build; bench 900 Scrip | sway x0.45, aim x0.85, recoil v0.8 h0.8 | costs: move x0.98, draw x1.25 | not sold (new row, classic false) | attachments.json classes.pistol.options.grip (new) | A2 |
| part, free (new) | `assault.grip.bipod` Clamp-On Bipod [model bipod] | L19 build; bench 1250 Scrip | sway x0.6, aim x0.8, recoil v0.8 h0.8 | costs: move x0.97, draw x1.1 | not sold (new row, classic false) | attachments.json classes.assault.options.grip (new) | A2 |
| part, free (new) | `bolt.grip.bipod` Rest Bipod [model bipod] | L20 build; bench 1250 Scrip | sway x0.55, aim x0.8 | costs: move x0.97, draw x1.1 (sniper via like; ptrs41 null: its own bipod) | not sold (new row, classic false) | attachments.json classes.bolt.options.grip (new) | A2 |
| part, experimental (new) | `pistol.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.pistol.options.mag (new) | A2 |
| part, experimental (new) | `pistol.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.pistol.options.barrel (new) | A2 |
| part, experimental (new) | `pistol.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.pistol.options.grip (new) | A2 |
| part, experimental (new) | `pistol.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.pistol.options.barrel (new) | A2 |
| part, experimental (new) | `pistol.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.pistol.options.grip (new) | A2 |
| part, experimental (new) | `pistol.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.pistol.options.sights (new) | A2 |
| part, experimental (new) | `smg.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.smg.options.mag (new) | A2 |
| part, experimental (new) | `smg.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.smg.options.barrel (new) | A2 |
| part, experimental (new) | `smg.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.smg.options.grip (new) | A2 |
| part, experimental (new) | `smg.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.smg.options.barrel (new) | A2 |
| part, experimental (new) | `smg.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.smg.options.grip (new) | A2 |
| part, experimental (new) | `smg.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.smg.options.sights (new) | A2 |
| part, experimental (new) | `rifle.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.rifle.options.mag (new) | A2 |
| part, experimental (new) | `rifle.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.rifle.options.barrel (new) | A2 |
| part, experimental (new) | `rifle.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.rifle.options.grip (new) | A2 |
| part, experimental (new) | `rifle.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.rifle.options.barrel (new) | A2 |
| part, experimental (new) | `rifle.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.rifle.options.grip (new) | A2 |
| part, experimental (new) | `rifle.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.rifle.options.sights (new) | A2 |
| part, experimental (new) | `bolt.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never; ptrs41 null (no mag slot) | not sold, not fitted | attachments.json classes.bolt.options.mag (new) | A2 |
| part, experimental (new) | `bolt.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.bolt.options.barrel (new) | A2 |
| part, experimental (new) | `bolt.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.bolt.options.grip (new) | A2 |
| part, experimental (new) | `bolt.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.bolt.options.barrel (new) | A2 |
| part, experimental (new) | `bolt.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.bolt.options.grip (new) | A2 |
| part, experimental (new) | `bolt.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.bolt.options.sights (new) | A2 |
| part, experimental (new) | `shotgun.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.shotgun.options.mag (new) | A2 |
| part, experimental (new) | `shotgun.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.shotgun.options.barrel (new) | A2 |
| part, experimental (new) | `shotgun.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.shotgun.options.grip (new) | A2 |
| part, experimental (new) | `shotgun.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.shotgun.options.barrel (new) | A2 |
| part, experimental (new) | `shotgun.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.shotgun.options.grip (new) | A2 |
| part, experimental (new) | `shotgun.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.shotgun.options.sights (new) | A2 |
| part, experimental (new) | `lmg.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.lmg.options.mag (new) | A2 |
| part, experimental (new) | `lmg.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.lmg.options.barrel (new) | A2 |
| part, experimental (new) | `lmg.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.lmg.options.grip (new) | A2 |
| part, experimental (new) | `lmg.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.lmg.options.barrel (new) | A2 |
| part, experimental (new) | `lmg.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.lmg.options.grip (new) | A2 |
| part, experimental (new) | `lmg.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json classes.lmg.options.sights (new) | A2 |
| part, experimental (new) | `m1911.mag.echo_spring` Echo Spring [model echo_spring] | L24 build and bench; bench 2500 Scrip | kit_refund {chance 0.25}: a kill puts one round back in the magazine (kill branch, weapon_holder.gd:1004) | costs: reserve x0.75, reload x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json weapons.m1911.options.mag (new) | A2 |
| part, experimental (new) | `m1911.barrel.tuning_fork` Tuning-Fork Muzzle [model tuning_fork] | L25 build and bench; bench 2750 Scrip | kit_stagger {chance 0.15}: a hit staggers the zombie (force_stagger); never bosses | costs: recoil v x1.15, ads x1.05; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json weapons.m1911.options.barrel (new) | A2 |
| part, experimental (new) | `m1911.grip.nineteen_cycle` Nineteen-Cycle Buffer Stock [model buffer_stock] | L26 build and bench; bench 2750 Scrip | recoil h x0.2, h_swing x1.6: the sideways kick becomes a fixed, learnable swing | costs: rpm x0.95, draw x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json weapons.m1911.options.grip (new) | A2 |
| part, experimental (new) | `m1911.barrel.pit_lamp` Pit-Lamp Shroud [model pit_lamp] | L27 build and bench; bench 3000 Scrip | kit_flare {4 m, 50 dps, 2.5 s}: close hits set the target alight (existing flare branch) | costs: range x0.8, flash x1.45 (censer); bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json weapons.m1911.options.barrel (new) | A2 |
| part, experimental (new) | `m1911.grip.infirmary_sling` Infirmary Sling [model infirmary_sling] | L28 build and bench; bench 3000 Scrip | kit_heal {4 hp}: a kill gives back 4 health, never while downed (blast_heal pattern) | costs: move x0.95, draw x1.15; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json weapons.m1911.options.grip (new) | A2 |
| part, experimental (new) | `m1911.sights.glassed_bead` Glassed Bead [model glass_bead] | L29 build and bench; bench 3000 Scrip | kit_mark {3 s}: a hit rims the zombie violet on your screen only (Overwatch outline); never HomageBoss | costs: ads x1.1, sway x1.1; bench checks the buyer's level; Jakub refuses; bots never | not sold, not fitted | attachments.json weapons.m1911.options.sights (new) | A2 |
| rule | Crucible drawback keep | upgraded part of a class table | a drawback keeps 80% (was 60% in code) | benefit x1.35 (upgrade_boost) | unchanged | attachments.json:32 (+ upgrade_drawback_keep) | A2 |
| rule | Unlock ladder for existing rows | price | <=500 L2, <=600 L3, <=750 L4, <=900 L6, <=1000 L7, <=1250 L9, <=1500 L11, <=1750 L12, <=2250 L13, power gate L15 | a row's own `level` wins | levels still gate saved builds; bench unaffected | attachments.json unlock_ladder (new) | A2 |
| rule | Lug slot (new) | slot_ids + slots.lug 'Bayonet Lug'; in smg, rifle, bolt, shotgun slot_order | a sixth slot; empty on guns without a lug (drops out of the order) | one bayonet per gun | unchanged rule | attachments.json:3-9, :10-31 | A2 |
| rule | Bayonet melee (new) | a fitted lug part on the gun in hand | melee.json upgrade.bayonet.enabled true, rank_after trench_knife | takedown gun_bayonet needs the fitted part | no bayonet: new rows are not sold | melee.json:35-37 | A2 |
| cap | Start weapon free parts | match start, local human | the saved build's free parts on the start weapon (`Muster.start_weapon`), sidearm or long gun | not counted (sidegrades, R19) | off | service_rules.json (p3) | A2 |
| rule | Bench price | every row | Scrip at the in-match bench; existing rows sold to everyone | one per slot; experimental rows need the buyer's weapon level | existing rows unchanged; rows with classic false not sold | attachments.json price keys | A2 |
| rule | Fit my build (one press) | bench, host decides | fits every bench part of the saved build for the summed price | atomic: short Scrip fits nothing | button hidden | attachments.json (prices) | A2 |
| rule | Free parts on arrival | wall, crate, parcel, dig spot, start weapon (`Muster.start_weapon`) | the saved build's free parts fitted at no cost | level-locked parts skipped | off | attachments.json fit keys | A2 |
| curve | Weapon level | weapon XP | XP to next = 500 + 150 x (level - 1) | max level 30 (75,400 XP) | XP still records | progression.json:640-646 | A2 |
| source | Weapon XP: kill | a kill with the gun | 10 XP | - | records | progression.json:642 | A2 |
| source | Weapon XP: head kill | a head kill with the gun | 15 XP (instead of 10) | - | records | progression.json:643 | A2 |
| source | Weapon XP: round held (new) | round end, standing, at least 1 kill that round | 40 XP to every gun in your slots | xp_round_min_kills 1 | records | progression.json weapon_levels.xp_round (new) | A2 |
| source | Weapon XP: boss share (new) | the player's final host row `bt` (p1), read in `_commit_weapons` | cap x (damage with the gun / boss max health) | 300 per boss id per match, all guns together; share under 0.05 pays 0; shield_cell 0 | records | progression.json weapon_levels.xp_boss_cap, xp_boss_caps, boss_min_share (new) | A2 |
| source | No weapon XP | practice maps, tuned or practice matches | 0 | - | 0 | progression.json:21-24 | A2 |
| cap | Level used at the bench | committed profile level (host: identity lvl) | a level reached mid-match opens its parts next match | - | - | player_identity.gd weapons entry | A2 |
| cap | Identity weapons entries | join | lvl integer per gun at or above the lowest experimental unlock level, with or without a saved build | 48 guns, 4096 bytes; trimming only ever locks | lvl still sent | player_identity.gd:16-21 | A2 |
| cap | Saved builds | the Gunsmith | one build per gun, one part per slot | 48 guns, 6 slots; about 3.5 KB at maximum (test cap 4 KB) | kept, not applied | profile builds (new) | A2 |
| cap | Viewmodel triangles | fully fitted build | every gun's heaviest build | 25,000 per viewmodel; 1,200 per part; 3,800 parts per build | - | test_u40_model_budgets | A2 |
| cap | Gunsmith stage | menu | one SubViewport (`menu_model_view`) | 960x600, MSAA off on Compatibility, 80 ms debounce, zoom 0.7 to 1.6, pitch -20° to 35°, 24 preview models kept (`preview_keep`) | - | ui.json `stage`; menu_gunsmith.gd (new) | A2 |
| cap | Main web pack | attachments GLB in GAME_DIRS | deferred pack | main pack grows at most 3 MB | - | tools_src/web_pack_lists.gd:34-37 | A2 |
| camo | `olive_drab` Olive Drab | 100 kills with the gun | kill camo | - | cosmetic, kept | progression.json:278 | A2 |
| camo | `winter` Winter | 250 kills with the gun | kill camo | - | cosmetic, kept | progression.json:283 | A2 |
| camo | `bronze` Bronze | 500 kills with the gun | kill camo | - | cosmetic, kept | progression.json:288 | A2 |
| camo | `silver` Silver | 1000 kills with the gun | kill camo | - | cosmetic, kept | progression.json:293 | A2 |
| camo | `gold` Gold | 2000 kills with the gun | kill camo | - | cosmetic, kept | progression.json:298 | A2 |
| camo | `nachtglas` Nachtglas | Gold on every base weapon | meta camo | - | cosmetic, kept | progression.json:303-304 | A2 |
| camo | `camo_range_card` | headshots counter 150 | challenge camo | - | cosmetic, kept | cosmetics/camos.json:5 | A2 |
| camo | `camo_low_crawl` | crawlers counter 50 | challenge camo | - | cosmetic, kept | cosmetics/camos.json:20 | A2 |
| camo | `camo_forge_scale` | upgraded counter 200 | challenge camo | - | cosmetic, kept | cosmetics/camos.json:35 | A2 |
| camo | `camo_blackout` | set_piece counter 100 | challenge camo | - | cosmetic, kept | cosmetics/camos.json:50 | A2 |
| camo | `camo_mastery_<class>` x11 | every gun of the class at Gold | class mastery camo | - | cosmetic, kept | cosmetics/camos.json:65-216 | A2 |
| camo (new) | `camo_long_watch` Long Watch (tint 0.42/0.45/0.38, metal 0) | rounds_held counter 150 | challenge camo | counter +1 per round held with the gun | cosmetic, kept | cosmetics/camos.json (new row) | A2 |
| camo (new) | `camo_giants_due` Giant's Due (tint 0.45/0.32/0.18, metal 0.5) | boss_share counter 25 | challenge camo | +1 per boss you dealt at least 5% to with it | cosmetic, kept | cosmetics/camos.json (new row) | A2 |
| finish | `m1911 blued` Blued | 25 M1911 kills | M1911 finish | - | cosmetic, kept | attachments.json:2327 | A2 |
| finish | `m1911 battle_worn` Battle-Worn | 100 M1911 kills | M1911 finish | - | cosmetic, kept | attachments.json:2338 | A2 |
| finish | `m1911 nickel` Nickel | 250 M1911 kills | M1911 finish | - | cosmetic, kept | attachments.json:2349 | A2 |
| finish | `m1911 engraved` Engraved | 500 M1911 kills | M1911 finish | - | cosmetic, kept | attachments.json:2360 | A2 |
| finish | `m1911 nachtglas_inlay` Nachtglas Inlay | 1000 M1911 kills | M1911 finish | - | cosmetic, kept | attachments.json:2372 | A2 |
| pick (folded) | M1911 Loadout Pick | was 75 M1911 kills | folds into builds.m1911 on migration | the block leaves the data | - | attachments.json:2390-2397 | A2 |
| wear (new) | `wear_fresh_issue` Fresh Issue | rounds_held counter 75 on that gun | shader wear 0.12, grime 0.15, scratches 0.10 | GLB guns only; one wear per gun | cosmetic, kept | cosmetics/wear.json (new) | A2 |
| wear (new) | `wear_hard_used` Hard Used | headshots counter 300 on that gun | shader wear 0.85, grime 0.70, scratches 0.80 | GLB guns only; one wear per gun | cosmetic, kept | cosmetics/wear.json (new) | A2 |
| wear (new) | `wear_trench_mud` Trench Mud | crawlers counter 100 on that gun | shader wear 0.60, grime 1.00, scratches 0.55 | GLB guns only; one wear per gun | cosmetic, kept | cosmetics/wear.json (new) | A2 |
| wear (new) | `wear_bright_steel` Bright Steel | boss_share counter 50 on that gun | shader wear 1.00, grime 0.25, scratches 0.90 | GLB guns only; one wear per gun | cosmetic, kept | cosmetics/wear.json (new) | A2 |
| Curve | Tonic mastery (existing) | kills and round ends with the tonic held | 1 a kill, 20 a round end | never spent | records as normal | perks.json upgrades.mastery | A3, A4 |
| Unlock | Tier II / III / IV in a match (existing) | mastery 250 / 1,200 / 1,200 and round 8 / 15 / 15 | the in-match upgrade at the machine | max tier 4; IV is permanent | as p3 sets it | perks.json upgrades | A3, A4 |
| Unlock | Maker's Note 1 gate | tonic mastery 100 | the right to open note 1 | checked, never spent | the page works; notes off in matches | perk_notes.json gates | A3, A4 |
| Unlock | Maker's Note 2 gate | tonic mastery 600 | the right to open note 2 | checked, never spent | the page works; notes off in matches | perk_notes.json gates | A3, A4 |
| Unlock | Maker's Note 3 gate | tonic mastery 2,000 | the right to open note 3 | checked, never spent | the page works; notes off in matches | perk_notes.json gates | A3, A4 |
| Price | Notes 1 / 2 / 3 | Coupons | 60 / 120 / 180 | 360 a tonic; 5,400 for all 45 | may be bought | perk_notes.json prices | A3, A4 |
| Unlock | A note by Requisition Token | one token | one note with no gate and no price | one a token | may be spent | progression.json tokens.kinds (p3) | A3, A4 |
| Cap | Note health | mend notes | health back | 15 a fire, 25 a round per note; never while downed | off | perk_notes.json caps | A3, A4 |
| Cap | Note speed | stride notes | a speed multiplier on its own key | x1.10 and 3 s; never stacks | off | perk_notes.json caps | A3, A4 |
| Cap | Note ward | Rocket Man n2 | no damage | 0.3 s | off | perk_notes.json caps | A3, A4 |
| Cap | Note refund | refund notes | rounds | 2 into the magazine, or a quarter magazine into the reserve; never a wonder weapon | off | perk_notes.json caps | A3, A4 |
| Cap | Note Scrip | Ledger Lager n2, n3 (host) | Scrip with no multipliers | 25 a fire; 100 a match (n2); 9 a round (n3) | off | perk_notes.json caps | A3, A4 |
| Cap | Note mark | Magpie Mead n3 | a drop pulses and pings its place to the squad | 5 s; no number grows (order :79) | off | perk_notes.json caps | A3, A4 |
| Limit | Note relay | each player | the look and sound for the others | 2 a second; the mask 1 a second | off | perk_notes.json | A3, A4 |
| Note | Ironhide Stout n1 Sunday Weight | mastery 100, 60 Coupons or a token | a hit leaves you under 30%: look and sound [rust_hoops / perk_note_ironhide_stout] | cooldown 20 s | off | perk_notes.json | A3, A4 |
| Note | Ironhide Stout n2 Pioneers' Soup | mastery 600, 120 Coupons | the same hit gives back 15 health [rust_hoops / perk_note_ironhide_stout] | once a round | off | perk_notes.json | A3, A4 |
| Note | Ironhide Stout n3 Stopped Feeling the Cold | mastery 2,000, 180 Coupons | a kill while under 30% gives back 5 health [rust_hoops / perk_note_ironhide_stout] | 25 a round | off | perk_notes.json | A3, A4 |
| Note | Second Wind n1 Counted Aloud | mastery 100, 60 Coupons | you revive someone: look and sound [breath_plume / perk_note_second_wind] | none | off | perk_notes.json | A3, A4 |
| Note | Second Wind n2 Let Them Think It a Prayer | mastery 600, 120 Coupons | you revive someone: 10 health back [breath_plume / perk_note_second_wind] | 20 a round | off | perk_notes.json | A3, A4 |
| Note | Second Wind n3 The Pulse | mastery 2,000, 180 Coupons | a squadmate goes down within 20 m: x1.10 speed for 2 s [breath_plume / perk_note_second_wind] | cooldown 15 s | off | perk_notes.json | A3, A4 |
| Note | Trigger Tonic n1 Shift Whistle | mastery 100, 60 Coupons | a reload finishes: look and sound [brass_flick / perk_note_trigger_tonic] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Trigger Tonic n2 Pauli's Hare | mastery 600, 120 Coupons | a reload finishes: x1.05 speed for 1 s [brass_flick / perk_note_trigger_tonic] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Trigger Tonic n3 So Many Seconds | mastery 2,000, 180 Coupons | a bullet kill within 1 s of a reload: 1 round back into the magazine [brass_flick / perk_note_trigger_tonic] | cooldown 8 s | off | perk_notes.json | A3, A4 |
| Note | Twin Barrel n1 Boots Second | mastery 100, 60 Coupons | every 25th kill in a match: look and sound [two_curls / perk_note_twin_barrel] | none | off | perk_notes.json | A3, A4 |
| Note | Twin Barrel n2 Do Not Tell the Major | mastery 600, 120 Coupons | a kill with the magazine's last round: 2 rounds back [two_curls / perk_note_twin_barrel] | cooldown 10 s | off | perk_notes.json | A3, A4 |
| Note | Twin Barrel n3 Rate-of-Fire Tables | mastery 2,000, 180 Coupons | 3 kills in 2 s: x1.05 speed for 1.5 s [two_curls / perk_note_twin_barrel] | cooldown 10 s | off | perk_notes.json | A3, A4 |
| Note | Marathon Malt n1 Above the Treeline | mastery 100, 60 Coupons | hit while sprinting: look and sound [heel_dust / perk_note_marathon_malt] | cooldown 10 s | off | perk_notes.json | A3, A4 |
| Note | Marathon Malt n2 Gentian | mastery 600, 120 Coupons | hit while sprinting: x1.08 speed for 1 s [heel_dust / perk_note_marathon_malt] | cooldown 10 s | off | perk_notes.json | A3, A4 |
| Note | Marathon Malt n3 The Taste of Running Home | mastery 2,000, 180 Coupons | a round starts: x1.10 speed for 3 s [heel_dust / perk_note_marathon_malt] | once a round | off | perk_notes.json | A3, A4 |
| Note | Hawkeye Brandy n1 Wait for the Second Breath | mastery 100, 60 Coupons | an aimed shot after 1.5 s without firing: look and sound [feather_glint / perk_note_hawkeye_brandy] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Hawkeye Brandy n2 Sowa's Exercise Book | mastery 600, 120 Coupons | every 5th head kill: 1 round back into the magazine [feather_glint / perk_note_hawkeye_brandy] | 1 a fire | off | perk_notes.json | A3, A4 |
| Note | Hawkeye Brandy n3 The Owl's Count | mastery 2,000, 180 Coupons | a head kill at 25 m or more: the distance shown for 2 s [feather_glint / perk_note_hawkeye_brandy] | cooldown 4 s | off | perk_notes.json | A3, A4 |
| Note | Packmule Porter n1 Entered as Rounds | mastery 100, 60 Coupons | a round starts: look and sound [chalk_strokes / perk_note_packmule_porter] | once a round | off | perk_notes.json | A3, A4 |
| Note | Packmule Porter n2 Nobody Counts Bread | mastery 600, 120 Coupons | a round starts, from round 2: +1 frag under the max [chalk_strokes / perk_note_packmule_porter] | once a round | off | perk_notes.json | A3, A4 |
| Note | Packmule Porter n3 Standing Order 17 | mastery 2,000, 180 Coupons | a kill with an empty reserve: a quarter magazine into the reserve [chalk_strokes / perk_note_packmule_porter] | once a round; never a wonder weapon | off | perk_notes.json | A3, A4 |
| Note | Blastproof Bock n1 Stand Where the Instructor Stands | mastery 100, 60 Coupons | a blast reaches you: look and sound [blast_cloth / perk_note_blastproof_bock] | cooldown 5 s | off | perk_notes.json | A3, A4 |
| Note | Blastproof Bock n2 He Has All His Fingers | mastery 600, 120 Coupons | a blast reaches you: 5 health back [blast_cloth / perk_note_blastproof_bock] | 15 a round | off | perk_notes.json | A3, A4 |
| Note | Blastproof Bock n3 Course Note | mastery 2,000, 180 Coupons | a blast reaches you: x1.05 speed for 1 s [blast_cloth / perk_note_blastproof_bock] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Overclock Cordial n1 Again | mastery 100, 60 Coupons | the reload burst: look and sound [tape_sparks / perk_note_overclock_cordial] | none | off | perk_notes.json | A3, A4 |
| Note | Overclock Cordial n2 Punched Holes | mastery 600, 120 Coupons | a burst that reaches 5 or more: x1.05 speed for 1 s [tape_sparks / perk_note_overclock_cordial] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Overclock Cordial n3 Read the Tape | mastery 2,000, 180 Coupons | the reload burst: its reach drawn as a ring for 1 s [tape_sparks / perk_note_overclock_cordial] | none | off | perk_notes.json | A3, A4 |
| Note | Skyhook Sekt n1 The Point Was the Landing | mastery 100, 60 Coupons | the hop: look and sound [wing_streaks / perk_note_skyhook_sekt] | cooldown 3 s | off | perk_notes.json | A3, A4 |
| Note | Skyhook Sekt n2 Lift Off | mastery 600, 120 Coupons | the hop: x1.05 speed for 1 s [wing_streaks / perk_note_skyhook_sekt] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Skyhook Sekt n3 Open the Sekt | mastery 2,000, 180 Coupons | a bullet kill in the air: 1 round back [wing_streaks / perk_note_skyhook_sekt] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Magpie Mead n1 Bayonne Rule | mastery 100, 60 Coupons | a drop falls (host): you see it through walls for 3 s [coin_glint / perk_note_magpie_mead] | none | off | perk_notes.json | A3, A4 |
| Note | Magpie Mead n2 Nothing Is Scrap | mastery 600, 120 Coupons | you pick up a drop (host): 5 health back [coin_glint / perk_note_magpie_mead] | 15 a round | off | perk_notes.json | A3, A4 |
| Note | Magpie Mead n3 Until I Say It Is | mastery 2,000, 180 Coupons | your drops pulse and ping their place to the squad for 5 s (host) [coin_glint / perk_note_magpie_mead] | 5 s | off | perk_notes.json | A3, A4 |
| Note | Ledger Lager n1 The Pennies Are Where the Truth Is | mastery 100, 60 Coupons | a round ends: the round's Scrip shown for 3 s [penny_stack / perk_note_ledger_lager] | once a round | off | perk_notes.json | A3, A4 |
| Note | Ledger Lager n2 Coal Merchant's Books | mastery 600, 120 Coupons | every 50th kill: 25 Scrip (host, no multipliers) [penny_stack / perk_note_ledger_lager] | 4 a match | off | perk_notes.json | A3, A4 |
| Note | Ledger Lager n3 Round Figures | mastery 2,000, 180 Coupons | a round ends: Scrip rounded up to the next 10 (host) [penny_stack / perk_note_ledger_lager] | 9 a round | off | perk_notes.json | A3, A4 |
| Note | Rocket Man n1 Forty Minutes Before | mastery 100, 60 Coupons | a rocket jump: look and sound [exhaust_ring / perk_note_rocket_man] | none | off | perk_notes.json | A3, A4 |
| Note | Rocket Man n2 Keep Your Hands | mastery 600, 120 Coupons | a blast jump: 0.25 s with no damage [exhaust_ring / perk_note_rocket_man] | cooldown 8 s | off | perk_notes.json | A3, A4 |
| Note | Rocket Man n3 Keep Your Head Down | mastery 2,000, 180 Coupons | the first blast jump of a round: x1.05 speed for 1.5 s [exhaust_ring / perk_note_rocket_man] | once a round | off | perk_notes.json | A3, A4 |
| Note | Cutthroat Kirsch n1 Kept the Parish Knives | mastery 100, 60 Coupons | a knife kill: look and sound [cherry_arc / perk_note_cutthroat_kirsch] | cooldown 3 s | off | perk_notes.json | A3, A4 |
| Note | Cutthroat Kirsch n2 Once, and Cleanly | mastery 600, 120 Coupons | a knife kill: 5 health back [cherry_arc / perk_note_cutthroat_kirsch] | 20 a round | off | perk_notes.json | A3, A4 |
| Note | Cutthroat Kirsch n3 Sharpened for Nothing | mastery 2,000, 180 Coupons | a knife kill: x1.05 speed for 1 s [cherry_arc / perk_note_cutthroat_kirsch] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Note | Mole Rat Rum n1 Listen with Your Feet | mastery 100, 60 Coupons | a round starts with you below ground: look and sound [falling_grit / perk_note_mole_rat_rum] | once a round | off | perk_notes.json | A3, A4 |
| Note | Mole Rat Rum n2 The Rod Dips | mastery 600, 120 Coupons | a kill below ground: 5 health back [falling_grit / perk_note_mole_rat_rum] | 15 a round | off | perk_notes.json | A3, A4 |
| Note | Mole Rat Rum n3 Before the Ground Does | mastery 2,000, 180 Coupons | a kill below ground: x1.05 speed for 1 s [falling_grit / perk_note_mole_rat_rum] | cooldown 6 s | off | perk_notes.json | A3, A4 |
| Sundry | carters_wedge: Window Wedge / Carter's Wedge (tins, Common; audit T1) | first match; round 10; map00_radio s3_valve, once a tracked match (p8); c_boards_1500 x3; Store 100 | fortify: every board back on the nearest window within 4 m | cooldown 60 s; carry 6; value 100 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | pit_wick: Lamp Wick / Pit Lamp Wick (tins, Common; T2) | Screamer; c_heads_3000 x3; Store 100 | reveal for you: the dead within 20 m marked for 10 s, never a boss | cooldown 45 s; carry 6; 24 marks | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | dry_socks: Dry Socks / Peg's Order of the Day (tins, Common; T10) | 10 matches; Test Pilot; map04a_jette x2 once; c_surv_peg_rounds x3; Store 100 | stride: x1.10 for 10 s, you | cooldown 60 s; carry 6 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | spare_mag: Spare Magazine / Ammer's Spare (tins, Common) | 10 matches x2; round 20; Foreman; c_crates_100 x3; Store 100 | ammo: one magazine into the reserve of the gun in hand | cooldown 45 s; carry 6; never wonder, launcher, special | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | newspaper_frag: Spare Grenade / Wrapped in Newspaper (tins, Common) | map00_radio s1_notes once; c_map_map00 x2; Store 100 | grenade: +1 frag | cooldown 60 s; carry 6; under grenade_max | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | dressing_roll: Bandage Roll / Sister Agnieszka's Roll (tins, Common; R20) | first match x2; s_samaritan x3; Store 100 | mend: 50 health, you | cooldown 45 s; carry 6; never while downed | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | ammo_tin: Ammo Tin / Ammer's Full Tin (tins, Scarce) | The Slender; map04c_cage once; Store 150 | refill: the gun in hand to full | cooldown 90 s; carry 4; never wonder, launcher, special | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | flare_cartridge: Flare / Flare Cartridge (pipes, Scarce; S10) | first egg step; Paul; map01_song once; Store 150 | reveal for every squadmate: the dead within 25 m of you for 12 s | cooldown 90 s; carry 4 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | steady: Steady / A Pipe in A (pipes, Scarce) | round 30; Kranführer; map02_letzte_fahrt s6_boss once; c_map_map02 x1; Store 150 | ammo: one magazine for each squadmate within 12 m | cooldown 90 s; carry 4 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | marching_song: Marching Song / A Pipe in G (pipes, Rare; S3) | 50 matches; the Totenross; map02_letzte_fahrt every; c_kills_10000 x2; Store 250 | stride: x1.08 for 15 s, squad within 15 m | cooldown 120 s; carry 3 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | hold_fast: Hold Fast / A Pipe in D (pipes, Rare) | round 40; Der Kielholer; map01_requiem s6_bells once; map04_kuendigung every; c_map_map01 x1; s_stone_wall x1; Store 250 | fortify: up to 6 windows within 12 m | cooldown 120 s; carry 3 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | soup_kettle: Soup Kettle / Kessler's Field Soup (pipes, Rare; S9) | round 50; Der Koloss; map01_requiem every; c_revives_100 x2; Store 250 | mend: to full, squad within 10 m, not the downed | cooldown 120 s; carry 3 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | egg_basket: Egg Basket / Ammer's Egg Basket (pipes, Rare) | map00_radio after the first, every; Store 250 | grenade: +1 frag, squad within 10 m | cooldown 120 s; carry 3 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | doormat: Doormat / Please Wipe Your Feet (preserves, Common; Y1) | map04d_smile x2 once; c_doors_250 x3; Store 100 | stun: the dead within 3 m pause 0.5 s, at most 8 | cooldown 30 s; carry 6 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | pomp_whistle: Drill Whistle / Feldwebel Pomp's Whistle (preserves, Common; Y9) | 100 rounds x2; map01_wren_tag once; Store 100 | stun: the dead within 6 m stand still 1 s, at most 6; bots within 15 m salute | cooldown 45 s; carry 6 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | postcard_home: Postcard Home (preserves, Common; Y10) | first match; map04b_crew_tags x2 once; s_penny x1; not sold | nothing in the world: a feed line and an end-of-match postcard | cooldown 30 s; carry 6 | pack off; still earned | sundries.json | A3, A4 |
| Sundry | pierogi: Pierogi / Babcia's Pierogi (preserves, Scarce; Y7) | the Cousins; c_surv_dutch_rounds x2; Store 150 | stun: the dead within 5 m stop 2 s, at most 10 | cooldown 90 s; carry 4 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | quince_jam: Quince Jam / Grossmüeti's Quince Jam (preserves, Scarce) | Bordwart; map04_kuendigung s5_kranfuehrer once; c_surv_wren_rounds x2; Store 150 | stride: x1.15 for 8 s, you | cooldown 90 s; carry 4 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | cocoa_flask: Hot Cocoa / The Deacon's Flask (preserves, Scarce) | first revive; the Account Manager; c_surv_deacon_rounds x2; Store 150 | mend: 30 health, squad within 8 m | cooldown 90 s; carry 4 | pack off; still earned and sold | sundries.json; store.json | A3, A4 |
| Sundry | inns_last_jar: Feast Day / The Inn's Last Jar (preserves, One of a Kind) | map00_radio done, once ever; not sold | mend to full and x1.08 speed for 15 s, every squadmate on the map | one use ever; carry 1 | pack off; still earned | sundries.json | A3, A4 |
| Unlock | Pack slots | rank 16 / 32 / 49 (p3) | 1 / 2 / 3 uses a match | 3 | no pack | muster.json (p3) | A3, A4 |
| Cap | Carry by rarity | every grant and buy | stock | Common 6, Scarce 4, Rare 3, One of a Kind 1; a grant past it is dropped and announced | earned as normal | sundries.json rarities | A3, A4 |
| Limit | Shared cooldown | every use | the next use of any slot | 20 s | none | sundries.json limits | A3, A4 |
| Limit | Requests | each player | a judged use | 2 a second; a refusal costs nothing | refused "classic" | sundries.json limits | A3, A4 |
| Cap | Stun | stun items | the dead stand still | 2 s, 10 dead, never a boss | none | sundries.json limits | A3, A4 |
| Cap | Speed | stride items | a speed multiplier on its own key | x1.15, 15 s | none | sundries.json limits | A3, A4 |
| Cap | Reveal and fortify | reveal and fortify items | marks; boards | 24 marks; 6 windows | none | sundries.json limits | A3, A4 |
| Price | Store by rarity | p3's stack rows | Common 100, Scarce 150, Rare 250 Coupons | 3 a buy; carry cap; One of a Kind and the postcard not sold | buying allowed | store.json (p3 kind) | A3, A4 |
| Source | m_first_match | 1 match played | dressing_roll x2, carters_wedge x1, postcard_home x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | m_matches_10 | 10 matches | spare_mag x2, dry_socks x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | m_matches_50 | 50 matches | marching_song x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | m_first_revive | 1 revive | cocoa_flask x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | m_rounds_100 | 100 rounds | pomp_whistle x2 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | m_first_egg | 1 egg | flare_cartridge x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Round 10 / 20 / 30 / 40 / 50 reached | in one match, counted from the round it began on | carters_wedge / spare_mag / steady / hold_fast / soup_kettle | once a match each | earned | sundries.json earn | A3, A4 |
| Source | Boss: foreman | each human present | spare_mag | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: screamer | each human present | pit_wick | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: cousin_hammer, cousin_reach, cousin_alix | each human present | pierogi | once a match for the three | earned | sundries.json earn | A3, A4 |
| Source | Boss: paul | each human present | flare_cartridge | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: the_slender | each human present | ammo_tin | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: der_kielholer | each human present | hold_fast | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: totenross, totenross_fuhrmann | each human present | marching_song | once a match for the two | earned | sundries.json earn | A3, A4 |
| Source | Boss: der_koloss | each human present | soup_kettle | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: kranfuehrer | each human present | steady | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: bordwart | each human present | quince_jam | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: account_manager | each human present | cocoa_flask | once a match | earned | sundries.json earn | A3, A4 |
| Source | Boss: testpilot | each human present | dry_socks | once a match; shield_cell pays nothing | earned | sundries.json earn | A3, A4 |
| Source | Egg: map00_radio:s1_notes | each human present | newspaper_frag x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map00_radio:s3_valve | each human present | carters_wedge x1 | once a tracked match (R20) | earned | sundries.json earn | A3, A4 |
| Source | Egg: map00_radio done | each human present | inns_last_jar x1, then egg_basket x1 each later time | the jar once ever | earned | sundries.json earn | A3, A4 |
| Source | Egg: map01_song done | each human present | flare_cartridge x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map01_wren_tag done | each human present | pomp_whistle x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map01_requiem:s6_bells | each human present | hold_fast x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map01_requiem done | each human present | soup_kettle x1 | every time | earned | sundries.json earn | A3, A4 |
| Source | Egg: map02_letzte_fahrt:s6_boss | each human present | steady x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map02_letzte_fahrt done | each human present | marching_song x1 | every time | earned | sundries.json earn | A3, A4 |
| Source | Egg: map04_kuendigung:s5_kranfuehrer | each human present | quince_jam x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map04_kuendigung done | each human present | hold_fast x1 | every time | earned | sundries.json earn | A3, A4 |
| Source | Egg: map04a_jette done | each human present | dry_socks x2 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map04b_crew_tags done | each human present | postcard_home x2 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map04c_cage done | each human present | ammo_tin x1 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Egg: map04d_smile done | each human present | doormat x2 | once per profile | earned | sundries.json earn | A3, A4 |
| Source | Challenge supply: c_boards_1500 | row complete | carters_wedge x3 | once (row completes once) | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_doors_250 | row complete | doormat x3 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_crates_100 | row complete | spare_mag x3 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_heads_3000 | row complete | pit_wick x3 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_revives_100 | row complete | soup_kettle x2 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_kills_10000 | row complete | marching_song x2 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_map_map00 | row complete | newspaper_frag x2 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_map_map01 | row complete | hold_fast x1 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_map_map02 | row complete | steady x1 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_surv_dutch_rounds | row complete | pierogi x2 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_surv_peg_rounds | row complete | dry_socks x3 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_surv_deacon_rounds | row complete | cocoa_flask x2 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: c_surv_wren_rounds | row complete | quince_jam x2 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: s_stone_wall | row complete | hold_fast x1 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: s_samaritan | row complete | dressing_roll x3 | once | earned | challenges.json | A3, A4 |
| Source | Challenge supply: s_penny | row complete | postcard_home x1 | once | earned | challenges.json | A3, A4 |
| Cap | Cloud copy size | each upload | one cloud copy | 30,000 base64 characters on the client, 32,768 on the service | same | service.json sync.budget_bytes, limits.save_max_bytes | A6 |
| Cap | Cloud copies on the service | first upload | - | 5,000 (`cloud_full`) | same | service.json limits.saves_max | A6 |
| Limit | Cloud uploads and removals | menus only | - | 12 an hour | same | service.json limits.saves_per_hour | A6 |
| Limit | Upload gap | a changed profile in the menus | - | 300 s (after a match and Sync now skip it) | same | service.json sync.upload_gap_s | A6 |
| Limit | Upload check | menus | - | every 60 s | same | service.json sync.check_s | A6 |
| Limit | Pull gap | Friends page opened | - | 3,600 s | same | service.json sync.pull_gap_s | A6 |
| Limit | Retries | a failed call | - | 10, 30, 90, 300 s | same | service.json sync.retry_s | A6 |
| Limit | Waiting squad row | `no_match` | - | 240 min while the game runs | same | service.json sync.pending_max_min | A6 |
| Cap | Summary | each committed match | friends can compare | 1,024 bytes, 32 keys, integers up to 2,000,000,000 or ids | same | service.json limits.summary_max_bytes, summary_keys_max, summary_int_max | A6 |
| Limit | Summary uploads | after a match | - | 12 an hour | same | service.json limits.summaries_per_hour | A6 |
| Limit | Summary reads | Friends page, rivals | - | one a minute | same | service.json limits.summaries_gap_s | A6 |
| Limit | Other reads | boards, cloud copy | - | one per 2 s | same | service.json limits.read_gap_s | A6 |
| Limit | Match registrations | host, eligible exit | squad rows | 6 an hour, kept 60 min, 8 entries | same | service.json limits.matches_per_hour, match_ttl_min, squad_max | A6 |
| Limit | Board submits | eligible match | one board row | 12 an hour | same | service.json limits.boards_per_hour | A6 |
| Cap | Board rows a player | first row per map, board and mode | - | 32 (`boards_full`) | Classic rows share the board, marked Classic | service.json limits.boards_max | A6 |
| Cap | Board page | board read | - | 50 rows | same | service.json limits.board_top_max | A6 |
| Limit | Global listing changes | the switch | - | 6 an hour | same | service.json limits.listing_per_hour | A6 |
| Floor | Time a round | every board row | - | 20 s a round after the first (equals stat_limits.json) | same | service.json limits.round_floor_s | A6 |
| Cap | Match length | every board row | - | 43,200 s | same | service.json limits.match_max_s | A6 |
| Cap | Round | every board row | - | 999 | same | service.json limits.round_max | A6 |
| Floor | Board entry | match end | - | round 5 or more | same | service.json boards.min_round | A6 |
| Limit | Board cache | board page | - | 60 s | same | service.json boards.cache_s | A6 |
| Reward | Rival passed | passing the target | 250 XP | one active; each friend and stat once (50 kept) | granted: XP records under Classic | service.json rivals.xp, rivals.done_max | A6 |
| Rule | Rival chosen | summaries refresh | a rivalry | within 25 percent of their number, mine at least 1 | same | service.json rivals.gap_max_frac, rivals.min_value | A6 |
| Cap | Compare rows | Compare view | - | 8 keys today, 12 at most | same | service.json compare.keys | A6 |
| Cap | Muted players | Mute | hides gestures, chalk, quick chat | 100 codes, plus this match's players without one | same | service.json social.muted_max | A6 |
| Cap | Fallen tags in a summary (design) | the end of a best run | A8's reward | 9 | the lead's call | service.json limits.tags_max | A6 |
| Cap | Friends (existing) | Accept | - | 100 | same | friends.json limits.friends_max | A6 |
| Cap | Requests sent (existing) | Add | - | 20 waiting | same | friends.json limits.pending_out_max | A6 |
| Cap | Requests received (existing) | others' Add | - | 50 waiting | same | friends.json limits.pending_in_max | A6 |
| Cap | Blocks (existing) | Block | - | 100 | same | friends.json limits.blocks_max | A6 |
| Limit | Requests (existing) | Add | - | 6 a minute, 40 a day | same | friends.json limits.requests_per_min, requests_per_day | A6 |
| Limit | Invites (existing) | Invite | - | 10 a minute | same | friends.json limits.invites_per_min | A6 |
| Limit | New codes per address (existing) | register | - | 6 an hour, 20 a day | same | friends.json limits.registers_per_ip_hour, registers_per_ip_day | A6 |
| Limit | New codes in total (existing) | register | - | 30 a minute | same | friends.json limits.registers_per_min_all | A6 |
| Cap | Players on the service (existing) | register | - | 5,000 | same | friends.json limits.players_max | A6 |
| Limit | Ticket claims (existing) | import | - | 10 an hour per address, 60 a minute in total | same | friends.json limits.claims_per_ip_hour, claims_per_min_all | A6 |
| Limit | Heartbeat gap on the service (existing) | heartbeat | - | 1 s | same | friends.json limits.beat_gap_s | A6 |
| Rule | Shown offline after (existing) | heartbeat | - | twice the expected beat plus 15 s | same | friends.json limits.offline_factor, offline_grace_s | A6 |
| Time | Request kept (existing) | Add | - | 30 days | same | friends.json limits.request_ttl_days | A6 |
| Time | Invite kept (existing) | Invite | - | 600 s | same | friends.json limits.invite_ttl_s | A6 |
| Time | Player kept (existing, rule extended) | the last call | - | 90 days; 14 with nothing attached; a cloud copy or a board row now counts as attached | same | friends.json limits.player_ttl_days, idle_ttl_days | A6 |
| Time | Move ticket (existing) | export | - | 7 days | same | friends.json limits.move_ttl_days | A6 |
| Cap | Service card (existing) | register, beat | - | 600 bytes | same | friends.json limits.card_max_bytes | A6 |
| Cap | Display name (existing) | register, beat | - | 24 characters | same | friends.json limits.name_max | A6 |
| Rule | Friend code (existing) | register | - | 9 characters from 25, groups of 3 | same | friends.json code | A6 |
| Timing | Heartbeat (existing) | the hub | - | menus 20 s, lobby 20 s, match 60 s; gaps 5 s and 1.2 s; stops after 60 s in the background; backoff up to 300 s; cache saved every 600 s | same | friends.json heartbeat | A6 |
| Cap | Friends page (existing) | the page | - | 100 rows, 20 recent rows, 3 strip cards, toast 20 s | same | friends.json ui | A6 |
| Cap | Lobby size (existing) | Create | - | 4 players | same | online.json max_players | A6 |
| Time | Rejoin grace (existing) | a drop | - | 60 s | same | online.json rejoin_grace_s | A6 |
| Time | Lobby row (existing) | the host | - | beat 20 s, expires after 120 s | same | online.json lobby_heartbeat_s, lobby_expire_s | A6 |
| Rule | Join code (existing) | Create | - | 6 characters | same | online.json join_code_len | A6 |
| Time | Connect timeout (existing) | Join | - | 15 s | same | online.json connect_timeout_s | A6 |
| Time | Kick block (existing) | Kick, or a blocked joiner | - | 30 s | same | lobby.json kick_block_s | A6 |
| Cap | Recent squadmates (existing) | an online match | - | 20 | same | lobby.json recent_squad_max | A6 |
| Time | Play Again vote (existing) | match end | - | 45 s | same | lobby.json play_again_s | A6 |
| Cap | Unseen entries | every tier C note, and tier B leftovers at match end | a "new" mark until looked at | 64; the oldest go first | Same: unlocks still record, so they are still announced | announce.json `unseen_max` | A9 |
| Cap | Banners per calm window | tier B kinds | one banner and one sound each | 2 per round break, 0.8 s apart; the rest become tier C | Same | announce.json `banner.per_break`, `banner.gap_s` | A9 |
| Limit | Banner time (existing) | `RankUpBanner` HOLD_S and FADE_S (`rank_up_banner.gd:10-11`) | the banner on screen | 2.6 s hold, 0.5 s fade | Same | announce.json `banner.hold_s`, `banner.fade_s` | A9 |
| Limit | Calm: break time left | `RoundManager.break_left`, or the client's own break clock | lets tier B show | more than 1.5 s | Same | announce.json `calm.break_left_s` | A9 |
| Limit | Calm: since this player's last down | `GLBus.player_downed` | lets tier B show | 10 s | Same | announce.json `calm.since_down_s` | A9 |
| Limit | Calm: since the round ended | `GLBus.round_ended` | the round stamp lands first | 3 s | Same | announce.json `calm.since_round_end_s` | A9 |
| Cap | Tier A sound rate | tier A kinds | one `ui_` sound | one per 0.5 s; later rows are silent | Same | announce.json `sound.min_gap_s` | A9 |
| Cap | Burst merge | kinds with `merge` on | one row, "5 attachments unlocked" | notes within 1.0 s | Same | announce.json `merge_s` | A9 |
| Cap | Menu toasts | untoasted unseen entries | a passive toast | 3 per menu visit, 3 s each, never over an invite | Same | announce.json `toast.per_visit`, `toast.show_s` | A9 |
| Cap | Link and tab counts | unseen entries per place and tab | a number on the link or tab | 1 to 9, then "9+" | Same | announce.json `badge_max` | A9 |
| Cap | Squad feed rows (existing) | `squad_feed.gd:63`, :67 | progress rows join medal rows | 5 rows, 6 s each | Same | squad_social.json `feed.rows`, `feed.show_s` | A9 |
| Cap | After-Action lines per column (existing) | `after_action.gd:558` | report lines | 4, then "+N more in the menus" | Same | after_action.json `column_lines_max` | A9 |
| Limit | Screen open time | test_u40_screens S8 | none | 100 ms a page, 50 ms a list, median of 5 | Not affected | ui.json `screens.open_ms`, `screens.list_ms` | A9 |
| Limit | Screen shapes | test_u40_screens S3 | none | 1920x1080, 1920x1200, 2580x1080, Small text 18 | Not affected | ui.json `screens.sizes`, `screens.small_text` | A9 |
| Limit | Stage size | `MenuModelView._init` | none | 960x600 at most | Not affected | ui.json `stage.max_px` | A9 |
| Limit | Stage zoom | `MenuModelView.zoom` | none | 0.7 to 1.6 | Not affected | ui.json `stage.zoom` | A9 |
| Limit | Stage pitch | `MenuModelView.pitch` | none | -20 to 35 degrees | Not affected | ui.json `stage.pitch_deg` | A9 |
| Limit | Stage turn on the pad | the right stick | turn speed | 2.4 rad/s | Not affected | ui.json `stage.pad_turn` | A9 |
| Limit | Stage rebuild | `MenuModelView.show_kit` | none | one rebuild per 80 ms | Not affected | ui.json `stage.debounce_ms` | A9 |
| Limit | Main menu reach | `MenuPlaces.route` | none | every place within 2 accepts or clicks | Not affected | none: a rule, checked by S0 | A9 |
| Jet guns | Mixed belts `gun_mixed` | Ho 229 level 1 (stock) | 360 rounds, 900 rpm, 0.55 of a zombie's health a hit (at least 140), 60 to a demon; load 0 | today's numbers | the only gun | jet.json `cannon`; vehicle_loadouts.json | A7 |
| Jet guns | Long belts `gun_long` | Ho 229 level 3 | 480 rounds, 750 rpm, 0.48, demon 52, spread 0.40 deg; load +3 | rpm x frac at most stock (495); rounds x frac at most 1.2 x stock (237.6) | stock | vehicle_loadouts.json | A7 |
| Jet guns | Heavy rounds `gun_heavy` | Ho 229 level 6 | 240 rounds, 600 rpm, 0.80 (at least 200), demon 90, spread 0.50 deg; load +2 | the same two caps | stock | vehicle_loadouts.json | A7 |
| Jet rails | Irrlicht and Hagel `rails_mixed` | Ho 229 level 1 (stock) | 4 Irrlicht, 24 Hagel; load 0 | today's numbers | the only rails | jet_weapons.json; vehicle_loadouts.json | A7 |
| Jet rails | Two Irrlicht only `rails_light` | Ho 229 level 2 | 2 Irrlicht, 0 Hagel; load -4, drag -0.001 | no row carries 0 Irrlicht | stock | vehicle_loadouts.json | A7 |
| Jet rails | Six Irrlicht `rails_hunter` | Ho 229 level 4 | 6 Irrlicht, 0 Hagel; load -1 | at most 6 Irrlicht before the Totenvogel's +2 | stock | vehicle_loadouts.json | A7 |
| Jet rails | Hagel salvo `rails_salvo` | Ho 229 level 8 | 2 Irrlicht, 36 Hagel; load +3, drag +0.002 | at most 36 Hagel | stock | vehicle_loadouts.json | A7 |
| Jet bombs | Six bombs `bombs_six` | Ho 229 level 1 (stock) | 6 bombs, 9 m, 3.0 (at least 1,500); load 0 | today's numbers | the only bombs | jet.json `bombs`; vehicle_loadouts.json | A7 |
| Jet bombs | No bombs `bombs_none` | Ho 229 level 2 | 0 bombs; load -6, drag -0.002 | none | stock | vehicle_loadouts.json | A7 |
| Jet bombs | Two heavy bombs `bombs_heavy` | Ho 229 level 7 | 2 bombs, 12 m, 5.0 (at least 2,500); load 0, drag +0.001 | count x radius² x frac at most stock (1,458) | stock | vehicle_loadouts.json | A7 |
| Jet tanks | None `tanks_none` | Ho 229 level 1 (stock) | the main tank only | fuel.max 100 | the only choice | jet.json `fuel` | A7 |
| Jet tanks | Wing tanks `tanks_pair` | Ho 229 level 5 | 45 fuel units that top the main tank up as it burns; load +5, drag +0.004 | main tank never above 100; not refilled by a rearm pass | stock | vehicle_loadouts.json | A7 |
| Jet flares | None `flares_none` | Ho 229 level 1 (stock) | nothing | none | the only choice | vehicle_loadouts.json | A7 |
| Jet flares | Flare box `flares_box` | Ho 229 level 3 | 6 flares; one goes when a demon has tailed within 120 m for 0.4 s; every tailing demon in range breaks off; load +1 | 2 s between flares; no damage; refilled by a landing or a rearm pass; idle on Easy | stock | vehicle_loadouts.json | A7 |
| Jet armour | None `armour_none` | Ho 229 level 1 (stock) | nothing | none | the only choice | vehicle_loadouts.json | A7 |
| Jet armour | Engine plating `armour_plate` | Ho 229 level 9 | hits on each engine and the controls x 0.7; load +6 | fire not softened; health.max stays 100 | stock | vehicle_loadouts.json | A7 |
| Jet curve | Load budget | sum of the rows' loads | the pick flies | -10 to +12 | load 0 | vehicle_loadouts.json `jet.weight` | A7 |
| Jet curve | Thrust and lift | load W | `thrust_static`, `wing_k` x 1/(1 + 0.01 W) | x0.88 to x1.10 | x1 | vehicle_loadouts.json `jet.weight` | A7 |
| Jet curve | Roll | load W | `roll_peak_deg` x 1/(1 + 0.012 W) | x0.86 to x1.12 | x1 | vehicle_loadouts.json `jet.weight` | A7 |
| Jet curve | Drag | sum of the rows' drag | `cd0` + the sum | -0.004 to +0.008 | +0 | vehicle_loadouts.json `jet.weight` | A7 |
| Sherman shell | High explosive `shell_he` | Sherman level 1 (stock) | 6 m burst, whole within 2 m, 0.7 to 0.15 of a zombie's health, reload 6.5 s | today's numbers | the only shell | sherman.json `assist` | A7 |
| Sherman shell | Shrapnel `shell_shrapnel` | Sherman level 2 | 8 m burst, whole within 3 m, 0.45 to 0.10 | none | stock | vehicle_loadouts.json | A7 |
| Sherman shell | Armour piercing `shell_ap` | Sherman level 5 | 3 m burst, whole within 1 m, 1.3 to 0.3; x2 on enemy armour plates | plate x2 only through `main_gun` | stock | vehicle_loadouts.json | A7 |
| Sherman armour | None `armour_none` | Sherman level 1 (stock) | nothing | none | the only choice | vehicle_loadouts.json | A7 |
| Sherman armour | Skirts and plates `armour_skirts` | Sherman level 4 | swipes x 0.6 while driven outside the assault; speed 3.2 to 2.88 m/s, reverse 1.6 to 1.44, pivot 34 to 30.6, turn 24 to 21.6 deg/s | swipe x at least 0.5; speed x at least 0.85; the assault's health untouched | stock | vehicle_loadouts.json | A7 |
| Sherman crew | Standard crew `crew_none` | Sherman level 1 (stock) | nothing | none | the only choice | vehicle_loadouts.json | A7 |
| Sherman crew | Loader drill `crew_loader` | Sherman level 3 | reload 6.5 to 5.0 s; machine gun 9 to 6 rounds a second | reload at least 4.5 s | stock | vehicle_loadouts.json | A7 |
| Sherman crew | Field mechanic `crew_mechanic` | Sherman level 5 | hatch shut 30 to 15 s after the dead drive you out; reload 6.5 to 7.5 s | lockout at least 10 s | stock | vehicle_loadouts.json | A7 |
| XP source | Ho 229 time | host: the pid in `hub.flights` | 2 XP per 10 s | 120 a flight | records | vehicle_loadouts.json `xp.jet` | A7 |
| XP source | Ho 229 fighting | host: jet kill ids; demons paid | 5 a dead, 10 a demon | 300 a flight | records | vehicle_loadouts.json `xp.jet` | A7 |
| XP source | Ho 229 brought home | the pilot's landing, fitted to a host-seen flight of 60 s or more | 100 | one per such flight | records | vehicle_loadouts.json `xp.jet` | A7 |
| XP cap | Ho 229 a match | all three | the sum | 1,500 | records | vehicle_loadouts.json `xp.jet` | A7 |
| XP source | Sherman driving | host: `tank.driver` | 2 XP per 10 s | 120 a match | records | vehicle_loadouts.json `xp.sherman` | A7 |
| XP source | Sherman fighting | host: Sherman kill ids while the pid drives | 5 a kill | 300 a match | records | vehicle_loadouts.json `xp.sherman` | A7 |
| XP source | Sherman brought home | host: climbs out on their own after 60 s or more | 40 | 3 a match | records | vehicle_loadouts.json `xp.sherman` | A7 |
| XP cap | Sherman a match | all three | the sum | 600 | records | vehicle_loadouts.json `xp.sherman` | A7 |
| XP source | Courier seat | host: in `riders` while the state is `ride` | 1 XP per 10 s | 60 a match | records | vehicle_loadouts.json `xp.courier` | A7 |
| XP source | Courier fighting | host: `courier_gun` kills | 5 a kill | 200 a match | records | vehicle_loadouts.json `xp.courier` | A7 |
| XP source | Courier trip home | host: `ride` to `cooldown` with the pid aboard | 40 | none past the match cap | records | vehicle_loadouts.json `xp.courier` | A7 |
| XP cap | Courier a match | all three | the sum | 400 | records | vehicle_loadouts.json `xp.courier` | A7 |
| XP source | Horse riding | host: `rider` | 1 XP per 10 s | 150 a match | records | vehicle_loadouts.json `xp.horse` | A7 |
| XP source | Krad riding | host: `rider` | 1 XP per 10 s | 150 a match | records | vehicle_loadouts.json `xp.krad` | A7 |
| XP source | Held role (A8) | the second and later sortie, drive or trip in one role in a match, no other role between | +25% of that run's vehicle XP | 150 a match | records (XP, not a play bonus) | vehicle_loadouts.json `xp.role` | A7 |
| Level curve | Ho 229 | `xp.jet.step` 400 | level L at 400 x L(L-1)/2 XP: L2 400, L5 4,000, L10 18,000 | level 10 | levels grow; nothing applies | vehicle_loadouts.json `xp.jet` | A7 |
| Level curve | Sherman | `xp.sherman.step` 250 | L2 250, L5 2,500 | level 5 | levels grow; nothing applies | vehicle_loadouts.json `xp.sherman` | A7 |
| Level curve | Courier | `xp.courier.step` 200 | L5 2,000; unlocks nothing | level 5 | levels grow | vehicle_loadouts.json `xp.courier` | A7 |
| Level curve | Horse | `xp.horse.step` 150 | L5 1,500; unlocks nothing | level 5 | levels grow | vehicle_loadouts.json `xp.horse` | A7 |
| Level curve | Krad | `xp.krad.step` 150 | L5 1,500; unlocks nothing | level 5 | levels grow | vehicle_loadouts.json `xp.krad` | A7 |
| Bot preset | Jet (escorts; squad bots if `board_jet` is turned on) | `VehicleLoadout.bot_pick`, called at `jet_start` | Mixed belts, Six Irrlicht, Six bombs, Flare box; load 0 | one preset | stock: `bot_pick` asks `ServiceRules.bonuses_on()` (`vehicle_loadout_bots`) | vehicle_bots.json `loadout.jet` | A7 |
| Bot preset | Sherman (only if `board_tank` is turned on) | `VehicleLoadout.bot_pick`, called at `on_board` | High explosive, Skirts and plates, Loader drill | one preset | stock: `bot_pick` asks `ServiceRules.bonuses_on()` (`vehicle_loadout_bots`) | vehicle_bots.json `loadout.sherman` | A7 |
| Stat limit | `vehicles.jet.landings` | the pilot | count | at most `long_flights` | records | stat_limits.json (p1) | A7 |
| Stat limit | jet crashes + bails + landings | the pilot | counts | at most host-seen `flights`; flights at most 20 a match | records | stat_limits.json (p1) | A7 |
| Stat limit | `vehicles.jet.flares` | the pilot | count | 60 a match | records | stat_limits.json (p1) | A7 |
| Stat limit | `vehicles.<veh>.xp_seen` | host | XP | the match caps above | records | stat_limits.json (p1) | A7 |
| Existing, kept | Krad garage upgrades | Scrip in the match (`krad_garage.gd:177-187`) | as today | as today | as today (not Part A) | motorcycle.json | A7 |
| Existing, kept | Horse tack | Scrip in the match | as today | as today | as today (not Part A) | horse.json | A7 |
| Existing, kept | Totenvogel jet upgrade | the airship fight (`totenvogel_jet_mod.gd:28-46`) | +2 Irrlicht a load, on any rails row | as today | as today | bosses/totenvogel.json | A7 |
| Existing, kept | Rearm pass | low over the runway (`jet_weapons.json:105-123`) | the loadout's own counts; flares too | 30 s between loads; no fuel, no repair | stock counts | jet_weapons.json | A7 |
| Existing, kept | Turnaround | a landing (`jet.json:235`) | a fresh flight with the full loadout | 20 s | as today | jet.json | A7 |
| Existing, kept | Sherman guns pay | `sherman.json:106`, `:159` | no Scrip; the driver gets XP and stats only | 0 Scrip | as today | sherman.json | A7 |
| Existing, kept | Demon pay | `jet.json:326` | 120 Scrip a demon | as today | as today | jet.json | A7 |
| Reward | Part-way Scrip | `s3_valve` done, InnEgg listener | 500 Scrip to every player, bots included | once a match (`egg_partway_paid`) | paid (egg content, not a Part A bonus) | data/gravelight/map00_egg.json `partway` | Part B |
| Reward | Part-way Sundry | `s3_valve` done, p4 listener | 1 `carters_wedge` (Common) | once a tracked match; never in practice | earned; the pack stays home (p4) | data/gravelight/sundries.json `earn.eggs` (p4) | Part B |
| Reward | Step XP | each finished step (existing `add_xp`) | 500 XP a step, 4,000 a full run | practice pays nothing | recorded | data/gravelight/progression.json (unchanged) | Part B |
| Reward | Weekly row `w_eggstep_5` | 5 egg steps (existing) | 3,000 XP | one Inn run can finish it | recorded | data/gravelight/challenges.json (unchanged) | Part B |
| Reward | Final reward | `s2_tune` and quest `on_complete` | Map 1 unlock, 5,000 XP, archive, every tonic | unchanged, pinned by a test | unchanged | data/gravelight/quests/map00_radio.json | Part B |
| Carry | Valve | `s3_valve` active | ballast (move x0.5) | one carrier; breaks home on a down | same | map00_egg.json `parts.valve` | Part B |
| Ride | Wire drum | `s4_aerial` active | ballast on foot; a human must arrive mounted | box 4 x 3 x 4 m at the tower foot | same | map00_egg.json `parts.drum`, `arrival` | Part B |
| Boss | Choir Foreman | the organ while `s5_choir` is active | existing `foreman_health(round, players)`; the knob to the killer | one alive; Blackout takes 25% of max health; re-arm 20 s; leash 45 s | same | map00_egg.json `organ` | Part B |
| Timer | Knob clock | the knob lifted (`egg_knob_out`) | 90 s solo | -8 s an extra human, -4 s a bot, floor 60 s | same | map00_radio.json `s6_knob.params.time_limit` | Part B |
| Solve | Line code | match seed | 3 digits, 1,000 codes | a wrong digit resets the board | same | map00_radio.json `random.line` | Part B |
| Defend | Crypt stand | junction box while `s8_stand` is active | 75 s; a wave every 10 s: 1+2 solo, 3+2 co-op | abandoned after 12 s with nobody inside | same | map00_radio.json `s8_stand.params` | Part B |
| Practice | Step select setup | p6's button | 3,000 Scrip, doors, zones, the well route | Egg Mode, no progress | same | map00_egg.json `practice` | Part B |
| Voice | 24 takes | the bake | about 1,300 characters | 131,000 a month | n/a | data/gravelight/vo/lines.json | Part B |
| Soak | Bot completion | ee_full, 3 runs; botmode (the solo run), 3 runs | pass: 2 of 3 complete in each | ee_full by round 20; botmode by round 25 | n/a | tools_src/ai_soak.gd | Part B |
| Unlock | Vow slot | rank 15 | one vow in a loadout | one vow per loadout | kept: a vow is a handicap, not a bonus | data/gravelight/muster.json | A8 |
| Curve | Vow XP share | a vow kept to its round, judged on the host's ledger row | 5, 10 or 15 percent of the match's base XP, by row | vow share at most 15 percent; vow and Squad Bonus together at most 40 percent, which is the natural maximum (15 + 25), so only the vow cap binds | paid: it is XP, and XP is recorded | data/gravelight/vows.json | A8 |
| Unlock | Vow cosmetics | vows kept, career count | a calling card at 10, an emblem at 25, a title at 50 | one of each | earned the same way | data/gravelight/vows.json | A8 |
| Unlock | Lend a build (On Loan) | rank 30 and a saved build for that gun | one saved build offered to the squad in the lobby | one loan per lender and one per borrower in a match; bots never borrow | off with every saved build | data/gravelight/on_loan.json | A8 |
| Curve | Lender's share | the borrower's kills with the loaned gun, from the host's relayed kills | 25 percent of the borrower's weapon XP, to the lender's weapon XP for that gun | at most 1,500 weapon XP a match | off (no loan) | data/gravelight/on_loan.json | A8 |
| Cap | Deeds per gun (Gun History) | deed rows judged on host events | an engraved mark and a line on Ammer's Card | 12 deeds per gun; the oldest common deed gives way to a rarer one | kept: cosmetic | data/gravelight/gun_deeds.json | A8 |
| Limit | Boss deed | a boss defeated with this gun | the deed "Faced <boss>" | at least 25 percent of the boss's health dealt with this gun | kept | data/gravelight/gun_deeds.json | A8 |
| Limit | Witness window | the host's boss_defeated event | a squadmate's salute engraves their squad tag beside the deed | 10 seconds; at most 3 witnesses a deed; tags through the existing filter | kept | data/gravelight/gun_deeds.json | A8 |
| Limit | Gun name | typed by the owner on the Gunsmith page | a name on Ammer's Card | 20 characters; kept on this PC, never sent to anyone | kept | data/gravelight/gun_deeds.json | A8 |

## 5. The A8 ideas (order :132-140)

The order asks for at least five ideas of our own, the best three built, and the reason logged. Each must fit rules 1
to 3. The order's six bullets are read as starting points to beat, not as a list to build (order :134, :194).

### 5.1 Five ideas of our own, and two spares

| # | Idea | What the player does | Stands on (opened at master `15356a00d`) | Rule 1 | Under Classic Rules | Cost |
|---|---|---|---|---|---|---|
| 1 | **Vows** | Puts one vow in a loadout slot: "buy no tonic before round 10", "never go down before round 15", "spend nothing before round 5". Keeping it pays a share of extra match XP and, over time, a card. The squad sees the vow on the card and sees it break. | the per-match flags the profile already keeps (`profile_save.gd:1498-1510`, set at `:1613-1693`), the Squad Bonus path (`ProgressMath.with_bonus`, `progress_math.gd:44`; `profile_save.gd:1771-1772`), the kit cleaner | The only idea that makes a maximum-level match harder. | Stays on. It is not a bonus: the vow is judged and its XP is recorded. | small |
| 2 | **Witness Marks** | When a boss falls to my gun, squadmates have ten seconds to salute. Each salute engraves that player's four-letter squad tag beside the deed on my gun. | the Gun History record (5.3), the host-checked gesture relay (`squad_social.gd:412-422`), `clean_tag`, the one free text already allowed on the wire (`player_identity.gd:331`), `WeaponCosmetics.dress` (`weapon_cosmetics.gd:86`) | Cosmetic. | Nothing to switch off. | medium |
| 3 | **On Loan** | In the lobby a veteran puts one saved build on loan. A lower-level squadmate who buys that gun gets it with the lender's build and marks. The borrower's kills pay the borrower weapon XP and the lender a share. | kits already ride the roster to every peer (`net.gd:1357-1362`), `WeaponKit.encode` and `decode`, `GLBus.weapon_acquired` (`event_bus.gd:50`), A2's purchase hook | Serves order :49 directly: a new player in a veteran's squad matters more, not less. The wall price is still paid. | Off, with every saved build. Both players' XP still records. | medium |
| 4 | **The Slate** | A revive chalks one on the slate between two players and it outlasts the match. Next time we play, the lineup says who owes whom. Paying it back pays both a little XP, and a cleared slate earns a medal. | `GLBus.player_revived(player, by_player)` (`event_bus.gd:32`), friend codes in the identity and in `recent_squad`, a MedalJudge rule | XP and a medal only, capped per pair per match. | Nothing to switch off. | small |
| 5 | **The Understudy** | Playing alone with bots, one bot wears a friend's card and name and carries their marked gun. It plays at the bot skill I chose. | `PlayerIdentity.bot_identity` (`player_identity.gd:176`), the friends cache, A1's bot loadouts | None: skill and kit are the bot's. | The card and name stay; the bot's kit follows the bot row. | small |

Spares: **Next of Kin** (a bled-out player's Scrip goes to a squadmate named before the match; it touches the
economy, so it is off under Classic Rules) and **The Operator Remembers** (a radio slip at match start that quotes the
zone and round where my last run ended).

### 5.2 The three that are built, and why

1. **Vows.** It is the cheapest, it needs no server, and it answers rule 1 from the other side: the game's best
   players get a way to make the match harder for themselves, in front of their squad.
2. **Gun History with Witness Marks.** The gun's own record is the one starting point that is already half built
   (kills, tally marks). Witness Marks turn it from a private counter into something a squad does together.
3. **On Loan.** It is the only idea that gives a maximum-level player a reason to help a new one, which is what
   order :49 asks progression not to break.

If A2's purchase hook cannot carry a second player's build safely, **the Slate** is built in place of On Loan and
the swap is logged. The Understudy and the two spares are not built in this order.

### 5.3 What is built

**Vows** (kit key `vow`, block `vows`, data `data/gravelight/vows.json`)

- A loadout slot named Vow, placed on the rank ladder in section 4. One vow per loadout, or none.
- Each row: id, the sentence shown, the facts it is judged on, the round it must hold until, the XP share, and the
  cosmetic paid at a count of vows kept. First set, six rows, all judged on facts the host already counts for the
  ledger: tonics bought, downs, Scrip spent, crate pulls, kills by weapon class, doors opened by me.
- `VowJudge` is a pure class: `verdict(row, facts) -> {state, at_round}` with states open, kept and broken. The
  facts come from the player's own ledger row, so a kept vow is a host-recorded fact (order :110).
- The XP share is added the way the Squad Bonus is, and both together stop at a cap in data.
- Shown: a badge on the card in the lobby and on the scoreboard. A broken vow is a feed row for the whole squad
  (`vow_broken`, tier A). A kept vow is a line in the After-Action Report (`vow_kept`, tier C) and counts in the
  ledger key `vows`.
- Under Classic Rules the kit is emptied of bonuses and the vow key is kept. Bots take no vows.

**Gun History with Witness Marks** (block `gun_history`, data `data/gravelight/gun_deeds.json`)

- A5 lays down the slim record per weapon id (counts, first and last use, maps, bosses faced, best round carried).
  A8 adds a name (kept on this PC, never sent), and deeds: at most twelve per gun, each with its date, map and
  witnesses.
- A deed is a row in data with a condition on host-recorded events: a boss defeated with this gun at or above a
  damage share set in data, round 20 or 30 survived carrying it, an Easter egg finished carrying it. Each deed has a
  small engraved mark, drawn as a third dressed node beside the charm and the tally.
- **The witness window.** On `boss_defeated` the host opens a ten-second window for the killer's gun. The prompt
  suggests the Salute (`gesture_salute`, `data/gravelight/cosmetics/gestures.json:5`), and any gesture that arrives
  through the host-checked gesture relay counts, so nobody is shut out by an unlock. The host then sends the owner the
  deed with the witnesses' tags, the same way a medal is sent, and the owner's machine notes `engraving_earned`
  (tier C). Alone, the deed is marked "unwitnessed" and still counts.
- Shown: a Gun History panel on the Gunsmith page ("Ammer's Card": name, tally, deeds and who witnessed them, bosses
  faced, maps). On the gun: the engraved marks. To other players: only a count of deeds, added to the gun's entry in
  the identity blob so the marks draw on their screen; names and tags do not travel in the blob.
- A saluter gets a feed row and a count in the ledger key `witnessed`. Nothing here changes a number in a fight.

**On Loan** (kit key `loan`, built after A2)

- In the lobby a player at or above a rank set in data may put one saved build on loan. It rides in the kit, so every
  peer already holds it.
- A squadmate whose own level with that gun is lower, and who has no loan yet, gets the lender's build when they buy
  that gun in the match: the free parts arrive, and the rest fit at the bench for Scrip, by exactly the rule their
  own saved build would follow. The gun carries a stamp that says whose it is.
- One loan per lender and one per borrower in a match. Bots do not borrow.
- The borrower earns normal weapon XP. The lender earns a share set in data, capped per match, counted from the
  host's relayed kill events and recorded under the ledger key `loan`.
- Off under Classic Rules with every saved build.

**Rows A8 adds to other parts' tables**

- `service_rules.json`: `a8_loan` (`off`; asks_at `gravelight/progression/builds.gd::free_parts`; test
  `test_u40_loan.gd::test_nothing_under_classic`) and `a8_vow` (`kept`; why: a vow is a handicap and its XP is a
  record).
- Announce kinds: `vow_kept` (C), `vow_broken` (A), `engraving_earned` (C).
- Ledger keys `vows`, `witnessed` and `loan`, with no `record.` prefix; A8's data step appends them and their
  per-match caps to `stat_limits.json` `keys` (R23).

### 5.4 The order's six starting points

| Starting point | In this order | Where, or why not |
|---|---|---|
| A gun with a history | built | the `gun_history` block in A5; the name, deeds and marks in A8 |
| Fallen tags | half | Where each best run ended is latched and saved with A5 (`best_runs`). Showing friends' tags in a match is designed in section 2 (A6) and not built: it is a fourth idea on top of the three, and it only means something once the owner has applied the new migrations. |
| Squad kits | not built | It adds a combat effect that needs its own soak rows. The data path it would use (habit pairs resolved once in `Muster.begin_match`) is written down in `docs/u40/audit/gap_the_bar_a8_seams.md` section 7.2. |
| A field workshop | exists | The Armorer's Bench is that bench. A2 adds "fit my build" in one press there. Parts found only in the world are not added. |
| Crew roles | built, small | A7 pays role XP and keeps role stats for the bomber's seats. |
| Rivalries | built, small | A6 adds one private challenge picked from a friend's public summary: the friend just ahead of me on one stat. |

### 5.5 Proof

- Unit: `test_u40_vows.gd` (every row judged from a facts table; the XP cap; Classic keeps the vow and nothing
  else), `test_u40_gun_history.gd` (a deed from a scripted event list; the cap of twelve; the identity blob stays
  under 4096 bytes with deeds on 48 guns; a name never enters the blob), `test_u40_loan.gd` (who may lend, who may
  borrow, one loan each, the share and its cap, nothing under Classic Rules).
- Smokes: `smoke_u40_vow` (a vow kept and a vow broken in one headless match), `smoke_u40_witness` (two peers: a
  boss falls, a salute arrives, the deed is saved on the owner's `_qa_` profile with the witness tag),
  `smoke_u40_loan` (two peers: the borrower's bought gun carries the lender's free parts and both profiles record
  XP).
- Balance soak rows: "maximum profile with a vow" and "new profile with a loaned build" (in the mixed squad, 7.2).

## 6. The answer to every "you decide"

Each answer is logged in `docs/DECISIONS.md` under the number given.

| Order | Left to us | The answer | Why |
|---|---|---|---|
| :55 | The level cap and the curve | Rank 60 stays the cap and the curve stays as it is: 800 + 120(n-1) + 6(n-1)² XP from rank n to the next, 234,234 XP to rank 40 and 652,894 XP to rank 60. Veteran Levels 1 to 1,000 stay above it. Weapon levels stay at 30 with their curve. (T-521) | Rank is worked out from XP on every load, so a new curve would move every existing player to a new rank. The ladder already has room: 24 of its 60 ranks unlock nothing and no gameplay unlock comes after rank 28. The new slots and lists fill those ranks. |
| :55 | Prestige, only if it gives the player something real to do | Prestige 1 to 10 stays. Each prestige pays an emblem, one more named loadout slot (up to 10) and a Requisition Token, and the token opens one Maker's Note step early (A1 rows are already open to every prestige holder, `muster.gd:113-116`; a token already earned still opens a sidearm or habit row, as today). Unlocks are kept through prestige, as today. (T-521, R17) | Today the token opens only a sidearm or a Field Habit, which a prestige holder already has, so a prestige buys little. A Maker's Note step is gated by mastery and Coupons, so opening one early is a real choice the player makes. |
| :71 | How loadout guns meet the match economy | A gun bought or found in a match (wall, crate, dig spot, parcel) arrives with the free parts of my saved build: sights, grips and stocks, slings, bipods, muzzle devices and bayonets. The power parts of the build (damage ammunition, bigger magazines and drums, experimental parts) are fitted at the Armorer's Bench in one press for their summed Scrip price. A gun the Crucible hands back keeps exactly what it went in with, and Jakub's hand-over only fills empty slots. (T-522) | It is the owner's default kept as far as rule 1 allows. A full build is worth 3,400 to 8,250 Scrip per gun against a 5,000 Scrip Crucible upgrade, so a free full build would make the bench, the Scrip from the first rounds and part of the Crucible pointless. Free parts are sidegrades (any gain in damage, rate of fire, limb, capacity or an effect is a bench part), so they save time, do not add power and count 0 toward the start-kit value (R19). |
| :86 | The consumables' name | **Sundries**, in the world "Ammer's off-ledger issue": three families (tins, pitch pipes, preserves) and four rarities (Common, Scarce, Rare, One of a Kind). (T-523) | Ammer is the quartermaster of our canon and his ledger is already in the fiction. The words belong to the 1940s and to no other game. |
| :127 | The bomber, and anything else a player can crew, where it makes sense | The bomber's four gun seats earn vehicle XP and role stats, and keeping to one role pays a crew bonus (+25% from the second run in the same role, at most 150 XP a match). The horse and the Krad keep their in-match Scrip upgrades and gain stats and XP only. The Tiger and the IS-2 are enemies and are not crewed. (T-524) | The bomber has a crew to reward. The horse and the Krad already have upgrade tracks inside the match, so a second track in the menu would only duplicate them. |
| :134 | Which A8 ideas to build | Vows, Gun History with Witness Marks, On Loan. Five ideas and two spares are in section 5. (T-525) | Section 5.2. |
| :154 | How many steps is "roughly twice" | Eight engine steps: the two kept and six new, about fourteen things to do against six today, covering the church, the crypt, the Deep and the grounds. (T-526) | Two steps doubled would be four, which cannot hold the seven kinds of step, the four places, the church boss and the silly steps the same bullets ask for. Eight is what those bullets need. |
| :161 | A small part-way reward | Yes: when the first new step (`s3_valve`) is done, 500 Scrip for each player once a match, and from A4 on one Window Wedge (Carter's Wedge), a Common Sundry, for each human present once a tracked match (p4's `earn.eggs` row, R20). Both are paid by listeners on the quest signal, so no key is added to the quest file. (T-526) | It marks progress early in a longer egg without touching the final reward or the egg guard. |

## 7. Proof, trailer and buttons (order sections 10 and 12)

### 7.1 Tests and smokes

Every smoke the order names (order :169), and the section that builds it. Each prints one RESULT line, runs
headless with its own user folder (T-517), and is added to `tools/u40_smokes.py`, a copy of UPDATE 39's runner that
reads PASS from the log and not only the exit code.

| The order asks for | Smoke | Built with |
|---|---|---|
| levelling a weapon and unlocking an attachment | `smoke_u40_weapon_level` | A2 |
| fitting an attachment and seeing it in a match | `smoke_u40_attach_seen` | A2 |
| a loadout applied at spawn | `smoke_u40_loadout_spawn` | A1 |
| a perk upgrade triggering | `smoke_u40_perk_note` | A3 |
| a consumable used | `smoke_u40_consumable` | A4 |
| stats written and read back | `smoke_u40_stats` | A5 |
| a save migrated from the old version | `smoke_u40_migrate` | A5 |
| two peers, both players' progress recorded | `smoke_u40_online_progress` | A5 |
| friends invite and join | `smoke_u40_friends_party` | A6 |
| a vehicle loadout applied | `smoke_u40_vehicle_loadout` | A7 |
| every new Easter egg step | `smoke_u40_egg_<step id>`, one per new step | Part B |
| (ours) the gunsmith, the ten places by mouse and by pad, the five buttons | `smoke_u40_gunsmith`, `smoke_u40_menus`, `smoke_u40_menus_pad`, `smoke_u40_buttons` | A2, A9 |
| (ours) the three ideas | `smoke_u40_vow`, `smoke_u40_witness`, `smoke_u40_loan` | A8 |

- The documented script check does not walk `gravelight/progression`, where most new code lands
  (`gravelight/tools_src/check_scripts.gd:6-8`). That folder is added to its list with A5.
- The full unit suite runs once before each section merges. The full smoke pass (233 scenes plus the new ones, about
  nine hours) runs once in section 10 on the final code. A smoke that fails there is rerun alone before it is called
  red; UPDATE 39 recorded `smoke_totenvogel` failing only under load. What stays red is listed with its reason.
- `tests/voice` (pytest, outside GUT) runs after any voice line or speaker is added.

### 7.2 The balance soak (order :170)

- Tool: `tools/ai_soak.sh`. `tools_src/ai_soak.gd` always starts from a blank profile today (`:307-308`) and hands
  the player a free Thompson, which would hide any start kit. It gains `--qa-profile=new|max` (the generated test
  profiles of A5) and plays the profile's own loadout.
- Set-up: the classic Crossroads, three bots, the round-30 vote declined, bank balance 0 on both profiles. The same
  five seeds for the new and the maximum profile, each with the homage bosses on and with `--homage=0`, because every
  recorded three-bot run with them on ended at round 10. Twenty runs to round 30 or the squad's end. The pass-rule
  runs are the ten with `--homage=0`; the homage-on runs are reported, not judged.
- Reported per run, as the order asks: round reached, downs per round, Scrip per round. Also seconds per round, and
  the player's share of kills in rounds 1 to 5 against rounds 10 and later, which is where a start kit should show
  and then stop showing.
- **The pass rule, fixed before any run.** From round 10 on, on each of four measures (round reached, team downs
  per round, seconds per round, Scrip per round from the host ledger's `se`) the maximum profile's median over the
  five seeds must lie inside the range of the new profile's five runs, and its mean advantage must be under 15
  percent. If it fails, a bonus is cut and the before and after numbers are logged. The rule is not moved.
- Extra rows, three seeds each, judged by the same rule: the maximum profile with every Maker's Note forced on, and
  the maximum profile with a vow. The loaned-build row runs in the mixed squad below.
- Mixed squad: five seeds, `--homage=0`, two peers on one host, both in bot mode, one with the new profile and one
  with the maximum profile (who also lends a build), plus two bots, to round 30 or the squad's end. Pass: from round
  10 on, the new profile's share of kills and of Scrip is at least 80 percent of its share on the same seeds beside
  a second new profile.

### 7.3 Performance (order :171)

The clause cannot pass as written on the web build, and the plan says so instead of claiming it. The last real web
build (2026-12-02) put about 558 MB before the menu against a 150 MB target, the build has never been opened in a
browser, and no min-spec hardware has ever been measured. "Inside the frame budget" is therefore proved as six
gates that can pass or fail on this PC, and the two things nobody can measure here go to the owner's list.

| Gate | Measured with | Passes when |
|---|---|---|
| 1. Script cost on the Low preset | `perf_marks --preset=low --probe` on map00, UPDATE 40 systems on against off in the same run | the added median frame time is under 0.3 ms |
| 2. Script cost on the web preset | the same with `--preset=web` | the same |
| 3. Draw calls on Low | `tools/wsl_perf.sh map00_crossroads low` on master and on the UPDATE 40 head in the same session (1,849 and 1,320 are history from other tools, not baselines) | the head is at most 2,500 draw calls and within 2 percent of master |
| 4. The Compatibility renderer | one WSL render of the same views | no regression against master |
| 5. The menu budget | `MenuScene.census()` with the Gunsmith open | at most 1,200 draw calls and 4 shadowed lights |
| 6. The web main pack | one real `tools/build_web.sh` in its own worktree | the main pack grows by at most 3 MB; the stale size tables in `docs/PERFORMANCE.md` are replaced by what the build measures |

WSL renders run one at a time, after checking free memory.

### 7.4 The security pass (order :172)

1. Static tests over the new migration files: every new table has row-level security on and no policy, grants are
   revoked from the public roles, the client functions and the sweep are `security definer` with a fixed search path,
   and every helper runs with the caller's rights and is revoked from the public roles (ruling R14).
2. Attack tests against the mock backends that mirror the SQL: player A cannot write or read player B's save, cannot
   write B's board row or summary, cannot register a match as another host, and cannot read a summary of someone who
   is not an accepted friend.
3. A scan test: no service-role key and no secret in the client tree.
4. A real run of all migrations, old and new, against a throwaway PostgreSQL started as a normal user on this PC
   (portable binaries, no service, no admin; WSL has no PostgreSQL and no password-free sudo). The same attack list
   is run in SQL. If a local server cannot be started, this step is reported as not done and stays with the owner.
5. Nothing is applied to the live project. The exact steps to apply and to check are in `morning/NEEDS_DEVIN.md`.

### 7.5 The trailer (order :182)

- One trailer, at the finish. The standing line asks for one with every player-facing merge; UPDATE 40 merges
  eleven sections of one release and the order names a single film with six shots taken from across them. The film
  hooks are added to each section's smoke as it is built, so the film costs one capture pass at the end. This call
  is logged in DECISIONS as a T-number when A5 merges.
- `tools/trailer/service_record.py`, after `tools/trailer/one_front.py`. Six shots: the gunsmith, a level-up, a
  consumable, a jet loadout, the service record, one new Easter egg step. Twenty to thirty seconds, text cards and
  licensed audio already in the repo, no narration (a narration would spend voice credits the order does not ask for).
- Captures use a `_qa_` profile and their own user folder, under WSL where the shot renders there and off-screen on
  Windows otherwise (the order approves off-screen rendered runs). One render at a time.
- It ships as a video item in `launcher/feed.json` with its file in `launcher/media` and a 960x540 cover. The three
  launcher checks that pin the feed are updated in the same commit.

### 7.6 The buttons, the wiki and the reports (order :183-186)

- The shortcut column Play.bat already opens gains one row, "Service Record tests", which opens the five buttons:
  "Gunsmith", "Service record", "Max-level test profile", "New-player test profile", "First map Easter egg - step
  select" (ruling R5). The dev launcher mirrors them. Section 2 (A9) has what each one starts.
- `docs/u40/wiki.md` lists everything new: each section's merge commit adds its own `##` block, so the wiki picks up
  each section as it lands. The first map's section of `docs/gravelight/EASTER_EGGS.md` is rewritten.
- `morning/MORNING_REPORT.md` and `morning/NEEDS_DEVIN.md` as order :185-186 describe them.

### 7.7 DONE WHEN, line by line

| Order | Proved by |
|---|---|
| :190 levels, gun levels, modelled attachments in a gunsmith, seen in a match | `smoke_u40_weapon_level`, `smoke_u40_attach_seen`, `smoke_u40_gunsmith`, ads_check on every weapon, sight and three FOVs |
| :191 loadouts, start with what is unlocked, Maker's Notes, consumables | `smoke_u40_loadout_spawn`, `smoke_u40_perk_note`, `smoke_u40_consumable` |
| :192 every A5 stat tracked and shown, history, leaderboards, friends | `smoke_u40_stats`, `smoke_u40_online_progress`, `smoke_u40_friends_party`, a test that walks order :95-102 against the record block and the Service Record page |
| :193 the jet and the Sherman take loadouts | `smoke_u40_vehicle_loadout` |
| :194 three ideas of ours in and working | `smoke_u40_vow`, `smoke_u40_witness`, `smoke_u40_loan` |
| :195 the egg about twice as long, a church boss item, solo and bots | one smoke per step, the bot completion soak (completions out of three), the solo run: `--scenario=botmode --runs=3 --until-egg --max-round=25`, gated at 2 of 3 |
| :196 not overpowered, nothing for real money | the balance soak and its pass rule; the start kit value test; `takes_real_money()` false; a test that no Store row has a money price |

## 8. What only the owner can do, and the stand-in for each

The order says to finish everything else with a clearly marked stand-in and to put the exact step in
`morning/NEEDS_DEVIN.md`. These are the steps known today.

| Only the owner can | Why | The stand-in in the build |
|---|---|---|
| Apply migration 0005 (written in an earlier update, never applied) and the new ones to the live Supabase project, then run the live security check | live changes to the project need the owner's word | The mock backends mirror the SQL and every online feature is tested against them. The migrations are also run against a throwaway local PostgreSQL if one can be started here. Until they are applied, the client treats a missing function as "not available yet": leaderboards, compare and cloud save show a plain notice and nothing else changes. |
| Rebuild and ship the launcher | it is a signed build made on the owner's PC | The hours-and-summary code and its node tests are in the repo. The launcher players have keeps showing hours. |
| Provide the voice key or quota if the bake tool cannot find them | the key is the owner's and is never read or printed by this work | Part B's new lines ship as subtitles with `missing` rows in the audio manifest, and the exact bake and lip-sync commands are listed. |
| Install an image-to-3D stack | not installed, and the candidates have licence blockers recorded in `docs/u39/MODELS.md` | Every attachment and vehicle part comes from a scripted Blender generator. |
| Supply a real version 6 save as a test fixture | the real save is never read by this work | A version 6 fixture is synthesised from the version 3 fixture and filled blocks. |
| Measure frames per second on min-spec hardware and in a browser | neither exists on this PC | The six gates of section 7.3. |
| Try every new screen with a real pad in the hand | cannot be done headless | Pad smokes that walk every control, and a reach test on every screen. |
| Pull master into the main checkout | an untracked copy of the order blocks the pull | Already written up under 17 December in `morning/NEEDS_DEVIN.md`. |
| Decide whether the seven uncast minor speakers get voices | casting spends credits outside this order (T-520) | They stay as subtitles. |
