class_name MenuSettings
extends MenuScreen
## Settings with tabs: Gameplay, Controls (keyboard + controller remap), Audio, Video, Accessibility, Profile.
## LB/RB (or Q/E) switch tabs. Everything saves immediately.
## T-218: the tab bar sits above the scroll (MenuScreen.header) and marks the open tab; every tab is grouped under
## section headings; sliders print their value; the help lines are readable (MenuKit.section / help / row).

const TABS: PackedStringArray = ["Gameplay", "Controls", "Audio", "Video", "Accessibility", "Profile"]
const SUBTITLE_SIZES: PackedStringArray = ["normal", "large", "largest"]   # T-218
const SUBTITLE_BACKS: PackedStringArray = ["off", "light", "dark"]
const ACTION_NAMES: Dictionary = {
	"move_forward": "Move forward", "move_back": "Move back", "move_left": "Move left", "move_right": "Move right",
	"jump": "Jump", "crouch": "Crouch / slide", "sprint": "Sprint", "rocket_jump": "Rocket jump (Rocket Man)", "jet_throttle_up": "Jet: throttle up", "jet_throttle_down": "Jet: throttle down",
	"jet_yaw_left": "Jet: yaw left", "jet_yaw_right": "Jet: yaw right", "jet_bomb": "Jet: drop bomb", "jet_camera": "Jet: cockpit / chase view",
	"jet_bail": "Jet: bail out (hold)", "jet_gear": "Jet: landing gear", "jet_flaps": "Jet: flaps (up / take-off / landing)",
	"jet_airbrake": "Jet: airbrake / wheel brakes (hold)", "jet_engine": "Jet: engines stop / start", "jet_free_look": "Jet: free look (hold)", "jet_gunsight": "Jet: gunsight view (hold)",
	"fire": "Fire", "ads": "Aim", "alt_fire": "Alt-fire",
	"reload": "Reload", "interact": "Use / buy", "melee": "Knife", "lethal": "Grenade", "tactical": "Tactical",
	"swap_weapon": "Swap weapon", "weapon_1": "Weapon 1", "weapon_2": "Weapon 2", "weapon_3": "Weapon 3",
	"lean_left": "Lean left", "lean_right": "Lean right", "pause": "Pause", "ui_scoreboard": "Scoreboard",
	"bot_command": "Squad orders (hold)",
	"look_left": "Look left", "look_right": "Look right", "look_up": "Look up", "look_down": "Look down",
	"dev_console": "Dev console",
	"minimap_zoom": "Minimap zoom",
	"ping": "Ping / mark (double-tap: danger)",
	"bot_mode": "Bot mode (an AI plays you)",
	"visor": "Suit visor (the Moon)",
	"gesture_wheel": "Gestures (hold, pick a direction)", "quick_chat": "Quick chat (hold, pick a line)", "chalk_mark": "Chalk mark (on the wall you look at)",
	"voice_talk": "Voice chat: talk (hold)",
	"prone": "Prone (sprinting: dive)", "shove": "Shove / kick (staggered enemy: grab, then throw)", "check_watch": "Check watch (hold)",
	"tuning_panel": "Tuning panel", "tuning_ab": "Tuning panel: A/B preset (hold)",
	"takedown": "Takedown (an open zombie; or hold Melee)",
	"jet_missile": "Jet: fire missile / rockets", "jet_weapon_mode": "Jet: missile / rocket salvo", "jet_target_next": "Jet: next target",
	"jet_target_nearest": "Jet: target nearest the reticle", "jet_look_target": "Jet: look at target (hold)", "jet_bomb_view": "Jet: bomb sight view",
	"jet_autoland": "Jet: auto-land (Easy)", "jet_assist_cycle": "Jet: assist level (Easy / Assisted / Direct)",
}

var _tab: int = 0
var _waiting_action: StringName = &""
var _waiting_pad: bool = false
var _wait_label: Label
var _tab_bar: HBoxContainer
var _tab_buttons: Array[Button] = []
## UPDATE 22 (T-298) Profile tab: the import path field, the checked file waiting for a confirm, the status line.
var _import_field: LineEdit
var _import_path: String = ""
var _import_pending: Dictionary = {}
var _profile_status: String = ""


func _init() -> void:
	super._init("Settings")


func build_header() -> void:
	_tab_bar = HBoxContainer.new()
	_tab_bar.name = "Tabs"
	_tab_bar.add_theme_constant_override("separation", 8)
	header.add_child(_tab_bar)
	_refresh_tabs()


## The tab bar: the open tab in gold with an underline, the others dimmer, the switch keys at both ends.
func _refresh_tabs() -> void:
	for c: Node in _tab_bar.get_children():
		_tab_bar.remove_child(c)
		c.queue_free()
	_tab_buttons.clear()
	_tab_bar.add_child(_tab_hint("Q / LB  <"))
	for i: int in TABS.size():
		var b: Button = MenuKit.button(TABS[i], _set_tab.bind(i), 20)
		b.name = "Tab_" + TABS[i]
		b.custom_minimum_size = Vector2(176, 44)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		if i == _tab:
			var sb: StyleBoxFlat = StyleBoxFlat.new()
			sb.bg_color = Color(MenuKit.GOLD, 0.13)
			sb.border_color = MenuKit.GOLD
			sb.border_width_bottom = 3
			sb.content_margin_left = 14
			sb.content_margin_right = 14
			for st: String in ["normal", "hover", "pressed"]:
				b.add_theme_stylebox_override(st, sb)
			for cs: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
				b.add_theme_color_override(cs, MenuKit.GOLD)
		else:
			b.add_theme_color_override("font_color", MenuKit.PAPER.darkened(0.3))
		_tab_bar.add_child(b)
		_tab_buttons.append(b)
	_tab_bar.add_child(_tab_hint(">  RB / E"))


static func _tab_hint(text_str: String) -> Label:
	var l: Label = MenuKit.label(text_str, 15, MenuKit.DIM)
	l.add_theme_font_override("font", MenuKit.mono_font())
	l.custom_minimum_size = Vector2(96, 44)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func build() -> void:
	match _tab:
		0: _gameplay()
		1: _controls()
		2: _audio()
		3: _video()
		4: _access()
		5: _profile()


func _set_tab(i: int) -> void:
	_tab = posmod(i, TABS.size())
	_waiting_action = &""
	_refresh_tabs()
	rebuild()
	var b: Button = _tab_buttons[_tab]
	(func() -> void:   # after rebuild's own focus_first: the open tab keeps the focus (it used to jump to Gameplay)
		if is_instance_valid(b):
			b.grab_focus()).call_deferred()


func _setter(key: String) -> Callable:
	return func(v: Variant) -> void: GLSettings.set_value(key, v)


