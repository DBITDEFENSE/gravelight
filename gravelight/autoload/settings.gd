extends Node
## User settings (user://gravelight_settings.cfg), input bindings (data/input_defaults.json + saved user overrides),
## graphics presets, and the colorblind / film-grain screen overlays.

const PATH: String = "user://gravelight_settings.cfg"
const MOUSE_BUTTONS: Dictionary = {"LEFT": MOUSE_BUTTON_LEFT, "RIGHT": MOUSE_BUTTON_RIGHT, "MIDDLE": MOUSE_BUTTON_MIDDLE, "X1": MOUSE_BUTTON_XBUTTON1, "X2": MOUSE_BUTTON_XBUTTON2}   # X1 / X2: the thumb buttons (UPDATE 25)
const PAD_BUTTONS: Dictionary = {
	"A": JOY_BUTTON_A, "B": JOY_BUTTON_B, "X": JOY_BUTTON_X, "Y": JOY_BUTTON_Y,
	"LEFT_SHOULDER": JOY_BUTTON_LEFT_SHOULDER, "RIGHT_SHOULDER": JOY_BUTTON_RIGHT_SHOULDER,
	"LEFT_STICK": JOY_BUTTON_LEFT_STICK, "RIGHT_STICK": JOY_BUTTON_RIGHT_STICK,
	"START": JOY_BUTTON_START, "BACK": JOY_BUTTON_BACK,
	"DPAD_UP": JOY_BUTTON_DPAD_UP, "DPAD_DOWN": JOY_BUTTON_DPAD_DOWN, "DPAD_LEFT": JOY_BUTTON_DPAD_LEFT, "DPAD_RIGHT": JOY_BUTTON_DPAD_RIGHT,
}
const PAD_AXES: Dictionary = {
	"LEFT_X": JOY_AXIS_LEFT_X, "LEFT_Y": JOY_AXIS_LEFT_Y, "RIGHT_X": JOY_AXIS_RIGHT_X, "RIGHT_Y": JOY_AXIS_RIGHT_Y,
	"TRIGGER_LEFT": JOY_AXIS_TRIGGER_LEFT, "TRIGGER_RIGHT": JOY_AXIS_TRIGGER_RIGHT,
}
const COLORBLIND_MODES: PackedStringArray = ["off", "protanopia", "deuteranopia", "tritanopia"]
## T-133: the graphics presets. Each preset is a full set of the individual gfx_* settings (Settings > Video): picking
## a preset writes them all; changing one afterwards keeps the rest (the preset reads "Custom").
signal graphics_edited
const FRAME_CAPS: PackedInt32Array = [-1, 0, 30, 40, 45, 60, 90, 120, 144, 165, 240, 360]
const TEXTURE_BIAS := {"low": 1.25, "medium": 0.5, "high": 0.0, "ultra": -0.25}
const PRESET_ORDER: PackedStringArray = ["performance", "low", "handheld", "medium", "high", "ultra"]
const PRESET_LABELS: Dictionary = {"performance": "Performance", "low": "Low", "handheld": "Handheld", "medium": "Medium", "high": "High", "ultra": "Ultra", "web": "Browser"}
const PRESETS: Dictionary = {
	"performance": {"gfx_aa": "off", "gfx_scale": 0.60, "gfx_upscaler": "fsr1", "gfx_shadows": "low", "gfx_ao": "off", "gfx_gi": false,
		"gfx_texture": "low", "gfx_view": "low", "gfx_ragdolls": 0, "gfx_decals": 8, "gfx_anim_distance": 6, "vfx_quality": "low",
		"gfx_ssil": false, "gfx_ssr": false, "gfx_fog": "off", "gfx_lod": "low"},
	"low": {"gfx_aa": "fxaa", "gfx_scale": 0.75, "gfx_upscaler": "fsr1", "gfx_shadows": "low", "gfx_ao": "low", "gfx_gi": false,
		"gfx_texture": "low", "gfx_view": "low", "gfx_ragdolls": 2, "gfx_decals": 16, "gfx_anim_distance": 8, "vfx_quality": "low",
		"gfx_ssil": false, "gfx_ssr": false, "gfx_fog": "off", "gfx_lod": "low"},
	# T-264: a handheld PC with a 1280x800 screen (the Deck: an APU of about GTX 1050 class, four Zen 2 cores, 15 W).
	# 800 lines are already about what Low draws on a 1080p monitor (1080 x 0.75), so the scale stays at 100% and
	# nothing is upscaled; the thin volumetric fog stays because the maps' look hangs on it; everything that costs
	# CPU draw calls (shadowed lamps, small detail, LODs) is at Low's level. Judged from the hardware's class, never
	# measured on the device (docs/u21/t264_ports.md).
	"handheld": {"gfx_aa": "fxaa", "gfx_scale": 1.0, "gfx_upscaler": "bilinear", "gfx_shadows": "low", "gfx_ao": "low", "gfx_gi": false,
		"gfx_texture": "medium", "gfx_view": "low", "gfx_ragdolls": 2, "gfx_decals": 16, "gfx_anim_distance": 8, "vfx_quality": "low",
		"gfx_ssil": false, "gfx_ssr": false, "gfx_fog": "low", "gfx_lod": "low"},
	"medium": {"gfx_aa": "msaa2", "gfx_scale": 0.9, "gfx_upscaler": "fsr1", "gfx_shadows": "medium", "gfx_ao": "medium", "gfx_gi": false,
		"gfx_texture": "medium", "gfx_view": "medium", "gfx_ragdolls": 4, "gfx_decals": 48, "gfx_anim_distance": 12, "vfx_quality": "medium",
		"gfx_ssil": true, "gfx_ssr": false, "gfx_fog": "low", "gfx_lod": "medium"},
	"high": {"gfx_aa": "msaa2", "gfx_scale": 1.0, "gfx_upscaler": "bilinear", "gfx_shadows": "high", "gfx_ao": "high", "gfx_gi": true,
		"gfx_texture": "high", "gfx_view": "high", "gfx_ragdolls": 6, "gfx_decals": 72, "gfx_anim_distance": 16, "vfx_quality": "high",
		"gfx_ssil": true, "gfx_ssr": true, "gfx_fog": "high", "gfx_lod": "high"},
	"ultra": {"gfx_aa": "msaa4_taa", "gfx_scale": 1.0, "gfx_upscaler": "bilinear", "gfx_shadows": "ultra", "gfx_ao": "ultra", "gfx_gi": true,
		"gfx_texture": "ultra", "gfx_view": "ultra", "gfx_ragdolls": 6, "gfx_decals": 96, "gfx_anim_distance": 24, "vfx_quality": "high",
		"gfx_ssil": true, "gfx_ssr": true, "gfx_fog": "ultra", "gfx_lod": "ultra"},
	# T-139 (UPDATE 09 section 2c): the browser / Compatibility renderer. No anti-aliasing (no MSAA by the work order;
	# the Compatibility renderer has no FXAA / SMAA / TAA), bilinear 85% scale
	# (FSR needs Forward+), low shadows, none of SSAO / SDFGI / SSIL / SSR / volumetric fog (the Compatibility
	# renderer has none of them; WebProfile turns the maps' volumetric fog into depth fog), coarse LODs.
	"web": {"gfx_aa": "off", "gfx_scale": 0.85, "gfx_upscaler": "bilinear", "gfx_shadows": "low", "gfx_ao": "off", "gfx_gi": false,
		"gfx_texture": "low", "gfx_view": "low", "gfx_ragdolls": 1, "gfx_decals": 16, "gfx_anim_distance": 6, "vfx_quality": "low",
		"gfx_ssil": false, "gfx_ssr": false, "gfx_fog": "off", "gfx_lod": "low"},
}
const WEB_PRESET: String = "web"
const HANDHELD_PRESET: String = "handheld"
## T-264: the 3D picture's height limit in lines (gfx_max_lines; 0 = none). A Retina or 4K panel has two to four
## times the pixels of a 1080p monitor behind the same GPU: with a limit the render scale drops as the window grows
## (effective_scale) and the upscaler fills the screen; the menus and the HUD always draw at the panel's full
## resolution. First launch sets it on Apple silicon by chip tier (detect_max_lines); elsewhere it starts at 0.
const MAX_LINES_STEPS: PackedInt32Array = [0, 720, 900, 1080, 1200, 1440, 1800, 2160]
## T-264: the Small text setting's values (ui_text_floor): as designed (the smallest print, 13, is 8.7 real pixels
## on a 1280x800 screen), 15 (10 real pixels there), 18 (12 real pixels).
const TEXT_FLOORS: PackedInt32Array = [0, 15, 18]
const HANDHELD_TEXT_FLOOR: int = 15

