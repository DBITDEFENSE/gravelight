# Zombie overhaul asset usage

## One Front concept references

[Three original A-poses and prompts](docs/u39/concepts/) were generated with the built-in image tool. They are internal modelling references in a Godot-ignored directory, excluded from the game. See SOURCE.txt, LICENSE.txt and [the pipeline](docs/u39/MODELS.md) for provenance and the status of the mesh generators. The Blender proof uses the existing licensed Bellringer. No third-party model or generator output was added.

The [Crossroads winder operator](tools_src/blender/characters/winder/README.md) uses five original AI-generated
reference views and a Blender mesh fitted to ZombieRig. Its [source record](assets/ours/characters/winder/SOURCE.txt)
lists the build inputs. The Godot gallery loads the existing animation library separately.

The [cast gallery](tools_src/blender/characters/cast/README.md) adds 88 fitted characters
with 22 front and portrait sheets and 11 rear sheets. See the
[source record](assets/ours/characters/cast/SOURCE.txt) for the Blender inputs.

The project's canonical ledger remains [docs/ASSETS.md](docs/ASSETS.md).
The owner supplied MoCap Online Zombie Starter 2.7 on 2026-11-09. Original FBXs are
kept under `assets/user_supplied/mocap_online/zombie_starter_2_7/` (ignored); derived
GLBs are local under `assets/zombies/anims/`. No standalone animation files are published.