func _gameplay() -> void:
	var v: Dictionary = GLSettings.values
	content.add_child(MenuKit.section("Camera and aim"))
	content.add_child(MenuKit.row("Field of view", MenuKit.slider(65, 110, 1, float(v["fov"]), _setter("fov"), "deg")))
	content.add_child(MenuKit.row("Screen shake", MenuKit.slider(0.0, 1.5, 0.05, float(v.get("screen_shake", 1.0)), _setter("screen_shake"), "pct")))
	content.add_child(MenuKit.row("Mouse sensitivity", MenuKit.slider(0.1, 4.0, 0.05, float(v["sensitivity"]), _setter("sensitivity"), "x")))
	content.add_child(MenuKit.row("Aiming sensitivity", MenuKit.slider(0.2, 1.5, 0.05, float(v["ads_sensitivity"]), _setter("ads_sensitivity"), "x")))
	content.add_child(MenuKit.row("Controller look speed", MenuKit.slider(0.2, 3.0, 0.05, float(v["pad_sensitivity"]), _setter("pad_sensitivity"), "x")))
	var sway_modes: PackedStringArray = CameraSway.MODES   # T-220: the flight's camera motion (the Kranich)
	var sway_labels: PackedStringArray = PackedStringArray(Array(sway_modes).map(func(k: Variant) -> String: return str(CameraSway.LABELS.get(str(k), k))))
	content.add_child(MenuKit.row("Camera Sway / Turbulence", MenuKit.options(sway_labels, maxi(0, sway_modes.find(CameraSway.normalize(v.get("camera_sway", "full")))),
		func(i: int) -> void: GLSettings.set_value("camera_sway", sway_modes[i]))))
	content.add_child(MenuKit.help("How much the camera rolls and shakes with the aircraft (the Kranich's banks and turbulence). Off keeps the sky, the sound and the wind; only the camera holds still. Weapon and explosion shake follow Screen shake."))
	content.add_child(MenuKit.switch_row("Invert look (Y)", bool(v["invert_y"]), _setter("invert_y")))
	content.add_child(MenuKit.switch_row("Lean (Z / E)", bool(v.get("lean_enabled", true)), _setter("lean_enabled")))
	content.add_child(MenuKit.section("Rules and practice"))
	content.add_child(MenuKit.switch_row("Classic Rules (no character traits)", bool(v["classic_rules"]), _setter("classic_rules")))
	if not OS.has_feature("web"):   # T-558: the joined start is the desktop's (MenuCharacter.joined_on); the web build's own Solo and host starts keep the separate maps
		var joined_row: HBoxContainer = MenuKit.switch_row("Inn, Kaltenbrunn and Totenhafen as one map", bool(v.get("joined_world", true)), _setter("joined_world"))
		var joined_sw: CheckButton = joined_row.find_child("Switch", true, false) as CheckButton
		if MenuCharacter.classic_session and joined_sw != null:
			joined_sw.disabled = true   # a Play.bat session keeps the separate maps whatever the switch says
		content.add_child(joined_row)
		content.add_child(MenuKit.help("On: Crossroads Inn, Kaltenbrunn and Totenhafen are one joined map. For Kaltenbrunn ride the express from Station Square, south of the Inn, take the freight road, or fly from the airfield. For Totenhafen ride the ropeway from the east edge of the Inn's grounds, or walk the coast road from the churchyard. Off: three separate maps, as before. The Campaign always uses the separate maps. In co-op the host's setting decides. Changes apply when you next start a match from the menu."))
		if MenuCharacter.classic_session:
			content.add_child(MenuKit.help("Started from Play.bat: Solo and co-op use the separate maps in this session."))
	var ht_cur: int = maxi(0, HardTruth.MODES.find(HardTruth.mode_of(v)))
	content.add_child(MenuKit.row("Hard Truth (the fourth-day rule)", MenuKit.options(HardTruth.MODE_LABELS, ht_cur,
		func(i: int) -> void: GLSettings.set_value(HardTruth.SETTING, HardTruth.MODES[i]))))
	content.add_child(MenuKit.help("A teammate who bleeds out rises as one of them four seconds later. Put them down: their kit drops where they fall. They still come back next round. In co-op the host's setting decides."))
	var bs_cur: int = maxi(0, BodyShield.MODES.find(BodyShield.mode_of(v)))   # T-355
	content.add_child(MenuKit.row("Body shield (grab a staggered zombie)", MenuKit.options(BodyShield.MODE_LABELS, bs_cur,
		func(i: int) -> void: GLSettings.set_value(BodyShield.SETTING, BodyShield.MODES[i]))))
	content.add_child(MenuKit.help("Shove (Alt, or LT + R3 on a pad) a zombie to stagger it, then shove again to hold it in front of you: it takes the hits from the front, you fire a pistol one-handed, and shove or G throws it into the others. In co-op the host's setting decides."))
	var fear_levels: PackedStringArray = ["off", "normal", "nightmare"]   # T-419
	var fcur: int = maxi(0, fear_levels.find(str(v.get("fear", "normal"))))
	content.add_child(MenuKit.row("Fear (the Deep)", MenuKit.options(PackedStringArray(["Off", "Normal", "Nightmare"]), fcur,
		func(i: int) -> void: GLSettings.set_value("fear", fear_levels[i]))))
	content.add_child(MenuKit.help("Below the Inn something decides when you have had it too easy. Off: a few ambushes, nothing more. Normal: the power trips, the roof comes in, and they wait for you. Nightmare: more of all of it, and a grab you don't break can put you down. Screen shake and camera motion still scale every jolt. In co-op the host's setting decides."))
	var td_cur: int = maxi(0, Takedowns.MODES.find(Takedowns.mode_of(v)))   # T-361
	content.add_child(MenuKit.row("Takedowns", MenuKit.options(Takedowns.MODE_LABELS, td_cur,
		func(i: int) -> void: GLSettings.set_value(Takedowns.SETTING, Takedowns.MODES[i]))))
	content.add_child(MenuKit.help("A staggered, knocked-down, crippled, held or unaware zombie in reach can be finished with the takedown key (4, or hold melee). Kill again within a moment to chain: x3 heals, x5 reloads your gun, x8 staggers everything near you. Auto: on in Story, off under Classic Rules. In co-op the host's setting decides."))
	var TC: Dictionary = Takedowns.sec("camera")
	var tc_modes: Array = TC.get("modes", ["first_person", "cinematic"]) as Array
	var tc_cur: int = maxi(0, tc_modes.find(str(v.get(str(TC.get("setting", "takedown_camera")), "first_person"))))
	content.add_child(MenuKit.row("Takedown camera", MenuKit.options(PackedStringArray(TC.get("mode_labels", ["First person", "Cinematic (big moves)"]) as Array), tc_cur,
		func(i: int) -> void: GLSettings.set_value(str(TC.get("setting", "takedown_camera")), tc_modes[i]))))
	content.add_child(MenuKit.help("Cinematic cuts to a quick outside angle for the big moves only, and never when a wall is in the way or (online) a threat is behind you."))
	content.add_child(MenuKit.switch_row("Takedown highlight and prompt", bool(v.get("takedown_prompt", true)), _setter("takedown_prompt")))   # T-362
	content.add_child(MenuKit.help("Marks a zombie you can take down (corners round the one the key takes, a small diamond over others in sight) and shows the key over it. Off: no marks, no prompt; the key still works."))
	var egg_cur: int = maxi(0, EggMode.MODES.find(EggMode.mode_of(v)))
	content.add_child(MenuKit.row("Easter Egg Mode (practice)", MenuKit.options(EggMode.MODE_LABELS, egg_cur,
		func(i: int) -> void: GLSettings.set_value(EggMode.SETTING, EggMode.MODES[i]))))
	content.add_child(MenuKit.help("Few Crawlers: a couple of slow crawlers a round. No Zombies: rounds pass on a short clock with none. The egg's own enemies (its bosses, holds and kill counts) still come. Practice only: no XP, challenges, stats, best rounds, unlocks, egg rewards or bank. From the next match."))
	content.add_child(MenuKit.switch_row("Hint mode (show the next objective)", bool(v["hint_mode"]), _setter("hint_mode")))
	var spoil: int = maxi(0, ObjectiveLog.LEVELS.find(ObjectiveLog.level(v.get("objective_spoilers", "hints"))))
	content.add_child(MenuKit.row("Objective spoilers (pause OBJECTIVES tab)", MenuKit.options(ObjectiveLog.LEVEL_NAMES, spoil,
		func(i: int) -> void: GLSettings.set_value("objective_spoilers", ObjectiveLog.LEVELS[i]))))
	content.add_child(MenuKit.section("AI teammates"))
	content.add_child(MenuKit.switch_row("Bot Bonus Perk (each AI teammate gets one random perk)", bool(v.get("bot_bonus_perk", true)), _setter("bot_bonus_perk")))
	var bc: Dictionary = BotConfig.cfg()
	var skill_ids: Array = bc.get("skill_order", ["recruit", "veteran", "elite"])
	var skill_cur: int = maxi(0, skill_ids.find(BotConfig.skill_key(bc, str(v.get("bot_skill", "veteran")))))
	var skill_labels: PackedStringArray = PackedStringArray(skill_ids.map(func(k: Variant) -> String: return str(k).capitalize()))
	content.add_child(MenuKit.row("Bot Skill (AI teammates)", MenuKit.options(skill_labels, skill_cur,
		func(i: int) -> void: GLSettings.set_value("bot_skill", str(skill_ids[i])))))
	var brains: PackedStringArray = BotConfig.AI_BRAIN_CYCLE   # T-217
	var brain_labels: PackedStringArray = PackedStringArray(Array(brains).map(func(k: Variant) -> String: return str(BotConfig.AI_BRAIN_LABELS.get(str(k), k))))
	content.add_child(MenuKit.row("Bot AI (the planning bot's brain)", MenuKit.options(brain_labels, maxi(0, brains.find(BotConfig.brain_setting(v))),
		func(i: int) -> void: BotConfig.set_brain(brains[i]))))
	content.add_child(MenuKit.help("Built-in works on any PC with no download. Small and Large run a local model through Ollama (Small ~3 GB of video memory, Large ~17 GB); CPU only uses no video memory but thinks slower. Auto picks Small, or CPU only on a low-end GPU. Without Ollama every choice falls back to Built-in."))
	var ee_cur: int = maxi(0, BotEECatalog.MODES.find(BotEECatalog.mode_of(v)))
	content.add_child(MenuKit.row("Bot Easter-Egg Help", MenuKit.options(BotEECatalog.MODE_LABELS, ee_cur,
		func(i: int) -> void: GLSettings.set_value(BotEECatalog.SETTING, BotEECatalog.MODES[i]))))
	content.add_child(MenuKit.help("Off: bots never touch easter-egg objects. When Asked: only steps you give them (Objectives tab, a map mark, the ping key). Full Partner: they work open steps alongside you and say what they're doing; the last steps wait for you."))
	content.add_child(MenuKit.section("Homage"))
	content.add_child(MenuKit.switch_row("Homage Bosses (the Cousins, PAUL, THE SLENDER)", bool(v.get("homage_bosses", true)), _setter("homage_bosses")))
	var name_modes: PackedStringArray = ["real", "world"]
	var ncur: int = maxi(0, name_modes.find(str(v.get("homage_names", "real"))))
	content.add_child(MenuKit.row("Homage Names", MenuKit.options(PackedStringArray(["Real", "In-World"]), ncur,
		func(i: int) -> void: GLSettings.set_value("homage_names", name_modes[i]))))
	content.add_child(MenuKit.help("Homage Bosses are tributes to real people. Real shows their first names on the title cards and boss bars; In-World shows only the in-world names. In co-op the host's settings decide."))
	content.add_child(MenuKit.section("Squad"))   # UPDATE 22 (T-304)
	content.add_child(MenuKit.switch_row("Squad feed (medals, revives, downs, doors)", bool(v.get("squad_feed", true)), _setter("squad_feed")))
	content.add_child(MenuKit.switch_row("Squad intro at the match start", bool(v.get("squad_intro", true)), _setter("squad_intro")))
	content.add_child(MenuKit.help("The feed is a few small lines with each player's card at the screen's corner opposite the minimap; off hides it. The intro shows your squad's cards for a few seconds as the match begins (any key skips it) and never delays the first round."))
	content.add_child(MenuKit.switch_row("Save my best moments", bool(v.get("save_moments", true)), _setter("save_moments")))   # UPDATE 32 (T-402)
	content.add_child(MenuKit.help("Saves a picture of each of the match's best moments (a burst of kills, a boss down, a close call) on this PC, without the HUD, and shows them on the After-Action Report. Nothing is sent anywhere. The newest 20 matches are kept."))
	content.add_child(MenuKit.help("Looking for the M1911's finish and its fitted attachment? They moved to Loadout (main menu), where you can see them on the pistol."))
	_feel_rows(v)
	_minimap_rows()