## T-570: the first-launch settings for each Apple silicon chip, by the model Metal reports. Apple silicon is
## "integrated" by RenderingDevice type but spans an order of magnitude (an M1's 7 GPU cores to an M3 Ultra's 80),
## so one tier guess per family is too coarse: each chip names its own preset, its 3D height limit (these panels
## are Retina, so the limit is what keeps the picture a size the chip can fill) and a frame cap.
## Only the M1 Pro row is measured (T-570: Crossroads Inn on a 16 inch M1 Pro / macOS 26.6 would not finish
## loading at medium and runs at low). The rest are judged from each chip's GPU core count and memory bandwidth
## relative to that one, never measured on the device - the same basis as the handheld row above. Intel Macs are
## deliberately absent: they fall through to the generic rules below.
const APPLE_CHIPS: Dictionary = {
	#  chip          preset      3D lines   frame cap
	"m1":       {"preset": "low",    "lines": 900,  "cap": 60},
	"m1 pro":   {"preset": "low",    "lines": 900,  "cap": 60},
	"m1 max":   {"preset": "medium", "lines": 1200, "cap": 60},
	"m1 ultra": {"preset": "medium", "lines": 1440, "cap": 60},
	"m2":       {"preset": "low",    "lines": 900,  "cap": 60},
	"m2 pro":   {"preset": "medium", "lines": 1080, "cap": 60},
	"m2 max":   {"preset": "medium", "lines": 1200, "cap": 60},
	"m2 ultra": {"preset": "high",   "lines": 1440, "cap": 60},
	"m3":       {"preset": "low",    "lines": 1080, "cap": 60},
	"m3 pro":   {"preset": "medium", "lines": 1200, "cap": 60},
	"m3 max":   {"preset": "high",   "lines": 1440, "cap": 60},
	"m3 ultra": {"preset": "high",   "lines": 1440, "cap": 60},
	"m4":       {"preset": "medium", "lines": 1080, "cap": 60},
	"m4 pro":   {"preset": "medium", "lines": 1200, "cap": 60},
	"m4 max":   {"preset": "high",   "lines": 1440, "cap": 60},
	"m4 ultra": {"preset": "high",   "lines": 1440, "cap": 60},
}
## The quality tiers behind the individual settings (RenderingServer's global quality, per tier).
const SHADOW_Q: Dictionary = {   # [directional atlas, positional atlas, soft filter quality 0..5]
	"low": [1024, 1024, 1], "medium": [2048, 2048, 2], "high": [4096, 4096, 3], "ultra": [8192, 8192, 4]}
const AO_Q: Dictionary = {"low": 0, "medium": 1, "high": 2, "ultra": 3}            # SSAO / SSIL quality (VERY_LOW..HIGH / ULTRA)
const FOG_Q: Dictionary = {"low": [64, 64], "high": [96, 96], "ultra": [160, 128]}   # volumetric fog [volume size, depth]
const LOD_Q: Dictionary = {"low": 2.0, "medium": 1.4, "high": 1.0, "ultra": 0.5}  # mesh LOD threshold (px): lower = more detail
const SDFGI_RAYS: Dictionary = {"low": 0, "medium": 1, "high": 2, "ultra": 4}     # RenderingServer.ENV_SDFGI_RAY_COUNT_*
const AA_MODES: PackedStringArray = ["off", "fxaa", "smaa", "msaa2", "msaa4", "msaa8", "taa", "msaa4_taa"]
const UPSCALERS: PackedStringArray = ["bilinear", "fsr1", "fsr2"]
const NIGHT_VISIBILITY: PackedStringArray = ["off", "low", "high"]   # T-337: Settings > Video, beside the brightness

