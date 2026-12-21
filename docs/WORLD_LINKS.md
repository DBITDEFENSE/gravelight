# Connecting districts

Since T-558, Solo's Crossroads Inn and Kaltenbrunn start One Front at that place while the `joined_world` setting is on (the default, desktop only). `MenuCharacter.start_id` maps a place to its joined scene, and the co-op host's start (`LobbyService.start`, `MenuLobby.lan_scene`) uses the same rule. With the setting off, the two One Front buttons return under the war map and the lobby lists name both starts (`LobbyService.map_rows`). The Campaign, the web build's own Solo and hosts, and a Play.bat session keep the original maps; a web guest follows its host. A joined match records its best round, challenges and unlocks for the district it started in (`GameState.joined_start`, `ProfileSave.record_key`). A valley start counts as the Inn until Kaltenbrunn is unlocked (`MapRoot.joined_start_of`). A co-op lobby names the joined map only while the match runs; back in the lobby it names the place again (`LobbyService._restore_place`). The war map's panel lines live in `world_links.json` under `war_map`. Use `gravelight/maps/front_inn.tscn` or `front_valley.tscn` for a direct launch. Both scenes inherit the shipped Inn and set the same joined flag. Neither scene loads a second match.

## Travel services added in T-545

The freight route has two stands in `front_road.json`. Register joined riding volumes there, keep the physical doors in the scene, and validate the rider, gate ID, distance and speed on the host. Buying the Inn barricade from the other side must free the actual taproom door as well as the Grounds zone.

`front_express.json` describes a second rail service above the freight road. Keep its two ticket transforms, exit anchors and elevated track points in world coordinates. The shared train controller uses separate ticket and replication keys. Add new services to `GameState.front_passenger` so a reserved seat cannot double as a replacement bot or horde target. Empty recalls never unlock destinations. The ore line retains power, Salt Chapel and boarding attacks.

The local travel guide looks up service platforms and parked motorcycles. It draws a bearing to the next navigation corner and a straight-line distance to the current destination or locked door. Author the chart, fare and timings with the service. Selectors belong on the joined pause map only.

## Station plots and mine access

Keep the ground-level ticket centre, departure pad and carriage stop synchronized in `front_express.json`. Each `station_square.json` site carries its local footprint, yaw, marker name, canopy, paving and finish. Local negative Z faces pedestrians. The station name takes precedence on the chart only. Gameplay zone IDs, spawn ownership and gate locks remain unchanged.

The timetable reads the replicated train state. The boards never initiate travel or spend Scrip. `transit_site.gd` collects static structures during map setup, then cuts their ground footprints from local navigation meshes, including the alternate breach mesh and the nested valley regions. Overhead signs keep bullet collision without cutting walk lanes. Check the new site with `smoke_station_square.tscn`. Run it rendered with `-- --shots` or `-- --shots --film` for the captures. Use `--survey` only for a baseline.

`underground_access.json` supplies the signed landings. The live entrances anchor the assemblies. Only the metalwork on the cellar lid follows its hinge. Keep permanent roof supports off the interaction pad and verify both the galleries and the shaft movement tests.

## Author another connection

1. Survey playable floor, lift, roof, spawn and door coordinates in both districts. Store a translation in world metres, padded survey rectangles, starting points, gate positions and the polyline for each route in `data/gravelight/world_links.json`. This first pair uses translations only. Rotation would require rotating destinations, authored look vectors and chart polygons as well. The top level currently names the first mine explicitly. Add a district mount adapter and extend the district index and atlas when adding a third.
2. Mount the second packed scene under the authoritative MapRoot before children enter. Follow `front_valley.gd`. Cache its fields, remove the second match script, sky, environment, opening and duplicate spawns, preserve local NodePaths. Translate explicit world targets once. Clone quest data before translating it. Leave the stored quest graph and its guard unchanged. Use uniquely named flag, zone and door IDs, disjoint mystery crate indices and relative replicated node paths.
3. Allocate free walk and climb mask pairs. The Inn uses bits 1 and 17. The valley uses 2 through 11 and their climb pairs. Map link masks as well as regions, and keep the player's zone open at both entries. Include the road in drop recovery, carve a real opening through each boundary and reserve the approach in landscape and flight height queries.
4. A walk link has `points`, `zones`, `costs` and `requires`. Load the road detail data for its physical deck, training loop, wall buys, spawns and gate IDs. The freight barricade and Minehead gate are purchased once for the whole squad. A train adds `duration`, `cost` per departure and `cooldown` in seconds. Power is shared. `F_CHAPEL` must be open. Use the host's normal interaction requests and state snapshots. Treat riders as temporarily inside the play space. Reserve and replicate distinct exits.
5. Register the connector on the chart, project local floors onto shared floor bands, and add both web packs to the loader. Keep the story transition local to the player crossing. Add both directional entries to the lobby and match setup if the new district is a starting location.
6. Extend standing-player allocation, including split and departure tests. The director counts the live pool when choosing a district. Riders are handled by the train's attack sequence. Ordinary walkers in a deserted area can rejoin the fight out of view. No new round, economy or save is created. Scripts, quest objects, collisions and navigation are resident. The viewer unloads far static render instances from the scene tree in batches, retaining their resources to warm them on the way back. This does not evict the whole district from RAM.

