# Online play

How co-op over the internet works, in plain words. Decisions and details: `docs/DECISIONS.md` T-138; the contract
between the parts: `docs/U09_CONTRACTS.md` C3. (The browser build's own notes, UPDATE 09 section 2c, go in their own
section of this file.)

## Play with a friend (by code)
1. Main menu → **Co-op** (later: Play → Online). The first time it asks for a **display name** (no account; it is kept
   on your PC and shown to the others).
2. One of you presses **Create Lobby**: pick the map, how many players (2–4), **Public** (listed for strangers) or
   private, and whether **bots fill empty slots**. The lobby screen shows a **6-letter code**, e.g. `KXMRTA`.
3. Send the code to your friend (chat, phone, anything). They press **Join by Code** and type it (case doesn't matter).
4. Each of you picks a survivor (each survivor once), the friend presses **Ready**, the host presses **Start**.

Other ways in: **Quick Match** joins the public lobby with the fewest players (or creates a public one if there is
none); **Browse Lobbies** lists the public lobbies (it refreshes every 5 seconds).

Nobody has to open a port or touch their router. Desktop and browser builds use the same connection, so a browser
player and a desktop player can play together.

### If something goes wrong
- **"Couldn't connect to that lobby (timed out after 15 s)."** The two computers couldn't reach each other (see
  "Known limits"). You're back on the lobby screen; try again, or try the other person hosting.
- **"Waiting for ... to load."** The match starts when everyone's map is in, or after 3 minutes without the last one,
  who then joins the running match. If a player never arrives, their game probably closed or hung: ask for the newest
  file in `%LOCALAPPDATA%\ClaudeZombies\game\logs`.
- **"The host left the match."** The host quit or closed the lobby: the match ends for everyone (there is no host
  migration). You land back on the lobby screen.
- **Your own connection dropped** ("Lost the connection to the host."): the lobby screen shows **Rejoin the match**
  for 60 seconds. Rejoining puts you back in as the same player with the same survivor and the same gear, where your
  body was. Meanwhile your slot is played by a bot if the host switched "bots fill empty slots" on; otherwise your
  body steps out of the match until you're back (after 60 s without you, it's gone for good).
- **"No lobby with that code"**: the code is wrong, the host closed it, or it expired (a lobby disappears 2 minutes
  after its host stopped answering).

### In the lobby (UPDATE 22, T-303)
- **Your squad stands there in 3D**: each player's survivor in their outfit, holding their Loadout pistol with its
  camo, their Player Card above them. Ready raises the pistol and ticks the card.