var values: Dictionary = {
	"fov": 80.0,
	"sensitivity": 1.0,
	"ads_sensitivity": 0.8,
	"pad_sensitivity": 1.0,
	"invert_y": false,
	"subtitles": true,
	"subtitle_size": "normal",     # T-218: normal / large / largest (x1, x1.2, x1.4)
	"subtitle_back": "off",        # T-218: off / light / dark: a band behind the words (readable on snow)
	"vol_master": 1.0, "vol_music": 0.8, "vol_sfx": 1.0, "vol_vo": 1.0, "vol_jingles": 0.8, "vol_ambience": 1.0,
	"vol_voice_chat": 1.0,
	"voice_chat": "push",          # T-564 voice chat in co-op: push (hold voice_talk) / open (sends when you speak) / off
	"voice_public": false,         # T-564: talk with everyone in a public lobby; off = with friends only
	"voice_device": "Default", "voice_mic_gain": 1.0, "voice_sensitivity": 0.5,
	"vo_room_acoustics": true,     # T-205: voices sit in the room they are spoken in (VORoomAcoustics); off = studio-dry
	"classic_rules": false,
	"joined_world": true,          # T-558: Solo and the co-op host start Crossroads Inn and Kaltenbrunn as the joined One Front map (MenuCharacter.joined_on); read on the desktop only (the web build's own starts stay separate; a web guest follows its host), never by the Campaign
	"hard_truth": "auto",          # T-192 the fourth-day rule (HardTruth): auto (on unless Classic Rules) / on / off; online the host's
	"egg_mode": "off",            # T-181 Easter Egg Mode: off / sparse (a few crawlers) / none (no zombies); practice, no profile progress (EggMode)
	"hint_mode": false,
	"colorblind": "off",
	"film_grain": true,
	"post_vignette": true,         # T-208: the post stack's pieces (LookPost): the vignette, the lens softness at the frame
	"post_edge_soft": true,        # edge, the chromatic aberration at the frame edge (film_grain is the grain); the per-map
	"post_ca": true,               # numbers are data/look/<map>.json `post`, the web profile's _web.json
	"graphics_preset": "high",
	"far_battles": "full",
	"graphics_custom": false,
	"gfx_fps": -1,   # inherit the existing frame cap until the player chooses a mode-specific one
	"gfx_max_lines": 0,            # T-264: the 3D picture is at most this many lines high (0 = no limit); MAX_LINES_STEPS
	"ui_text_floor": 0,            # T-264 Small text: 0 (as designed) / 15 / 18: no menu or HUD text below this size (MenuKit.text_floor)
	"zombie_smooth": true,         # T-162: the zombies' meshes interpolated between physics ticks (above 60 Hz), within the full-rate animation distance
	"smooth_motion": true,         # T-133: camera + viewmodel at the render rate, the eye interpolated (high-refresh screens)
	"brightness": 1.0,             # T-133: scales each map's own adjustment brightness (0.7..1.4)
	"night_visibility": "low",     # T-337: off / low / high: the post's toe lift of the darkest values at night (LookPost, day_cycle.json night_visibility)
	"gfx_sharpness": 0.4,          # T-133: the FSR sharpening (0 = sharpest, 2 = softest)
	"lean_enabled": true,
	"jet_controls": "mouse_aim",   # Direct's mouse preference: aim point or the original raw stick ("direct").
	"jet_controls_rev": 1,
	"jet_assist": true,            # T-331 stability assist: the stick stops under the stall, small banks level by themselves, the crew sets take-off flap
	"jet_auto_gear": true,         # T-331 the gear comes up by itself after take-off
	"jet_pad_curve": 1.6,          # T-332 controller: the stick's response curve in the jet (1 = linear, higher = finer round the centre)
	"jet_pad_throttle_stick": false,   # T-332 controller: the right stick's up / down is the throttle
	"jet_lead_indicator": true,    # T-333 the HUD's lead marker on the demon nearest the gun line (where a round fired now meets it)
	"sprint_mode": "hold",     # hold / toggle (Update 02 §1)
	"prone_enabled": true,     # prone: hold crouch or the prone key (Update 02 §1); on by default since UPDATE 25 (T-351); off = never stay prone
	"prone_rev": 1,            # T-351: a settings file saved before this revision gets the new prone default once (it pinned false)
	# UPDATE 25 (T-350 contract; each key is read by the section named):
	"feel_preset": "",         # GLFeel: "" = the shipped default (data/gravelight/feel/index.json), or classic / heavy / a saved preset's name
	"head_bob": true,
	"reduce_camera_motion": false,   # T-352 (Accessibility): head bob, strafe roll and the landing dip scaled to zero
	"weapon_bar": "top",       # T-356 the HUD's weapon bar: top (the bar across the top) / corner (the classic corner readout) / off
	"body_shield": "auto",     # T-355: auto (on in Story, off under Classic Rules) / on / off; online the host's
	"tuning_panel": false,     # T-357: F1 opens the tuning panel outside a dev run (never in a public online match)
	# UPDATE 27 (T-360 contract; each key is read by the section named):
	"takedowns": "auto",       # T-361: auto (on in Story, off under Classic Rules) / on / off; online the host's
	"takedown_camera": "first_person",   # T-361 / T-362: first_person / cinematic (a quick third-person angle for the big moves; never forced online when it would hide danger)
	"takedown_prompt": true,   # T-362: the highlight on an open zombie and the key prompt
	"jet_assist_level": "easy",   # T-363 the Ho 229: easy (point and it flies there) / assisted (UPDATE 23's instructor) / direct; JetAssist
	"jet_assist_rev": 1,       # T-363: a settings file saved before this revision gets Easy once (the new default; the prone_rev pattern)
	"jet_aim_pull": true,      # T-363: on Easy and Assisted the aim is pulled softly toward a hostile's lead point near the reticle
	# UPDATE 27b (T-374; the defaults are also jet_controls.json settings):
	"jet_key_hints": "always",     # the key strip on the jet's HUD: always / first (the first flights) / off; JetKeyHints
	"jet_ground_avoid": "level",   # ground avoidance: level (auto on Easy and Assisted, warn on Direct) / auto / warn / off; JetGcas
	"jet_keys_w_climbs": false,    # the jet's keys: false = S climbs (the stick pulled back), true = W climbs
	"fall_cues": "level",          # T-376: the fall's edge cue: true / false, or "level" (not a bool: jet_bailout.json cues.default by level; FallDemons.cues_on)
	"impact_effects": true,
	"hit_sounds": true,
	"screen_shake": 1.0,       # 0..1.5: camera shake + recoil FOV punch (weapons, explosions)
	"reduce_motion": false,    # T-267 (Accessibility): menus fade instead of sliding, no staggered lists, no zoom, the 3D previews stand still (MenuMotion)
	"camera_sway": "full",     # T-220 Camera Sway / Turbulence: full / reduced / off: the flight's camera motion (der Kranich's
	                           # bank roll, its turbulence shake; CameraSway); off keeps the visuals and the audio
	"last_join_ip": "127.0.0.1",   # co-op: the address typed in the lobby's Join field last time
	"bots": 0,                     # AI teammates in a solo match (0-3, T-031)
	"bot_skill": "veteran",        # Bot Skill: recruit / veteran / elite (Update 03 section 7; bots.json skills + ai/skills.json)
	"bot_local_ai": true,          # one bot plans its own objectives (the map's tasks, power, perks, guns) instead of following
	"bot_ai_brain": "auto",        # T-217: its brain: auto / builtin (any PC, no Ollama) / small / small_cpu / large (Ollama tiers, bots.json local_ai.brains)
	"bot_bonus_perk": true,        # each bot gets one random bonus perk at match start (U02 section 5, bots.json bonus_perk)
	"bot_ee_help": "full",         # Bot Easter-Egg Help: off / ask (When Asked) / full (Full Partner, the default since T-086) (Update 04 section 5, T-067)
	"bot_ee_help_rev": 2,          # T-086: a settings file saved before this revision gets the new Full Partner default once
	"fear": "normal",              # T-419: off / normal / nightmare: the Deep's ambushes and the Fear Director (in co-op the host's)
	"gore": "full",                # off / low / full: dismemberment and blood (MZ, T-041); the shatter VFX always shows
	"vfx_quality": "high",         # low / medium / high: particle counts, flash lights, casings, near snow, motes (U05 section 6, T-095; Effects.quality())
	"homage_bosses": true,         # the homage bosses (the Cousins on Map 0 round 10, PAUL on Kaltenbrunn round 15, THE SLENDER on Totenhafen round 25 / 45); Off = those rounds play normally
	"homage_names": "real",        # real / world: real first names on the title cards, bars and subtitles, or the in-world names only
	"objective_spoilers": "hints", # hidden / hints / full: the pause OBJECTIVES tab (Update 04 section 4, ObjectiveLog)
	"classic_hud": false,          # Update 04 section 2: true = no minimap (the v1 classic HUD)
	"minimap_rotate": true,        # the minimap turns with the player (false = north up)
	"minimap_zoom": 1,             # 0..2 (data/maps/minimap.json view_radius_m); the minimap_zoom key cycles it
	"minimap_size": 1.0,           # x the 250 px diameter
	"minimap_opacity": 0.92,
	"minimap_position": "tl",      # tl / tr
	"minimap_icon_scale": 1.0,
	"minimap_shape": "circle",     # circle / square (rounded)
	"minimap_cb_shapes": false,    # colourblind-safe: letters on the buyable shapes too
	"minimap_zombies": "firing",   # off / firing (shots reveal nearby zombies for 1 s) / always (nearby zombies)
	"minimap_fog": "visit",        # visit (areas reveal as you go) / always (the whole map)
	"squad_feed": true,            # UPDATE 22 (T-304): the squad feed (medals, revives, downs, doors) at the HUD corner; off hides it (SquadFeed)
	"squad_intro": true,           # UPDATE 22 (T-304): the 3-4 s squad lineup over the first seconds of a match (SquadLineup); any key skips it
	"save_moments": true,          # UPDATE 32 (T-402): Save my best moments: stills of the match's best moments under user://moments/ (MatchMoments)
	"aspect": "fill",              # T-100: fill (the window's content stretches to any aspect: 21:9, 32:9) / keep (16:9, letterboxed)

}
## User binding overrides: action -> {"kb": spec, "pad": spec}. A spec is a plain Dictionary (see event_to_spec).
var overrides: Dictionary = {}
var path: String = PATH   # tests point this elsewhere
## Where a HEADLESS run keeps its settings unless it names its own file: the settings' twin of
## ProfileSave.HEADLESS_PATH (T-389). Every unattended run (unit tests, smokes, probes, tools) is headless and the
## real game never is, so a test or tool that forgets to point `path` elsewhere can no longer rewrite the player's
## settings. The full unit suite did on every run: on a clean machine it left a gravelight_settings.cfg with gore off.
const HEADLESS_PATH: String = "user://_headless_settings.cfg"
## True when the last input came from a controller (prompts switch to pad glyphs).
var using_pad: bool = false

var _overlay: CanvasLayer
var _had_preset: bool = false   # T-139: a saved graphics_preset was found (else auto_detect_preset runs once)
var _cb_rect: ColorRect
var _grain_rect: ColorRect


