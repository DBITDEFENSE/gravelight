class_name CancelSign
extends Node3D
## The transmitter status board above the blast door. The scene serializes
## the labels from map04d.json so the door and the sign share one count.

@export var text: String = "SENDER  3/3"
@export var stages: Array = []
var stage: int = 0
var _display: Label3D
var _lamp: OmniLight3D


static func stage_text(stages_list: Array, dark_count: int) -> String:
	if stages_list.is_empty():
		return ""
	return str(stages_list[clampi(dark_count, 0, stages_list.size() - 1)])


func _ready() -> void:
	add_to_group(&"cancel_sign")
	Props.obox(self, Vector3(0, 0, -0.14), Vector3(12.2, 2.18, 0.24), "steel")
	Props.obox(self, Vector3(0, 0, -0.04), Vector3(11.88, 1.91, 0.07), "machine_grey")
	_display = Label3D.new()
	_display.font = MenuKit.stamp_font()
	_display.font_size = 128
	_display.pixel_size = 0.010
	_display.outline_size = 6
	_display.outline_modulate = Color(0.09, 0.06, 0.03)
	add_child(_display)
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0, -0.5, 1.5)
	_lamp.light_energy = 1.8
	_lamp.omni_range = 12.0
	add_child(_lamp)
	set_stage(0)


func set_stage(dark_count: int) -> void:
	stage = dark_count
	_display.text = text if stages.is_empty() else stage_text(stages, stage)
	var color := Color(0.62, 0.94, 0.65) if stage == 3 else Color(1, 0.76, 0.38)
	_display.modulate = color
	_lamp.light_color = color


func lights_out() -> void:
	_display.modulate = Color(0.15, 0.15, 0.14)
	_lamp.light_energy = 0.0