## UPDATE 25 (T-357): the feel preset (how heavy the gun and the body play) and the Developer switch for the tuning panel.
func _feel_rows(v: Dictionary) -> void:
	content.add_child(MenuKit.section("Feel"))
	var names: PackedStringArray = [""]
	var labels: PackedStringArray = ["Default (%s)" % GLFeel.preset_label(GLFeel.default_preset())]
	for n: String in GLFeel.presets():
		names.append(n)
		labels.append(GLFeel.preset_label(n) + ("  (saved)" if GLFeel.is_user_preset(n) else ""))
	var cur: int = maxi(0, names.find(str(v.get("feel_preset", ""))))
	content.add_child(MenuKit.row("Feel preset", MenuKit.options(labels, cur, func(i: int) -> void:
		GLSettings.set_value("feel_preset", names[i])
		if not Net.is_online():
			GLFeel.apply_preset(names[i] if names[i] != "" else GLFeel.default_preset()))))
	content.add_child(MenuKit.help("Heavy: the gun has weight when you turn and strafe; stopping, aiming and shooting stay instant. Classic: the game as it played before. Applies at once; online, the host's preset is the match's. A preset you saved from the tuning panel makes a match a practice match (no progress)."))
	content.add_child(MenuKit.section("Developer"))
	content.add_child(MenuKit.switch_row("Tuning panel (F1 in a match)", bool(v.get("tuning_panel", false)), _setter("tuning_panel")))
	content.add_child(MenuKit.help("Live sliders for the movement, camera and gun numbers, A/B between two presets (hold F2), and your own saved presets. A match where you change a value is a practice match: no progress. Never online, except in a private lobby whose host switched Cheats on."))


## The starting pistol's cosmetic finish and Loadout Pick (UPDATE_04 section 6, M1911Kit): unlocked by lifetime
## M1911 kills. Static so the pause menu's LOADOUT tab can build the same rows into its own container.
static func m1911_rows(into: Control) -> void:
	var kills: int = ProfileSave.weapon_kills(&"m1911")
	into.add_child(MenuKit.section("M1911  (%d kills)" % kills))
	var rows: Array = M1911Kit.finish_rows(kills)
	var names: PackedStringArray = []
	var cur: int = 0
	for i: int in rows.size():
		var r: Dictionary = rows[i]
		names.append(str(r["name"]) if bool(r["unlocked"]) else "%s  (%d kills)" % [str(r["name"]), int(r["kills"])])
		if StringName(str(r["id"])) == M1911Kit.equipped_finish():
			cur = i
	var fin: OptionButton = MenuKit.options(names, cur, func(i: int) -> void: M1911Kit.set_finish(StringName(str(rows[i]["id"]))))
	for i2: int in rows.size():
		fin.set_item_disabled(i2, not bool(rows[i2]["unlocked"]))
	into.add_child(MenuKit.row("Finish", fin))
	var picks: Array = [""] + M1911Kit.pick_choices()
	var pick_names: PackedStringArray = ["None"]
	for c: Variant in M1911Kit.pick_choices():
		var parts: PackedStringArray = str(c).split(":")
		pick_names.append(M1911Kit.option_name(parts[0], parts[1]))
	var pick: OptionButton = MenuKit.options(pick_names, maxi(0, picks.find(M1911Kit.equipped_pick())),
		func(i: int) -> void: M1911Kit.set_loadout_pick(str(picks[i])))
	pick.disabled = not M1911Kit.pick_unlocked(kills)
	into.add_child(MenuKit.row("Loadout Pick" if not pick.disabled else "Loadout Pick  (%d kills)" % M1911Kit.pick_kills(), pick))
	into.add_child(MenuKit.help("Your starting M1911 wears the finish, and the Loadout Pick comes fitted every match. Buy the rest at an Armorer's Bench."))


## Keep the Direct mouse choice across level changes and in-flight cycling.
static func set_jet_level(level: StringName) -> void:
	GLSettings.set_value("jet_assist_level", String(level))
	if level != &"direct":
		GLSettings.set_value("jet_assist", true)