func _ready() -> void:
	ensure_pad_ui_actions()
	if path == PATH and is_headless_run():
		path = HEADLESS_PATH   # an unattended run never starts on the player's settings (see HEADLESS_PATH)
	load_settings()
	if not _had_preset and DisplayServer.get_name() != "headless":
		var picked: String = auto_detect_preset()   # T-139: first launch picks low / medium / high / web from the GPU
		var adapter: String = RenderingServer.get_video_adapter_name()
		values["gfx_max_lines"] = detect_max_lines(adapter)   # T-264: Apple silicon behind a Retina panel
		if picked == HANDHELD_PRESET:
			values["ui_text_floor"] = HANDHELD_TEXT_FLOOR      # T-264: a 7 inch screen: no text under 10 real pixels
		print("[GLSettings] first launch: graphics preset %s, 3D limit %d lines (%s)" % [picked, int(values["gfx_max_lines"]), adapter])
		var keep_custom := bool(values.get("graphics_custom", false))
		set_preset(picked)
		if keep_custom:
			set_preset("custom")
		# T-570: Apple silicon gets the same treatment for the same reason: a 120 Hz ProMotion panel and a frame
		# that is CPU-bound in late rounds. Only when the shared settings were never saved, so a returning
		# player's own V-Sync or cap is never replaced.
		var apple_cap: int = apple_frame_cap(adapter, DisplayServer.screen_get_refresh_rate())
		if apple_cap > 0 and has_node("/root/Settings") and not FileAccess.file_exists(str(get_node("/root/Settings").get("path"))):
			get_node("/root/Settings").call("set_value", "vsync", true)
			get_node("/root/Settings").call("set_value", "maxFps", apple_cap)
		if picked == HANDHELD_PRESET and has_node("/root/Settings") and not FileAccess.file_exists(str(get_node("/root/Settings").get("path"))):
			# T-264: a frame cap that divides the panel's refresh (60 Hz -> 60, 90 Hz -> 45) with V-Sync on: the
			# frame is CPU-bound in late rounds on four Zen 2 cores, and an even 45 reads better than a 60 that dips
			# (only when the shared settings were never saved either: a player's own V-Sync or cap is never replaced)
			var hz: float = DisplayServer.screen_get_refresh_rate()
			get_node("/root/Settings").call("set_value", "vsync", true)
			get_node("/root/Settings").call("set_value", "maxFps", handheld_frame_cap(hz))
	if DisplayServer.get_name() != "headless":
		print(boot_line())   # T-264: one line a tester on a Mac or a handheld can send back
		get_tree().root.size_changed.connect(_apply_scale)
	if OS.get_cmdline_user_args().has("--frame-log") and ResourceLoader.exists("res://gravelight/tools_src/frame_log.gd"):
		add_child((load("res://gravelight/tools_src/frame_log.gd") as GDScript).new())   # dev: a played session's frame times (not in the web build)
	if OS.get_cmdline_user_args().has("--probe-campaign") and ResourceLoader.exists("res://gravelight/tools_src/probe_campaign_start.gd"):
		# T-216: the crash probe inside the exported exe (release builds refuse a scene path on the command line):
		# ClaudeZombies.exe --headless --audio-driver Dummy -- --probe-campaign [--solo] [--seconds=N]
		var probe: Node = (load("res://gravelight/tools_src/probe_campaign_start.gd") as GDScript).new() as Node
		probe.name = "ProbeDriver"
		add_child.call_deferred(probe)
	_build_overlays()
	_overlay.visible = false   # Gravelight only: see activate() (T-024)
	get_tree().node_added.connect(_on_node_added)


## T-264: the engine's own menu actions answer to the keyboard only in this project (ui_accept: Enter / Space,
## ui_cancel: Escape; the D-pad and the stick do move the focus), so a controller could walk every menu and press
## nothing. A confirms and B goes back, on every pad, in every mode of the game; Space is jump and Escape is pause
## in the same way, so nothing new can be pressed by accident in a match. Returns how many bindings it added.
static func ensure_pad_ui_actions() -> int:
	var added: int = 0
	for pair: Array in [[&"ui_accept", JOY_BUTTON_A], [&"ui_cancel", JOY_BUTTON_B]]:
		var action: StringName = pair[0]
		if not InputMap.has_action(action):
			continue
		var has_pad: bool = false
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton:
				has_pad = true
		if has_pad:
			continue
		var jb: InputEventJoypadButton = InputEventJoypadButton.new()
		jb.device = -1   # every controller
		jb.button_index = pair[1] as JoyButton
		InputMap.action_add_event(action, jb)
		added += 1
	return added


## T-264: the static caches are emptied while the servers still live (ExitSweep: a release build crashed on the
## way out). Autoloads leave the tree only when the game quits.
func _exit_tree() -> void:
	var swept: Array = ExitSweep.run(get_tree().root if get_tree() != null else null)
	if DisplayServer.get_name() != "headless" or OS.has_feature("template"):
		print("[GLSettings] exit: %d scripts' static caches emptied (%d variables, %d nodes freed)" % swept)


func load_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	_had_preset = false
	if cfg.load(path) != OK:
		return
	_had_preset = cfg.has_section_key("settings", "graphics_preset")
	for key: String in values.keys():
		values[key] = cfg.get_value("settings", key, values[key])
	# The launcher requests one application of the named preset in this same ConfigFile.
	# The numeric settings live here in Godot, so a new preset cannot leave stale overrides.
	var requested := bool(cfg.get_value("settings", "graphics_apply", false))
	var base := preset()
	for key: String in base:
		values[key] = base[key] if requested else cfg.get_value("settings", key, base[key])
	values["graphics_custom"] = bool(cfg.get_value("settings", "graphics_custom", false)) or matching_preset(values) == "custom"
	if not FRAME_CAPS.has(int(values.get("gfx_fps", -1))):
		values["gfx_fps"] = -1
	overrides = cfg.get_value("bindings", "overrides", {})
	MenuKit.text_floor = clampi(int(values.get("ui_text_floor", 0)), 0, 24)
	if not cfg.has_section_key("settings", "bot_ee_help_rev"):
		values["bot_ee_help"] = "full"   # T-086: the default became Full Partner; an older file took "ask" as the default
		values["bot_ee_help_rev"] = 2
	if not cfg.has_section_key("settings", "prone_rev"):
		values["prone_enabled"] = true   # T-351: prone became the default (UPDATE 25); an older file saved the old default, false
		values["prone_rev"] = 1
	if not cfg.has_section_key("settings", "jet_assist_rev"):
		values["jet_assist_level"] = "easy"   # T-363: Easy became the jet's default (UPDATE 27); an older file never chose a level
		values["jet_assist_rev"] = 1
	# The old level selector always saved "direct" for Direct, even without a mouse choice.
	# A stick choice saved on either other level could only have been set by the player.
	if not cfg.has_section_key("settings", "jet_controls_rev") and values["jet_assist_level"] == "direct":
		values["jet_controls"] = "mouse_aim"


## An unattended run (no window). The player's settings are only ever those of a game with a screen.
static func is_headless_run() -> bool:
	return DisplayServer.get_name() == "headless"


func save_settings() -> void:
	if path == PATH and is_headless_run():
		# a test or tool put the real path back: never write the player's settings from a run without a window
		push_warning("GLSettings: a headless run tried to save the real settings; saved to %s instead" % HEADLESS_PATH)
		path = HEADLESS_PATH
	var cfg: ConfigFile = ConfigFile.new()
	for key: String in values.keys():
		cfg.set_value("settings", key, values[key])
	cfg.set_value("bindings", "overrides", overrides)
	cfg.save(path)


func get_f(key: String) -> float:
	return float(values.get(key, 0.0))


## Sets a value, saves, and re-applies anything visual or audible.
func set_value(key: String, v: Variant) -> void:
	if key == "graphics_preset" and PRESETS.has(str(v)):
		set_preset(str(v))   # T-133: a preset writes its individual settings
		return
	if (key.begins_with("gfx_") or key == "vfx_quality") and gfx(key) != v:
		values["graphics_custom"] = true
		graphics_edited.emit()
	values[key] = v
	save_settings()
	apply_visuals()
	if key.begins_with("vol_") and has_node("/root/AudioDirector"):
		AudioDirector.apply_volumes()
	if key.begins_with("voice_") and has_node("/root/VoiceChat"):
		VoiceChat.refresh()
	if key == "vo_room_acoustics" and has_node("/root/GLVO") and GLVO.rooms != null:
		GLVO.rooms.refresh()   # T-205: the room goes (or comes back) at once, not at the next poll


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.4):
		using_pad = true
	elif event is InputEventKey or event is InputEventMouseButton:
		using_pad = false


# ================================================================== bindings

## Short label for the key/button bound to an action, for "Hold [F]" prompts.
func action_label(action: StringName) -> String:
	return binding_label(action, using_pad)