- **Copy invite** copies the code with a short line ("Join my squad in GRAVELIGHT: open Co-op > Join with a Code and
  type KXMRTA").
- **The host's settings**: map, bots fill empty slots, public / private, **Classic Rules** and **Easter Egg Mode**
  (for everyone in the match; your own settings come back afterwards), a starting round (only on maps whose data
  allows one; none does yet, so it's hidden), the **map vote** (three maps, the host's pick first; ties go to the
  host's pick; Start plays the winner) and **lobby tags**: Casual, High Round, Egg Hunt, Campaign Run. Find a Game
  shows the tags and **Quick Match looks for** one tag if you pick it on the Co-op page.
- **Kick**: the host can remove a player; that player can't join the lobby again for 30 seconds.
- **Find a Game** marks a lobby whose host uses the name of someone you played with recently ("Played with you
  before"). Names aren't accounts, so it may be someone else (the tooltip says so). The list of recent squadmates
  (the last 20) is kept in your profile.
- **At the end of a match** everyone votes **Play again / Back to lobby / Leave**. A majority of the players (bots
  don't vote) decides: Play again restarts the same map (or campaign) with the same squad and the same lobby code;
  Back to lobby takes everyone back; Leave takes only you out. When everyone has voted without a majority the host's
  vote decides; after 45 seconds without one, it's Back to lobby.

## Friends (UPDATE 30, T-398)
Friends are people you can see and reach between sessions. There is **no account, no email and no password**: the
list belongs to your profile.

- **Your friend code** is at the top of the Friends page (nine letters and digits, shown `XXX-XXX-XXX`, with Copy).
  Your game gets it the first time you open Friends or join an online lobby.
- **Add a friend**: type their code under Add a friend, or press Add on someone under Recent (the players you were
  last in a match with, if their game shared a code). They get a request and **need to say yes**. You can cancel a
  request you sent, decline one you got, and remove a friend at any time.
- **The list** shows who is online first, then by name, each with their Player Card and what they are doing:
  Offline, In the menus, In a lobby (map, 2 of 4, and whether you can join), In a match (map, round).
- **Join** appears on a friend whose lobby has room. **Invite** appears on your online friends while you are in a
  lobby; they get a small notice in their menus with Join and Dismiss. Nothing pops up over a match: the invite
  waits on the Friends page. It goes away when the lobby does.
- **Block** stops requests and invites from a player. They are not told, and nothing changes on their screen.
- **Appear offline**: your friends see you as offline; you still see them.
- **Friends can join me without asking** (on by default): your friends get the Join button for your lobby, also a
  private one, while it has room. Off: they need your invite or the lobby's code.
- **Online features** off: the game sends and fetches nothing about friends at all, and the people you play with no
  longer get your friend code. Your list stays as it was.
- **No connection?** The page shows the list as it last knew it, says why in one line, and has Try again.
- **Moving to another PC**: export your profile (Settings > Profile > Export), start the game online once more so
  it can tell the service an export exists, then import the file on the other PC within 7 days. The list moves; the
  old PC is told so and can start a new code. Only the newest export works, and only once. Losing the profile
  without an export loses the list.
- **Delete it all**: Friends > Add a friend > "Delete my friend code and my list from the service".

### What others can see about you
- **A friend** (both of you said yes): your display name, your Player Card, and whether you are in the menus, in a
  lobby or in a match, with the map, the round and how many players. Your lobby's join code only while "Friends can
  join me without asking" is on and the lobby has room, or when you invite them.
- **Someone you sent a request to, or who sent you one**: your display name, your Player Card and your friend code.
  Not whether you are online.
- **The people in your lobby or match**: your friend code, so they can send you a request afterwards (a request
  does nothing until you accept it). Not your friends, not your list.
- **Everybody else**: nothing. Knowing a code shows nobody your presence, and nobody can list your friends.
- **A player you blocked**: nothing, and not that they are blocked.
- There is **no chat and no typed message** anywhere in this. The only words that travel are display names, and the
  game runs its name filter on every one before it draws it.

### What the service keeps, and how it is protected
The same Supabase project as the lobbies keeps, per player: an id (never shown to anyone), the friend code, **the
SHA-256 of a secret your game made** (never the secret), your display name and the small card, what you were last
doing and when, your friendships, requests, blocks and live invites. For the abuse limits it notes the internet
address a new friend code or a moved list came from, for one day. A friend code that is not used for 90 days is
removed with everything attached to it (14 days if it never had a friend).

- With the public key nobody can read or write these tables: Row Level Security is on with no rule that allows
  anything, and every operation is a database function that first checks the caller's id and secret.
- Friend codes cannot be guessed in bulk: there are 3.8 million million of them, the two functions that say
  whether a code exists share 6 tries a minute and 40 a day per player, and new players are limited per internet
  address (6 an hour, 20 a day) and in total. A wrong guess costs a try exactly as a right one does, and so does an
  invite that fails and a wrong move ticket: the service writes the try down first and then answers "no" as an
  ordinary answer, not as an error, because an error would undo what it had just written down.
- Caps: 100 friends, 20 requests waiting for others, 50 waiting for you, 100 blocks, 10 invites a minute, one live
  invite per pair of friends, 5,000 friend codes in all.
- What an attacker is left with, case by case: `docs/u30/t398_friends.md` ("The attacker's table").
- It costs the free plan little: one small call every 20 seconds in the menus and a lobby, every 60 seconds in a
  match, none in the background after a minute. Fifty players on a busy evening make about 12,500 calls.

For developers: `supabase/migrations/0004_friends.sql` (schema and functions), `gravelight/net/friends_service.gd`
(the `Friends` autoload), `friends_rules.gd` (every pure rule), `mock_friends_backend.gd` (the same rules in memory
for tests), `data/gravelight/friends.json` (every number), `gravelight/ui/menu_friends.gd` (the page).
`smoke_friends` runs two clients through the real page on the mock; a run without a window never calls the live
service.

## Voice chat (T-564)
Your squad can talk in the lobby and in the match, online and on a LAN. Everyone needs this version of the game.

- **Push to talk** (the default): hold **5**. Change the key in Settings > Controls. A controller has no free button, so
  bind one there or use Open mic.
- **Open mic**: your squad hears you whenever you speak, and 5 mutes you. Wear headphones, or they hear themselves.
- **Who is talking** shows at the right edge of the screen, your own line too while you send.
- **Mute** someone in the lobby (the button on their row) or in the pause menu under Settings. They are not told.
- **Settings > Audio** has the mode, the squad's volume, the microphone and its level, and **Test my microphone**, which
  plays four seconds of you back to you.
- **In a public lobby you only talk with your friends** (people on your Friends list). To talk with everyone, turn on
  "Talk with everyone in public lobbies"; they need it on too. Private lobbies and LAN games are open to everyone in them.
- **A player you blocked** never hears you and you never hear them.

**Privacy.** The game does not touch the microphone before you first press the key with someone there to hear it (in Open
mic: before you are in a lobby with someone). It closes it when you leave. Nothing is recorded or stored and no voice goes
through Supabase: it travels from your game to the host's game, which passes it to the players you talk to. Like the rest
of the match it is encrypted on the way online, and not on a LAN. The host's game handles every voice in the match, so a
tampered host could listen in: talk with people you trust.

**For developers.** `gravelight/autoload/voice_chat.gd` (who hears whom, microphone, relay), `gravelight/net/voice_codec.gd`
(16 kHz mono ADPCM in 40 ms packets of 326 bytes), `gravelight/net/voice_speaker.gd` (playback), numbers in
`data/gravelight/voice_chat.json`. One talker costs about 80 kbit/s up, and the host sends the same again to each listener.
`smoke_voice_chat` runs three games on one PC with a tone as the microphone.

## LAN (direct IP)
Still there for playing on one network or testing: lobby screen → **LAN (direct IP)** → **Host a LAN game** on one PC;
the others type its address (shown on the host's screen; same PC: `127.0.0.1`). This uses UDP port 24785 directly
(ENet), so over the internet it needs a forwarded port; use the code lobbies for that instead.

## What Supabase does (and doesn't)
Supabase is a hosted database service (project `fkoebguijrmlqdqrsgdy`, free tier). The game uses it for two small
jobs only:
- **The lobby list**: one row per open lobby (the code, map, public/private, the host's display name, the player list,
  the bots switch, when it was last heard from). The host refreshes its row every 20 seconds.
- **The introduction** ("signaling"): before two games can talk directly, they swap a few short messages (who's there,
  how to reach each other). These go through Supabase Realtime as broadcast messages on a channel named after the
  lobby code; nothing is stored.

- **The friends list** (UPDATE 30): friend codes, who is friends with whom, and what each player was last doing.
  See "Friends" above.

After that the games talk **directly to each other** (WebRTC, peer to peer). Gameplay never goes through Supabase,
so it costs nothing per match and adds no lag. The schema is `supabase/migrations/0001_lobbies.sql`; how to apply it:
`supabase/README.md`.

## Security model
- The game only contains Supabase's **public "anon" key** (`data/gravelight/online.json`). It is meant to be public:
  on its own it can do only what the database rules allow. The **service-role key is never in the game or the repo.**
- **Row Level Security** is on. With the anon key anyone can: list *public* lobbies; read one lobby by its exact code;
  create a lobby; join a lobby by code. Nobody can change or delete a lobby except through two functions that check the
  host's secret **host token** (made fresh for each lobby, kept only in the host's memory, never readable from the
  table).
- **Abuse limits**: at most 5 lobbies a minute per host token, one open lobby per host token, 30 a minute per internet
  address, 500 open lobbies in total; lobbies without a heartbeat for 2 minutes are swept.
- What others can see about you: your display name, your survivor and ready state, the lobby code. Peer to peer means
  the other players' games learn your internet address (that's how every peer-to-peer game works). There are no
  accounts, passwords or typed chat; voice chat is described above.
- A rejoin needs the **session token** your game got when it joined; nobody else can take your slot.
- The host runs the match (host-authoritative, like the LAN game): clients send their inputs and hits, the host checks
  them (hit validation, D-066).

## What your squad sees, and what's trusted
(UPDATE 22, DECISIONS T-297 / T-298; the full field list is in `docs/gravelight/MULTIPLAYER_PROGRESSION.md` section 5.)

**What your squad sees.** When you join a lobby, your game sends the host one small "identity" with your **Player
Card** (calling card, emblem, title, squad tag, showcase, favourite survivor), your **rank, prestige and Veteran
Level**, the **outfit** you picked for each survivor, the **camo, charm and kill stamp** on each weapon, your
**gestures, chalk mark and quick-chat lines**. The host passes it on to everyone with the player list, so their
lobby, Scoreboard and teammate models show your look. It goes out again whenever you change something in the lobby,
and it stays with your slot if you drop and rejoin. Your **display name** travels with the join, as before.

**What's trusted, and why that's fine.** Your cosmetics and your rank come from **your own profile on your own PC**,
and the other games believe them. There is no server that could check what you really earned, so a tampered game
could show a card, a camo or a rank it never earned. Among friends that's harmless: **none of it changes a match**.
No outfit, camo, charm, title or rank makes anyone stronger, faster or richer.

**Anything with a gameplay effect is still checked by the host**, exactly as before UPDATE 22: your Loadout (the
host checks every sidearm and Field Habit against the unlock rules, `Muster.sanitize_kits`), Scrip and purchases,
damage and hits (hit validation), downs and revives, perks, doors and the Easter eggs. The identity never reaches any
of those.

**In a match: gestures, chalk marks and quick chat** (T-304, `docs/u22/t304_in_match.md`). A gesture, a chalk mark or a
quick-chat line is a request to the host, never something a client shows to the others itself. The host checks it
against **that player's own wheel** (the ids the host holds in their identity, not whatever the request says), a cooldown
and the player's state (not down, bled out, climbing, riding or driving), then tells everyone. A chalk mark is judged on
the host's own view of the wall (a client cannot chalk somewhere other than where it looks) and is **never placed on an
Easter egg surface or over a prompt**. Quick chat is preset lines only: there is no free text anywhere, so nothing to
moderate. The Scoreboard's ping is measured by the host.

**What the host does to every identity it receives** (`PlayerIdentity.sanitize`, run on the host before it shares
anything):
- **Ids only.** Every card, emblem, title, outfit, camo, charm, stamp, gesture, chalk mark and quick-chat line must be
  an id from the game's own tables (`data/gravelight/cosmetics/`); anything unknown becomes that slot's default. An
  outfit must belong to the survivor it is on. Unknown weapons are dropped; at most 48 weapon entries.
- **Numbers are clamped**: rank 1-60, prestige 0-10, Veteran Level 0-1000, kill tallies 0-999,999.
- **The only free text is your squad tag and your name.** The tag is at most 4 characters, A-Z and 0-9 only; the name
  at most 24 printable characters. Both go through a word filter (`data/gravelight/cosmetics/name_filter.json`, which
  also catches common letter-for-number spellings): a filtered tag becomes no tag, a filtered name becomes "Player".
  Quick chat sends line ids, never typed text, so there is no chat to abuse.
- **A size cap**: an identity over 4 KB is thrown away and the host keeps the last good one (or the default).

Your profile itself never leaves your PC except when you export it yourself (Settings > Profile > Export).

## TURN (optional) and how to add one
Most home connections can connect directly using the free public **STUN** servers already configured (they only tell a
computer its own public address). Some networks (strict company / school / mobile-carrier networks, "symmetric NAT")
block direct connections; for those a **TURN** server relays the traffic. It's optional and costs money or a free-tier
account, so it's off.

To add one: create a TURN account (for example Metered.ca's free "Open Relay" tier, Twilio Network Traversal, or
Cloudflare Calls TURN, or run `coturn` on a small server), then put its details in `data/gravelight/online.json`:
```json
"turn": {"urls": ["turn:your.turn.host:3478", "turns:your.turn.host:5349"], "username": "...", "credential": "..."}
```
Leave `urls` empty to switch it off again. (A TURN credential in the game is visible to players; use a provider's
limited or time-boxed credentials, never an admin password.)

## What works the same online
Everything in a match runs on the host and shows on every screen: rounds, Scrip, perks, the crate, power-ups, quests,
**Jakub and the map companions** (talk to them and their choice card opens on your screen; they fight, go down and get
revived like offline), the Totenglocke's **Bell Dome** (whoever plants it, it slows and staggers the zombies on the
host and everyone sees it), and **the bank** (each player's savings stay in their own profile; deposits and
withdrawals move Scrip through the host).

## Known limits
- **No host migration**: when the host leaves, the match ends.
- **Strict networks without TURN** can't connect (the 15 s timeout message). Adding TURN fixes it.
- A rejoin restores your body, gear, the round, Scrip, perks, the doors, the boards, the zombies alive and the quest
  state; small effects that were already running when you dropped (a power-up glinting on the ground, a dynamic
  world object spawned while you were away) may be missing until they change again.
- Classic games only allow a returning player within 60 s of a drop. In One Front an exact lobby code can also claim an available original bot seat.
- The desktop build needs the `addons/webrtc` extension (webrtc-native, MIT; Windows and Linux 64-bit are included);
  the browser build has WebRTC built in. Without the extension, online lobbies say so and LAN still works.
- Up to 4 players (humans + bots).
- Online, Jakub is the Map 0 prisoner you free in the match; the Jakub who travels with you between campaign maps
  (and the one from your profile on other maps) is still offline-only, as is a map companion carried between acts.
- The bank trusts each player's own saved balance (it lives on their PC), so a tampered game could withdraw more than
  it saved. Fine among friends; there is no server-side bank.

## For developers
- Code: `gravelight/autoload/net.gd` (Net: ENet `host_game`/`join_game`, WebRTC `host_online`/`join_online`, the roster,
  bots in slots, drop/rejoin), `gravelight/net/rtc_transport.gd` (WebRTC peer + connections + trickle ICE),
  `gravelight/net/signaling.gd` (abstract) + `supabase_signaling.gd` + `mock_signaling.gd` + `mock_signal_server.gd`,
  `gravelight/net/lobby_service.gd` (the `Lobbies` autoload) + `supabase_lobby_backend.gd` + `mock_lobby_service.gd` +
  `mock_lobby_backend.gd`, the screens in `gravelight/ui/menu_lobby.gd`.
- Local testing without the internet: start the game with `--mock-online-serve=28500` on one instance (it hosts a
  local lobby table + relay) and `--mock-online=28500` on the others; or set `"backend": "mock"` in online.json.
- Tests: `gravelight/tests/unit/test_online.gd`, `test_coop.gd`; smokes `smoke_webrtc` (two headless instances over
  WebRTC + the mock relay: lobby, identity exchange both ways with a lobby update, 2 rounds with a bot, drop + rejoin
  with the identity kept, host leaves) and `smoke_lobby` (the lobby state machine on the mock backend).
- The identity path is the same on the desktop and in the browser: both transports hand Net a MultiplayerPeer, and the
  client's `_on_connected` sends the hello, the kits and the identity over it (UPDATE 22, T-298).
- Lobby tags in Supabase need `supabase/migrations/0003_lobby_tags.sql` (a `tags` jsonb column, its check constraint,
  `lobby_update` taking `tags`). Until it's applied the game still works: `SupabaseLobbyBackend` asks once whether the
  column exists and otherwise leaves it out of its insert and its Browse select; the tags then travel in the host's
  entry of the `players` jsonb, which `LobbyRules.row_tags` reads (UPDATE 22, T-303). The rest of the lobby settings
  never touch the table: they ride in `Net.lobby` to the clients.

## The browser build: what to expect

*(UPDATE 09 §2c, DECISIONS T-139.)*

**It looks simpler than the desktop game, on purpose.** Browsers run Godot on WebGL 2, which means Godot's
*Compatibility* renderer, not the *Forward+* renderer the desktop game uses. The Compatibility renderer has none of:
SDFGI (the bounce light), SSIL (indirect light), SSR (reflections), SSAO, volumetric fog and fog volumes, FSR
upscaling, TAA. So in the browser:
- the maps that use volumetric fog get plain distance ("depth") fog in the same colour instead;
- shadows from the sun reach 40 m, and each zone keeps at most 4 lamps that cast shadows (the ones nearest where
  you start; the others still light the room, without shadows);
- textures are at most 1024 px (the desktop has 2048 px on the guns, wonder weapons and the Poly Haven materials);
- particles and snow are halved, and zombies far away animate at a lower rate (from half the desktop distance);
- anti-aliasing is FXAA, the 3D view renders at 85% and is scaled up.

The game, its rules, timings, hitboxes and maps are the same. The browser picks this "Browser" graphics preset by
itself; Settings > Video still lets you change it.

**What computer.** A desktop browser (Chrome, Edge or Firefox, recent) with WebGL 2 and a GPU from the last few
years. Phones and tablets are not supported. The target is 30 FPS or more on a laptop with Intel Iris Xe graphics
(docs/PERFORMANCE.md; not yet measured on such a laptop), more on anything with a real graphics card. The desktop (Windows) build is faster and looks better on the same machine.

**Threads and headers.** The browser build uses Godot's single-threaded web template (`web_nothreads`). That
means the site needs no special `Cross-Origin-Opener-Policy` / `Cross-Origin-Embedder-Policy` headers, works on
any static host, and works inside other pages. The price is that audio and loading share one thread with the game,
so a heavy moment can stutter a little more than on the desktop. The threaded template would need those headers
on every file; we measured no reason to switch yet.

**How big it is (the real numbers of the 2026-11-01 build after the map rebuilds and the new menu, `tools/build_web.sh`; T-150).**

| What | Size | Over the wire (gzip/brotli) |
|---|---|---|
| Engine (`cz-<hash>.wasm` + js) | 37.7 MB | ~10 MB |
| Main pack (menus, scripts, data, the inn set's textures, the zombie bodies and the squad's four people, the menu's sounds and music) | 97.8 MB | ~85 MB |
| **To reach the menu** | **135.8 MB** | **~95 MB** |
| Game packs `game1..game6` (people and living bodies, voices, the material and prop libraries, guns, wonder weapons, world objects, arms, the match sounds and music), each 25-64 MB | 276.2 MB | |
| Map packs (each map's own scene, textures and beds): Crossroads 14.4, Kaltenbrunn 7.7, Totenhafen 28.9, Thalbach 22.0, Kranich 9.6, Groom Lake 14.4, Mondlicht 22.4 | 119.4 MB | |
| **Before the first match** (menu + all game packs + the map) | **420-441 MB** | |

How it loads: the page downloads the engine and the main pack (the loading bar), then shows the menu. While you
are in the menu the six game packs download in the background. When you pick a map, its pack downloads (8-29 MB,
Crossroads 14 MB) and the match starts; if the game packs are not finished yet, a progress bar shows what is
left. Everything is cached by the browser after the first visit (the file names carry a hash, so a new version is
always fetched fresh and an old one never sticks).

**Running it yourself.** `tools/build_web.sh` builds `build/web/`; `tools/serve_web.sh` serves it on
http://127.0.0.1:8060/; `tools/deploy_web.sh` puts it on Vercel (one-time `npx vercel login`; set `CZ_PASSWORD`
in the Vercel project to put the site behind a password; without it the site is open).

## Joining a running One Front match

Enable Fill Bots before the match and share the exact code with a friend. After the host has loaded, a new player can take a standing bot's position, character, Scrip and equipment. If the bot is a passenger or down, try after the next lobby refresh. Browse and Quick Match skip matches in progress.

The server accepts each original bot seat once. A disconnect does not advertise a new opening. Use Rejoin with the original session within the normal grace period. A new player cannot inherit a disconnected human's seat or their claim to the bell weapon.

One Front uses the loading ENet limits until the guest restores the scene plus enet_drain_s in net.json. This lets pending reliable packets clear. Check the host observes movement after reconnect with smoke_front_reserve_online. A body appearing on the guest alone is insufficient.