func _controls() -> void:
	content.add_child(MenuKit.section("Movement"))
	var sprint_modes: PackedStringArray = ["hold", "toggle"]
	var scur: int = maxi(0, sprint_modes.find(str(GLSettings.values.get("sprint_mode", "hold"))))
	content.add_child(MenuKit.row("Sprint", MenuKit.options(PackedStringArray(["Hold", "Toggle"]), scur,
		func(i: int) -> void: GLSettings.set_value("sprint_mode", sprint_modes[i]))))
	content.add_child(MenuKit.switch_row("Prone (P, or hold Crouch)", bool(GLSettings.values.get("prone_enabled", true)), _setter("prone_enabled")))
	content.add_child(MenuKit.help("Sprint + Prone is the dolphin dive (on a controller: sprint, then hold B). Off: you never stay prone; a dive still lands on your belly and gets you up by itself."))
	content.add_child(MenuKit.section("Flying (the Ho 229)"))
	var levels: Array[StringName] = JetAssist.LEVELS
	var lcur: int = maxi(0, levels.find(JetAssist.setting()))
	content.add_child(MenuKit.row("Assist level", MenuKit.options(PackedStringArray(["Easy (automatic)", "Assisted (the instructor)", "Direct (manual control)"]), lcur,
		func(i: int) -> void: set_jet_level(levels[i]))))
	content.add_child(MenuKit.help("Easy manages speed, takeoff and level flight for you. Assisted follows your aim while you manage throttle, gear and flaps. Direct follows the mouse without target pull. Use the movement keys for manual control and move the mouse to resume aiming. Press [%s] to switch levels in flight." % GLSettings.binding_label(&"jet_assist_cycle", false)))
	content.add_child(MenuKit.switch_row("Aim help: pull toward a target near the reticle", bool(GLSettings.values.get("jet_aim_pull", true)), _setter("jet_aim_pull")))
	content.add_child(MenuKit.help("Easy and Assisted: when a demon's lead point is close to your aim, the aim drifts gently onto it (a few degrees a second at most). The ring with wings is where the jet is going; the gold cross is where your rounds will meet."))
	var jet_modes: PackedStringArray = ["mouse_aim", "direct"]
	var jcur: int = maxi(0, jet_modes.find(str(GLSettings.values.get("jet_controls", "mouse_aim"))))
	content.add_child(MenuKit.row("Direct mouse steering", MenuKit.options(PackedStringArray(["Aim point", "Mouse as stick"]), jcur,
		func(i: int) -> void: GLSettings.set_value("jet_controls", jet_modes[i]))))
	content.add_child(MenuKit.help("Move the white ring where you want the jet to turn. Hold [%s] to look around without steering. Mouse as stick uses mouse speed for pitch and roll. On a controller, steer with the left stick and look with the right." % GLSettings.binding_label(&"jet_free_look", false)))
	content.add_child(MenuKit.switch_row("Stability assist", bool(GLSettings.values.get("jet_assist", true)), _setter("jet_assist")))
	content.add_child(MenuKit.help("On: the stick stops just short of the stall, small banks level by themselves and the ground crew sets take-off flap. Off: the raw airframe (a hard pull stalls it)."))
	content.add_child(MenuKit.switch_row("Gear up by itself after take-off", bool(GLSettings.values.get("jet_auto_gear", true)), _setter("jet_auto_gear")))
	content.add_child(MenuKit.row("Controller stick curve (jet)", MenuKit.slider(1.0, 2.5, 0.1, float(GLSettings.values.get("jet_pad_curve", 1.6)), _setter("jet_pad_curve"), "x")))
	content.add_child(MenuKit.switch_row("Controller: right stick up / down is the throttle", bool(GLSettings.values.get("jet_pad_throttle_stick", false)), _setter("jet_pad_throttle_stick")))
	content.add_child(MenuKit.switch_row("Lead marker on air targets", bool(GLSettings.values.get("jet_lead_indicator", true)), _setter("jet_lead_indicator")))
	content.add_child(MenuKit.help("A diamond where a round fired now would meet the demon nearest your guns' line: put the gun marker on it. Hold the gunsight key for a zoomed view along the guns. The jet camera's shake and G squeeze follow Camera Sway and Screen Shake; Reduce Motion turns them off."))
	# T-374 (UPDATE 27b): the key strip, ground avoidance, the W/S keys
	var hint_modes: PackedStringArray = ["always", "first", "off"]
	var hcur: int = maxi(0, hint_modes.find(str(GLSettings.values.get("jet_key_hints", "always"))))
	content.add_child(MenuKit.row("Key hints while flying", MenuKit.options(PackedStringArray(["Always", "First flights only", "Off"]), hcur,
		func(i: int) -> void: GLSettings.set_value("jet_key_hints", hint_modes[i]))))
	var gcas_modes: PackedStringArray = ["level", "auto", "warn", "off"]
	var gcur: int = maxi(0, gcas_modes.find(str(GLSettings.values.get("jet_ground_avoid", "level"))))
	content.add_child(MenuKit.row("Ground avoidance", MenuKit.options(PackedStringArray(["By assist level", "Auto pull-up", "Warning only", "Off"]), gcur,
		func(i: int) -> void: GLSettings.set_value("jet_ground_avoid", gcas_modes[i]))))
	content.add_child(MenuKit.help("Auto pull-up: at the last moment before the ground it takes the stick, levels the wings, pulls up and gives full power, then hands the jet back (it stays out of landings and the auto-land). Warning only: PULL UP and a tone, early enough to pull out yourself. Off: nothing, and the instructor no longer lifts your aim off the ground. By assist level: auto on Easy and Assisted, warning on Direct."))
	content.add_child(MenuKit.switch_row("Jet keys: W climbs (S dives)", bool(GLSettings.values.get("jet_keys_w_climbs", false)), _setter("jet_keys_w_climbs")))
	# T-376's fall_cues (a bool once chosen; until then "level": jet_bailout.json cues.default for the assist level)
	var fc: Variant = GLSettings.values.get("fall_cues", "level")
	var fc_on: bool = fc if fc is bool else bool(JetAssist.pick(null, (GLData.table("jet_bailout").get("cues", {}) as Dictionary).get("default", false), false))
	content.add_child(MenuKit.switch_row("Falling: a cue at the screen edge for a dive", fc_on, _setter("fall_cues")))
	content.add_child(MenuKit.help("Under the canopy after you eject, a faint darkening at the edge of the screen on the side a demon dives from. On by default on Easy only, until you choose."))
	content.add_child(MenuKit.help("Select a binding, then press the new key / button. Esc cancels; so does waiting %d seconds (a controller has no Esc)." % int(REBIND_WAIT_S)))
	content.add_child(MenuKit.section("Bindings"))
	_wait_label = MenuKit.label("", 20, MenuKit.GOLD)
	content.add_child(_wait_label)
	var g: GridContainer = GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 4)
	content.add_child(g)
	for head: String in ["Action", "Keyboard / mouse", "Controller"]:
		var hl: Label = MenuKit.label(head, 16, MenuKit.DIM)
		hl.add_theme_font_override("font", MenuKit.spaced(MenuKit.type_font(), 2))
		var hs: StyleBoxEmpty = StyleBoxEmpty.new()
		hs.content_margin_left = MenuKit.ROW_INSET
		hl.add_theme_stylebox_override("normal", hs)
		g.add_child(hl)
	for a: Variant in GLData.table("input_defaults").keys():
		var action: String = str(a)
		if action.begins_with("_"):
			continue
		var al: Label = MenuKit.label(str(ACTION_NAMES.get(action, action)), 19)
		var als: StyleBoxEmpty = StyleBoxEmpty.new()
		als.content_margin_left = MenuKit.ROW_INSET
		al.add_theme_stylebox_override("normal", als)
		al.custom_minimum_size = Vector2(300, 0)
		g.add_child(al)
		var kb: Button = MenuKit.button(GLSettings.binding_label(StringName(action), false), _capture.bind(StringName(action), false), 18)
		kb.custom_minimum_size = Vector2(240, 34)
		g.add_child(kb)
		var pad: Button = MenuKit.button(pad_name(GLSettings.binding_label(StringName(action), true)), _capture.bind(StringName(action), true), 18)
		pad.custom_minimum_size = Vector2(240, 34)
		g.add_child(pad)
	content.add_child(MenuKit.button("Reset all bindings to default", _reset_bindings, 20))


## A controller binding the way the pad's own labels read (pure, unit-tested): LEFT SHOULDER -> LB, TRIGGER RIGHT+
## -> RT, LEFT Y- -> Left stick up, DPAD UP -> D-pad up, LEFT STICK -> L3 (stick click).
const PAD_NAMES: Dictionary = {"LEFT SHOULDER": "LB", "RIGHT SHOULDER": "RB", "LEFT STICK": "L3 (left stick click)",
	"RIGHT STICK": "R3 (right stick click)", "START": "Menu", "BACK": "View", "DPAD UP": "D-pad up",
	"DPAD DOWN": "D-pad down", "DPAD LEFT": "D-pad left", "DPAD RIGHT": "D-pad right",
	"TRIGGER RIGHT+": "RT", "TRIGGER LEFT+": "LT", "LEFT Y-": "Left stick up", "LEFT Y+": "Left stick down",
	"LEFT X-": "Left stick left", "LEFT X+": "Left stick right", "RIGHT Y-": "Right stick up",
	"RIGHT Y+": "Right stick down", "RIGHT X-": "Right stick left", "RIGHT X+": "Right stick right"}


