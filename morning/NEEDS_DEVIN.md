# NEEDS DEVIN

## Banks and guns (T-627, T-628) | 30 December

- [x] **Say "push and merge" when you want the banks and guns in the game.** Done on 30 December.
- [ ] **Say if the three banks stand right** once you have played with them.
- [ ] **Say if a bank should start with more or less than 5,000.** One number per bank in `data/gravelight/bank.json`.
- [ ] **Shoot the eight new guns** (all are in the gym) and say which are too strong or too weak.

## The Moon Gate, guns, bosses, the egg (T-621 to T-626) | 30 December

- [x] **Say "push and merge" when you want it in the game.** Done on 30 December.
- [ ] **Go to the Moon and back once** and say if 3,000 is the right price. That is one number in `data/gravelight/moon_gate.json`.
- [ ] **Fight the First Man and the Weaver** and say if they are too hard or too soft. The numbers are in `data/gravelight/bosses/moon.json`.
- [ ] **Try the Easter egg without looking it up** and say where you got stuck.

## The Moon (T-617 to T-620) | 30 December

- [x] **Say "push and merge" when you want it in the game.** Done on 30 December.
- [ ] **Say if you want any of the black and white back.** The old Moon had one colour, violet, on purpose. That is gone.
- [ ] **Drive the rover** and say if it is quick enough. I drove it in test runs, not by hand.

## Round 35 and the new ground (T-611 to T-616) | 30 December

- [x] **Say "push and merge" when you want this in the game.** Done on 30 December.
- [ ] **Play to round 35 once.** Say if the barrage is long enough and loud enough. I checked it in test runs, not in a played match.
- [ ] **Say if the colours are right.** I took about a third of the grey out of the picture. One number per map puts it back.
- [ ] **Say if the ruins should be flat.** Walls up to chest height stay, so doors, perks and the Crucible still work after round 35.

## The map from the air (T-610) | 29 December

- [ ] **Fly once round the whole map** and say if anything is still missing, or if it feels slow.

## The town moved south, and the lag (T-606) | 29 December

- [ ] **Walk the square and say if the size is right.** The new ground is 54 m by 64 m, with 27 m of open snow before the first shop. The great barn, the bank and Bruno's house stayed by the Inn.
- [ ] **Say if it still lags, and where.** Turn the FPS counter on in the settings and send a picture of the spot.

## Bosses every round, zombie dogs, the town, Bruno (T-601 to T-604) | 29 December

- [ ] **Play to round 12 and say if the bosses are too hard or too soft.** Solo they have about 4,000 health on round 6 and 10,000 on round 11. The numbers are in `data/gravelight/bosses/parade.json`.
- [ ] **Say if you want a door between the old stable and the new barn.** It would let players into the stable without paying the 1,000.
- [ ] **Listen to Bruno and the dead dogs.** I can't hear them. Real dog recordings would be better.

## The performance pass, the mystery box and the weather (T-595 to T-600) | 28 December

- [x] **Say "merge" when you want this on master.** Done on 29 December. It was on the branch `perf-pass`. After the merge every player's next update imports 60 pictures again (about a minute) and downloads the 100 MB of compiled shaders.
- [ ] **Roll the mystery box on the Mac once it is merged and installed.** Say if the first roll of a match still stutters, and if later rolls do. If later rolls lag too, it is something else and I need the map.
- [ ] **Decide about the branch `claude/mac-launcher` (launcher 1.4.0).** It is not merged. It has the Mac launcher, the engine's faster release build, and installs that leave out 1.5 GB. Say if you want it merged and a Windows 1.4.0 launcher built. I have not tested it.
- [ ] **The Windows launcher players have is 1.3.2.** A new player on it downloads everything (about 3.5 GB of large files, 9 GB on disk).
- [ ] **Look at a concrete wall and a metal door from across a room on One Front.** Sixty surfaces are now compressed and have mipmaps. Near, I could not tell them apart. Far, they are smoother than before. Say if anything looks wrong.
- [ ] **Play a blizzard and a mist.** Is it fair to fight in, and is the wind too loud or too quiet? In the console: `weather blizzard`, `weather mist`, `weather auto`. The numbers are in `data/gravelight/weather.json`.
- [ ] **Still slow, and not touched:** One Front at the Inn (34 to 39 FPS on your PC) and Crossroads (45 to 50). The processor is the limit. Say if you want that next. `docs/PERFORMANCE.md` lists where the time goes.
- [ ] **Still open from before:** what you wanted looked at in the log you pasted on the 28th; rooftop combat for players and walking freely aboard the Express.

## Blasts rock the Express (T-594) | 28 December

- [ ] **Throw a grenade beside the train at a platform and watch a coach.** Say if it rocks too much or too little. That is one number in `data/gravelight/front_express.json` ("rock": `roll_deg`, now 2.4; `most` is how far several blasts can take it).
- [ ] **Ride it and have a grenade go off beside your coach.** Say if the lamps blinking and the dust are right, or too much.
- [ ] **Look at a scorch mark on a red panel.** Say if you want it bigger or darker ("rock", "soot").
- [ ] **Still open from before:** rooftop combat for players, and walking freely aboard with physics. Those are the two parts of your brief I have not built. Say if you want them.
- [ ] **Next is the performance pass** you asked for on the 27th, unless you say otherwise. I will measure first and send you the numbers before I change anything.

## The Express's gangways (T-593) | 28 December

- [ ] **Ride round a curve and look at the bellows between the coaches.** Say if they look right to you, and if the shake over the rail joints is too much or too little. That is two numbers in `data/gravelight/front_express.json` ("stock", "collar", "ride": `up_m`, `side_m`).
- [ ] **Between the coaches you still cross near the middle.** The opening is as wide as the coach now. Say if you want to be able to cross anywhere across it. I left it because the same number also places the boarders who come in by a door (`express_raid.door_in_m`).
- [ ] **Still open from before:** rooftop combat for players, and walking freely aboard with physics. Say if you want them before I build anything.
- [ ] **What is left of your brief:** blasts that rock the cars. I take that next unless you say otherwise. After it, the performance pass you asked for.

## The snow gallery and the light (T-592) | 28 December

- [ ] **Ride from Totenhafen to the airfield by day.** Say if the dark under the gallery is too dark or too little, and if the bright moment after it is too much. Each is one number in `data/gravelight/front_express.json` ("feel", "eye": `dark`, `gain`, `dark_s`, `light_s`).
- [ ] **The posts flicker past 2.7 times a second.** I kept it under three a second on purpose. Say if it bothers you; fewer posts is one number (`gallery.post_every`).
- [ ] **Do you want a longer gallery, or a second one?** It is 86 m and 4.5 seconds. Its two ends are two numbers (`gallery.from_m`, `to_m`); the hill beside the line is the limit.
- [ ] **Do you want a real tunnel as well?** The line is on piers, so a tunnel needs a hill built for it. Say so and where.
- [ ] **Listen under the roof.** The wheels are 2.5 dB louder there and the knocks echo. I measured it but cannot hear it.
- [ ] **Still open from before:** rooftop combat for players, and walking freely aboard with physics. Say if you want them before I build anything.
- [ ] **What is left of your brief:** blasts that rock the cars, and moving gangways. I take these next unless you say otherwise. After them, the performance pass you asked for.

## The ride's sound (T-591) | 28 December

- [ ] **Listen to a ride.** I measured it but cannot hear it. Say if the knock sounds like a wheel on a rail joint, if the rush sounds like a mast going by, and if the whole is too loud or too quiet. Every level is one number in `data/gravelight/front_express.json` ("sound").
- [ ] **Is it too busy?** At full speed there are about ten knocks a second along the train (three of them under your own coach, and those are the loud ones) and a mast every 11 m, which is nearly two a second. Say if you want fewer masts heard, or only your own coach's wheels.
- [ ] **How loud the train should be.** At full speed it is about as loud as the old rumble was, and quieter when it is slow. Say if you want the train louder, or lower so that voices are clearer on a ride.
- [ ] **The whistle is the loudest thing on a ride**, about 4 dB over the train at full speed, for four seconds at every stop. It was there before this work. Say if you want it lower.
- [ ] **Still open from before:** rooftop combat for players, and walking freely aboard with physics. Say if you want them before I build anything.
- [ ] **What is left of your brief:** a tunnel with its change of light, blasts that rock the cars, moving gangways. I take these next unless you say otherwise.

## The ride's feel (T-590) | 28 December

- [ ] **Ride a full round and say how it feels.** Too much shake, too little, or about right? The same for the lean on braking and in curves. Each is one number in `data/gravelight/front_express.json` ("feel").
- [ ] **Look at the masts.** One at every pier, posts 2.3 m from the track. Say if they are too close, too many, or should be on both sides.
- [ ] **Look at the snow in the coaches.** By day it shows little against the snow outside; at night more. Say if you want more of it.
- [ ] **Rooftop combat for players, and walking freely aboard with physics.** These two change how the ride plays (today you can walk the aisle of the two coaches during a ride, but not jump, climb out or stand on the roof). Say if you want them before I build anything.
- [ ] **What is left of your brief:** sound (wind, wheels on the joints, masts going by), a tunnel with its change of light, blasts that rock the cars, moving gangways. I take these next unless you say otherwise.

## The flight to the Moon (T-589) | 28 December

- [ ] **Watch it in a match.** Round 38 at Kaltenbrunn, pull the lever, watch to the Moon. Say if the film fits the game: its look, its length (13 s), its sound.
- [ ] **The train in the film is not the game's model.** Higgsfield drew it from the game's pictures. Say if it is close enough, or which shot to redo (about 80 credits a shot).
- [ ] **The licence.** `assets/video/cutscenes/LICENSE.txt` says NOT CONFIRMED for commercial use, as the menu reel's does. Check what your Higgsfield plan allows before the game is sold. The repo's licence check only lets Higgsfield footage live in listed folders; I added this film's folder to that list, as was done for the menu reel and the comics.
- [ ] **Co-op cannot skip it.** Say if the host should be able to.
- [ ] **The launcher's Moon film and the 30-second trailer still show the old steam train.** Say if I should record them again with the new one.
- [ ] **The download grows by 12.6 MB** (the film).

## The Express: movement, the new train, the new line (T-588) | 27 December

- [ ] **Ride it.** A full round from the Inn, and one free call. Say if anything still feels jerky, and where: which leg, and whether at the start, the stop or in a curve. Nobody has ridden it; every number is from a measuring tool.
- [ ] **Ride it with a friend.** Say if he sits in his seat on your screen and you in yours on his. I measured it between two copies of the game on your PC, not over a real connection.
- [ ] **Look at the new train.** Oxblood and cream with a graphite roof, a long nose, open-sided coaches. Say what to change: the colours, the nose, the coaches. It is my own design in the manner of your picture, not a copy of that train.
- [ ] **The open coaches.** I kept them open above the waist because the zombies that board the Express climb in over the sides and drop through the roof, and the squad shoots out. Glazed coaches would need that fight redone. Say if you want them glazed anyway.
- [ ] **Two hops are slower.** The airfield to the Inn takes 13 s (it was 10), and calling the train between those two takes 11 (8), and between the Inn and Kaltenbrunn 16 (14). A gentle start needs the time. Say if that is too slow.
- [ ] **The bomber has the same fault.** Its plane is moved 60 times a second under the same smoothed view, so it should shake the way the train did. I found it by reading the code and did not measure or change it. Say if I should fix it too.
- [ ] **The stations are still timber.** Say if they should be rebuilt to match the concrete line.
- [ ] **Nothing on a Mac**, as before.

