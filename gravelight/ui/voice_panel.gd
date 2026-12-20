class_name VoicePanel
extends VBoxContainer
## T-564: voice chat in the pause menu of an online match: how to talk, the mode, and a switch per squadmate.

var _seats: String = "?"
var _hint: Label = null
var _list: VBoxContainer = null


func _ready() -> void:
	name = "VoicePanel"
	add_theme_constant_override("separation", 8)
	add_child(HSeparator.new())
	add_child(MenuKit.label("Voice chat", 18, MenuKit.PAPER, true))
	add_child(MenuKit.row("Voice chat", MenuKit.options(VoiceChat.MODE_NAMES, maxi(0, VoiceChat.MODES.find(VoiceChat.mode())),
		func(i: int) -> void: GLSettings.set_value("voice_chat", VoiceChat.MODES[i])), 260.0))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	add_child(_list)
	_hint = MenuKit.label("", 16, MenuKit.DIM)
	add_child(_hint)
	VoiceChat.changed.connect(_refresh)
	Net.roster_changed.connect(_refresh)
	_refresh()


## The switches are built again only when the players change, so a controller keeps its focus.
func _refresh() -> void:
	_hint.text = VoiceChat.hint()
	var others: Array = Net.human_pids().filter(VoiceChat.is_other_human) if Net.is_online() else []
	var seats: String = str(others.map(func(p: int) -> String: return "%d %s" % [p, Net.player_name(p)]))
	if seats == _seats:
		for pid: int in others:
			(_list.get_node("Hear%d" % pid) as CheckButton).set_pressed_no_signal(not VoiceChat.is_muted(pid))
		return
	_seats = seats
	for c: Node in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	for pid: int in others:
		var sw: CheckButton = MenuKit.check("Hear %s" % Net.player_name(pid), not VoiceChat.is_muted(pid),
			func(on: bool) -> void: VoiceChat.set_muted(pid, not on))
		sw.name = "Hear%d" % pid
		_list.add_child(sw)