## Districts are a list (T-565)

`world_links.json` has a `districts` list. Each row gives an id, the place (map id), its region number, the node it mounts as, its scene, origin, survey rectangles, spawns, its road and the road's region, and for a third place onward an `adapter` script, a `ride` script and `chart_floors`. Kaltenbrunn's row points at the `valley_*` keys by name, so those keys, `front_valley.gd` and every test that reads them are unchanged. `front_world.gd` resolves the list: `rows`, `by_id`, `by_place`, `by_region`, `regions`, `extra_region`, and for any node under a mount `of`, `origin_of`, `inside` and `local_inside`.

| Region | Place |
|---|---|
| 0, 1, 2 | Inn, Kaltenbrunn, freight road (constants in `front_stream.gd`, as before) |
| 3 | Totenhafen (rectangle) |
| 4 | coast road (a corridor along its centre line between the two gates) |

To add a fourth district: add a row with the next two region numbers, write an adapter with `cfg()` and `mount(root, links, row)` after `front_harbour.gd`, and give it a data file like `front_harbour.json`. Nothing else names a district.

## Totenhafen as built

- **Site.** Mounted at (24, 0, -250), translation only, on a new north coast. `front_relief.gd` cuts the cove, the dock basin and the pad under the quay; `front_harbour.gd` adds the far sea, the aprons and the shut sea gate under `Totenhafen/Shore` and strips the separate map's sky, storm cards, cliff blocks, opening, survivors and spawns.
- **The bunker from outside.** The separate map keeps the pen hall inside its cliffs; here the coast road passes under 30 m of its bare outer wall. `front_harbour.gd` `_bunker` (data: `front_harbour.json` `bunker`) adds a snow cap, a cornice, roof vents, pour bands, buttresses, drifts, a ladder and a shut service door as leaves of `StaticBatches/VisGroup_ALL`, so they stream out with the walls. Hand-built faces go through `_face`, which winds them clockwise from outside; `test_front_harbour` checks it, because a face wound the other way is only seen from below and no headless run notices (the far sea was, until the first rendered frame). Views: `shots_front_coast.tscn` under WSL, frames in `morning/screenshots/u41/`.
- **Navigation layers.** Five full walk and climb pairs were free and the harbour has seven zones. Only the pen hall and the boat have ladders, so they take pairs 12 and 13; the quay, cannery and workshop take walk bits 14 to 16 with no climb layer; the lower pens and the signal tower take bits 30 and 31, which are the unused climb layers of 14 and 15. `ClimbLink.walk_mask()` and the director's `nav_plain_bits` carry the two high bits. `test_front_harbour` fails if a layer is used twice.
- **Coast road** (`front_coast_road.gd`, `front_coast_road.json`, node `FrontCoastRoad`): 258 m from a gate in the churchyard's north wall to the gap in the quay's parapet. Gates `Door_CoastRoad` (1000, zone `COAST`) and `Door_HarbourGate` (1250, zone `HARBOUR_GATE`), each bought once for the squad from either side.
- **Each district's own air** (`front_air.gd`, `front_air.json`, T-566): mounting a district strips its sky, and with it went its fill light, exposure, fog colour and night table. `FrontAir.read` takes them off the district before the strip (its scene's Environment under its own `data/look` file; Kaltenbrunn's three levels by camera height), and the Inn's `DayCycle` blends them in while the camera is in the district's rect (30 m fade outside, none above 45 m, so a plane keeps the Inn's air). The district's lamps take its own look file's `lights` rules. The sky, the moon and the post grade stay the Inn's.
- **Coast ropeway** (`front_coast_line.gd`, `front_coast_line.json`, node `FrontCoastLine`): a second service on the train controller, key `front_coast`, 500 Scrip a squad, from the Inn's grounds to the quay. The cars cross the pen bunker's roof 3 m above its snow (floors at 33.6 m; the roof block is 30 m high) and go down the quay face to the stop (T-566; the first path ran through the block at 22 m).
- **Match-wide state stays in the harbour.** The harbour's scripts read their data in the harbour's own frame and add `World.origin_of(self)`. Banners, the Operator's lines and 2D sounds go through `Totenhafen.say` / `hears()`, the tide's `_announce` and the raid's `concerns()`: a peer gets them only while its own player stands in the harbour's rectangle. The flags `flooded`, `sailing` and `curtain_open` are still set for the match, and only harbour code reads them. While U-1047 sails, a camera in the harbour loses the branches listed in `front_harbour.json` `sail.hide`; a camera anywhere else keeps the world and sees no sea stage. The round hold and the `holdout` flag during the sail, the egg's guide lines and its ending are for the whole squad.
- **Net paths.** The systems node is `Totenhafen/Systems`; everything it builds at runtime goes under `Totenhafen/Gameplay` with the names the separate map uses, on every peer, so the host's calls find the same path on a guest.
- **Streaming.** The Inn and valley code path is unchanged. Each further district gets an interior set and a shell set in `front_stream.gd` (`_sets`), with margins from the adapter's `stream` block.
- **Raid and exfil.** `ShermanEvent.attach_districts` adds `HarbourRaid`: map02's own round-30 block moved to the harbour, with its siren, counter and banners for players in the harbour only. The Inn's round-35 raid no longer warns a player who stands in the harbour. Totenhafen's round-40 exfil belongs to the campaign and is not in the joined map.
- **Crate.** `MysteryCrate.gives_upgraded()` asks which district the spot stands in and whether `crate.json` `upgraded_maps` lists that place. Kaltenbrunn's crate keeps Crucible guns; the harbour's is ordinary.
- **Starts.** `front_harbour.tscn` starts the joined map at the harbour. It is locked until Totenhafen is earned, and a match started there counts for Totenhafen.
- **Not in the joined map:** Totenhafen's own MapAmbience and ZoneAmbience (its storm, rain and room tones), Jakub's two Totenhafen lines, the Slender Man's visit.