func binding_label(action: StringName, pad: bool) -> String:
	if not InputMap.has_action(action):
		return "?"
	for ev: InputEvent in InputMap.action_get_events(action):
		if pad and ev is InputEventJoypadButton:
			var jb: InputEventJoypadButton = ev as InputEventJoypadButton
			for pad_name: String in PAD_BUTTONS.keys():
				if PAD_BUTTONS[pad_name] == jb.button_index:
					return pad_name.replace("_", " ")
		elif pad and ev is InputEventJoypadMotion:
			var jm: InputEventJoypadMotion = ev as InputEventJoypadMotion
			for axis_name: String in PAD_AXES.keys():
				if PAD_AXES[axis_name] == jm.axis:
					return axis_name.replace("_", " ") + ("+" if jm.axis_value > 0.0 else "-")
		elif not pad and ev is InputEventKey:
			var k: InputEventKey = ev as InputEventKey
			if DisplayServer.get_name() == "headless":
				return OS.get_keycode_string(k.physical_keycode)
			return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(k.physical_keycode))
		elif not pad and ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			match mb.button_index:
				MOUSE_BUTTON_LEFT: return "LMB"
				MOUSE_BUTTON_RIGHT: return "RMB"
				MOUSE_BUTTON_MIDDLE: return "MMB"
			return "Mouse %d" % mb.button_index
	return "-"


## Defaults from data, then the user's overrides on top.
func apply_bindings() -> void:
	apply_input_defaults(GLData.table("input_defaults"))
	for action: Variant in overrides.keys():
		var o: Dictionary = overrides[action]
		for slot: String in ["kb", "pad"]:
			if o.has(slot):
				_replace_slot(StringName(str(action)), slot, spec_to_event(o[slot]))


## Rebinds the keyboard/mouse or controller slot of an action (picked from the event type) and saves.
func rebind(action: StringName, ev: InputEvent) -> bool:
	var spec: Dictionary = event_to_spec(ev)
	if spec.is_empty() or not InputMap.has_action(action):
		return false
	var slot: String = "pad" if str(spec["t"]) in ["pad", "axis"] else "kb"
	var o: Dictionary = overrides.get(String(action), {})
	o[slot] = spec
	overrides[String(action)] = o
	_replace_slot(action, slot, spec_to_event(spec))
	save_settings()
	return true


func reset_bindings() -> void:
	overrides = {}
	apply_bindings()
	save_settings()


static func _is_slot(ev: InputEvent, slot: String) -> bool:
	if slot == "pad":
		return ev is InputEventJoypadButton or ev is InputEventJoypadMotion
	return ev is InputEventKey or ev is InputEventMouseButton


static func _replace_slot(action: StringName, slot: String, ev: InputEvent) -> void:
	if ev == null or not InputMap.has_action(action):
		return
	for old: InputEvent in InputMap.action_get_events(action):
		if _is_slot(old, slot):
			InputMap.action_erase_event(action, old)
	InputMap.action_add_event(action, ev)