static func pad_name(raw: String) -> String:
	return str(PAD_NAMES.get(raw, raw))


func _capture(action: StringName, pad: bool) -> void:
	_waiting_action = action
	_waiting_pad = pad
	_wait_label.text = "Press a %s for \"%s\"..." % ["controller button" if pad else "key or mouse button", ACTION_NAMES.get(String(action), action)]


func _reset_bindings() -> void:
	GLSettings.reset_bindings()
	rebuild()


## T-264: a controller cannot press Esc, and while a controller binding is awaited every button is a candidate:
## the wait ends by itself after REBIND_WAIT_S; while a keyboard binding is awaited, pad B cancels too.
const REBIND_WAIT_S: float = 6.0
var _wait_started_ms: int = 0
var _wait_seen: StringName = &""


func _process(delta: float) -> void:
	super._process(delta)
	if _waiting_action == &"":
		_wait_seen = &""
		return
	if _wait_seen != _waiting_action:
		_wait_seen = _waiting_action
		_wait_started_ms = Time.get_ticks_msec()
	elif Time.get_ticks_msec() - _wait_started_ms > int(REBIND_WAIT_S * 1000.0):
		_waiting_action = &""
		if is_instance_valid(_wait_label):
			_wait_label.text = "Cancelled."


func _input(event: InputEvent) -> void:
	if _waiting_action == &"":
		return
	var pad_b: bool = not _waiting_pad and event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == JOY_BUTTON_B
	if (event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_ESCAPE and event.is_pressed()) or (pad_b and event.is_pressed()):
		_waiting_action = &""
		_wait_label.text = "Cancelled."
		get_viewport().set_input_as_handled()
		return
	if not event.is_pressed() or event.is_echo():
		return
	var is_pad: bool = event is InputEventJoypadButton or event is InputEventJoypadMotion
	var is_kb: bool = event is InputEventKey or event is InputEventMouseButton
	if (_waiting_pad and not is_pad) or (not _waiting_pad and not is_kb):
		return
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) < 0.6:
		return
	get_viewport().set_input_as_handled()
	GLSettings.rebind(_waiting_action, event)
	_waiting_action = &""
	rebuild.call_deferred()


func _audio() -> void:
	var v: Dictionary = GLSettings.values
	content.add_child(MenuKit.section("Volume"))
	for pair: Array in [["Master", "vol_master"], ["Music", "vol_music"], ["Sound effects", "vol_sfx"], ["Voices", "vol_vo"], ["Perk jingles", "vol_jingles"], ["Ambience", "vol_ambience"]]:
		content.add_child(MenuKit.row(str(pair[0]), MenuKit.slider(0.0, 1.0, 0.05, float(v[pair[1]]), _setter(str(pair[1])))))
	content.add_child(MenuKit.section("Voices"))
	content.add_child(MenuKit.switch_row("Room acoustics", bool(v.get("vo_room_acoustics", true)), _setter("vo_room_acoustics")))   # T-205
	content.add_child(MenuKit.help("Voices carry a little of the room they are spoken in: the inn, a cellar, a mine, a plane. Off: every voice dry."))
	_voice_chat()


## T-564: talking with the squad in co-op.
func _voice_chat() -> void:
	var v: Dictionary = GLSettings.values
	content.add_child(MenuKit.section("Voice chat (co-op)"))
	content.add_child(MenuKit.row("Voice chat", MenuKit.options(VoiceChat.MODE_NAMES, maxi(0, VoiceChat.MODES.find(VoiceChat.mode())),
		func(i: int) -> void: GLSettings.set_value("voice_chat", VoiceChat.MODES[i]))))
	var key: String = GLSettings.binding_label(VoiceChat.ACTION, false)
	content.add_child(MenuKit.help("Push to talk: your squad hears you while you hold [%s]. Open mic: they hear you whenever you speak, and [%s] mutes you; wear headphones. Change the key in Controls. Nothing is recorded." % [key, key]))
	content.add_child(MenuKit.switch_row("Talk with everyone in public lobbies", bool(v.get("voice_public", false)), _setter("voice_public")))
	content.add_child(MenuKit.help("Off: in a public lobby you only talk with people on your Friends list. In private lobbies and LAN games everyone can talk. You can mute anyone in the lobby or the pause menu."))
	content.add_child(MenuKit.row("Squad volume", MenuKit.slider(0.0, 1.0, 0.05, float(v["vol_voice_chat"]), _setter("vol_voice_chat"))))
	var devices: PackedStringArray = AudioServer.get_input_device_list()
	content.add_child(MenuKit.row("Microphone", MenuKit.options(devices, maxi(0, devices.find(str(v["voice_device"]))),
		func(i: int) -> void: GLSettings.set_value("voice_device", devices[i]))))
	content.add_child(MenuKit.row("Microphone level", MenuKit.slider(0.5, 4.0, 0.1, float(v["voice_mic_gain"]), _setter("voice_mic_gain"), "x")))
	content.add_child(MenuKit.row("Open mic sensitivity", MenuKit.slider(0.0, 1.0, 0.05, float(v["voice_sensitivity"]), _setter("voice_sensitivity"))))
	var line: MarginContainer = MenuKit.help("Records four seconds and plays them back to you. Nothing is sent.")
	var says: Label = line.find_children("*", "Label", true, false)[0] as Label
	content.add_child(MenuKit.button("Test my microphone", VoiceChat.start_test, 20))
	content.add_child(line)
	VoiceChat.test_changed.connect(says.set_text)
	line.tree_exiting.connect(VoiceChat.stop_test)


func _video() -> void:
	_graphics()
	content.add_child(MenuKit.section("The look"))
	content.add_child(MenuKit.switch_row("Film grain", bool(GLSettings.values.get("film_grain", true)), _setter("film_grain")))
	# T-208: the rest of the post stack, piece by piece (LookPost); Volumetric fog is the quality row above
	content.add_child(MenuKit.switch_row("Vignette", bool(GLSettings.values.get("post_vignette", true)), _setter("post_vignette")))
	content.add_child(MenuKit.switch_row("Lens softness at the edges", bool(GLSettings.values.get("post_edge_soft", true)), _setter("post_edge_soft")))
	content.add_child(MenuKit.switch_row("Chromatic aberration (frame edge)", bool(GLSettings.values.get("post_ca", true)), _setter("post_ca")))
	content.add_child(MenuKit.section("Effects"))
	var gore_levels: PackedStringArray = ["off", "low", "full"]
	var gcur: int = maxi(0, gore_levels.find(str(GLSettings.values.get("gore", "full"))))
	content.add_child(MenuKit.row("Gore", MenuKit.options(PackedStringArray(["Off", "Low", "Full"]), gcur,
		func(i: int) -> void: GLSettings.set_value("gore", gore_levels[i]))))
	content.add_child(MenuKit.help("Off: no dismemberment or blood (the Nachtglas shatter stays). Low: limbs come off, no spray. Full: everything."))
	var vfx_levels: PackedStringArray = ["low", "medium", "high"]
	var vcur: int = maxi(0, vfx_levels.find(str(GLSettings.values.get("vfx_quality", "high"))))
	content.add_child(MenuKit.row("VFX quality", MenuKit.options(PackedStringArray(["Low", "Medium", "High"]), vcur,
		func(i: int) -> void: GLSettings.set_value("vfx_quality", vfx_levels[i]))))
	content.add_child(MenuKit.help("Muzzle flashes, casings, impact debris, snow and dust: how many at once. Low keeps the flashes and the Nachtglas sparks."))
	content.add_child(MenuKit.section("Screen"))
	var aspects: PackedStringArray = ["keep", "fill"]   # T-100: ultrawide
	var acur: int = maxi(0, aspects.find(str(GLSettings.values.get("aspect", "fill"))))
	content.add_child(MenuKit.row("Aspect", MenuKit.options(PackedStringArray(["Keep 16:9", "Fill screen"]), acur,
		func(i: int) -> void: GLSettings.set_value("aspect", aspects[i]))))
	content.add_child(MenuKit.help("Fill screen uses the whole of a 21:9 or 32:9 monitor (the HUD keeps to its edges); Keep 16:9 shows black bars at the sides."))
	var fs: bool = DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	# T-264: the switch writes the shared window mode (core Settings), so it is kept for the next launch and the
	# hub's own settings page shows the same thing (before, the next start put the window back)
	content.add_child(MenuKit.switch_row("Fullscreen", fs, func(on: bool) -> void:
		Settings.set_value("windowMode", "borderless" if on else "windowed")
		GLSettings.apply_frame_cap()))


