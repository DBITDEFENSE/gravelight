# All Aboard | 18 December 2026

[Travel film](../../launcher/media/merge/T-545.mp4) | [Player guide](wiki.md#getting-to-kaltenbrunn) | [Technical notes](../WORLD_LINKS.md) | [Decisions T-545 through T-551](../DECISIONS.md)

## Where to start

Start the game from the launcher and choose **Play**, then **Solo**, a character and **Crossroads Inn** on the war map. Since T-558 that is the joined map: the Inn and Kaltenbrunn are one match, and the place panel says how to cross. Kaltenbrunn starts the joined map at the valley once it is unlocked. In **Co-op** the host's setting decides in the same way. To play the two maps separately, turn off **Settings > Gameplay > Inn and Kaltenbrunn as one map**. The Campaign always uses the separate maps.

**Play.bat** keeps its own column: **Joined map - start at the Inn** for a normal match, or **Train & road test** and **Board the express** for practice. In a Play.bat session **Classic maps & co-op** stays separate maps. From the launcher the same row reads **All play modes**, because there Solo and Co-op start the joined map.

In the web build, Solo and a web host's co-op keep the separate maps. The two One Front buttons under its war map still start the joined map. A web guest in a desktop host's lobby follows the host.

A match started at Kaltenbrunn counts for Kaltenbrunn only once Kaltenbrunn is unlocked. Before that it counts for the Inn, so round 10 still opens Kaltenbrunn.

![Joined game and practice menu](../../morning/screenshots/u39/travel/menu.jpg)

## Why travel was easy to miss

The playtest branch predated the joined map. In One Front the only train was underground and required power and Salt Chapel. The freight road supported walking, but the motorcycle's rideable zone list ended at the district edge. The bomber required access to both airfields before the first flight. Unlocking a zone could still leave a physical door blocking the return trip.

The new surface railway has its own train, fare and rider list. Look for the illuminated ticket gate below the viaduct. Use the local pause map choices to point to a departure and show the next turn. The distance displayed is straight-line range to the stop or locked door.

![The express above the freight road](../../morning/screenshots/u39/travel/express.jpg)

| Method | Inn | Kaltenbrunn | Cost |
|---|---|---|---|
| Express | South edge of Grounds, west of the freight gate | North edge of the Minehead | 500 Scrip for one squad departure. Empty calls are free. |
| Krad | Beside the freight road | Near the north exit of the Minehead | Stop and hold Use at the two barriers. 1,000 and 1,250 Scrip once per match. |
| Bomber | Airfield radio | Railyard airstrip radio | 1,000 per departure. Reach the local pad first. |
| Fighter | Repair the Ho 229, then fly and land manually | Fly the parked fighter back | Solo pilot. No passenger fare. |
| Mine train | East Galleries | Salt Chapel | Power, Chapel access and 500 Scrip. Watch for boarders. |

![Lift ticket from the player view](../../morning/screenshots/u39/travel/ticket.jpg)

## Checks run

* Godot 4.7.2. The focused GUT run passed 228 tests in 24 scripts, including the license gate. Launcher checks and seven graphics and playtime tests passed. The H.264/AAC film decoded through all 576 frames at 1280 by 720.
* `smoke_front_access` found paths from both start positions to the two levers, two freight bikes and two bomber radios. Pause-map buttons selected the right district and the direction could be cleared.
* `smoke_front_drive` used throttle and steering in both directions, starting separately on either side. One payment per barrier, no crash or forced dismount. Verified physical taproom access and armor on all three bikes. The garage regression and all 14 freight road spawn paths passed.
* `smoke_front_express` ran from both ends with a bot, checked reach and distance rejection, charged once and returned without a bounds rescue. The original underground train passed its boarding attack and return tests.
* Separate two-peer runs passed for the express, mine train and bomber. The host accepted passenger gunfire during the flight. The bomber passed first arrival, return and abort with refund. The fighter test covered landing at both strips, aircraft loss and a parachute exit.
* Rendered the practice selector and actual ticket prompt on an RTX 5090. The first capture exposed the squad overlay. The practice scene now skips it before creating the lineup. Practice is isolated from profile progression.

## Still worth a human run

Ethan should drive with a remote player at the controls, try a disconnect while riding, test the guide during combat, and check the two districts in a later round. No claim of a new full-game sweep or a 30-round performance run. The dummy renderer logged null-material diagnostics for the jet. Rendered sessions also logged engine cleanup warnings at exit. Inspect those separately from gameplay test results.
