# UPDATE 41: Totenhafen joins One Front

Written 2026-12-20 before building, on branch `u41-harbour` (worktree `.wt/u41`, cut from `origin/master` 17e69aafc). Decision number: T-565.

Frame everywhere: +X east, +Z south, metres. "Local" means Totenhafen's own frame (`gen_map02.gd`): the sea is north of the quay (z < 0) and south of the pen mouth (z > 84).

## 1. The site

Totenhafen is mounted at world **(24, 0, -250)**, translation only. No rotation: the look vectors, the chart polygons, the tide boxes, the sail's scroll axis and every quest coordinate assume the authored axes.

- It sits on a new **north coast**, about 190 m north of the church. The quay keeps its authored view: open sea to the north, the breakwater 46 m out and the patrol boat between.
- The pen mouth faces south, toward the Inn. It opens onto a **dock basin** cut into the hills (local x -24..88, z 85..132), which a channel along the bunker's east side joins to the sea behind a shut sea lock. The lock explains why the pens' tide level and the sea's differ.
- The land bridge is on the **west**. The hills north of the Inn (6 to 20 m in the landscape's own height function) end at the shore, so the bunker stands in a cut and the road reaches the sea through a cutting.
- Why north: nothing else is there. The valley, the freight road, the airstrip and both flight routes are south and east; the strip's western approach corridor runs along z 135..227. The landscape already draws a road north from the church over the frozen stream.
- What the mount strips from the standalone scene: the sky, moon and post effects (the Inn's are kept), the four storm cards, the two 46 m cliff blocks and the headland boxes (the joined landscape supplies the shore), the opening, the survivors and the four player spawns. The breakwater, the shingle, the patrol boat, the sea plane and the tide water stay.
- Landscape: `front_relief.gd` gains a harbour term. Terrain, ridge bands and the far country are capped to a sea bed north of the shore line and in the basin and channel, to a pad under the quay, and they rise from those edges at a shore slope. One large sea plane lies under the authored one and runs to the horizon. A jet's ground height query treats the bunker roof (30 m) as ground.

## 2. The routes

**Coast road (walk).** From a new gate in the churchyard's north wall at (6.8, -58), between the headstones and the wall lamp, over the frozen stream on a plank deck, north-west onto the landscape's north road, north along it past the basin's west bank, down to the shingle, east along the beach under the cannery's north wall, and up through the gap in the quay's parapet at local (1.2, 0, 0). 258 m, flat at y 0 like the freight road, with cover and two wall chalks.
- Two paid gates, priced like the freight road's: **Coast road gate** at the churchyard wall (1000, opens zone `COAST`) and **Harbour gate** at the parapet (1250, opens `HARBOUR_GATE`, also `COAST` and `A_QUAY`). Each is bought once for the squad, from either side.
- Buying the churchyard gate from the road side also opens the churchyard for the arrivals, as the freight barricade frees the taproom door today.
- As built: the coast road has its own builder, `front_coast_road.gd` with `front_coast_road.json` (node `FrontCoastRoad`). `front_road.gd`, `front_road.json` and the node `FrontRoad` are not touched, so the freight road cannot change.

**Coast ropeway (ride).** As built this is a cable ropeway, not the rail line first planned: a second viaduct across 190 m of hills and the dock basin would have been the largest new structure on the map, and a rope over the spruces needs two terminals and five pylons. It is a second service on the shared train controller (boarding, the ride, the call, the cooldown and the bots' rules are the express's), with its own ticket and replication key (`front_coast`), 500 Scrip a squad, 26 seconds. The Kaltenbrunn express, its tests and its smokes are untouched.
- Inn end: a mast at the east edge of the grounds, terminal at (55.4, 0, -16.5). Harbour end: on the quay at local (16.9, 0, 1.3), inside the harbour gate, as express riders are set down inside the Minehead gate. The cars cruise at 22 m over the trees, the basin and the pen roof. Numbers: `front_coast_line.json`.
- `GameState.front_passenger` learns the new service. Bots board with their leader. The horde uses the road; riders are covered by the service's own sequence.

From the valley: express to Station Square, then the coast road or the ropeway; or the freight road and the coast road on foot. No loading screen on any leg.

## 3. Start rules (as T-558)

- `MenuCharacter.FRONTS` gains `front_harbour` (place `map02_totenhafen`), with `gravelight/maps/front_harbour.tscn` inheriting the Inn like the other two. With the joined setting on, Solo Totenhafen and a co-op host's Totenhafen start it.
- `MapRoot.valley_start` stays for the two shipped scenes; a new `front_start` names the district id and wins when set. `joined_start_of` takes the district: a harbour start counts for Totenhafen only when this profile has Totenhafen unlocked, else for the Inn, exactly as the valley rule reads.
- The war map still locks Totenhafen until it is earned as today, so Solo cannot start there early. Host a Game, the lobby lists and the dev buttons can, and then the record goes to the Inn.
- Campaign, the web build's own starts and Play.bat keep the separate maps. `map02.tscn` and standalone play are not edited. A web guest of a desktop host gets the map02 pack added to the joined pack list.
- Text: the Settings switch reads "Inn, Kaltenbrunn and Totenhafen as one map"; `world_links.json` `war_map` gets a Totenhafen line and the other two name the coast road; the lobby rows list three One Front starts when the setting is off.

## 4. Only the Inn owns the match

One round counter, one economy, shared power (the harbour's lever joins the two-lever chain: whichever is thrown first runs the other circuits). The harbour's start zone `A_QUAY` is open from the first round, as `A_MINEHEAD` is.

- **Round-40 exfil.** It is a Campaign beat (`ExfilPoint` spawns only in a campaign) and the Campaign keeps the separate maps. In the joined map it does not exist, as Kaltenbrunn's does not. Leaving is still the Inn's extraction.
- **Round-30 raid.** It runs, on round 30 of the shared counter, as a second raid instance scoped to the harbour: the siren, countdown, banners and counter reach only players standing in the harbour; bombs fall only on the quay and the cannery; the shelters are the authored ones. The Inn's own Sherman and dive bomber keep rounds 25 and 35. Round 30 is reserved so no horse or Koloss round lands on it.
- **Tide.** The stage still follows the round number, now the shared one. Wading, cables, drifting power-ups, spawn switches and the banners and voice lines act only inside the harbour.
- **Kielholer.** Its spawn table still keys off `flooded`; it spawns and hunts only inside the harbour.

## 5. The hard parts

**Districts as a list.** `world_links.json` gains `districts`: Inn, valley, harbour, each with id, place, node name, scene, origin, rects, spawns and adapter script. The valley entry points at the existing `valley_*` keys, which stay in the file because shipped tests and smokes read them by name; nothing is stored twice. A new `front_world.gd` resolves the list. `front_stream.district()` keeps 0 Inn, 1 mine, 2 freight road and adds 3 harbour, 4 coast road; `front_pressure`, `front_chart`, `front_bot`, the streamer and the crate rule loop over the list. Kaltenbrunn's adapter (`front_valley.gd`) is called through the list and is otherwise unchanged.

**Navigation masks.** Checked: the Inn uses 1/17, the valley walk 2..11 with climb 18..27, so walk bits 12..16 and their partners 28..32 are free: five pairs for seven zones. Only the Pen Hall and U-1047 have climb links. So: Pen Hall 12/28 and U-1047 13/29 take full pairs; Quay 14, Cannery 15, Workshop 16 take walk bits and need no partner; Lower Pens 30 and Signal Tower 31 take the unused partners of 14 and 15 as walk bits. Two small changes make that safe, both no-ops for every existing map: the director does not add a climb partner for a zone listed as plain, and the bots' walk mask (`0xFFFF`) gains the joined map's high walk bits. A unit test fails if a climb link is ever authored in a plain zone. Bit 32 is left unused (the "every layer" mask is `0x7FFFFFFF`).

**Flags and the tide.** `flooded`, `sailing` and `curtain_open` stay GameState flags with their names (the egg graph and its guard read them), and no Inn or valley data uses those names. What changes is reach: every world-space box, point and spawn list the harbour scripts read from `map02.json` is offset by the district origin through one helper (`Totenhafen.origin`), and banners, voice lines, 2D sounds and HUD counters go through one scoped call that plays only for peers whose own player stands in the harbour. Standalone passes origin zero and scope "everyone", so it runs the same code.

**The sail.** The boat still does not move. While the sail runs, a viewer on the deck gets the authored sea cell plus a world curtain: every visual branch of the joined map outside the harbour (the Inn, the valley, the landscape, the roads, the rail lines) is hidden for that viewer only, lights and sky kept, colliders and navigation untouched. Viewers elsewhere never see the sea stage, the cards, the flash or the lurch, and hear no 2D boom. Auto cast-off and the overboard haul count only living players inside the harbour, so a player in the valley is neither waited for nor pulled aboard. The round hold during the sail stays match-wide, as Kaltenbrunn's holdout already is in the joined map. The dive cutscene plays for peers in the harbour.

**Net paths.** Mirrored calls address nodes by their path from the map root. The harbour's runtime objects are built under `Totenhafen/Gameplay` with the same fixed names on every peer, and the controller sits at `Totenhafen/Systems`. Both peers mount the district with the same code before any child enters, so the paths agree; a unit test compares the full list of mirrored node paths between two mounts, and the online smoke drives a tide cycle across the wire.

**Size.** The third district is mounted and streamed like the second: scripts, colliders and navigation resident, static render batches detached in batches when the viewer is far, and for the harbour every other visual branch (70 lamps, particles, water, decals) hidden with them. Measured before and after on this PC, headless: load time to first round, static memory and object count, and process and physics time per frame standing at the Inn and in the valley. Rendered frame time needs a real screen and is listed as not measured unless a WSL capture is possible.

**The crate.** `gives_upgraded()` walks up to the district mount and asks the list which place that mount is, then checks `upgraded_maps`. Kaltenbrunn stays upgraded, the harbour stays normal unless `crate.json` lists `map02_totenhafen`. Harbour crate indices are moved past the valley's. `smoke_bell_client_online` gets the harbour's count.

## 6. Not changed

Every Easter egg's steps, timings and rewards; the egg guard and Letzte Fahrt tests' expected data; gameplay timings, hitboxes and prompts inside the three places; `map00.tscn`, `map01.tscn`, `map02.tscn`.

## 7. Build order

1. District list and `front_world.gd`; Kaltenbrunn through the list; its tests green.
2. `front_harbour.gd` mount, navigation masks, origin-aware Totenhafen scripts, scoped presentation.
3. Landscape term, sea, stripped backdrop.
4. Coast road, then the coast ropeway.
5. Streamer, pressure, chart, bots for three districts.
6. Start rules, menus, lobby, settings, packs.
7. Raid scope, sail scope, crate.
8. Tests and smokes, measurements, docs, wiki, reports, merge.

## 8. Checks

- Unit: district list, harbour mount (masks, paths, offsets, crate), start rules.
- Smokes: `smoke_front_three` (start at each place, cross to the other two), `smoke_front_tide_online` (one peer at the harbour, one at the Inn, a tide cycle), `smoke_front_lf_online` (Letzte Fahrt to the end with a second peer in the valley).
- Existing: script check, full GUT once before the merge, every joined-map and map02 smoke once at the end.