## T-133: the graphics block. A preset fills in every setting below it; change any one and the preset reads Custom.
func _graphics() -> void:
	var g: Node = GLSettings
	content.add_child(MenuKit.section("Graphics"))
	var order: PackedStringArray = GLSettings.preset_order(GLSettings.is_compat())   # T-139: + "Browser" on the web
	var names: PackedStringArray = []
	for pn: String in order:   # T-264: the labels follow the order (Handheld joined the desktop presets)
		names.append(str(GLSettings.PRESET_LABELS.get(pn, pn.capitalize())))
	names.append("Custom")
	var now: String = GLSettings.matching_preset(_gfx_values())
	var pi: int = order.find(now)
	if bool(GLSettings.values.get("graphics_custom", false)):
		pi = order.size()
	var selector := MenuKit.options(names, pi if pi >= 0 else order.size(), func(i: int) -> void:
		GLSettings.set_preset(order[i] if i < order.size() else "custom")
		rebuild())
	# Keep the preset label current during slider drags without rebuilding the form or losing focus.
	GLSettings.graphics_edited.connect(selector.select.bind(order.size()))
	content.add_child(MenuKit.row("Graphics preset", selector))
	content.add_child(MenuKit.help(detected_line()))
	content.add_child(MenuKit.help("Performance uses 60% render scale, fewer effects and animated deaths. Handheld keeps native 800p. Custom lets you fine-tune your current settings."))
	_choice("Anti-aliasing", "gfx_aa", GLSettings.AA_MODES, ["Off", "FXAA (cheap, soft)", "SMAA (sharp)", "MSAA 2x", "MSAA 4x", "MSAA 8x", "TAA (smoothest, softer in motion)", "MSAA 4x + TAA (best)"])
	content.add_child(MenuKit.row("Render scale", MenuKit.slider(50, 100, 5, float(g.call("gfx", "gfx_scale")) * 100.0, func(v: float) -> void:
		GLSettings.set_value("gfx_scale", v / 100.0), "%d%%")))
	# T-264: the 3D picture's height limit (Retina, 4K and 5K panels): not part of a preset, so a preset keeps it
	var lines: PackedInt32Array = GLSettings.MAX_LINES_STEPS
	var line_names: PackedStringArray = []
	for ln: int in lines:
		line_names.append("Off" if ln == 0 else "%d lines" % ln)
	content.add_child(MenuKit.row("3D resolution limit", MenuKit.options(line_names, maxi(0, lines.find(int(GLSettings.values.get("gfx_max_lines", 0)))),
		func(i: int) -> void: GLSettings.set_value("gfx_max_lines", lines[i]))))
	content.add_child(MenuKit.help("On a very sharp screen (a Retina laptop, 4K, 5K) the 3D picture is drawn at most this high and upscaled; menus and the HUD stay at full sharpness. Lower it if the frame rate drops in fullscreen."))
	_choice("Upscaler", "gfx_upscaler", GLSettings.UPSCALERS, ["Bilinear", "AMD FSR 1", "AMD FSR 2 (also anti-aliases)"])
	content.add_child(MenuKit.row("Sharpening (FSR)", MenuKit.slider(0.0, 2.0, 0.1, 2.0 - float(GLSettings.values.get("gfx_sharpness", 0.4)), func(v: float) -> void:
		GLSettings.set_value("gfx_sharpness", 2.0 - v))))
	_choice("Shadows", "gfx_shadows", PackedStringArray(["low", "medium", "high", "ultra"]), ["Low", "Medium", "High", "Ultra"])
	_choice("Ambient occlusion", "gfx_ao", PackedStringArray(["off", "low", "medium", "high", "ultra"]), ["Off", "Low", "Medium", "High", "Ultra"])
	content.add_child(MenuKit.switch_row("Global illumination (bounce light)", bool(g.call("gfx", "gfx_gi")), _setter("gfx_gi")))
	content.add_child(MenuKit.switch_row("Indirect light (SSIL)", bool(g.call("gfx", "gfx_ssil")), _setter("gfx_ssil")))
	content.add_child(MenuKit.switch_row("Reflections (SSR)", bool(g.call("gfx", "gfx_ssr")), _setter("gfx_ssr")))
	_choice("Far battles", "far_battles", PackedStringArray(["off", "reduced", "full"]), ["Off", "Reduced", "Full"])
	_choice("Volumetric fog", "gfx_fog", PackedStringArray(["off", "low", "high", "ultra"]), ["Off", "Low", "High", "Ultra"])
	_choice("Level of detail", "gfx_lod", PackedStringArray(["low", "medium", "high", "ultra"]), ["Low", "Medium", "High", "Ultra"])
	_choice("Texture quality", "gfx_texture", PackedStringArray(["low", "medium", "high", "ultra"]), ["Low", "Medium", "High", "Ultra"])
	_choice("View distance", "gfx_view", PackedStringArray(["low", "medium", "high", "ultra"]), ["Near", "Medium", "Far", "Extra far"])
	content.add_child(MenuKit.help("View distance controls small details and lights. Shadow quality also controls shadow distance."))
	_budget_slider("Ragdoll limit", "gfx_ragdolls", 0, 6, 1)
	_budget_slider("Impact decals per surface", "gfx_decals", 8, 96, 8)
	_budget_slider("Full animation distance (m)", "gfx_anim_distance", 6, 36, 2)
	content.add_child(MenuKit.row("Brightness", MenuKit.slider(0.7, 1.4, 0.05, float(GLSettings.values.get("brightness", 1.0)), _setter("brightness"), "x")))
	# T-337: night visibility beside the brightness: lifts only the darkest values, only at night
	var nv_ids: PackedStringArray = GLSettings.NIGHT_VISIBILITY
	content.add_child(MenuKit.row("Night visibility", MenuKit.options(PackedStringArray(["Off", "Low", "High"]),
		maxi(0, nv_ids.find(str(GLSettings.values.get("night_visibility", "low")))), func(i: int) -> void: GLSettings.set_value("night_visibility", nv_ids[i]))))
	content.add_child(MenuKit.help("At night the darkest parts of the picture are lifted a little, so the ground, the walls and the dead stay readable on a dim screen. Lamps, fire and the daylight are left alone. Off shows the night as it was lit."))
	content.add_child(MenuKit.switch_row("Smooth motion (high-refresh screens)", bool(GLSettings.values.get("smooth_motion", true)), _setter("smooth_motion")))
	content.add_child(MenuKit.help("The camera and the gun move every frame instead of 60 times a second: on a 144 or 240 Hz screen aiming and strafing stop looking steppy. On by default."))
	content.add_child(MenuKit.switch_row("Smooth zombies (high-refresh screens)", bool(GLSettings.values.get("zombie_smooth", true)), _setter("zombie_smooth")))
	content.add_child(MenuKit.help("Nearby zombies are drawn between their 60 Hz steps. Costs a little CPU with many on screen; turn it off on a slow laptop."))
	content.add_child(MenuKit.section("Frame rate"))
	content.add_child(MenuKit.switch_row("V-Sync", bool(Settings.values.get("vsync", true)), func(on: bool) -> void:
		Settings.set_value("vsync", on)
		GLSettings.apply_frame_cap()))
	var caps := GLSettings.FRAME_CAPS
	var cap_names := PackedStringArray()
	for limit: int in caps:
		cap_names.append("Game default" if limit < 0 else ("Off" if limit == 0 else str(limit)))
	var ccur := maxi(0, caps.find(int(GLSettings.values.get("gfx_fps", -1))))
	content.add_child(MenuKit.row("Frame cap", MenuKit.options(cap_names, ccur,
		func(i: int) -> void: GLSettings.set_value("gfx_fps", caps[i]))))
	content.add_child(MenuKit.help("With V-Sync on the game runs at your screen's refresh rate. V-Sync off with a frame cap at your refresh rate gives the least input lag."))