## Bots on One Front, bot mode on a Mac (T-587) | 27 December

- [ ] **Try bot mode on the Mac.** Start a match and press 0, or fn + F6, or tick Bot mode on the pause menu's Settings page. Nothing was run on a Mac. Say what happens.
- [ ] **To have it tested on the Mac:** open this chat in the Claude desktop app on the Mac and add the game's folder.
- [ ] **`DevLauncher.command` has never been run.** It is `Play.command` with the dev launcher's scene. Double-click it on the Mac and say if it opens.
- [ ] **The 0 key.** On a Mac bot mode is on 0 as well as F6. Say if you want another key. A Mac that already has saved controls keeps them; set the key in Settings > Controls there.
- [ ] **Bot mode stays in its section.** It shops and trains where it stands and does not travel by itself. Ride or walk to another section and it takes up that section's plan. Say if it should cross the front on its own.
- [ ] **Nothing online was checked.** A guest's view of a relief squad in another section, and bots in a co-op match on One Front.
- [ ] **Still open:** a unit test (`test_u27_assist`) rewrites your game settings on every full test run. Say if I should fix it. The tests ran against a scratch folder again.

## The bank, the teller and the conductor (T-586) | 27 December

- [x] **Say "push and merge"** when you want it in the game. Done on 27 December: master 36a75d3d8.
- [ ] **Listen to the voices.** 94 new takes. A speech recogniser confirmed the words; nobody has heard how they sound. Say which to redo.
- [ ] **Older profiles get the 5,000 too.** An account that already exists with less is topped up to 5,000 once, at its next match. Your profile on the PC already holds more, so it gets nothing. Say if only brand-new profiles should get it.
- [ ] **The teller's kills pay nothing.** No Scrip and no kill credit for what he shoots. Say if the customer should be paid.
- [ ] **How strong he is.** 210 a shot, six shots, three seconds to reload, no bosses, and only while a living player stands within 4 m of the window. The numbers are `guard` in `data/gravelight/bank.json`.
- [ ] **One Front has one bank.** Only the Inn's Ledger machine stands by it; Kaltenbrunn's and Totenhafen's copies stay in their districts. Say if those districts should get their banks on the joined map.
- [ ] **The other three tellers** got the revolver and lines for the shooting, and keep their old frightened lines at the counter. Say if they should get a steady set like Lassmann's.
- [ ] **Groom Lake.** Its Ledger machine is 13 m from the counter, the nearest spot that map has. Say if it should move closer.
- [ ] **The conductor's voice** is the one the harbour pilot Petersen has. They never meet. Say if he should have one of his own.
- [ ] **Still open from the trailer:** a unit test (`test_u27_assist`) rewrites your game settings on every full test run. Say if I should fix it. This time the tests ran against a scratch folder, so your settings were not touched.

## The Moon Line trailer | 27 December

- [ ] **Watch it with the sound on.** The music is made by the script and nobody has listened to it. Say if it sounds wrong, or too loud over the train.
- [ ] **30 seconds, not a minute.** The launcher's other films run 24 seconds, so this one follows them. Say if you want a longer cut.
- [ ] **The News pictures are full.** The launcher allows 6 MB of pictures on its News page and about 37 KB are left. The next story needs the limit raised in `launcher/tests/check.js` or old stories retired. Say which.

## The Moon line (T-585) | 27 December

- [ ] **Play it once.** On the joined map, get to round 38, take the Express to Kaltenbrunn and hold the lever at the east end of the platform. Say how the launch looks and if 13 seconds is the right length.
- [ ] **"Only after round 37".** I read it as: shut until round 37 is over, open from the start of round 38 until the match ends. Say if you meant something else.
- [ ] **It is free.** No price and nothing to do first. Say if it should cost Scrip or need a step of the quest.
- [ ] **It is one way.** The match on the joined map ends and the run goes on as a campaign run on Mondlicht, from that act's first round. Say if the squad should be able to come back.
- [ ] **The ramp is always there.** It stands north of the airstrip from round 1 with its gate shut. Say if it should only appear at round 38.
- [ ] **Boosters from round 38.** Once the line is open both engines carry them all round the ring. Say if they should only appear at the launch.
- [x] **No voice.** The conductor's two new lines are subtitles only. Done in T-586: he is voiced.

## The train's ring, the airfield stop and the conductor (T-584) | 27 December

- [x] **Say "push and merge"** when you want it in the game. Done on 27 December: master ae58d1173.
- [ ] **Ride a lap** and say if anything still feels glitchy, and where.
- [ ] **The airfield stop opens the airfield for free.** Getting off there opens the airfield's gate to the Inn without its price, as landing a flight does. Say if it should stay shut until it is bought.
- [ ] **The runway's east end.** The new curve into the Inn stands near the runway's line, 33 m past its east end and 6 m up. Say if a low approach from that side clips it.
- [ ] **The jokes.** 26 of them, in `data/gravelight/front_conductor.json`. Cut or rewrite any. He has a voice since T-586: a changed joke needs its take baked again.
- [ ] **Kaltenbrunn.** The train turns there because the station is on a spur. Say if you want the station moved onto the ring.

## Menus and the reel behind them (T-583) | 26 December

- [ ] **Watch the reel on your screen.** Say which of the twelve clips to cut or remake, and whether it is too dark, too grainy or too fast (`data/gravelight/menu_reel.json`). `"show": false` there brings the live inn scene back.
- [ ] **The five rows.** Say if a row is in the wrong place (Friends under Play, the Store under Armory, the drills under Extras > Practice).
- [ ] **Which inner pages to redo next.** Settings, the Co-op lobby, the Loadout and the Store were not redesigned.
- [ ] **Higgsfield commercial terms** now cover the menu clips too: `assets/video/menu/LICENSE.txt` waits for the same check as the comics. 504 credits were spent on the clips.

## Comic pages found in matches (T-582) | 26 December

- [ ] **The pace.** A page in round 2 and every second round after, three a match at most: a six-page comic takes two matches. Say if that is too slow or too fast. The numbers are `collect` in `data/gravelight/loading_comics.json`.
- [ ] **Everyone starts with page 1 of each comic, you too.** Say if the pages should all be open for you, or if more than one page should be free.
- [ ] **One Front.** The joined map gives only the Crossroads Inn's pages. Say if Kaltenbrunn's and Totenhafen's pages should turn up in their own districts there.
- [ ] **Play one match on your screen, and one in co-op.** Every run was solo in an off-screen window. In co-op each player should see and find their own pages.

## A comic on the loading screen (T-581) | 26 December

- [ ] **Read the comics.** Say which pictures or lines to change. The words are in `data/gravelight/loading_comics.json`, one picture to a page in `assets/comics/`.
- [ ] **Comic or clip.** A map with a comic no longer plays its loading clip. Say if some maps should keep the clip.
- [ ] **How much the secret pages give away.** They say where to look and never give a code. Say if that is too much or too little.
- [ ] **Higgsfield commercial terms** now cover the comic panels too: `assets/comics/LICENSE.txt` waits for the same check as the cutscene clips. 30 credits were spent on the panels.

## Loading under the card (T-580) | 26 December

- [ ] **Watch a load on your screen.** Every run of this work was in an off-screen window. Say whether the short stops in the clip are fine as they are, and whether anything flickers or tears when a load starts or ends: V-Sync is off while the card draws for itself and comes back when the match starts.
- [ ] **A longer clip.** A map's own clip loops when the build outlasts it (a 20 s clip, a 31 s build on One Front). Drop a longer one into `assets/video/loading/<map id>/` and it plays as far as the load needs.
- [ ] **Restart.** A restart from the pause menu still builds under a black screen. Say if it should go through the card too.

## UPDATE 48 repair (T-578, T-579) | 26 December

- [ ] **Look at the far battles on your screen.** Ride the Express and the ropeway. Say which kind of site reads badly from the seat: the line, the armour, the guns, the lorries, the villages, the ships. The west village moved to the woods north of the runway, the east village 38 m along its hillside; the quay village is gone.
- [ ] **The war as something to fight.** It is still scenery. Say what taking part should mean: shooting into it from the train, walking into a live battle near the line, fighting beside the soldiers. That is a new work order.
- [ ] **The Mac.** An M1 Pro starts on Low at 900 lines with a 60 cap. Try Medium in Graphics there; UPDATE 48's own bench ran Medium at about the speed of Low.

## PC jobs

- UPDATE 48 rides, first real-screen check. On master buy one ticket at the Inn on round 15 with bots. Look along the fence for runners, shove one at the window, shoot a hand, then cross the centre gangway before the next stop. Watch the corner posts and roof hatch. Invite another machine to take a reserve during the second leg. Take the ropeway back from the quay and look toward the towers. Compare the timings of the side banner, scream and swipe. Off-screen Metal images and two local Godot processes were the only visual and network checks. Four humans, a physical display, speaker playback and wide-area network lag were never tested.
- PC jobs for the ride clips. Record and retarget a sustained one-hand hang, roof-edge mantle, door squeeze, window reach and spinning release with the existing MZ pipeline. The branch uses the existing sprint, vault, wall climb, attack and ragdoll motions. Inspect feet on slopes and hands on cabin frames, especially when the train reverses. The approach follows the moving car. Ropeway attackers now launch from a snow ledge, tower braces and the bunker roof. All three passed the capsule and landing smoke. Direction warnings have no dedicated spoken recording. Bots prefer their own side, with a text callout and creature audio.
- The combined run passed 4,153/4,153, including all 17 movement tests. A separate TLS handshake warning appeared on the earlier off-screen run. Check online play from a second machine.

- UPDATE 48 war. First ride from the Inn through Kaltenbrunn and look past the right-hand fence, then take the ropeway and look down toward the batteries. Try Full, Reduced and Off in Graphics. I saw off-screen stills only. Listen on speakers for the gap between the flash and the boom. Compare the breaking line on two machines after a reconnect. The test used simulated host timestamps. Check the PC GPU at full density, especially the simplified silhouettes, smoke and searchlights in fog. Metal reported existing particle and light cleanup errors on exit with and without the effects.

- UPDATE 48 guns, first look. On master open morning/screenshots/u48_guns and try the P08, top-feed Bren, MG42 and Undertow in the range. Inspect grip contact, reloads and the upgraded glow in motion. I saw only off-screen comparisons. Several long guns share furniture and material treatments. I retained the three licensed hero models, Type 100 and four existing Blender wonder weapons with revised shader settings. The Kar98k, Lodestone, Sawed-Off, Springfield and flamethrower are below 20k triangles. No replacement art was downloaded.

- The gun merge passed 4,149/4,149. The gallery and unit runner still reported resource cleanup warnings at shutdown. Godot also reported missing UVs during tangent generation on existing character meshes.

**UPDATE 48 verification**

- Across all three branches, 247 of 250 smoke scenes passed with focused reruns. Check the three remaining cases on master with `for case_name in horse_boss lobby v2_intercept; do "$GODOT" --headless --audio-driver Dummy --path . "res://gravelight/tools_src/smoke_${case_name}.tscn"; done` after sourcing the environment. Check the Inn horse stomp, kick and trample, then the lobby vote result and selected map before start. The V2 retest reached round 11 and showed 10 HP. The cloud remained with zero alive and zero queued.