| Source | License | Used in |
|---|---|---|
| Existing six `assets/ours/characters/zombie_base/char_zombie_base_*.glb`, their embedded outfit/gear parts and existing skin textures | Project-owned original work; `assets/ours/characters/LICENSE.txt` | Zombie gallery bodies and baseline captures |
| Existing `ZombieRig`, `ZombieBody`, `ZombieClips` generated animation library and materials | Project-owned original code/art; canonical ledger MZ/T-041 and character pipeline T-091 | Gallery's 102 clip previews and live AI baseline |
| `ambientcg/fabric-031/textures/Fabric031_albedo.png`, Lennart Demes / [Fabric 031](https://ambientcg.com/a/Fabric031) | CC0 1.0; bundled LICENSE.txt/SOURCE.txt | Existing zombie clothing colour detail, aligned with normal/ORM projections |
| `ambientcg/fabric-031/textures/Fabric031_normal.png`, Lennart Demes / [Fabric 031](https://ambientcg.com/a/Fabric031) | CC0 1.0; bundled LICENSE.txt/SOURCE.txt | Zombie-only fabric surface normals; rest-space triplanar sampling |
| `ambientcg/fabric-031/textures/Fabric031_orm.png`, Lennart Demes / [Fabric 031](https://ambientcg.com/a/Fabric031) | CC0 1.0; existing project channel packing | Zombie-only fabric occlusion and roughness |
| `ambientcg/leather-014/textures/Leather014_albedo.png`, Lennart Demes / [Leather 014](https://ambientcg.com/a/Leather014) | CC0 1.0; bundled LICENSE.txt/SOURCE.txt | Existing zombie boots/belts/gloves colour detail |
| `ambientcg/leather-014/textures/Leather014_normal.png`, Lennart Demes / [Leather 014](https://ambientcg.com/a/Leather014) | CC0 1.0; bundled LICENSE.txt/SOURCE.txt | Zombie-only leather surface normals |
| `ambientcg/leather-014/textures/Leather014_orm.png`, Lennart Demes / [Leather 014](https://ambientcg.com/a/Leather014) | CC0 1.0; existing project channel packing | Zombie-only leather occlusion and roughness |

All rows below: source **Motus Digital / MoCap Online Zombie Starter 2.7**, owner-supplied
`FBX_Zombie_27_Starter`; license **MoCap Online Standard License**,
<https://mocaponline.com/pages/standard-license>. Commercial game use and retargeting are
permitted for the licensee; standalone redistribution is restricted. No receipt was bundled.
The owner's explicit purchased-asset instruction supplies the exception to the project's usual
free-asset intake rule. The Motus demonstration body/textures are not used in the game.

| Source FBX in `Animation/Root_Motion` | Derived clip / use |
|---|---|
| `Zombie_Walk_F_1_Loop.fbx` | `mco_walk` / gallery, retarget/contact validation |
| `Zombie_Chase_1_Loop.fbx` | `mco_chase` / live shamble + walk tiers, gallery |
| `Zombie_HyperChase_1_Loop.fbx` | `mco_fast_chase` / live jog + run + sprint tiers, gallery |
| `Zombie_Crawl_1_Loop.fbx` | `mco_crawl` / gallery |
| `Zombie_Idle_1_v2.fbx` | `mco_idle` / live upright idle blend, gallery |
| `Zombie_Idle_2.fbx` | `mco_idle_2` / live upright idle blend, gallery |
| `Zombie_Reach_1_Loop.fbx` | `mco_reach` / gallery |
| `Zombie_Atk_Loop_1.fbx` | `mco_attack_loop` / gallery |
| `Zombie_Atk_Arms_3_SHORT_Loop.fbx` | `mco_attack_arms` / gallery; `mco_swipe_l` and `mco_swipe_r` / trimmed, retimed left/right live swipes at the unchanged gameplay hit time |
| `Zombie_HyperAttack_1_SHORT_Loop.fbx` | `mco_fast_attack` / gallery |
| `Zombie_HyperAttack_1_SHORT_Idle_Loop.fbx` | `mco_fast_attack_idle` / gallery |
| `Zombie_Death_Back_Mid_1.fbx` | `mco_death_back` / live `death_sit` visual, recorded root travel and momentum into ragdoll; gallery |
| `Zombie_Death_Hit_Back_1.fbx` | `mco_death_hit_back` / live `death_back` visual, recorded root travel and momentum into ragdoll; gallery |
| `Zombie_Turn_L_45_Loop.fbx` | `mco_turn_l_45` raw gallery; `mco_turn_l_45_yaw` contact cleanup/root-yaw extraction, stationary turn presentation; same MoCap Online Standard License |
| `Zombie_Turn_R_45_Loop.fbx` | `mco_turn_r_45` raw gallery; `mco_turn_r_45_yaw` contact cleanup/root-yaw extraction, stationary turn presentation; same MoCap Online Standard License |
| `Zombie_Turn_L_90_1.fbx` | `mco_turn_l_90` / gallery |
| `Zombie_Turn_R_90_1.fbx` | `mco_turn_r_90` / gallery |
| `Zombie_Walk_F_1_KnockBack_Walk.fbx` | `mco_walk_knockback` / gallery |
| `Zombie_Chase_1_KnockBack_Chase.fbx` | `mco_chase_knockback` / gallery |
| `Zombie_Stand_Walk_F_1.fbx` | `mco_stand_walk` / gallery |
| `Zombie_Stand_To_Chase_1.fbx` | `mco_stand_chase` / gallery |
| `Zombie_Stand_To_Atk_1.fbx` | `mco_stand_attack` / gallery |
| `Zombie_Stand to_Crawl_1.fbx` | `mco_stand_crawl` / gallery |
| `Zombie_OnFire_2A_SHORT.fbx` | `mco_on_fire` / gallery |
| `Zombie_Idle_1_v2_to_MOB_Stand.fbx` | `mco_idle_to_stand` / gallery |
| `MOB_Stand_to_Zombie_Idle_1_v2.fbx` | `mco_stand_to_idle` / gallery |

`tools/zombie_mocap_build.ps1` repeats conversion and import. Config/source hashes, measured
speeds and contacts are in `docs/captures/after/mocap/conversion.json`; those measurements
are not animation files. Runtime promotion is recorded separately in the overhaul plan.
The current manifest has 30 clips from 26 distinct source FBXs. Two swipe trims and two
turns with extracted yaw reuse recordings. Timing maps sample the licensed recordings.

## Immersion pass · runtime character assemblies

The 88 fitted humanoids and Winder use the original art and license. Runtime derivatives include fitted heads and clothes, face shapes, cut geometry, shader dyes and LOD indices. The 89 compressed CPU geometry companions have an adjoining [source record](assets/ours/characters/cast/geometry/SOURCE.txt) and [license](assets/ours/characters/cast/geometry/LICENSE.txt). No hosted assets were imported. See the [cast source](assets/ours/characters/cast/SOURCE.txt), [cast license](assets/ours/characters/cast/LICENSE.txt), [Winder source](assets/ours/characters/winder/SOURCE.txt) and [Winder license](assets/ours/characters/winder/LICENSE.txt).

## Claude Zombies held and mounted props

| Changed asset | Source and terms | Use |
|---|---|---|
| [assets/materials/shaders/weapon.gdshader](assets/materials/shaders/weapon.gdshader) | In-house GRAVELIGHT material, [source](assets/materials/shaders/SOURCE.txt) and [license](assets/materials/shaders/LICENSE.txt) | Filtered surface finish, Nachtglas glazes and dust for static wall displays |

The procedural bevels, chalk projection, material noise and hand animation accents are generated at runtime in `gravelight/weapons/`. They use the project's existing shapes, textures and prop IDs. No model or clip was imported or redistributed.

## Immersion pass · The Deep

The procedural bays reuse the existing CC0 material library, Props and PropsStory geometry, plus code-generated work lights, occluders and particles in gravelight/world/deep_atmosphere.gd. No new texture, decal image or imported model was added.

## Claude Zombies immersion audio

| Asset | Provenance | Playback |
|---|---|---|
| Twelve mono PCM WAVs in [gravelight/audio/sfx/immersion](gravelight/audio/sfx/immersion/) with three variations each of `stage_contact`, `stage_body`, `stage_horizon` and `stage_tear` | Original in-house [Python synthesis](tools_src/audio/render_immersion.py), [source record](gravelight/audio/sfx/immersion/SOURCE.txt) and [license](gravelight/audio/sfx/immersion/LICENSE.txt) | Close detail, low impact, distant reflections and tearing timber on the existing SFX bus |

Sprint strain and remote Nachtglas use existing bank assets without altering their recordings. No new spoken lines are included. Existing `gravelight/audio/vo_tts/` takes are placeholders for human voice recordings.

## Combat feedback and switch dressing

Combat feedback reuses the existing hitmarker, kill_confirm and headshot effects, GoreScreen and assets/ours/vfx/blast/blast_scorch.png. The round light is a runtime gradient. Groom Lake uses the same power switch model and labels on a corrected mount. No image, recording, model file or third-party attribution changed.

## Winter sky and Crossroads rocket exterior

| Asset | Source and terms | Use |
| --- | --- | --- |
| [Winter cloud field](assets/ours/weather/winter_deck.res) | Original [bake script](tools/audit/bake_weather.gd), [source](assets/ours/weather/SOURCE.txt), [license](assets/ours/weather/LICENSE.txt) | 1024 × 1024 mipmapped RGBA8 scalar data. One shared resource for clouds and surface weathering. |
| [Winter sky shader](gravelight/world/landscape/shaders/sky_dome.gdshader) | Project [source](gravelight/world/landscape/shaders/SOURCE.txt) and [license](gravelight/world/landscape/shaders/LICENSE.txt) | Crossroads, Kaltenbrunn and Totenhafen, including day cycle, flight haze and the existing sky cues. |
| [Set piece mesh](gravelight/world/rocket/v2_model.gd) and [enamel](gravelight/world/rocket/enamel.gdshader) | Project [source](gravelight/world/rocket/SOURCE.txt) and [license](gravelight/world/rocket/LICENSE.txt) | Runtime geometry and four reusable weathered paint materials. Retains the original plain black and cream trial pattern. No text or insignia. |
| [Crossroads and preview captures](docs/captures/immersion_skyline/) | [Source](docs/captures/immersion_skyline/SOURCE.txt) and [terms](docs/captures/immersion_skyline/LICENSE.txt) | Three unedited Godot screenshots for visual review, excluded from game imports. |
| [Winter Skies gallery](launcher/assets/news/) | [Source](launcher/assets/news/SOURCE.txt) and [terms](launcher/assets/news/LICENSE.txt) | The launcher reuses the night and paint previews as `winter_night.png` and `winter_enamel.png`. |

## Crossroads · After the inn falls

| Art | Credit and terms | Where it appears |
| --- | --- | --- |
| [Inn ruins and impact sites](gravelight/world/rocket/SOURCE.txt) | Original project [geometry and shader](gravelight/world/rocket/LICENSE.txt) | Broken brickwork, wood, exposed roof edges, a radio shelf, earth and embers. |
| [Evacuation courier](assets/ours/world/evac_bomber/SOURCE.txt) | Original [project model](assets/ours/world/evac_bomber/LICENSE.txt) from [Blender](tools_src/blender/world/evac_bomber.py) | Hangar 02, boarding and departure. The cabin, hatch, trim and propellers are separate. |
| [Flying wing](assets/ours/world/ho229/SOURCE.txt) | Updated [project model](assets/ours/world/ho229/LICENSE.txt) from [Blender](tools_src/blender/world/ho229.py) | Cockpit trim, panels, seat and instruments. Mesh counts are in the [build report](assets/ours/world/ho229/build_report.json). |
| [Noriker](gravelight/world/horse/SOURCE.txt) | Original [project mesh and rig](gravelight/world/horse/LICENSE.txt) | Rideable horse, tack, hoof contacts and mounted player pose. |
| Lamplighter and Bellwether | Existing [first model](assets/third_party/opengameart/tt-m1-carbine/SOURCE.txt) and [second model](assets/third_party/opengameart/tt-ppsh41/SOURCE.txt) by TastyTony and Pichuliru, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | Two game variants with distinct finishes and sound selections from the current library. [HUD sources](assets/ours/ui/weapon_bar/SOURCE.txt) and [terms](assets/ours/ui/weapon_bar/LICENSE.txt) cover both new icons. |
| Tunnel wall displays | Existing project [wall board](assets/ours/world/wall_mount/SOURCE.txt) and game inventory art | Both church passages, Salt Drift, Well Drift and Rail Gallery. No new sound recordings. |
| [After the Fall gallery](launcher/assets/news/SOURCE.txt) | Original game captures under the [launcher terms](launcher/assets/news/LICENSE.txt) | `crossroads_bomber.jpg` and `crossroads_wing.jpg` show the two aircraft in their hangars. |
| [Crossroads test captures](docs/captures/crossroads_aftermath/SOURCE.txt) | Project screenshots under the [documentation terms](docs/captures/crossroads_aftermath/LICENSE.txt) | Inn, widow, radio, damaged stable, horse and two underground shop displays. |
| [Crossroads landing effects](gravelight/world/rocket/SOURCE.txt) | [Project terms](gravelight/world/rocket/LICENSE.txt) and existing [sound bank](data/gravelight/audio.json) credits | The impact cloud, new spray shader and debris batches use original procedural art. The [presets](data/gravelight/vfx.json) and [mix](gravelight/world/rocket/impact_feedback.gd) reuse the existing crack, blast, rumble and debris recordings. |
| [Impact preview](docs/captures/crossroads_aftermath/impact.mp4) | [Source](docs/captures/crossroads_aftermath/SOURCE.txt) and [terms](docs/captures/crossroads_aftermath/LICENSE.txt) | Normal-speed yard capture with in-game audio for visual review. |

## T-545 - All Aboard

The surface service reuses RailStock, project materials, lettering, lamps, ticket levers and the ore train audio. The bridge and coaches are original Godot geometry. The launcher poster and 24-second film use our rendered Godot captures and project music and effects. See launcher/assets/news and launcher/media/merge for source and license. No new external assets.

## T-552 | Station Square

In-house railway buildings, clock, signwork and mine entrance geometry use project materials and existing meshes. The waiting area reuses PropLibrary's bench_painted, suitcase_set and crate_wood_a. No new downloads. The 24-second gameplay film, poster and documentation stills come from the Godot station smoke. See launcher/media/merge, launcher/assets/news and morning/screenshots/u39/stations for their source and license records.

## T-585 | The Moon line

The launch ramp, its gate, the lever, the boosters, their jets and the Moon's disc are original Godot geometry built in gravelight/world/front_moon_art.gd. The launch plays sounds the project already had. No new downloads. The 30-second launcher film and its poster are filmed in the game by smoke_front_moon --film and cut by tools/trailer/moon_line.py, with a score the script makes and project sound effects. See launcher/assets/news and launcher/media for the records. winter_night.png and winter_enamel.png in launcher/assets/news were saved again without loss to stay under the launcher's picture limit.

## T-586 | The bank, the teller and the conductor

The counter's panelling, the teller's window, the banker's lamp, the shed's furniture, the teller's belt, strap and eyeshade, and the conductor's satchel, whistle and hand lamp are original Godot geometry (gravelight/world/bank_branch.gd, bank_teller.gd, cinema_sets/cinema_person.gd, front_conductor.gd). The teller's revolver is the game's own Webley model. The conductor's body is the cast's railwayman (assets/ours/characters/cast). 94 voice takes (gravelight/audio/vo/tel, jes, ruh, pru and cnd) were made with ElevenLabs eleven_v4 from our own lines, with Voice Library voices that data/voice/cast.json already used (Simon, Otto, Ellen, Liam, Michael Wogenburg); their records are the rows in data/gravelight/vo/audio_manifest.json. Their mouth cues (data/gravelight/vo/lipsync) are worked out from the takes' loudness. No new downloads.

## T-607 and T-608 | The town's two trailers

Kreuzweg (T-607) is filmed in the game by gravelight/tools_src/film_town.tscn. Hold the Square (T-608) is cut from eight AI-made clips generated for the project owner with Higgsfield, from stills drawn from game frames. Both scores are made by their scripts in tools/trailer. See launcher/media and launcher/assets/news for the records.

## T-632 | Five Words, the trailer

Filmed in the game with staged actors. Three inserts (11 of 75 seconds) are AI-made clips generated for the project owner with Higgsfield. Wren's narration uses her own ElevenLabs voice and the score is ElevenLabs Music, both generated for the project owner. Every effect is a game sound already listed here. See launcher/media and launcher/assets/news for the records.

## T-633 | The launcher's Social tab

Ten vertical clips (launcher/media/shorts) recorded in the game, with the owner's own album as music and the game's own sounds. Their covers (launcher/assets/shorts) are frames of them. The tab's line drawings are ours; no platform's logo is used. No new downloads.