## Regression checks

Run Godot from the worktree with the same imported assets as the original checkout. Run `test_front_pressure`, `test_front_valley`, `test_front_train` and `test_front_harbour` under GUT. Launch scenes below with `--headless --audio-driver Dummy --path . res://gravelight/tools_src/<name>.tscn`. Use separate local ports for simultaneous peer tests.

| Scene | Evidence to inspect |
|---|---|
| smoke_front_road | collision and purchase at both gates, navigation and physical walks in both directions, the loop, spawn paths and buys |
| smoke_front_bot | leader separation, real funds, gate crossings and return without recovery |
| smoke_front_access | two real starts, six marker choices and navigation endpoints |
| smoke_front_drive | mounted round trip with paid gates, garage armor and taproom access. Pass --valley to reverse the first leg |
| smoke_front_express | use rays, fare, bot, passenger list and both dismounts. Also test --valley |
| smoke_front_express_online | host and client board under one fare and arrive separately |
| smoke_front_shortcuts | use --one-front --station to board from the practice menu. Optional --shots on a rendered run |
| smoke_front_train | gates, price, voluntary boarding, gun use, ambushes, cooldown, both directions |
| smoke_front_train_online | independent peers, host-paid ticket, distinct synchronized dismounts |
| smoke_front_online | one peer per side, round 25, eight live walkers and both gate flags on the client |
| smoke_front_session | valley start, both schedules and quest graphs, chart, residency, four slots and 24 walkers. Omit headless to record photos and frame samples |
| smoke_front_three | starts at each of the three places, both coast gates, the walk both ways, the ropeway and the express, a bot along the coast road. --only=front_harbour for one start |
| smoke_front_tide_online | host at the Inn, client in the lower pens through a tide: the client gets the banners, the lines and the water, the host nothing |
| smoke_front_lf_online | Totenhafen start; the host sails U-1047 and dives, the client stands in Kaltenbrunn and keeps its world |

The soak command is `--headless --audio-driver Dummy --fixed-fps 60 --path . res://tools_src/ai_soak.tscn -- --map=front --scenario=player3 --runs=1 --seed=39 --max-round=30 --skill=veteran --player-kit=realistic`. Use the same command for both runs. The front_soak log reports deaths to the downed state, gross incoming Scrip and wall-clock physics tick percentiles. Headless tick timing is not rendered frame rate.

## Airports

The bomber link uses two parking centres. Lay out each boarding station and four separate dismounts on baked walkable ground, clear of landing gear. The stand offset, seat arcs, flight altitude, safety margins and service timings are in front_bomber.json and world_links.json. Use physical gates at departure. Leave the remote gate out of `requires` and open it after confirmed arrival. Reuse the train's consent and seat protocol. Do not bind boarding to the leader's map change.

A fighter airport needs a strip rectangle, centreline, threshold, takeoff direction, dock, pilot exit and three separate wingman exits. The controller in world/jet/front_fighter.gd accepts a touchdown only near a real threshold and verifies pilot proximity on the host. Run smoke_front_strip, smoke_front_fighter, smoke_front_fighter_online, smoke_front_wing and its --loss case plus smoke_front_bomber and smoke_front_bomber_online. All kilometre-scale turns must stay inside the flight model's world radius. The present arrival controllers handle a pair of terminals, so a multi-stop service will need a destination picker.