## T-144: what the first-launch auto-detect picked for this machine (GLSettings.auto_detect_preset, contract C4),
## or the renderer and adapter when that is not in this build.
static func detected_line() -> String:
	var gs: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GLSettings")
	var adapter: String = RenderingServer.get_video_adapter_name()
	var renderer: String = RenderingServer.get_current_rendering_method()   # what is running (a --rendering-driver flag can differ from the project)
	if gs != null and gs.has_method("auto_detect_preset"):
		var pick: String = str(gs.call("auto_detect_preset"))
		return "Auto-detect suggests %s for this machine (%s, %s)." % [pick.capitalize(), adapter if adapter != "" else "unknown GPU", renderer]
	return "Detected: %s on the %s renderer%s." % [adapter if adapter != "" else "an unknown GPU", renderer,
		" (browser: the web profile applies)" if OS.has_feature("web") else ""]


func _gfx_values() -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in (GLSettings.PRESETS["high"] as Dictionary).keys():
		out[str(k)] = GLSettings.gfx(str(k))
	return out


## One individual graphics option (ids from GLSettings, labels shown); changing it makes the preset Custom.
func _choice(label: String, key: String, ids: PackedStringArray, labels: Array) -> void:
	var cur: int = maxi(0, ids.find(str(GLSettings.gfx(key))))
	content.add_child(MenuKit.row(label, MenuKit.options(PackedStringArray(labels), cur, func(i: int) -> void:
		GLSettings.set_value(key, ids[i])
		rebuild())))


func _budget_slider(title: String, key: String, lo: int, hi: int, step: int) -> void:
	content.add_child(MenuKit.row(title, MenuKit.slider(lo, hi, step, float(GLSettings.gfx(key)),
		func(v: float) -> void: GLSettings.set_value(key, int(v)), "%d")))


func _access() -> void:
	content.add_child(MenuKit.section("Colour"))
	var modes: PackedStringArray = GLSettings.COLORBLIND_MODES
	var cur: int = maxi(0, modes.find(str(GLSettings.values.get("colorblind", "off"))))
	content.add_child(MenuKit.row("Colorblind mode", MenuKit.options(PackedStringArray(["Off", "Protanopia", "Deuteranopia", "Tritanopia"]), cur,
		func(i: int) -> void: GLSettings.set_value("colorblind", modes[i]))))
	content.add_child(MenuKit.section("Text"))   # T-264
	var floors: PackedInt32Array = GLSettings.TEXT_FLOORS
	content.add_child(MenuKit.row("Small text", MenuKit.options(PackedStringArray(["As designed", "Larger (small screens)", "Largest"]),
		maxi(0, floors.find(int(GLSettings.values.get("ui_text_floor", 0)))), func(i: int) -> void: GLSettings.set_value("ui_text_floor", floors[i]))))
	content.add_child(MenuKit.help("Raises the smallest print in the menus and the HUD (hints, captions, map notes) for a small or distant screen. Applies to each screen the next time it opens."))
	content.add_child(MenuKit.section("Subtitles"))
	content.add_child(MenuKit.switch_row("Subtitles", bool(GLSettings.values.get("subtitles", true)), _setter("subtitles")))
	var sizes: PackedStringArray = SUBTITLE_SIZES   # T-218 (gravelight/ui/subtitles.gd reads both)
	content.add_child(MenuKit.row("Subtitle size", MenuKit.options(PackedStringArray(["Normal", "Large", "Largest"]),
		maxi(0, sizes.find(str(GLSettings.values.get("subtitle_size", "normal")))), func(i: int) -> void: GLSettings.set_value("subtitle_size", sizes[i]))))
	var backs: PackedStringArray = SUBTITLE_BACKS
	content.add_child(MenuKit.row("Subtitle background", MenuKit.options(PackedStringArray(["Off", "Light", "Dark"]),
		maxi(0, backs.find(str(GLSettings.values.get("subtitle_back", "off")))), func(i: int) -> void: GLSettings.set_value("subtitle_back", backs[i]))))
	content.add_child(MenuKit.help("A dark band behind the words keeps them readable on snow and in bright rooms. Both apply from the next line."))
	content.add_child(MenuKit.section("Combat feedback"))
	content.add_child(MenuKit.switch_row("Hit and kill sounds", bool(GLSettings.values.get("hit_sounds", true)), _setter("hit_sounds")))
	content.add_child(MenuKit.switch_row("Impact effects", bool(GLSettings.values.get("impact_effects", true)), _setter("impact_effects")))
	content.add_child(MenuKit.help("Adds motion to hit markers and Scrip, a soft light change between rounds and dirt near explosions. Blood requires full gore."))
	content.add_child(MenuKit.section("Motion"))   # T-267
	content.add_child(MenuKit.switch_row("Reduce motion", bool(GLSettings.values.get("reduce_motion", false)), _setter("reduce_motion")))
	content.add_child(MenuKit.help("Menus fade, previews hold still and combat feedback stays steady."))
	content.add_child(MenuKit.switch_row("Head bob", bool(GLSettings.values.get("head_bob", true)), _setter("head_bob")))
	content.add_child(MenuKit.help("Follow your footsteps while moving. Reduce camera motion also turns this off."))
	content.add_child(MenuKit.switch_row("Reduce camera motion", bool(GLSettings.values.get("reduce_camera_motion", false)), _setter("reduce_camera_motion")))   # T-352
	content.add_child(MenuKit.help("In a match: no head bob, no camera roll when you strafe, slide, mantle, wall-run or get hit, and no dip when you land. Screen shake has its own slider."))


# ================================================================== Profile (UPDATE 22, T-298)

## Settings > Profile: what happened at load (a damaged file and the backup used), Export (one file to
## user://exports/, its path shown), Import (a path, or the newest export in one click; checked, summarized, and
## confirmed in-game before anything is overwritten; the current profile is kept first).
func _profile() -> void:
	content.add_child(MenuKit.section("Your profile"))
	content.add_child(MenuKit.help("Saved at %s. The last %d good saves are kept next to it as backups (.bak1 to .bak%d); if the profile file is ever damaged, the game loads the newest backup that works." % [
		ProjectSettings.globalize_path(ProfileSave.path), ProfileSave.BACKUPS, ProfileSave.BACKUPS]))
	if ProfileSave.load_note != "":
		var ln: Label = MenuKit.para(ProfileSave.load_note, 20, MenuKit.GOLD)
		ln.name = "LoadNote"
		content.add_child(ln)
	content.add_child(MenuKit.section("Export"))
	content.add_child(MenuKit.help("Writes your whole profile (rank, prestige, unlocks, stats, Loadout, cosmetics) to one file you can copy to another PC."))
	var ex: Button = MenuKit.button("Export profile", _export_profile, 22, "ui_confirm")
	ex.name = "ExportProfile"
	content.add_child(ex)
	content.add_child(MenuKit.section("Import"))
	content.add_child(MenuKit.help("Type the path of a profile file (an export, or a copied gravelight_profile.json), or use the newest file in the exports folder. Nothing changes until you confirm."))
	_import_field = LineEdit.new()
	_import_field.name = "ImportPath"
	_import_field.text = _import_path
	_import_field.placeholder_text = ProjectSettings.globalize_path(ProfileSave.EXPORT_DIR) + "gravelight_profile_....json"
	_import_field.add_theme_font_override("font", MenuKit.mono_font())
	_import_field.add_theme_font_size_override("font_size", 18)
	_import_field.custom_minimum_size = Vector2(480, 42)
	_import_field.focus_mode = Control.FOCUS_ALL
	_import_field.text_changed.connect(func(t: String) -> void: _import_path = t)
	content.add_child(MenuKit.row("Profile file", _import_field, 220.0))
	var newest: String = ProfileSave.newest_export()
	var nb: Button = MenuKit.button("Use the newest export" + ("  (%s)" % newest.get_file() if newest != "" else "  (none yet)"), _use_newest_export, 20)
	nb.name = "UseNewestExport"
	nb.disabled = newest == ""
	content.add_child(nb)
	var chk: Button = MenuKit.button("Check this file", _check_import, 22)
	chk.name = "CheckImport"
	content.add_child(chk)
	if not _import_pending.is_empty():
		var sm: Dictionary = _import_pending.get("summary", {})
		var exported: String = str(_import_pending.get("exported", ""))
		content.add_child(MenuKit.section("Replace your profile?"))
		content.add_child(MenuKit.para("This file holds rank %d, prestige %d, %d matches played, %d kills%s." % [int(sm.get("rank", 1)),
			int(sm.get("prestige", 0)), int(sm.get("matches", 0)), int(sm.get("kills", 0)),
			(" (exported %s)" % exported) if exported != "" else ""], 20))
		content.add_child(MenuKit.para("Your current profile: rank %d, prestige %d, %d matches. It is saved first and kept as %s, so you can import it back." % [
			ProfileSave.rank(), ProfileSave.prestige(), int((ProfileSave.profile.get("stats", {}) as Dictionary).get("matches", 0)),
			(ProfileSave.path + ".pre_import").get_file()], 18, MenuKit.DIM))
		var yes: Button = MenuKit.button("Replace my profile with this one", _confirm_import, 22, "ui_confirm")
		yes.name = "ConfirmImport"
		content.add_child(yes)
		var no: Button = MenuKit.button("Cancel", _cancel_import, 20, "ui_back")
		no.name = "CancelImport"
		content.add_child(no)
		focus_target = no   # a stray press of A never overwrites a profile
	if _profile_status != "":
		var st: Label = MenuKit.para(_profile_status, 20, MenuKit.GOLD)
		st.name = "ProfileStatus"
		content.add_child(st)