- In Blender on the PC, give Watchfire, Vespers and Home Tide distinct fittings on the Ashlight, Totenglocke and Undertow meshes following docs/WEAPON_MODELS.md. Preserve each existing rig and socket. The Mac build uses the existing upgraded meshes with new pulse effects and sounds.

- On the Windows build of open/u44, ring the Chapel bell as the guest in a live co-op match. If it freezes, save both peers’ logs/game_last.log before relaunching, noting the last [bell] line and which machine stalled. The Mac recovered from a guest hitch.

- Measure Kaltenbrunn and the stations on the PC card with tools/audit/pass_bench.py after the detail passes. Keep the results separate from the M1 Pro measurements.

## UPDATE 44 branch
Keep open/u44 out of master. Staged two-peer run passed with a late guest and an eight-second split. The staged smokes do not prove that bots can navigate the whole quest independently. The game suite also needs the Low-preset fixes below.

## Mac launcher

The merge with T-570 was clean and Apple silicon run [51816443690](https://github.com/DBITDEFENSE/gravelight/actions/runs/51816443690) passed. Leave claude/mac-launcher unmerged until Job 5 fixes four game suite failures (4140/4144). On Low, test_menu_scene expected volumetric fog, test_u25_brass expected 64 instead of 24, and both test_zombie_ragdoll_cap tests expected six instead of two.

## Kaltenbrunn, the detail pass (T-569) | 22 December

Nothing here stops the work. It is merged to master together with the round line (your "push merge", 22 December).

- [ ] **Say if I read you wrong.** I read "improve Kaltenbrunn, add more details" as more things to look at all over the mine (yard, rail yard, Administration upstairs, barracks, mess, lift house, stairs, ramps), with nothing that changes how it plays. If you meant new rooms, new routes or new things to do, say so.
- [ ] **Look on the real screen.** I only saw off-screen frames: `C:\Users\Devin\PROJECTS\gravelight\.wt\u41\morning\screenshots\u29_kaltenbrunn\after44` (the same cameras before the pass: `survey44` beside it). Frames 81 to 97 are the yard and the rail yard, 101 to 107 the Administration upstairs, the barracks, the mess and the lift house, 153 to 162 the barracks, the mess, the lift bay and the stairs, 185 to 188 the ramps.
- [ ] **Frame rate.** Not measured. The map draws 977 batches where it drew 852. If Kaltenbrunn feels slower, say so and I will thin the pass.
- [ ] **Red paint.** The fire buckets, the hydrant and the fire point's board come out grey-red, because the game's colour rule keeps strong red for blood. Say if you want fire equipment let through.

## The round line, the launch chart and the Waschkaue (T-568) | 22 December

Nothing here stops the work. It is merged to master (your "push merge", 22 December).

- [ ] **Say if I read you wrong.** I read "starting location of Kaltenbrunn" as the Waschkaue (the changing house you spawn in) and its front; "loop and stop at every map" as One Front's Express calling at the Inn, Kaltenbrunn and Totenhafen; "v2 control area" as the Launch Control desk in the Crossroads launch bunker.
- [ ] **Getting off the train.** At the stop on the way you hold Use to get off; otherwise you ride on. Kaltenbrunn to Totenhafen goes by the Inn, about 77 seconds. Say if you want everyone put off at every stop, or a direct Kaltenbrunn to Totenhafen leg. The wait (8 s) and the hold (0.4 s) are `dwell_s` and `alight_hold_s` in `data/gravelight/front_express.json`.
- [ ] **Strikes outside Crossroads.** They kill, scar the ground and open a passage, but roofs stay whole, and the automatic strikes from round eight still fall on Crossroads only. Say if you want either.
- [ ] **Look on the real screen.** I only saw off-screen frames: `C:\Users\Devin\PROJECTS\gravelight\.wt\u41\morning\screenshots\u43`. Frames 11 to 18 are the Waschkaue, 19 and 20 the launch chart, 06 to 10 the quay halt.

## The stations and the ropeway stops (T-567) | 21 December

Nothing here stops the work. It is merged to master (your "push and merge", 21 December).

- [ ] **Say if I read you wrong.** I read "train station and gondola" as the Express's two stations and the coast ropeway's two stops in One Front. If you meant something else, say which.
- [ ] **Walk both platforms on the real screen.** I only saw off-screen frames: `C:\Users\Devin\PROJECTS\gravelight\.wt\u41\morning\screenshots\u42`. Frames 08 to 14 and 24 to 30 are a ride seen through the rider's eyes.
- [ ] **The wait before leaving.** Alone it is 2.5 seconds after you step aboard; with others within 30 m it waits for them, 12 seconds at most. All three are numbers in `data/gravelight/front_express.json` and `front_coast_line.json` (`all_aboard_s`, `wait_for_m`, `boarding_s`).
- [ ] **The Minehead platform stands inside the paid yard wall**, so the gate you buy is still the only way to it. Say if you would rather reach it from outside.
- [ ] **Frame rate near the stations.** Four roofs and eight lanterns are new; I did not measure it on your card.

## Your five screenshots (T-566) | 21 December

Nothing here stops the work. It is merged to master (your "push and merge", 21 December).

- [ ] **Look at it on the real screen and say what to change.** Ride the ropeway both ways, walk Kaltenbrunn's lobby and Totenhafen's cannery, stand at the churchyard's coast gate. I only saw off-screen frames: `C:\Users\Devin\PROJECTS\gravelight\morning\screenshots\par\before` and `after`.
- [ ] **Brightness of the districts' rooms.** They now use the values each map was authored with (Kaltenbrunn's lobby is about twice as bright as the Inn's taproom setting). If a room is too bright next to the Inn, say which; it is one number per district in `data/gravelight/front_air.json` (`night`).
- [ ] **The ropeway's way down to the quay is steep**, because the stop stayed where it was. Say if you would rather move the quay stop back from the wall.

## One Front reaches the sea (UPDATE 41) | 20 December

Nothing here stops the work.

- [ ] **Look at the coast on a real screen.** Solo, Totenhafen with One Front on. The churchyard gate, the road past the pen bunker at night, the shingle, the quay, the ropeway cars. I only saw software-rendered stills (`morning/screenshots/u41/`).
- [ ] **Ride the ropeway once each way** and say if 26 seconds and 500 Scrip feel right. Both are numbers in `data/gravelight/front_coast_line.json`.
- [ ] **Sail U-1047 in the joined map with a friend at the Inn.** From the deck you should see only sea. Your friend should notice nothing until the dive plays for the squad.
- [ ] **Fly over the cove once.** The far sea is cut to the cove's shape and I never saw it from a plane.
- [ ] **One call.** In the joined map the harbour keeps its own air raid on round 30 (only players in the harbour are warned), and there is no round-40 exfil there. Say if you want either changed.
- [ ] **Two smokes are red after the merge.** `smoke_v2_intercept`: round 11 never ends after the Cousins round ("the cloud lifts with the round"); it fails the same way on master at fb87084c1, so it is older than this work. `smoke_vo`: "no survivor said a SPAWN line" in 3 of 3 runs on the branch, and it passed in 1 run on master, where the line landed 1.8 seconds before its deadline. This work does not touch the voice code. Say if you want either looked at.

## The bell freeze | 19 December

- [ ] **Send me the log from a freeze.** Right after it happens, before starting the game again, copy `logs\game_last.log` from the game folder on the machine that froze (yours and Ethan's if both did). The next launch overwrites it.
- [ ] **Three answers.** Did the host freeze, the guest, or both? Did it ever come back, or did you have to close it? Was it the moment Use finished, or when the hunter appeared a couple of seconds later?
- [ ] **One try for me.** Ring the same bell in Solo on the joined map. If Solo freezes too, it is not the network.
- [ ] **Look at the knife.** Hold the knife key standing, sprinting, in the air and hanging from a wall with the Bowie. The five hand positions are numbers in `data/gravelight/movement.json` (knife_hold, pose) and I could not see them.

## Service Record (UPDATE 40) | 17 December

Nothing here stops the work.

- **The main checkout needs one step before it can pull master.** `docs/work_orders/UPDATE_40.md` is now tracked. Your untracked copy in `bolt-and-sprocket-ultimate\docs\work_orders\` is byte-identical, and git refuses to overwrite an untracked file. Delete that copy, then run `git pull --autostash` in that folder. The autostash keeps the uncommitted Unity line in PROGRESS.md. I left that checkout alone because other sessions work in it. The launcher's UPDATE button is not affected.
- **Seven minor speakers have never had a voice.** Kaltenbrunn's night shift (Gorny, Kania, Pietsch, Mrozek) and Totenhafen's cannery opening (Boldt, Tews, Rahn): 17 lines, subtitle only. The cast file now lists them as not cast (T-520). 21 of the Totenvogel's 23 tower and squad lines have no take either. Casting and baking them spends ElevenLabs credits and is outside this order, so I left it. Say the word and they go in with Part B's bake.

## One Front | guardian meshes

The three fronts in [concepts](../docs/u39/concepts/) are design references. No new organic meshes have shipped. For final art, supply three commercially cleared textured A-pose GLBs with source and licence records, fitted to the MZ reference in [MODELS.md](../docs/u39/MODELS.md). Keep the interim performers until they pass the rig and gallery checks.

If you prefer the local TRELLIS.2 route, personally review [Meta's gated DINOv3 model](https://huggingface.co/facebook/dinov3-vitl16-pretrain-lvd1689m) and request access under your account. Do not share a token in chat. The stock pipeline also uses [BRIA's restricted model](https://huggingface.co/briaai/RMBG-2.0) and research components. Access alone does not clear it. Use transparent inputs, a separately audited loader and Blender export before any release. The [Hunyuan3D 2.1 licence](https://github.com/Tencent-Hunyuan/Hunyuan3D-2.1/blob/main/LICENSE) restricts distribution territories. Obtain alternate written terms if using it worldwide. Review the [Steam content survey](https://partner.steamgames.com/doc/gettingstarted/contentsurvey) for any AI-assisted assets players will see.

## Crossroads two-player playtest | 17 December

Use the [new checklist](../docs/FINAL_REPORT.md#two-player-playtest). Watch for late-round slowdowns at normal resolution, especially on the bridge. Two physical machines, speakers and a controller are still needed to verify reconnects, mix and rumble. No new assets or purchases were made.

## Earlier Grave Light playtest | 17 December

- Try the [Crossroads route](../docs/grave_light_playtest.md) and check the new reloads and first-person body at your preferred FOV.
- Listen for the Krad crash cue and try a garage purchase and reconnect with a teammate on another machine. Local checks used silent audio and simulated host requests.
- The [character inventory and shopping list](../docs/character_audit.md) explain what closer facial detail and articulated hands would require. No purchases have been made.

## Claude Zombies · 14 December
- No purchases are required for this pass. The existing synthesized dialogue is temporary. The group can record final performances against the current cue IDs.
- Listen to the new layers on speakers and headphones in a crowded room and outdoors. Automated tests ran silently.
- Validate the four-player target using separate PCs with a mid-range host. Prioritize Crossroads and Kaltenbrunn.
- The [approach review](../docs/audit/FACING_FOLLOWUP.md) lists physical clearance problems. A later layout pass would be needed to change those colliders or navigation.

## 2026-12-13 (UPDATE 36, The Deep: merged to master)
- [x] **Merged** on your word, 2026-12-13 (master, pushed). Press UPDATE.
- [ ] **Play the Deep once by hand** (Crossroads Inn: the west arch in the Old Cellar, the rope well in the yard, or the crypt's ossuary). Nobody has played it with hands: the ambushes, the power trip, the snatch and the fall were checked in scripted runs and still pictures only (`docs/u36/FEAR_CHECK.md` says which scares landed on paper and which I doubt).
- [x] **Done 2026-12-14: baked with ElevenLabs** (112 takes, lip sync). Was: the new voices are local placeholders (Kokoro): `ELEVENLABS_API_KEY` wasn't set. 112 lines in `docs/u36/VOICE_SCRIPT_T421.md`: being grabbed, freed, snatched, falling, deploying, landing, the first time in the Deep, the lights going out, the squad's calls, and three new quick-chat lines. Set the key and run the command at the top of that file, or record them.
- [ ] **Your call on the Fear setting's default** (Gameplay > Fear (the Deep): Off / Normal / Nightmare; Normal now). The snatch stays on at Off, because the order calls it gameplay.
- [ ] **Two branches both have a T-417.** `u36-deep` (blast walls) and the unmerged `claude/u38-voices` (more takes, conversations, bots). I kept UPDATE 36's numbers; the voices branch should take the next free number when it merges.
- [ ] **Three launcher trailers still end on a GRAVELIGHT card** (the teaser, the gameplay trailer, the anime trailer). Re-cutting them was not in this order. Say so and I swap the end cards the way T-414 did for UPDATE 34/35. The full list of where the old name is left: `docs/u36/GRAVELIGHT_LEFTOVERS.md`.

## 2026-12-09, night (UPDATE 32: best moments, films, cards, bot mode, the review's fixes)
- [ ] **Say what you clicked in the Store when it crashed**, and play one session with **Safe mode** on (launcher > Settings). If the Store and the jet stop crashing there, the cause is the renderer on its own thread.
- [ ] **Play one match and look at Best moments** on the After-Action Report. Does the HUD blink when a moment is taken? Is there HUD in the pictures (Open folder)? If it blinks: `data/gravelight/moments.json` `hide_hud: false`.
- [ ] **Watch the film** (launcher news, UPDATE 32) and say: films after every match by themselves (needs a Higgsfield key on this PC, 16 to 31 credits a match), or only when you ask?
- [ ] **Apply `supabase/migrations/0005_friends_limits.sql` to the live project, or not.** I do it on your word; the after-apply checks are in `supabase/README.md`.
- [ ] **Rocket Man on the other maps?** The bot can only rocket-jump where the machine stands (Crossroads Inn). Adding machines changes what players can buy there.
- [ ] **Your Moments prices are my guess:** 500 Coupons a calling card, 300 an emblem (`data/gravelight/store.json` `moments`).
- [ ] **Should other players see your picture on your card?** Today they see a stock Field Photo. Showing it means sending pictures between players; what that takes is in `docs/u32/t405_moment_cards.md`.

## 2026-12-09, later (UPDATE 30, The Front Door: menus, friends, the store's groundwork)
- [ ] **Press UPDATE in the launcher** and look at the menus: main menu, Co-op, a lobby room with the map vote on. Tell me which page still looks unfinished; the pages I only brushed are Settings, Solo, Loadout, Customize, Collection, Stats and Challenges.
- [ ] **Try Friends with a second PC or a friend.** Main menu > Friends shows your code. A request, a yes, joining a lobby and an invite between two real players have never run on the live service, only on the stand-in. If the page says the service is not reachable, the lobby project has paused again (see below).
- [ ] **Look at the Store's colours** (main menu > Store). The new camos are about as loud as Gold and the mastery camos, in hues the game did not have (bright blue, mint, yellow). If they are too loud for the look: the tints are in `data/gravelight/store.json`, and `morning/screenshots/u30/store/13_tone_existing_vs_store.png` shows them beside existing ones.
- [ ] **Coupon prices and pay are my guess** (two matches for the cheapest item, about four weeks for the dearest bundle): `data/gravelight/store.json` `earn` and each item's `price`.
- [ ] **A weapon for the Store needs a model.** Every finished weapon model is already in the game. Give me a model (or say which bought pack to take one from) and it goes on the shelf.
- [ ] **Real money is your decision and your paperwork**: accounts, a server, a payment provider or a platform's store, refunds, tax, an age rating, a privacy policy. `docs/STORE.md` has the list in order. Nothing of it is built.
- [ ] **The lobby service's history has one entry only** (`0004_friends`; the earlier files were pasted in by hand). Harmless now; it matters only if you ever use the Supabase command line to push migrations.
- [ ] **The free plan's limits now carry friends too**: 5,000 friend codes in total. Far away, but it is the same project that pauses when idle.

## 2026-12-09 (UPDATE 29: the review's fixes, flying, Kaltenbrunn, flak guns)
- [ ] **Press UPDATE in the launcher**, then start once and check the log's first lines: the `settings.gd boot_line` script error should be gone.
- [ ] **Buy the flak guns** on the Crossroads Inn (hangar 1 at the airfield, the lawn north of the Inn, the east field; 4,000 each) and let the airship come. Three should bring it down without you flying. Tell me if that is too easy or too dear: `data/gravelight/flak_line.json` (`price`, `gun.damage`, `gun.salvo`).
- [ ] **Fly a rearm pass**: low and level along the runway for a second with an empty store. The marker and the panel text have never been seen on a screen.
- [ ] **Fly the airship on Assisted.** Its flak now waits while you take off; after that it is still hard (my scripted pilot loses five to seven jets a fight). If it feels unfair: `data/gravelight/bosses/totenvogel.json` `attacks.flak`.
- [ ] **Walk Kaltenbrunn after the power**: Core Vault, the lab's drift, the three ramps, the chapel. Software renders are darker than your card and have no fog, so I may have over- or under-lit. `docs/u29/t393_kaltenbrunn.md` lists the five settings to change first.
- [ ] **A sun direction per map?** By day Kaltenbrunn's north-facing walls are in shade because every map shares one noon sun. A look decision; say yes and I add the key.
- [ ] **Send me your next game log** if you see `Parameter "particles" is null` again: the jet's two causes are fixed, the rest are listed in `docs/u29/t392_flight.md` and I would take the commonest next.
- [ ] **T-380:** four boardings in your last log, no crash. If you never see it again over a few more sessions, the small-prop cut stays off for good; say so and I close it.
- [ ] **The lobby service pauses.** It went down again two days after a green keep-alive. I restored it and changed the keep-alive (daily, with a write). If Co-op says "Couldn't reach the lobby service" again, the free plan is the cause and the sure fix is the paid plan: your call.
- [ ] **Bot mode with the local AI setting on starts `ollama serve`** on this PC (a probe of mine ran into it and stopped the one it had started). Nothing broke; mentioned so you know why it might be running.
- [ ] Still stopped, waiting for your word: flight school, the long-landing fix, UPDATE 23's section 8.

## 2026-12-03, later (the crash on getting into the jet, T-380, and UPDATE 28 from the Upcoming list)
- [ ] **Press UPDATE in the launcher** (master 7f33f8ca or later). The crash's cause is not found; this build switches off the one new thing I most suspect and logs every step of boarding.
- [ ] **If it crashes again on getting into the jet, just tell me.** The log's last `[jet] start` or `[FlightView]` line will name the step. If it does not crash in a few flights, say that too: then the small-prop cut is the suspect.
- [ ] **May I run the game on your graphics card, off-screen and silent, to reproduce the crash and to measure frame times** (item 1 of your list says "on a real graphics card")? Windows have shown on your screen before even when placed off it. Until you say yes, both stay unmeasured on the real card.
- [ ] **Your save: my runs changed it, and not only today.** Today: a probe (bank +9,504, the no-perk daily marked done, the card `card_sealed_empty_purse`, the key-strip hint counter at 3) and then the unit suite at 12:34 (XP, stats, weapon kills, dossiers, the challenge board). The suite's part is an old hole: one unit test has very likely committed a small fake Map 0 match into your save on every full test run since 2026-10-27. It is closed now (a run without a window can no longer touch your save, T-389). Your save as it was at 08:15 today is kept as `gravelight_profile.owner_last_own_save.json` in `%APPDATA%\Godotpp_userdata\TERMS & CONDITIONS`. Say "put my save back" (game closed) and I copy it over; that undoes today's changes, not the earlier weeks', and loses any rounds you play before then.
- [ ] **Look at the four new wall guns** (the chalk and the gun on its board): Inn Old Cellar north wall, Kaltenbrunn Rail Yard west wall, Totenhafen Pen Hall west wall, Werk Thalbach wind tunnel hall north wall. Nobody has seen them drawn. Prices: `data/gravelight/weapons` wall-buy rows; say if a gun should hang on more maps.
- [ ] **Play one Jakub breakout** with a relief patrol near, and once shoot his zombie yourself (another should come 2 s later, up to 3 times: `data/gravelight/companion_jakub.json`).
- [ ] **Walk up to the Crucible on any map**: nothing unseen should stop you 1.5 m out. On Kaltenbrunn look at the riveted breast over the walk behind it; the 3.2 m Foreman would clip its lowest girder if his fight goes there.
- [ ] **The real-card bench** (only with your OK, it opens an off-screen window): `GPU_BENCH_OK=1 tools/gpu_bench.sh card1`, then `card2`; the logs land in `.smoke_logs/t385/`. It is the only way to see shader stalls on a bot's first shots and the real FPS.
- [ ] **Small-prop cut** (`data/gravelight/jet_perf.json` `small_props.on`): off for now. It saved draw calls from the air, not the lag. It goes back on only when the crash is explained.
- [ ] **Look at the blood** (Gore on Full): a kill on the Inn's snow by day, one on the taproom boards at night, then walk through the pool and look back at your prints, and look at your rifle after a knife kill. I sent the first version back for flat red pools; the second is darker and mottled. Too dark, too bright, too much on the gun: `data/gravelight/vfx.json` `gore.looks` and `gore.weapon`. The pistol at the hip shows almost none; say if that matters.
- [ ] **Squad bots and the workbench**: play to round 6 with three bots and see whether they fit parts. I chose the setting that makes them use the bench reliably; the worker who measured it saw more bot downs with it in a small, noisy soak. If the bots feel poorer or die more, the way back is in `data/gravelight/ai/economy.json` `bench` (`_t388_doc`).
- [ ] **Kaltenbrunn's locomotive and boxcar, and the wreck at night**: look at them on your card. In the software frames the locomotive's shaded side is very dark by day. Frames: `morning/screenshots/u28/models/`.
- [ ] **The wreck's markings**: it still carries the RAF-style roundel, fin flash and "C-47 SER. KQ913 R.A.F." from T-211, and a crate beside it reads "U.S.". That was a recorded decision then; say if they should go.
- [ ] **Not done from your list**: Groom Lake's trucks and bomber and the ships off Totenhafen (item 6, the worker ran out of time), and measuring on your graphics card (item 1). Both are on the launcher's Upcoming list.

## 2026-12-03 (UPDATE 27b: flight lag, keys, ground avoidance, flak, the fall, bot mode in vehicles)
- [ ] **Fly one fast lap on your PC** (dev launcher > "Jet — Easy mode, airborne", full throttle, low over the village, then corner to corner). The lag's cause was found and the jet's step went from about 11 ms to about 1.2 ms a tick headless, but nothing was seen on your GPU. Say if it still stutters, and whether small props pop in or out from the air. If lamps on the airfield vanish when you are far out at night, try `flight_view.json` `far_m` 2600 (`docs/u27b/t373_flight_perf.md`, "What to try on the real GPU").
- [ ] **Feel of the keys**: A/D turns are kept now and keys ramp in. Too soft or too sharp: `data/gravelight/jet_controls.json` `keys.ramp_in_s` / `ramp_out_s` and `keys.key_bank_deg`.
- [ ] **Ground avoidance default**: "By assist level" is Auto pull-up on Easy and Assisted and Warning only on Direct. Say if Assisted should only warn.
- [ ] **Flak strength**: Direct loses the jet after about 15 s flying straight out; Assisted is softer (lost 5 times in 10). Say if Assisted should be as hard. There is no setting to switch flak off.
- [ ] **Play the fall with a mouse** (button "Eject — the fall"), once by day and once at night. Only a scripted defender has fought it. Things to judge: the plain grey canopy, the hard white seam of the cloud deck at about 570 m, whether the latch (hammer melee) is too hard or too rare, and whether partners should see your canopy.
- [ ] **Bot mode flies on Easy** whatever your level, and gives your level back when you take the stick. I chose that because it could not land on Assisted or Direct. Say if you would rather it flew your level and risked the landing (`vehicle_bots.json` `jet.fly_level` "").
- [ ] **Bot mode in the tank**: it drives and shoots safely but the tank is still wrecked every time on round 30. Say if bot mode should climb into the Sherman by itself (`board_tank`, off) and whether surviving matters to you here.
- [ ] **Flight school and the long-landing fix are still not built** (the two items at the top of the next section). Their workers were stopped by the model's safeguards in UPDATE 27; their worktrees are frozen as they were. I did not take "fix things" as your decision on them. Tell me to restart them in a fresh session if you want them. The long landing shows in bot mode too: 2 of 10 bot sorties touched down 8 m past the strip's west end.
- [ ] **Two machines**: flak tracers (the other player sees plain blasts), a friend shooting the demons off a falling pilot from the ground (the path where the shooter is the client was never run).

## 2026-12-02 (UPDATE 27 "FINISH HIM, THEN FLY")
- [ ] **Flight school was not built** (section 6). Its worker was stopped by the model's safeguards (request `req_011Chcj82ngVDvuU5U7nffAz`); I did not restart it, hand it to another model or build it myself. Its unfinished, uncommitted files are in `.claude/worktrees/agent-a6b7eb604127be489` (branch `u27-6-school`). Say whether to run that section again in a new session, and whether to keep or discard those files.
- [ ] **Landings that end long were not fixed.** Two of ten scripted Easy sorties touched down gently 60 and 137 m past the strip's west end; nothing refuses or goes around such an approach. The worker fixing it was also stopped by the safeguards (request `req_011ChdEjnX5eWacA11HmYM7B`). Its uncommitted, untested edits are in `.claude/worktrees/agent-ab8bf6f9b028a4793` (branch `u27-10-soaks`: `jet_autoland.gd`, `jet_landing_mod.gd`, `jet_assist.gd`, `jet_assist_mod.gd`, `jet_landing.json`, a test, the soak). Keep or discard; until then try `approach_k` lower in `jet_landing.json`.
- [ ] **Fly it once yourself on Easy**: take off, shoot a demon, lock a missile, bomb the ring, land with L. Every number here is from scripted pilots. Two things I could not settle: the scripted pilot hits demons 11 % of the time in a demons-only run but 2.5 % inside whole sorties, and it never shot down the rocket (0 of 10). If the rocket is too hard for you too, raise `flight.window_first_s` in `v2_intercept.json`.
- [ ] **Chain eight takedowns in the gym and in a real round 15.** The bots never chain past 2, so the soak cannot say whether x3 heal / x5 reload / x8 shockwave make a good player too safe.
- [ ] **Mocap moves worth filming** (22, one actor and a padded dummy; the full table with what the actor does and each length is in `docs/u27/t362_takedown_look.md`, "Mocap filming list"). First, because they are seen most: `knife_front`, `knife_back`, `knife_low`, `gun_pistol`, `gun_rifle`, `gun_butt`, `hands_neck`, `hands_hip_throw`, `world_wall`. Then: `knife_double`, `gun_smg`, `gun_shotgun`, `hands_knee_elbow`, `world_ledge`, `world_table`, `world_hazard`, `world_window`, `shield_finish`, `flavour_wonder`, `special_glasshide`, the boss takedown. `gun_bayonet` only if the bayonet comes back.
- [ ] **Voice lines to bake** (text or placeholder today; needs your key and budget): 15 takedown and chain barks (`docs/u27/t362_takedown_look.md`), 12 rocket lines (`docs/u27/t367_v2.md`), 23 airship lines (`docs/u27/t369_totenvogel.md`).
- [ ] **The airship by eye**: the scripted Easy pilot wins in the air three times in four; by day the falling ship still looks whole from far off, and at night you cannot find it without the HUD on arrival. Fly the "Airship boss" button once on Easy and once on Assisted (the scripted Assisted pilot crashed four times).
- [ ] **Runway 09**: landing east has 390 m of final inside the flight bounds. Say if you want the bounds moved west.
- [ ] **Looks to judge**: the airfield searchlight beams (flat pale slabs when seen from the side or from inside, in the airship trailer), the miss cloud from the air (faint), the interception blast (a small puff), a demon at 300 m (a small dot under its mark), the `world_table` body (lands at the table's foot).
- [ ] **Two machines**: boarding the airship, and a teammate's takedown (it can turn late on the other screen; only the mover's machine plays the bark).
- [ ] **Performance on a real slow PC and in a browser.** Headless only here: the jet over Map 0 with a round-15 crowd is about 18 ms a tick before any missile. The web build is 3.3 GB of packs and was never started in a browser. No number for the airship fight.
- [ ] **Bot soak stalls** (older than this update): about a quarter of soak runs stall at the 150-minute cap, with takedowns off as well.
- [ ] **UPDATE 24 has still not run**: no launcher wiki. The wiki text is `docs/u27/wiki.md`. The three trailers are in the launcher's News (I did not see them in a launcher window: Electron is not installed in my worktree; say if a poster or a text reads wrong).
- [x] **Smokes that did not pass at UPDATE 27's finish, looked at on 2026-12-02 (UPDATE 27b, T-378).** Fixed: `smoke_launcher` (the runner left Godot's input open and the console wrapper waited on it; `tools/run_smokes.sh` now gives it `/dev/null`), `smoke_ammo_box` (Map 0 has six boxes since the airfield; the smoke still said five), `smoke_map01_systems` (the Foreman sometimes charges a wall and is stunned when the smoke hits him, so the core took x4, and the smoke then stood the player behind that wall; the checks now follow his state). Corrected: `smoke_letzte_fahrt` **passes** (1,953 s alone; its two failures were runs starved by the other streams). Left: `smoke_bots_shop_m0` "no squad bot did 'bench'" is the intermittent known since November (DECISIONS T-271: 1 pass in 3, before and after; the bots reach the bench but a part for the main gun is their last choice, only in a break and after their reserve), not something UPDATE 27 did. `smoke_totenvogel` failed once of three runs under load (the ship landed).

## 2026-12-01 (UPDATE 25 "HEAVY HANDS")
- [ ] **Play ten minutes on Heavy, then hold F2 for Classic, and say which is the default.** I picked Heavy on numbers and captures; nobody has had a hand on the mouse. If it is too floaty, lower "Sway: travel x / y" first (F1 panel, Sway page), "Save as", and tell me the name.
- [ ] **Holding Crouch now goes prone** (prone is on by default, as ordered). If that fights your crouch on the thumb button, turn Prone off in Settings > Gameplay or tell me to make it key-only.
- [ ] **Open question from the soak.** With the scripted player in the squad it earns about 13 % more Scrip by round 9 on the new code than before, in Classic as well as Heavy (14,700 against 13,000, 17 runs against 8). Movement and gun probes for Classic are identical to before, and one suspect (a recoil fix) is now Heavy only without closing the gap. Squad results (rounds, downs) are not clearly different. Say if you want another night on it; the trail is in `docs/u25/soak_after.md`.
- [ ] **A bayonet model.** The knife upgrade hook is in (`melee.json` `bayonet.enabled` false); `weapon_models.gd` has no bayonet, so nothing is drawn. Say if you want one built.
- [ ] **Hand shapes for the reaches**: a flat push palm and a bottle grip need new arm meshes in `make_arms.py` for all six survivors. Today the reaches use the open hand and the fist.
- [ ] **Frame cost on a slow PC and in the browser.** I measured the casings headless only (0.32 ms for 64 in flight on High, 0.11 ms on the web profile). A real min-spec PC and the web build need your hardware.
- [ ] **Two machines**: a real late join with a body shield held, and whether a teammate should see the holding arm and hear your Garand's ping (neither is sent today).
- [ ] **UPDATE 24 has not run**: no launcher wiki and no merge-trailer slot exist. The wiki text for this update waits in `docs/u25/wiki_controls.md`; the trailer is in `morning/screenshots/u25/trailer/`.
- [ ] **Stalled rounds** (older than this update): a last zombie pacing outside a window (Inn stable, x 8.5 to 10, z 34.5) or a crawler outside the taproom's north wall (19.6, 0, -0.5) held a round for over 30 minutes in two soak runs. Wants its own fix.
- [ ] **Three more smokes fail on master exactly as on this branch** (run alone, 2026-12-01): `smoke_jakub` ("no tonic on offer while the machines are shut away"), `smoke_map01_systems` ("the core takes x3 (4000)", "a hurt player in his sight is his target"), `smoke_marks` ("an empty spot: collect, go"). `smoke_letzte_fahrt` failed on this branch (bots stuck at s6_boss); earlier reports list it as failing before; its master run was not finished when you said to merge. None of them is touched by UPDATE 25; each wants its own fix.
- [ ] **23 smokes ran only under Classic** (the pass started before Heavy became the default: act_bosses to cinema_reels_online alphabetically). To run them under Heavy: `tools/run_smokes.sh .smoke_logs/heavy "" heavy` runs all, or give a name.
- [ ] **`smoke_ammo_box` fails on master too** ("map00 has 5 ammo boxes (got 6)"): someone added a box; the smoke's count or the map needs a decision.

## 2026-11-30 (UPDATE 22 "THE SQUAD")
- [ ] **Look at it once in a real window** (nothing in UPDATE 22 was rendered here): Customize > Player Card and Outfits / Charms / Kill Stamps, a co-op lobby with a bot (the 3D lineup), the Scoreboard (hold Ctrl) and the After-Action Report at a match's end. Say what looks off.
- [ ] **Record the quick-chat lines** (16 lines x 4 survivors; placeholders are in). One file per line per survivor in `gravelight/audio/vo/<code>/` (dut / peg / dea / wrn), named `<id>_<survivor>.ogg`, e.g. `dut/qc_on_me_dutch.ogg`; in character, brisk, 1-2 s; import with `tools/voice.sh import`. Lines: qc_on_me "On me!", qc_need_help "I need help here!", qc_thanks "Thanks.", qc_reviving "Hold on, I'm coming for you.", qc_low_ammo "Running low on ammo.", qc_open_door "Let's open this door.", qc_power "Somebody get the power on.", qc_follow "Follow me.", qc_cover_me "Cover me!", qc_nice_shot "Nice shot!", qc_watch_out "Watch out!", qc_fall_back "Fall back!", qc_hold_here "Hold this spot.", qc_good_work "Good work, everyone.", qc_sorry "Sorry, that was me.", qc_one_more "One more round." Full tables: end of `docs/u22/t304_in_match.md`.
- [ ] **Optional: lobby tags in Supabase.** Dashboard for project `fkoebguijrmlqdqrsgdy` > SQL Editor > New query > paste all of `supabase/migrations/0003_lobby_tags.sql` > Run (safe to re-run). Without it, tags still work (they ride in the host's player entry).
- [ ] **Requisition Tokens**: each Prestige grants one as asked, but the Loadout already keeps every rank unlock after a Prestige, so tokens only matter for future Loadout items (the Deployment's two tokens can pull one early on a first climb). Say if you want tokens to do more.
- [ ] **Look over the new names** (titles, cards, camos Range Card / Low Crawl / Forge Scale / Blackout and the 11 class mastery camos, the Deployment "The Road North", outfits) in `data/gravelight/cosmetics/*.json`.
- [ ] **Default pad buttons** for gestures / quick chat / chalk: want any? (Every pad button is taken today.)
- [ ] **Hero outfits** (new geometry, not colourways) need a Blender build and your look; say if you want them.
- [ ] **§10 online records** (optional, flag off) was skipped at your word; say if you want it built.

## 2026-11-30 (UPDATE 23 "WINGS")
- [ ] **Fly the Ho 229 on your PC and tell me one of: too floaty / too heavy / too fast / too slow.** Also: does mouse-aim feel right, is the take-off too easy, is the landing possible (come in from the east, G gear, Z flaps twice). Each word maps to one or two numbers in `data/gravelight/jet.json` (the last table of `docs/u23/flight_model.md`).
- [ ] **Look at a night on each map** (Map 0, Kaltenbrunn, Totenhafen, Thalbach) with Night visibility on Low (the default), and say too dark / right / too flat. Two interiors are still under the target because lifting them more would flatten them: Totenhafen's cannery and pens.
- [ ] **Section 8 of UPDATE 23 was not done: rerun it if you want it.** Its worker (Sonnet 5.5) was stopped by the model's safeguards ("Sonnet 5.5's safeguards flagged this message", `[general_harms]`, request `req_011ChYHJwHZ6HW4ewNkvGQ93`) and I did not work around that. Missing: demons that dogfight on energy and angles, co-op partners seeing the demons, the glide-slope landing guide and GEAR UP warning, the hold-to-start engine sequence. Paste section 8 of `docs/work_orders/UPDATE_23.md` as its own job; DECISIONS T-338 lists what exists.
- [ ] **Your screen may have shown full-screen game windows while I worked.** Godot 4.7 stopped reporting `--position`, so the "off-screen" capture runs took your saved borderless mode. Fixed in `core/settings.gd` (tool runs now stay small and off-screen); the first captures of this update are 3440 x 1440 because of it.
- [ ] **Look at the cockpit view (V) and the gunsight view (hold Caps Lock) and say what bothers you.** The cockpit's frame posts and dark panel are the weakest thing I saw; engine smoke and fire are faint against a daytime sky. A controller has no gunsight button (every pad button is taken): tell me which one to give up.
- [ ] **Co-op flight is still untried on two machines** (a partner on the ground sees the jet only within 400 m, hears its engines, and does not hear its cannon).

## 2026-11-29
- [ ] **Try the flamethrower and a co-op tier upgrade (T-320).** Flamethrower numbers: `weapons.json` flamethrower "stream" (reach, tick_frac, burn_frac, spread) and "flame_spread". Nobody has seen the new flames in a rendered game yet; tell me if they look wrong.
- [ ] **Try the jetpack zombies, the airfield and the Ho 229 (T-295, merged).** Landing is the hard part: come in from the east end, slow (under 52 m/s), level and gently; tell me if it is too hard and I will lengthen the strip. All flight numbers are in `data/gravelight/jet.json`, the jetpack zombie in `enemies.json` "duesenlaeufer". Nobody has seen the jetpack, the demons or the jet in a real rendered game yet.
- [ ] **Play the climbing / Rocket Man / tower zip line / ray gun update (T-294) and the parkour + Use + NPC update (T-292/T-293), all merged, and say what feels off.** Climb numbers: `perks.json` `climb_max_h`; rocket jump: `perks.json` rocket_man `rocket_jump*`. Run Play.bat as usual. Try a sprint-jump along a wall, jump off it, climb a head-high crate, sprint into a rail, ride a tower zip line back up, and a few rounds with 3 bots past round 4. Every number is in `data/gravelight/movement.json` "parkour" (wall-run length, wall-jump push, trick bonuses) if something feels off; the Use cone is in `data/gravelight/player.json` "interact", the NPC strolls in `people_extra.json` "wander".
- [ ] **The repo is public: the purchased mocap pack (Zombie Starter 2.7) is downloadable.** Decide: back to private (and invite Joselin as a collaborator), or remove the pack from history and recreate the repo.

## 2026-11-25
- [ ] **Say yes or no to one rendered benchmark on your PC** (off-screen, sound off, a few minutes; 24 and 48 zombies, the T-281/T-283 fixes on and off). It is the only real proof of 60 FPS on the 5090. The command is at the end of `docs/perf/t281_zombie_count_2026-11.md`.
- [ ] **Install launcher 1.2.0 by hand** (`build\launcher\ClaudeZombiesLauncher-Setup-1.2.0.exe`; launchers don't update themselves). Press PLAY once: it stays up until the game window shows. If the game closes at start, the dialog says why and offers safe mode. If it still fails, send `%LOCALAPPDATA%\ClaudeZombies\launcher\logs\launcher_play.log`.
- [ ] **Play.bat check:** start a match from Play.bat, quit, and see in Task Manager whether a Godot process stays. If none stays, the launcher and the Windows build get the renderer on its own thread (about 3.8 ms back each frame).
- [ ] **Play it:** the tank's new third-person view (wheel zooms, Shift = gunner's sight), the new explosions, the rocket site's details, the solid U-boats, and a big horde and some stairs (Jolt physics is back on with a stair fix; if anything moves oddly, `physics/3d/physics_engine="GodotPhysics3D"` in an `override.cfg` next to project.godot switches back).
- [ ] **Scarier zombies (T-284):** listen to the 29 new sounds (scream, breathing, horde swell) in a round; pick any of the gameplay proposals: screams alert nearby zombies, a real first-sight lunge, faster amber-eyed zombies in the dark, window grabs, new mocap recordings (a purchase). Off switch: `CZ_T284_OFF=1`.

## 2026-11-24: photoreal cutscenes, the tower's ladders, the V2 site. All merged; these want your eyes or a decision.
- [ ] **Watch the three history cutscenes** (start a new campaign, or the Archive). They are Higgsfield footage made from the in-engine scenes. Say if any shot should go back to the 3D version.
- [ ] **Decide: Fourth Day shot 12** (the young soldiers' faces) has small period cap stars the AI added twice despite the no-insignia rule. Keep it, or delete `assets/user_supplied/cutscenes/fourth_day/shot_12.mp4`, run `python -I tools/cinema/archive_reel.py build --scene fourth_day --prune` (deletes the built shot_12 reel too) and the in-engine shot plays there instead.
- [ ] **Confirm the Higgsfield licence**: `assets/user_supplied/cutscenes/*/LICENSE.txt` still says the plan's commercial-use terms are to be confirmed by you (T-209). Until then the reels are for development and private builds.
- [ ] **Climb the watchtower** both ways (Map 0 yard) and say if the opening and the hatch feel right. Zombies still hop over a ladder's head instead of stepping.
- [ ] **Open the Forest Track** (Map 0, east fence, 1500), buy **Rocket Man** in the dugout, and try a rocket jump with a frag. Then reach round 6 and watch the launch. Only seen in software renders; the rocket's black quarters read weakly at noon.
- [ ] **Decide:** a voice line for the launch siren (none exists; banners carry the warning now).

Short, phone-readable. Nothing here blocks the build.

## 2026-11-22: voices, the day, the tank, the horse, the locker. All merged; these want your eyes or a decision.
- [ ] **Play a match past round 7 on the Inn** and look at the day on your GPU (sunrise round 7, noon round 13). It was only seen in software renders; the exposure and the sun in the fog may need a pass. The numbers are in `data/gravelight/day_cycle.json`.
- [ ] **Decide:** should der Kranich, Groom Lake and Mondlicht get the day too? They are off because each has a story time of day.
- [ ] **Decide:** the Inn's round-9 "midnight" bell now tolls in the morning, and Thalbach's "dawn that never comes" now comes. Keep, or change the lines?
- [ ] **Drive the Sherman on round 30** (dev console `sherman 30`) and say how the speed, the reload and the allowed ground feel. Co-op driving was not run on two machines.
- [ ] **Ride at a gallop and shoot**, buy the three pieces of tack at the chest by the rail, and say whether the swing is too much.
- [ ] **Use the arms locker** in the stable. Decide: 500 Scrip to store / free to take / one gun, and whether the other maps get one (spots in `docs/u20/t263_weapon_locker.md`).
- [ ] **Six voice lines have no words** (`REI_HEART_END`, `LSL_REC_DRUMMER_01`, `CSN_HUM_01`, `CSN_WHISPER_01`, `CSN_DARK_01`, `HAM_CATCH_01`): a sound effect, or a recording?
- [ ] **Listen** to some of the new Fine Print and Bolt & Sprocket takes.

Short, phone-readable. Nothing here blocks the build.

## UPDATE 15 (2026-11-12): movement, bot lag, maps 1-2, horses, bosses. Look, then merge.
- [ ] **Walk Map 1.** Kerbs and low props should carry you over, not stop you. If a spot lets you somewhere it
  should not, tell me where (`step.max_h` in `data/gravelight/movement.json` is the knob).
- [ ] **Ride the horse.** Map 1, buy the yard door, the horse is at the rail by the stable wall. Mount, trot a loop,
  shoot from the saddle, gallop through a zombie, get down. Say if it should be faster, turn tighter, or sit lower.
- [ ] **Fight the horses.** Dev console to round 20 and round 30 on Map 1. Is the charge fair to dodge? Is it
  frightening or silly?
- [ ] **Bot lag, with a window.** One match with 3 bots and one without, from the repo root:
  `tools\dl_godot\Godot_v4.7.2-stable_win64.exe --path . --log-file logs\game_last.log res://gravelight/ui/main_menu.tscn -- --frame-log`
  Send me the two frame logs. If it still stutters, try the AI-brain bot set to the built-in brain (Settings).
- [ ] **The Inn's vault.** If the cellar still feels cluttered, the next step is moving perk machines out of it. Say
  yes or no.
- [ ] **Fall speed.** The jump is a little floaty. Falling faster feels snappier but shortens the sprint jump from
  4.4 m to about 3.9 m. Say if you want it (`jump.fall_gravity_mult`).
- [ ] **Merge to master** when happy (this branch carries the maps 1-2 pass and the boss rework too):
  `git checkout master && git merge claude/boss-rework && git push`.
- Smokes on the final code: 101 run, 95 passed first time; two real bugs found and fixed (the Inn's chimney smoke,
  a Screamer falling out of Totenhafen and holding the round open); `smoke_late_kit` failed once and passed alone;
  `smoke_marks`, `smoke_npc_walls` and `smoke_letzte_fahrt` fail as they did before this work.
- Not yours to do, for the record: the zombie overhaul's file lets a body's fall speed build without limit off a
  floor (`Zombie._apply_gravity`), and its explosions cost 9-35 ms in a pack.

## THE CLIMB AND THE RIDE MOVE (2026-11-09 late): ride it, then merge. Nothing blocks the build.
- [ ] **Climb and ride.** Map 1, yard door, the tower: hold Use at the ladder (you go up hand over hand), up top hold
  Use at the trolley (you grab the bar, step off, roll down and swing). Renders of both mid-way:
  `morning/screenshots/u05/anim1/` or `tools_src/capture.gd --set=u05 --only=ride_climb,ride_zip,ride_zip_late`.
  Say if the climb pace (1.4 m/s, `PACE` in `gravelight/world/ladder_climb.gd`) or the line's cap (7.5 m/s, `speed` in
  `data/gravelight/map00.json`) should change.
- [ ] **The piece of wood.** I took it to be the poker by the hearth (now fire irons). If you meant something else in the
  taproom, say where you stood and where it was; `GL_PROBE_BOX` on the generator names any piece by its box.
- [ ] **Merge `claude/maps-1-2-production` to master** when happy:
  `git checkout master && git merge claude/maps-1-2-production && git push`.

## SNIPER TOWER + ZIP LINE + LADDERS (2026-11-09 night): look, then merge. Nothing blocks the build.
- [ ] **Ride it.** Map 1, buy the yard door (1250), the tower is in the south-west corner: hold Use at the ladder, up top
  hold Use at the trolley. Then buy the Old Cellar and watch the hatch behind the bar fall open; climb it both ways.
  Cameras: `tools_src/capture.gd --set=u05 --only=yard_tower,tower_deck,bar_hatch`. Say if the deck should be higher
  or the line faster (ZipLine speed is one number in `data/gravelight/map00.json`).
- [ ] **Say which "shut" ladders should work instead.** I made climbable every ladder that leads to a floor; the rest got
  guards, chains or were stowed (the list is in `docs/DECISIONS.md` T-229). If you want the crane cab or the U-boat
  bridge as perches, that is new floor, navmesh and zombie routes: a section of its own.
- [ ] **Merge `claude/maps-1-2-production` to master** when happy:
  `git checkout master && git merge claude/maps-1-2-production && git push`.

## TOUCH-UP after your look (2026-11-09 evening): look again, then merge. Nothing blocks the build.
- [ ] **Look at the attic flight and the Waschkaue again.** `DevLauncher.bat` into Map 0 (upstairs hall, east along
  the south wall) and Map 1 (you spawn inside the Kaue; step out and turn round), or
  `tools_src/capture.gd --set=u05 --only=attic_flight,attic_well,attic_stairhead` and
  `--set=u10_map01 --only=A_kaue_front,A_kaue_corner,A_kaue_inside`. My own renders of these are in
  `morning/screenshots/u05/touchup2` and `u10_map01/touchup2` (software renderer, darker than yours).
- [ ] **Say what else looks unfinished.** Name the spot and I will render it here first next time; I can now see the
  maps on this machine (WSL, off your screen), so "looks incomplete" is checkable before you are asked to look.
- [ ] **Merge `claude/maps-1-2-production` to master** when happy:
  `git checkout master && git merge claude/maps-1-2-production && git push`.

## MAPS 1-2 PRODUCTION PASS (2026-11-09): look before merging. Nothing blocks the build.
- [ ] **Eyeball the four new areas** (I had no renderer: everything was checked by geometry, navmesh and smokes only).
  `DevLauncher.bat` into Map 0 / Map 1, or capture them: `tools_src/capture.gd --set=u05 --only=attic_stairhead,attic_east,bar_counter,bar_service`
  and `--set=u10_map01 --only=A_kaue_inside,A_kaue_front,I_skyhook,I_crucible_corner`. What to judge: the attic's
  scale and clutter, the bar's proportions (is it "bigger" enough?), the Kaue's baskets and light before the power, the
  Core corner's density. Tell me what to push further.
- [ ] **Merge `claude/maps-1-2-production` to master** when happy (it carries the Fernflug plane pass; the full unit
  suite passed on this branch after two test updates). `git checkout master && git merge claude/maps-1-2-production && git push`.
- [ ] **Perf glance on your GPU:** the attic adds ~60 colliders and ~600 dressing primitives to the Inn, the Kaue and the
  Core about 300 to Kaltenbrunn. `tools/perf_census.sh` or just the FPS counter in the taproom and the Kaue.

## UPDATE 12 (2026-11-08): only you can do these. Nothing blocks the game: each has a stand-in.
- [ ] **The real C-47 for GRAVELIGHT ONE:** on Sketchfab, download "C47" by manilov.ap (CC-BY 4.0), https://sketchfab.com/3d-models/c47-c4fb0f24d55f4866a9669aa952dceaf3 , as **glTF Binary (.glb)**. Save it as `assets/user_supplied/u12/c47/c47-manilov-ap/model.glb` with a `SOURCE.txt` holding that link. Optional: "Douglas C-47B Dakota IV KN645" by mgg8 (CC0), https://sketchfab.com/3d-models/35da2958566f421593bcc2dac9c3b762 , into `assets/user_supplied/u12/c47/c47-dakota-kn645-mgg8/` the same way. Then run `sh tools/c47/build.sh`. It builds the crashed and intact planes and adds the artist to the credits. Until then the game uses our own C-47 built from the real dimensions. After the swap, check the model's own markings (it may carry USAAF stars or a real serial).
- [ ] **Higgsfield commercial terms:** check that your Higgsfield plan allows commercial use of the clips. Write the plan and the date you checked into each `assets/user_supplied/cutscenes/<scene>/LICENSE.txt`, and the model and dates into each `SOURCE.txt`. Until then, treat the clips as private and development use only.
- [ ] **Generate the archive-reel clips:** 49 shots in `docs/cutscenes/SHOT_PROMPTS.md` (Lazarus Saturday 21, Fourth Day 15, Staub 13), priority 1 first. Save each as `assets/user_supplied/cutscenes/<scene>/shot_NN.mp4`, then run `python -I tools/cinema/archive_reel.py build` (`... report` shows what's left; on Windows it uses WSL Ubuntu's ffmpeg, already installed). Any shot without a clip plays the in-engine version through the same film look.
- [ ] **Motion capture with friends:** `docs/MOCAP_GUIDE.md` has 27 shots and 100 takes, about 4.8 hours of filming (two phones nearly halve it). No free app tier covers it: Rokoko Vision free is 30 s/month and allows commercial use; DeepMotion (60 s/month) and QuickMagic (30 s) free tiers ban commercial use. Pick one app and pay for one month. Rokoko's free 30 s is enough to try one shot first. Drop the files in `assets/user_supplied/mocap/<scene>/`, then run `sh tools/mocap.sh report` and `sh tools/mocap.sh build`.
- [ ] **ElevenLabs:** about 1,400 characters left until the 2026-12-07 reset. After the reset, run `tools/voice.sh elevenlabs bake` again; it resumes The Fine Print at `fp.c3.outro.09`, then Bolt & Sprocket, and fills the reels' empty narration slots.
- [ ] **Look with your own eyes (no setup):** Play.bat's dev launcher (`DevLauncher.bat`) has "Look test — every map's style frame", "Map 0 — walk the wreck" and the three reel cutscenes. Voices: turn Settings > Audio > Room acoustics on and off in the inn's taproom and the cellar, and listen to the Russian accents in Fourth Day.

## UPDATE 11: ElevenLabs
<!-- eleven-plan:start (tools/voice.sh elevenlabs plan rewrites this block) -->
- **Estimate 2026-11-22** (`tools/voice.sh elevenlabs plan`, model `eleven_v4`, 1 credit per character): **49 characters** still to bake, so **Free (10,000 credits / month) in one month**.
- Per group, in bake order: 1 the new cutscenes 0; 2 the squad 0; 3 the Operator 0; 4 the map NPCs 18; 5 the bosses 31; 6 barks 0; 7 The Fine Print 0; 8 Bolt & Sprocket 0.
- Your account now: **pro** tier, 76,775 of 600,028 characters used this period, next reset 2026-12-18. Enough for the whole bake.
<!-- eleven-plan:end -->
- **The bake stopped on purpose (T-201 bake, 2026-11-07):** the account's own counter is at 123,965 of 131,000 (7,035 left; I stopped there to keep your 5,000 reserve, and the counter lags a little). Baked: groups 1-6 complete (cutscenes 113, squad 578, Operator 397, NPCs 438, bosses 68, barks 1,087 lines; 5 lines are only stage directions, such as "[faint giggle under the drum]", which need sound effects, not speech), The Fine Print 1,228 of 2,867 lines, Bolt & Sprocket 0 of 728. Left to bake: 158,596 characters (Fine Print 101,311, Bolt & Sprocket 57,242). The account counter moves only about 0.44 per billed character, so that is about 70,000 of the counter: **one Creator month is enough after the reset on 2026-12-07** (no need for Pro), then run `tools/voice.sh bake` again; it resumes where it stopped.
- **Optional, ElevenLabs key permission:** the key in `.env.local` has no `voices_write`, so nothing could be added to the account or Voice-Designed. The cast therefore uses Voice Library and premade voices by their ids directly (they speak fine without being added). If you want the cast pinned into your account (a library owner can withdraw a voice), make a key with `voices_write` and run `tools/voice.sh elevenlabs assign --char=.. --voice=.. --owner=..` per voice (30 slots on Creator). Nothing needs doing for the bake to run.

## UPDATE 10 (2026-11-02): the steps only you can do, one line each
1. **Vercel and the site password:** unchanged from UPDATE 09 (items 1-2 below); the web build must be rebuilt from this master first: `sh tools/build_web.sh` then `sh tools/deploy_web.sh`.
2. **Likeness (optional):** send Paul's details (a catchphrase, team, item or tattoo; his surname and unit, see HOMAGE_BOSSES D4 for the unit/date clash; what his letter should talk about) and your own (hair, height, glasses, beard, style; your surname for the watch-book) so `data/gravelight/bosses/likeness.json` can be filled; until then both use the defaults and no placeholder ever shows.
3. **Look at it in Forward+ (the renders here were all software):** Totenhafen at the spring tide and the sail (Play.bat > "Totenhafen - Spring Tide" and "sailing finale"), the air raid, the wing walk, the dust storm, the terminator (the four act buttons), PAUL and the Slender. Each button forces its set-piece a few seconds in.
4. **Real FPS:** play each map once with `--frame-log` (Play.bat forwards it) and leave `logs/frame_log_*.csv`; the smooth-zombies toggle (Settings > Video) is the one new per-frame cost.
5. **Cast voices:** every new line is placeholder TTS; the Operator, the PA, Wittkamp, Dee, Hale, the Woman in Violet, the Kielholer's four German lines and the Totenhafen people want recordings (`docs/PLACEHOLDERS_U10.md` lists the keys; the review page in the launcher takes your recordings line by line).
6. **Online, two real machines:** the lobby code path and a browser peer against a desktop host were only run as two processes on this PC; try it once with a friend (TURN is optional, item 4 below).
7. **The bar:** the scorecard target moved to 76 because Kaltenbrunn's living world raised it; Totenhafen and the acts are under it (docs/THE_BAR.md section 3.3). Decide whether the next order keeps 76 as the bar or the seed rows alone.

## UPDATE 09 (2026-11-01): the account steps left for you, one line each
1. **Vercel (publish the browser build):** `npx vercel login` then `sh tools/deploy_web.sh` (the session could not create the Vercel project itself: the permission guard blocks connecting the private repo to an outside service).
2. **The site password:** `cd build/web && npx vercel env add CZ_PASSWORD production` (type the password you will text your friend), then `sh tools/deploy_web.sh` again.
3. **Supabase:** nothing required; the project `claude-zombies` exists and the lobby tables are live (checked twice on 2026-11-01). Optional: enable `pg_cron` (Database > Extensions) so dead lobbies are swept every minute; the game sweeps on its own too.
4. **TURN (optional, for friends on strict networks):** make a free TURN account (Metered.ca Open Relay or Cloudflare TURN) and paste its urls / username / credential into `data/gravelight/online.json` "turn".
5. **Real FPS:** play each map once with `--frame-log` (Play.bat forwards it) and leave `logs/frame_log_*.csv`; and if you have a laptop with Iris Xe / Radeon 680M, open the browser build on it (`sh tools/serve_web.sh`, http://127.0.0.1:8060/) and note the FPS on Map 0.
6. **Look at it in Forward+:** the main menu, Totenhafen's pen hall, Fernflug Act II and the Moon yard were only ever seen through a software renderer here.


## 0. Start a cloud session (UPDATE 06 Part A is done)
The repo is on GitHub, **private**: https://github.com/DBITDEFENSE/bolt-and-sprocket-ultimate
(every branch and tag; big files in Git LFS).
1. Open **claude.ai/code** in a browser.
2. **Connect GitHub** if it asks (allow access to `DBITDEFENSE/bolt-and-sprocket-ultimate`; you can limit it to
   that one repo).
3. **Pick the repo** `bolt-and-sprocket-ultimate`, branch `master`.
4. **Paste the next work order** (e.g. UPDATE 06 Part B). The session reads `CLAUDE.md` and runs
   `tools/cloud_setup.sh` first (about 15 minutes the first time: Godot, Blender, import, tests).
5. When it finishes it pushes a branch; on the PC run `git pull` (or `git fetch` + merge) to get the work.
What can't happen in the cloud: playing (`Play.bat`), screenshots except slowly under a virtual display, the
local-LLM bot (Ollama), re-recording the Windows/Kokoro TTS voices unless it reinstalls Kokoro on Linux.
**GitHub LFS quota:** the repo uses about 0.7 GB of LFS storage; a free account includes enough for that, but
every full clone downloads ~0.7 GB of LFS bandwidth. If GitHub ever emails about LFS bandwidth, that's why.

## 0c. UPDATE 07 (Map 4): five things only you can do
1. **Allow `lfs.github.com` for the cloud environment.** The session's network policy let it clone and pull LFS, but every LFS *upload* was refused ("connect_rejected lfs.github.com"), so the new binaries of this update (the Lodestone model and textures, the two jingle sketches and the perk/weapon sound sketches, about 14 MB) are committed as plain git files, with the override lines at the end of `.gitattributes`. Fix: in the cloud environment's settings (the environment menu in the session's title bar → Edit → Network access) add `lfs.github.com` under Allowed domains (keep "Allow package managers" ticked), or pick a broader access level. Then, on the PC, move those files into LFS with the one-liner in `.gitattributes` and delete the override lines.
2. **Blender's download mirrors are blocked too** (mirrors.ocf.berkeley.edu, ftp.nluug.nl, download.blender.org all 403). `cloud_setup.sh` now falls back to the `bpy` wheel from PyPI (Blender 5.2.3 as a Python module behind `tools/blender_shim.sh`), which built the Lodestone fine. If you would rather have the real 5.1.2, allow one of those hosts the same way.
3. **Bake Map 4's voices on the PC.** About 310 new lines (the Operator, Wittkamp, the Bordfunk, the Bordwart, Dee, Hale, the Test Pilot, the Woman in Violet's machine, and the squad's Map 4 lines) are in `data/gravelight/vo/lines.json` and listed under `missing` in `audio_manifest.json` with "map4: bake on the PC". Run `python gravelight/tools_src/gen_vo.py` there (or hand the scripts to your cast: the per-actor scripts regenerate from the same data).
4. **Check the frame rate on Map 4.** The cloud can't render. Play each act once (Play.bat → "skip to Act II / III / IV") and watch for drops, especially the Great Hangar (Act I) and the Moon yard (Act IV).
5. **Name a likeness for Map 4's homage-boss slot if you want one.** Groom Lake's hangar has room for a fourth homage boss (a range mechanic who fights with the hangar's tools). Nothing is built until you say who it is.

## 0b. One small cleanup only you can do
- Delete the empty folder **`C:\c`** (an empty `C:\c\Users\...` tree a tool created by a typo tonight). I don't
  delete anything outside the project folder. It holds no files.

## Update 05 (art slice) items

## 1. Unity Asset Store (free) — zombies and set dressing
Log in to assetstore.unity.com, click **Add to My Assets** on each, then in Unity Hub / any Unity project open
**Package Manager → My Assets → Download** (no need to import into a scene). The `.unitypackage` files land in
`C:\Users\Devin\AppData\Roaming\Unity\Asset Store-5.x\<publisher>\<category>\`. Copy each `.unitypackage` to
`assets/user_supplied/characters/<short-name>/`.
1. FREE Zombie Male AAB (Studio New Punch) — https://assetstore.unity.com/packages/3d/characters/humanoids/free-zombie-male-aab-336744 — the realistic start point, body-parts version for dismemberment.
2. FREE Shirtless Zombie (Studio New Punch) — https://assetstore.unity.com/packages/package/276762
3. Zombie (Pxltiger) — https://assetstore.unity.com/packages/package/30232 — classic, comes with animations.
4. Free Female Zombie — https://assetstore.unity.com/packages/package/286579
5. WW2 Armed Forces Demo (18 tanks, wrecks for the field) — https://assetstore.unity.com/packages/package/184465
6. Vintage German Guardbooth — https://assetstore.unity.com/packages/package/403776
7. HQ MP40 weapon (free, a 14k-tri MP40 backup) — https://assetstore.unity.com/packages/package/223657

## 2. Unity Asset Store ($4.99 each, about $20 total)
Same download route as above, then `assets/user_supplied/characters/` (soldiers, mocap) or `.../weapons/`.
1. ZOMBIE Starter: MoCap Animation Pack — https://assetstore.unity.com/packages/package/61492 — real zombie mocap; retargets onto the ZombieRig.
2. German soldier WWII (WarArm) — https://assetstore.unity.com/packages/package/191563 — the soldier-zombie base (we swap any real insignia for the P·W·K mark).
3. Soldier russian WWII (WarArm) — https://assetstore.unity.com/packages/package/191185 — optional, Totenhafen/Kaltenbrunn variety.
4. Rifle M98kM1 FPS — https://assetstore.unity.com/packages/package/70908 — optional Kar98k upgrade (the Sketchfab dsamuta one is already in).

## 3. Mixamo (free with your Adobe login) — 12 animations for the people and the zombies
Go to mixamo.com, sign in, pick the **Y Bot** character (or upload nothing: Y Bot is fine, we retarget). For each
animation below: search the name, click it, **Download** with Format **FBX for Unity (.fbx)**, Skin **Without
Skin**, Frames per second **30**, Keyframe reduction **None**. Save all twelve to
`assets/user_supplied/animations/mixamo/` (file names as Mixamo gives them). Also download the **Y Bot** once
**With Skin** (T-pose) into the same folder so the rig comes with it.
1. Zombie Idle
2. Zombie Walk
3. Zombie Running
4. Zombie Crawl
5. Zombie Attack (the one-arm swipe)
6. Zombie Biting
7. Zombie Death (falling forward)
8. Zombie Dying (falling backward)
9. Zombie Stand Up
10. Rifle Idle
11. Rifle Walk (or "Walking With Rifle")
12. Pistol Idle
Nice to have if you are already there: "Zombie Scream", "Zombie Reaction Hit", "Crawling" (human), "Sitting Idle"
(the patrons), "Talking" (the survivors).

## 4. Sketchfab (free account, CC-BY) — the 6 guns still on the procedural greybox
16 guns now have real models (your 3 Sketchfab heroes + the OpenGameArt set). Still greybox: **Luger P08**
(I_Live), **Browning M1919** (MelvinEbbuts; not an "(Enlisted)" upload), **Panzerschreck** (Tactical_Beard),
**PTRS-41** (Naudaff3D), and the **Type 100** and **M2 flamethrower** (no free match). Optional hero upgrades over
the low-poly set: M1911 (FrenchBaguette), MP40 (Moony_State), STG-44 (Arbuzz747). Download **glTF**, keep the
license text, one folder each: `assets/user_supplied/weapons/sketchfab-<gun>-<author>/`. Skip NoAI uploads.
Optional too: a stick grenade (Stielhandgranate 24 by dsamuta).

## 5. Found missing tonight (no account needed, but a decision from you)
1. **No CC0 wheelbarrow, sack or hay bale model** worth having on Poly Haven / Kenney; the procedural ones stay
   (`Props.sack`, the bale blocks). If you want real ones, Quaternius's packs are CC0 but low-poly cartoon; say
   "ok, Quaternius" and the environment builder uses them, or we model them in Blender.
2. **Poly Haven props are photogrammetry-heavy** (bed frame 50k tris, tree stump 41k, lantern 34k, bottles 29k).
   They are in the library with `over_budget` flags; the plan is a headless Blender decimate pass to the 3k prop
   budget. No action from you unless you'd rather buy a clean period-furniture pack.
3. **The sky**: the two night HDRIs are reference only; the procedural sky dome (landscape.gd) stays until someone
   decides to swap it. No action.

## T-125 (2026-10-28): look at Map 0's yard in game
The fences round the barn's yard (and the roadside fence) were never drawn since 2026-10-25: their drawings were
lost when the map was generated headless. They are drawn now, as taller corral fences where they block you. I could
not render it here: please walk out of the stable's south door and check the yard fences show up and look right.

## T-126 (2026-10-28): look at the plane wreck and Selwyn in game
GRAVELIGHT ONE is hollow now: walk in by the cargo door or the torn hole on the starboard (low) side. The pilot,
Flt Lt Selwyn, is pinned in the cockpit: stand in the cabin at the wrecked doorway and hold the interact key to hand
him a second gun (not your only one); he shoots zombies ahead of the nose and asks for ammo when dry. I tested it
headless only: please check the hull reads well from inside and out, that Selwyn sits right in his seat and turns
to his targets, and that his gun sits in his hands. The minimap's wreck outline is unchanged (no re-bake needed).

## UPDATE 08 (2026-10-28): what's left for the egg work
Tier IV perks and the bots' round-25 kit are done and merged. "Bots finish every Easter egg" is partly done: Map 0's
egg completes with bots, and Kaltenbrunn's now gets as far as the power, the parts and the first pylon. The rest
isn't done yet: `docs/QA_REPORT_U08.md` (After) lists every blocker found and the ones still open. The work carries
on from the PROGRESS.md resume line. Nothing for you to do; try the new launcher buttons if you like.