static func event_to_spec(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k: InputEventKey = ev as InputEventKey
		return {"t": "key", "code": int(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)}
	if ev is InputEventMouseButton:
		return {"t": "mouse", "button": int((ev as InputEventMouseButton).button_index)}
	if ev is InputEventJoypadButton:
		return {"t": "pad", "button": int((ev as InputEventJoypadButton).button_index)}
	if ev is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = ev as InputEventJoypadMotion
		if absf(jm.axis_value) < 0.5:
			return {}
		return {"t": "axis", "axis": int(jm.axis), "value": signf(jm.axis_value)}
	return {}


static func spec_to_event(spec: Dictionary) -> InputEvent:
	match str(spec.get("t", "")):
		"key":
			var k: InputEventKey = InputEventKey.new()
			k.physical_keycode = int(spec["code"]) as Key
			return k
		"mouse":
			var mb: InputEventMouseButton = InputEventMouseButton.new()
			mb.button_index = int(spec["button"]) as MouseButton
			return mb
		"pad":
			var jb: InputEventJoypadButton = InputEventJoypadButton.new()
			jb.button_index = int(spec["button"]) as JoyButton
			return jb
		"axis":
			var jm: InputEventJoypadMotion = InputEventJoypadMotion.new()
			jm.axis = int(spec["axis"]) as JoyAxis
			jm.axis_value = float(spec["value"])
			return jm
	return null


## Pure (T-587): the keyboard keys an action starts with on `os_name` (OS.get_name()), the one its prompts name
## first. A binding may carry "key_mac": the top row of a Mac keyboard is brightness, volume and Do Not Disturb
## unless fn is held, so an action bound to F6 alone never reached the game there. On a Mac that key comes first
## and the usual one stays as a second way in (fn + F6 still works).
static func default_keys(b: Dictionary, os_name: String) -> PackedStringArray:
	var out: PackedStringArray = []
	if os_name == "macOS" and b.has("key_mac"):
		out.append(str(b["key_mac"]))
	if b.has("key") and not out.has(str(b["key"])):
		out.append(str(b["key"]))
	return out


## Builds the InputMap from the bindings table.
static func apply_input_defaults(bindings: Dictionary) -> void:
	for action_name: String in bindings.keys():
		if action_name.begins_with("_"):
			continue
		var b: Dictionary = bindings[action_name]
		var action: StringName = StringName(action_name)
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			InputMap.add_action(action, 0.2)
		for key_name: String in default_keys(b, OS.get_name()):
			var ev: InputEventKey = InputEventKey.new()
			ev.physical_keycode = _keycode(key_name)
			InputMap.action_add_event(action, ev)
		if b.has("mouse"):
			var mb: InputEventMouseButton = InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTONS[str(b["mouse"])]
			InputMap.action_add_event(action, mb)
		if b.has("pad"):
			var jb: InputEventJoypadButton = InputEventJoypadButton.new()
			jb.button_index = PAD_BUTTONS[str(b["pad"])]
			InputMap.action_add_event(action, jb)
		if b.has("pad_axis"):
			var spec: String = str(b["pad_axis"])
			var jm: InputEventJoypadMotion = InputEventJoypadMotion.new()
			var sign_str: String = spec.right(1)
			var axis_name: String = spec.trim_suffix("+").trim_suffix("-")
			jm.axis = PAD_AXES[axis_name]
			jm.axis_value = -1.0 if sign_str == "-" else 1.0
			InputMap.action_add_event(action, jm)


static func _keycode(key_name: String) -> Key:
	match key_name:
		"Shift": return KEY_SHIFT
		"Ctrl": return KEY_CTRL
		"Space": return KEY_SPACE
		"Escape": return KEY_ESCAPE
		"Tab": return KEY_TAB
		"QuoteLeft": return KEY_QUOTELEFT
	return OS.find_keycode_from_string(key_name)


# ================================================================== graphics & overlays

const CB_SHADER: String = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int mode = 0;
void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	mat3 rgb2lms = mat3(vec3(17.8824, 3.45565, 0.0299566), vec3(43.5161, 27.1554, 0.184309), vec3(4.11935, 3.86714, 1.46709));
	mat3 lms2rgb = mat3(vec3(0.0809444479, -0.0102485335, -0.000365296938), vec3(-0.130504409, 0.0540193266, -0.00412161469), vec3(0.116721066, -0.113614708, 0.693511405));
	vec3 lms = rgb2lms * c;
	vec3 sim = lms;
	if (mode == 1) { sim.x = 2.02344 * lms.y - 2.52581 * lms.z; }
	else if (mode == 2) { sim.y = 0.494207 * lms.x + 1.24827 * lms.z; }
	else if (mode == 3) { sim.z = -0.395913 * lms.x + 0.801109 * lms.y; }
	vec3 err = c - lms2rgb * sim;
	vec3 shift = vec3(0.0, err.r * 0.7 + err.g, err.r * 0.7 + err.b);
	COLOR = vec4(clamp(c + shift, 0.0, 1.0), 1.0);
}
"""
const GRAIN_SHADER: String = """
shader_type canvas_item;
uniform float strength = 0.045;
float rnd(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	float n = rnd(SCREEN_UV * 1000.0 + vec2(TIME * 37.0, TIME * 13.0));
	COLOR = vec4(vec3(n), strength);
}
"""


func _build_overlays() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 120
	add_child(_overlay)
	_cb_rect = ColorRect.new()
	_cb_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cb_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cbm: ShaderMaterial = ShaderMaterial.new()
	var cbs: Shader = Shader.new()
	cbs.code = CB_SHADER
	cbm.shader = cbs
	_cb_rect.material = cbm
	_overlay.add_child(_cb_rect)
	_grain_rect = ColorRect.new()
	_grain_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grain_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gm: ShaderMaterial = ShaderMaterial.new()
	var gs: Shader = Shader.new()
	gs.code = GRAIN_SHADER
	gm.shader = gs
	_grain_rect.material = gm
	_overlay.add_child(_grain_rect)


## The old full-screen grain (over everything, the HUD too) only where no LookPost draws the grade's own grain under
## the HUD (T-208): a map with no grade, the other screens of the game.
func refresh_grain() -> void:
	if _grain_rect == null or not is_inside_tree():
		return
	_grain_rect.visible = bool(values.get("film_grain", true)) and get_tree().get_nodes_in_group(&"look_post_grain").is_empty()


func preset() -> Dictionary:
	return PRESETS.get(str(values.get("graphics_preset", "high")), PRESETS["high"])


## T-133: an individual graphics setting: the player's own choice, else the current preset's.
func gfx(key: String) -> Variant:
	if values.has(key):
		return values[key]
	return preset().get(key, PRESETS["high"].get(key))


## T-133: picks a preset and writes its individual settings (one save, one apply).
func set_preset(name_: String) -> void:
	if name_ == "custom":
		values["graphics_custom"] = true
		save_settings()
		return
	if not PRESETS.has(name_):
		return
	values["graphics_custom"] = false
	values["graphics_preset"] = name_
	for k: Variant in (PRESETS[name_] as Dictionary).keys():
		values[str(k)] = PRESETS[name_][k]
	save_settings()
	apply_visuals()


## T-139: the presets the Settings menu offers: the desktop ones (T-264: with Handheld), plus "web" on the Compatibility renderer.
static func preset_order(compat: bool) -> PackedStringArray:
	var out: PackedStringArray = PRESET_ORDER.duplicate()
	if compat:
		out.append(WEB_PRESET)
	return out


## T-139 (UPDATE 09 section 2c): the browser build (an HTML5 export).
static func is_web() -> bool:
	return OS.has_feature("web")


## T-139: the Compatibility (OpenGL / WebGL 2) renderer: always on the web, and on a desktop started with
## --rendering-method gl_compatibility or --rendering-driver opengl3. Tests may force it with `compat_override`.
static var compat_override: int = -1   # -1 = ask the renderer, 0 = no, 1 = yes


static func is_compat() -> bool:
	if compat_override >= 0:
		return compat_override == 1
	return is_web() or RenderingServer.get_current_rendering_method() == "gl_compatibility"


## T-139: the first-launch preset from the GPU's name, its type (RenderingDevice.DeviceType) and the renderer:
## Compatibility -> web; integrated (Intel UHD / Iris, AMD's "Radeon Graphics" / 680M / 780M) or software -> low;
## a discrete NVIDIA or AMD card -> high; anything else (unknown, Intel Arc) -> medium. Never ultra. Pure.
## T-264: the Deck (its APU's name, or `steam_deck` = the SteamDeck=1 environment variable its client sets) ->
## handheld; Apple silicon (integrated by type, but far from an Intel UHD) by chip tier: M-series Max / Ultra ->
## high, the base chips and Pro -> medium (detect_max_lines holds their 3D picture to a size they can fill).
static func detect_preset(adapter: String, adapter_type: int, rendering_method: String, steam_deck: bool = false) -> String:
	if rendering_method == "gl_compatibility":
		return WEB_PRESET
	var a: String = adapter.to_lower()
	if adapter_type == RenderingDevice.DEVICE_TYPE_CPU or adapter_type == RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
		return "low"
	for sw: String in ["llvmpipe", "lavapipe", "swiftshader", "software", "microsoft basic"]:
		if a.contains(sw):
			return "low"
	if steam_deck or is_deck_adapter(adapter):
		return HANDHELD_PRESET
	var apple: Dictionary = apple_chip_row(adapter)   # T-570: each Apple chip names its own preset
	if not apple.is_empty():
		return str(apple["preset"])
	match apple_tier(adapter):
		"max":
			return "high"
		"base", "pro":
			return "medium"
	if adapter_type == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return "low"
	for ig: String in ["uhd graphics", "hd graphics", "iris", "radeon(tm) graphics", "radeon graphics", "radeon vega", "vega 8",
			"vega 7", "vega 6", "610m", "660m", "680m", "740m", "760m", "780m", "880m", "890m"]:
		if a.contains(ig):
			return "low"
	var nv_amd: bool = a.contains("nvidia") or a.contains("geforce") or a.contains("quadro") or a.contains("rtx") or a.contains("amd") or a.contains("radeon")
	if adapter_type == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU and nv_amd:
		return "high"
	if a.contains("geforce") or a.contains("rtx") or a.contains("radeon rx") or a.contains("radeon pro"):
		return "high"   # the type is unknown (some drivers) but the name is a discrete card's
	return "medium"


## T-264: the Deck's two APUs by the name Mesa's RADV driver gives them: "AMD Custom GPU 0405 (RADV VANGOGH)" (the
## LCD model) and "AMD Custom GPU 0932 (RADV VANGOGH)" (the OLED model; its chip is called Sephiroth and its board
## Galileo, kept here in case a driver ever prints those). Pure.
static func is_deck_adapter(adapter: String) -> bool:
	var a: String = adapter.to_lower()
	for mark: String in ["vangogh", "van gogh", "custom gpu 0405", "custom gpu 0932", "sephiroth", "galileo"]:
		if a.contains(mark):
			return true
	return false


## T-570: the chip Metal names, without the GPU family it appends. Godot's Metal driver reports the adapter as
## "Apple M1 Pro (Apple7)", not the bare "Apple M1 Pro" T-264 assumed, so every tier test that anchored on the end
## of the string ("Apple M1 Max (Apple9)" does not end in " max") read Pro, Max and Ultra chips as base ones.
## Returns the lower-case model without the "apple " prefix ("m1 pro") or "" when this is not Apple silicon. Pure.
static func apple_model(adapter: String) -> String:
	var a: String = adapter.to_lower().strip_edges()
	if not a.begins_with("apple "):
		return ""
	if a.contains("paravirtual") or a.contains("software"):
		return ""   # a virtual machine's GPU
	var paren: int = a.find("(")
	if paren > 0:
		a = a.substr(0, paren).strip_edges()   # drop the " (apple7)" GPU family
	return a.trim_prefix("apple ").strip_edges()


## T-570: the APPLE_CHIPS row for this adapter, or an empty Dictionary when the chip is not in the table (an Intel
## Mac, a VM, or a chip newer than this table: both fall back to the tier rules). Pure.
static func apple_chip_row(adapter: String) -> Dictionary:
	return APPLE_CHIPS.get(apple_model(adapter), {}) as Dictionary


## T-264: Apple silicon's tier from the adapter name Metal reports ("Apple M1", "Apple M2 Pro (Apple8)",
## "Apple M3 Max (Apple9)"): "" (not Apple silicon), "base", "pro" or "max" (Max and Ultra). Pure.
## T-570: matches on the model with the GPU family stripped, so the suffix no longer hides the tier.
static func apple_tier(adapter: String) -> String:
	var a: String = apple_model(adapter)
	if a == "":
		return ""
	if a.ends_with(" max") or a.ends_with(" ultra"):
		return "max"
	if a.ends_with(" pro"):
		return "pro"
	return "base"


## T-264: the first-launch 3D height limit (gfx_max_lines) for this GPU: Apple silicon sits behind Retina panels
## (2560x1664 on a 13 inch laptop, 3456x2234 on a 16 inch, 5120x2880 on a 27 inch display), so the base chips get
## 900 lines, Pro 1200, Max / Ultra 1440; every other GPU none (their panels are not forced on them). Pure.
static func detect_max_lines(adapter: String) -> int:
	var row: Dictionary = apple_chip_row(adapter)   # T-570: the chip's own limit wins over its tier's
	if not row.is_empty():
		return int(row["lines"])
	match apple_tier(adapter):
		"base":
			return 900
		"pro":
			return 1200
		"max":
			return 1440
	return 0


## T-264: the render scale in use: the Render scale setting, lowered so the 3D picture is at most `max_lines` high
## in a window `window_h` pixels high (never below 50%: the viewport's own floor here). 0 lines = no limit. Pure.
static func effective_scale(scale: float, max_lines: int, window_h: int) -> float:
	var s: float = clampf(scale, 0.5, 1.0)
	if max_lines > 0 and window_h > 0:
		s = minf(s, float(max_lines) / float(window_h))
	return clampf(s, 0.5, 1.0)


## T-264: the handheld's first-launch frame cap from its panel's refresh rate: the refresh itself up to 60 Hz, half
## of it above (90 Hz -> 45), 60 when the rate is unknown (screen_get_refresh_rate returns -1). Pure.
static func handheld_frame_cap(refresh_hz: float) -> int:
	if refresh_hz < 1.0:
		return 60
	var hz: int = roundi(refresh_hz)
	if hz <= 60:
		return hz
	return roundi(hz / 2.0) if hz <= 120 else 60


## T-570: the frame cap for an Apple silicon Mac, or 0 when this is not a chip in APPLE_CHIPS. These panels run
## at 120 Hz (ProMotion) and the frame is CPU-bound in late rounds, so an uncapped renderer spends its budget
## chasing a rate it cannot hold and the dips read as stutter. The cap is the chip's row, held to something the
## refresh rate divides evenly (120 -> 60) so V-Sync paces every frame the same. Pure.
static func apple_frame_cap(adapter: String, refresh_hz: float) -> int:
	var row: Dictionary = apple_chip_row(adapter)
	if row.is_empty():
		return 0
	var cap: int = int(row["cap"])
	if refresh_hz < 1.0:
		return cap   # no panel to ask (headless, or a driver that does not report): the chip's own cap
	var hz: int = roundi(refresh_hz)
	if hz <= cap:
		return hz   # never ask for more frames than the panel shows
	# The largest whole fraction of the refresh rate that still sits at or under the chip's cap: 120 -> 60,
	# 144 -> 48, 165 -> 55. A cap the refresh rate does not divide evenly (60 on a 144 Hz panel) hands V-Sync
	# an uneven frame every third one, which reads as judder even while the average rate looks fine.
	var div: int = 2
	while hz / div > cap:
		div += 1
	return hz / div


## T-264: true on a Deck: its client sets SteamDeck=1 for every game it starts, in game mode and in desktop mode
## (not set for a build started from a file manager or a terminal: the adapter name covers that).
static func on_steam_deck() -> bool:
	return OS.get_environment("SteamDeck") == "1"


## T-139: the preset for this machine (GLSettings._ready calls it on first launch, when no preset was saved).
func auto_detect_preset() -> String:
	var method: String = "gl_compatibility" if is_compat() else str(RenderingServer.get_current_rendering_method())
	var gpu := detect_preset(RenderingServer.get_video_adapter_name(), int(RenderingServer.get_video_adapter_type()), method, on_steam_deck())
	return memory_limit(gpu, int(OS.get_memory_info().get("physical", 0)))


## Physical RAM is a conservative ceiling on the GPU choice, never a reason to raise it.
## A missing report (including web) leaves the adapter decision intact.
static func memory_limit(gpu: String, bytes: int) -> String:
	if bytes <= 0 or gpu in [WEB_PRESET, HANDHELD_PRESET]:
		return gpu
	var gib := bytes / 1073741824.0
	if gib < 6.0:
		return "performance"
	if gib < 10.0:
		return "low"
	if gib < 15.0 and gpu == "high":
		return "medium"
	return gpu


const RENDER_THREAD_SETTING: String = "rendering/driver/threads/thread_model"


## T-391 (pure): the render thread's mode for the boot line, from the project setting (`setting`: 0, 1 or 2, or null
## when the engine has none). Godot 4.7.2 defines that setting only when the command line does not give
## `--render-thread <mode>`; Play.bat gives it ("separate", T-258), and the engine keeps the option to itself
## (OS.get_cmdline_args() does not list it). So at every start of the owner's game the old line read a setting that was
## not there: "Property not found", then int(null), a script error ("Nonexistent 'int' constructor"), and the boot
## line was never printed. With no setting the line now says where the mode came from instead of guessing it.
static func render_thread_name(setting: Variant) -> String:
	if setting is int or setting is float:
		return ["unsafe", "safe", "separate"][clampi(int(setting), 0, 2)]
	return "set on the command line (--render-thread)"


## T-264: what this build runs on, for the log: OS, CPU threads, GPU and its type, the driver, the renderer, the
## render thread, the window in pixels and the screen's scale and refresh rate.
func boot_line() -> String:
	var scr: int = DisplayServer.window_get_current_screen()
	return "[GLSettings] %s %s | %d threads | %s (type %d, %s) | %s %s | render thread %s | window %s, screen %s x%.2f %.0f Hz | preset %s, 3D limit %d" % [
		OS.get_name(), OS.get_version(), OS.get_processor_count(), RenderingServer.get_video_adapter_name(),
		int(RenderingServer.get_video_adapter_type()), RenderingServer.get_video_adapter_api_version(),
		RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_current_rendering_method(),
		render_thread_name(ProjectSettings.get_setting_with_override(RENDER_THREAD_SETTING) if ProjectSettings.has_setting(RENDER_THREAD_SETTING) else null),
		str(DisplayServer.window_get_size()), str(DisplayServer.screen_get_size(scr)), DisplayServer.screen_get_scale(scr),
		DisplayServer.screen_get_refresh_rate(scr), str(values.get("graphics_preset", "?")), int(values.get("gfx_max_lines", 0))]


## T-133: the preset the individual settings match ("custom" when any differs). Pure over `vals`.
static func matching_preset(vals: Dictionary) -> String:
	var order: PackedStringArray = PRESET_ORDER.duplicate()
	order.append(WEB_PRESET)
	for pn: String in order:
		var ok: bool = true
		for k: Variant in (PRESETS[pn] as Dictionary).keys():
			if vals.has(str(k)) and vals[str(k)] != PRESETS[pn][k]:
				ok = false
				break
		if ok:
			return pn
	return "custom"


## T-133: the anti-aliasing mode on a viewport (MSAA, the screen-space filter, TAA).
static func apply_aa(vp: Viewport, mode: String) -> void:
	vp.msaa_3d = Viewport.MSAA_DISABLED
	if is_compat():   # T-139: screen-space AA and TAA don't exist on the Compatibility renderer (setting them warns)
		var ms: Dictionary = {"msaa2": Viewport.MSAA_2X, "msaa4": Viewport.MSAA_4X, "msaa8": Viewport.MSAA_8X}
		if mode.begins_with("msaa"):
			vp.msaa_3d = ms.get(mode.substr(0, 5), Viewport.MSAA_4X)
		return
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	match mode:
		"fxaa":
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		"smaa":
			vp.screen_space_aa = ClassDB.class_get_integer_constant(&"Viewport", &"SCREEN_SPACE_AA_SMAA") as Viewport.ScreenSpaceAA \
				if ClassDB.class_has_integer_constant(&"Viewport", &"SCREEN_SPACE_AA_SMAA") else Viewport.SCREEN_SPACE_AA_FXAA
		"msaa2":
			vp.msaa_3d = Viewport.MSAA_2X
		"msaa4":
			vp.msaa_3d = Viewport.MSAA_4X
		"msaa8":
			vp.msaa_3d = Viewport.MSAA_8X
		"taa":
			vp.use_taa = true
		"msaa4_taa":
			vp.msaa_3d = Viewport.MSAA_4X
			vp.use_taa = true


static func animation_scale(distance_m: float) -> float:
	return clampf(distance_m, 6.0, 36.0) / 12.0


func apply_visuals() -> void:
	MenuKit.text_floor = clampi(int(values.get("ui_text_floor", 0)), 0, 24)   # T-264: the Small text setting
	if _cb_rect != null:
		var mode: int = maxi(0, COLORBLIND_MODES.find(str(values.get("colorblind", "off"))))
		_cb_rect.visible = mode > 0
		(_cb_rect.material as ShaderMaterial).set_shader_parameter("mode", mode)
		refresh_grain()
	for lp: Node in get_tree().get_nodes_in_group(&"look_post"):
		lp.call("refresh")   # T-208: the post stack re-reads its switches
	var vp: Viewport = get_tree().root
	apply_aa(vp, str(gfx("gfx_aa")))
	vp.use_debanding = true   # T-133: no banding in the dark gradients (fog, the cellar's lamplight)
	_apply_scale()
	vp.fsr_sharpness = clampf(float(values.get("gfx_sharpness", 0.4)), 0.0, 2.0)
	vp.mesh_lod_threshold = float(LOD_Q.get(str(gfx("gfx_lod")), 1.0))
	if active:
		apply_frame_cap()
		vp.texture_mipmap_bias = float(TEXTURE_BIAS.get(str(gfx("gfx_texture")), 0.0))
		Zombie.anim_lod_scale = WebProfile.ANIM_LOD_SCALE if is_compat() else animation_scale(float(gfx("gfx_anim_distance")))
		if has_node("/root/Effects"):
			Effects.set_decal_budget(int(gfx("gfx_decals")))
	if is_inside_tree():
		DetailRange.refresh(get_tree(), str(gfx("gfx_lod")))   # T-223: the draw distance of small detail follows the setting
	if is_inside_tree():
		ShadowBudget.refresh(get_tree(), str(gfx("gfx_shadows")))   # T-258: how many lamps draw shadows follows the setting
	var sq: Array = SHADOW_Q.get(str(gfx("gfx_shadows")), SHADOW_Q["high"])
	vp.positional_shadow_atlas_size = int(sq[1])
	RenderingServer.directional_shadow_atlas_set_size(int(sq[0]), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(int(sq[2]) as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(int(sq[2]) as RenderingServer.ShadowQuality)
	var aq: int = int(AO_Q.get(str(gfx("gfx_ao")), 2))
	if not is_compat():   # T-139: the Compatibility renderer has no SSAO / SSIL / SDFGI / SSR / volumetric fog to tune
		RenderingServer.environment_set_ssao_quality(aq as RenderingServer.EnvironmentSSAOQuality, aq <= 1, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_ssil_quality(aq as RenderingServer.EnvironmentSSILQuality, aq <= 1, 0.5, 4, 50.0, 300.0)
		RenderingServer.environment_set_sdfgi_ray_count(int(SDFGI_RAYS.get(str(gfx("gfx_shadows")), 2)) as RenderingServer.EnvironmentSDFGIRayCount)
		# (T-368b: no SSR roughness quality call: deprecated in Godot 4.7, a no-op that printed a warning with a backtrace on every map load)
		var fq: Array = FOG_Q.get(str(gfx("gfx_fog")), FOG_Q["high"])
		RenderingServer.environment_set_volumetric_fog_volume_size(int(fq[0]), int(fq[1]))
		RenderingServer.environment_set_volumetric_fog_filter_active(true)
	for n: Node in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		_apply_env(n as WorldEnvironment)
	for pn: Node in get_tree().get_nodes_in_group(&"players"):
		var pl: Player = pn as Player
		if pl != null and pl.is_local and pl.camera != null and pl.camera.current:
			pl.set_smooth_view(bool(values.get("smooth_motion", true)) and DisplayServer.get_name() != "headless")
	Zombie.smooth_motion = bool(values.get("zombie_smooth", true)) and DisplayServer.get_name() != "headless"
	if active:
		apply_aspect()


## The render scale and the upscaler on the root viewport. T-264: the scale follows the window's height when a 3D
## height limit is set (gfx_max_lines), so this also runs when the window is resized or goes fullscreen.
func _apply_scale() -> void:
	if not is_inside_tree():
		return
	var vp: Window = get_tree().root
	var scale: float = effective_scale(float(gfx("gfx_scale")), int(values.get("gfx_max_lines", 0)), vp.size.y)
	if not is_equal_approx(vp.scaling_3d_scale, scale):
		vp.scaling_3d_scale = scale
	var mode: Viewport.Scaling3DMode = Viewport.SCALING_3D_MODE_BILINEAR
	var upscaler := "bilinear" if is_compat() else str(gfx("gfx_upscaler"))
	match upscaler:
		"fsr1":
			mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
		"fsr2":
			mode = Viewport.SCALING_3D_MODE_FSR2   # also a temporal AA at 100%
	if vp.scaling_3d_mode != mode:
		vp.scaling_3d_mode = mode


## T-100 (ultrawide): the root window's content-scale aspect. The project stretches canvas_items from a 1920x1080
## base; "keep" letterboxes anything wider (a 3440x1440 monitor showed bars), "fill" uses `expand`, so the 3D view
## and the canvas grow to the screen's real width and the HUD grid (MenuKit.hud_margin) pins to its true edges.
static func aspect_mode(v: String) -> Window.ContentScaleAspect:
	return Window.CONTENT_SCALE_ASPECT_KEEP if v == "keep" else Window.CONTENT_SCALE_ASPECT_EXPAND


func apply_aspect() -> void:
	var w: Window = get_tree().root if get_tree() != null else null
	if w == null:
		return
	var want: Window.ContentScaleAspect = aspect_mode(str(values.get("aspect", "fill")))
	if w.content_scale_aspect != want:
		w.content_scale_aspect = want


## The preset gates the costly lighting a map asks for: a map's generator turns an effect on in its Environment
## (SDFGI bounce light, SSIL, SSR) and the preset can only take it away, never add it to a map that didn't want it.
## The map's own choice is remembered in the Environment's metadata ("gl_want_<effect>") the first time it is seen.
func _apply_env(we: WorldEnvironment) -> void:
	if we == null or we.environment == null:
		return
	var env: Environment = we.environment
	var allow: Dictionary = {"volumetric_fog": str(gfx("gfx_fog")) != "off", "sdfgi": bool(gfx("gfx_gi")), "ssil": bool(gfx("gfx_ssil")),
		"ssr": bool(gfx("gfx_ssr")), "ssao": str(gfx("gfx_ao")) != "off"}
	for fx: String in allow.keys():
		var key: String = "gl_want_" + fx
		if not env.has_meta(key):
			env.set_meta(key, bool(env.get(fx + "_enabled")))
		env.set(fx + "_enabled", bool(env.get_meta(key)) and bool(allow[fx]))
	# T-133: brightness scales the map's own grade (its adjustment brightness, remembered the first time)
	if not env.has_meta("gl_base_brightness"):
		env.set_meta("gl_base_brightness", env.adjustment_brightness if env.adjustment_enabled else 1.0)
	var b: float = clampf(float(values.get("brightness", 1.0)), 0.6, 1.5)
	if not is_equal_approx(b, 1.0) or env.adjustment_enabled:
		env.adjustment_enabled = true
		env.adjustment_brightness = float(env.get_meta("gl_base_brightness")) * b


## The shared game hosts several modes: Gravelight's bindings, screen overlays (colorblind, film grain) and
## environment presets apply only while Gravelight is active.
var active: bool = false
var _prior_bias := 0.0


func apply_frame_cap() -> void:
	if not active:
		return
	var limit := int(values.get("gfx_fps", -1))
	Engine.max_fps = limit if limit >= 0 else int(Settings.values.get("maxFps", 0))


func activate() -> void:
	if not active:
		_prior_bias = get_tree().root.texture_mipmap_bias
	active = true
	apply_bindings()
	_overlay.visible = true
	apply_visuals()


func deactivate() -> void:
	if active:
		Engine.max_fps = int(Settings.values.get("maxFps", 0))
		get_tree().root.texture_mipmap_bias = _prior_bias
		Zombie.anim_lod_scale = 1.0
		if has_node("/root/Effects"):
			Effects.set_decal_budget(Effects.HOLES_PER_SURFACE)
	active = false
	if get_tree() != null:   # T-100: the other modes keep the project's own aspect
		get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if _overlay != null:
		_overlay.visible = false


func _on_node_added(n: Node) -> void:
	if n is WorldEnvironment and active:
		_apply_env_if_present.call_deferred(n.get_instance_id())


# A menu preview or level can close again before the deferred call runs.
func _apply_env_if_present(id: int) -> void:
	if not active or not is_instance_id_valid(id):
		return
	var we := instance_from_id(id) as WorldEnvironment
	if we != null and we.is_inside_tree():
		_apply_env(we)