func _export_profile() -> void:
	var out: String = ProfileSave.export_profile()
	_import_pending = {}
	_profile_status = ("Exported to %s" % ProjectSettings.globalize_path(out)) if out != "" else "Couldn't write the export file."
	rebuild(true)


func _use_newest_export() -> void:
	var newest: String = ProfileSave.newest_export()
	if newest == "":
		return
	_import_path = ProjectSettings.globalize_path(newest)
	_check_import()


## Checks the typed file (ProfileSave.read_import) and, when it is good, shows the summary and the confirm buttons.
func _check_import() -> void:
	if GameState.phase != GameState.Phase.MENU or Net.in_match:
		_import_pending = {}
		_profile_status = "Import from the main menu: a match in progress would lose what it earned."
		rebuild(true)
		return
	var r: Dictionary = ProfileSave.read_import(_import_path)
	if bool(r.get("ok", false)):
		_import_pending = r
		_profile_status = ""
	else:
		_import_pending = {}
		_profile_status = str(r.get("error", "That file can't be imported."))
	rebuild(true)


func _confirm_import() -> void:
	if _import_pending.is_empty():
		return
	var ok: bool = ProfileSave.import_profile(_import_pending.get("profile", {}))
	_import_pending = {}
	if ok:
		_profile_status = "Profile imported: rank %d, prestige %d. Your old one is kept as %s." % [ProfileSave.rank(), ProfileSave.prestige(),
			(ProfileSave.path + ".pre_import").get_file()]
	else:
		_profile_status = "The import failed; your profile is unchanged."
	rebuild()


func _cancel_import() -> void:
	_import_pending = {}
	_profile_status = "Import cancelled; nothing changed."
	rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if _waiting_action != &"":
		return
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var kc: Key = (event as InputEventKey).physical_keycode
		if kc == KEY_Q or kc == KEY_E:
			_set_tab(_tab + (1 if kc == KEY_E else -1))
			get_viewport().set_input_as_handled()
			return
	if event is InputEventJoypadButton and event.is_pressed():
		var jb: InputEventJoypadButton = event as InputEventJoypadButton
		if jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
			_set_tab(_tab - 1)
			return
		if jb.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			_set_tab(_tab + 1)
			return
	super._unhandled_input(event)


## The minimap (Update 04 section 2, DECISIONS T-065): Classic HUD turns it off; the rest shapes it.
func _minimap_rows() -> void:
	var v: Dictionary = GLSettings.values
	content.add_child(MenuKit.section("Weapon bar"))   # UPDATE 25 (T-356)
	var wbars: PackedStringArray = ["top", "corner", "off"]
	content.add_child(MenuKit.row("Weapon readout", MenuKit.options(PackedStringArray(["Top bar", "Classic corner", "Off"]), maxi(0, wbars.find(str(v.get("weapon_bar", "top")))),
		func(i: int) -> void: GLSettings.set_value("weapon_bar", wbars[i]))))
	content.add_child(MenuKit.help("Top bar: your guns as pictures across the top (ammo, Crucible tier, knife, grenades). Classic corner: the name and ammo bottom right. Off: neither shows; Scrip and the rest stay."))
	content.add_child(MenuKit.section("Minimap"))
	content.add_child(MenuKit.switch_row("Classic HUD (no minimap)", bool(v.get("classic_hud", false)), _setter("classic_hud")))
	content.add_child(MenuKit.switch_row("Minimap turns with you (off: north up)", bool(v.get("minimap_rotate", true)), _setter("minimap_rotate")))
	content.add_child(MenuKit.row("Minimap zoom", MenuKit.options(PackedStringArray(["Close", "Medium", "Far"]), clampi(int(v.get("minimap_zoom", 1)), 0, 2),
		func(i: int) -> void: GLSettings.set_value("minimap_zoom", i))))
	content.add_child(MenuKit.row("Minimap size", MenuKit.slider(0.7, 1.5, 0.05, float(v.get("minimap_size", 1.0)), _setter("minimap_size"), "x")))
	content.add_child(MenuKit.row("Minimap opacity", MenuKit.slider(0.3, 1.0, 0.05, float(v.get("minimap_opacity", 0.92)), _setter("minimap_opacity"), "pct")))
	content.add_child(MenuKit.row("Minimap icon size", MenuKit.slider(0.7, 1.8, 0.05, float(v.get("minimap_icon_scale", 1.0)), _setter("minimap_icon_scale"), "x")))
	var corners: PackedStringArray = ["tl", "tr"]
	content.add_child(MenuKit.row("Minimap corner", MenuKit.options(PackedStringArray(["Top left", "Top right"]), maxi(0, corners.find(str(v.get("minimap_position", "tl")))),
		func(i: int) -> void: GLSettings.set_value("minimap_position", corners[i]))))
	var shapes: PackedStringArray = ["circle", "square"]
	content.add_child(MenuKit.row("Minimap shape", MenuKit.options(PackedStringArray(["Circle", "Rounded square"]), maxi(0, shapes.find(str(v.get("minimap_shape", "circle")))),
		func(i: int) -> void: GLSettings.set_value("minimap_shape", shapes[i]))))
	var zmodes: PackedStringArray = ["off", "firing", "always"]
	content.add_child(MenuKit.row("Show nearby zombies", MenuKit.options(PackedStringArray(["Off", "Firing only", "Always"]), maxi(0, zmodes.find(str(v.get("minimap_zombies", "firing")))),
		func(i: int) -> void: GLSettings.set_value("minimap_zombies", zmodes[i]))))
	var fmodes: PackedStringArray = ["visit", "always"]
	content.add_child(MenuKit.row("Map areas", MenuKit.options(PackedStringArray(["Reveal as you go", "Always visible"]), maxi(0, fmodes.find(str(v.get("minimap_fog", "visit")))),
		func(i: int) -> void: GLSettings.set_value("minimap_fog", fmodes[i]))))
	content.add_child(MenuKit.switch_row("Colourblind-safe map icons (letters on the shapes)", bool(v.get("minimap_cb_shapes", false)), _setter("minimap_cb_shapes")))
	content.add_child(MenuKit.help("Firing only: an unsuppressed shot shows the zombies near the shooter for a second. Always: zombies near you are always on the minimap. The minimap zoom key (N / D-pad left) cycles the zoom in a match."))
