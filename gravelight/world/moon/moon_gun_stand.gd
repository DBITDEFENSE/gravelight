class_name MoonGunStand
extends WallBuy
## T-624: a Moon gun where it belongs, for sale as a wall's is (WallBuy's own rules: the price, half of it for ammo): the
## MOON SICKLE stuck in a boulder beside Hauptmann Voss's grave, the FROST FAN on its rack at the ice works. No chalk and
## no board: the thing itself, a lamp and its name. Local -Z is the buyer's side.

@export var look: String = "rack"


func build_greybox() -> void:
	var g: Node3D = Props.group(self, "Visual", Vector3.ZERO)
	var gun: Node3D = WeaponModels.build(weapon_id, false, &"", {}, true)
	var col: Color = Color(0.75, 0.82, 1.0)
	if look == "rock":
		var rock: MeshInstance3D = MeshInstance3D.new()
		rock.mesh = MoonGround.rock_mesh(37, true)
		rock.material_override = MoonKit.mat("boulder")
		rock.scale = Vector3(1.7, 1.25, 1.4)
		rock.position.y = 0.3
		add_child(rock)
		preload("res://gravelight/world/transit_site.gd").solid(self, Vector3(0, 0.35, 0), Vector3(1.2, 1.0, 1.0), false)
	else:
		col = Color(0.5, 0.82, 1.0)
		for s: float in [-0.62, 0.62]:
			MoonKit.block(g, Vector3(s - 0.05, 0, 0.1), Vector3(s + 0.05, 1.55, 0.2), "steel")
			MoonKit.block(g, Vector3(s - 0.09, 0, -0.3), Vector3(s + 0.09, 0.08, 0.45), "dark")
			MoonKit.block(g, Vector3(s - 0.04, 0.92, -0.1), Vector3(s + 0.04, 1.0, 0.2), "orange")
		MoonKit.block(g, Vector3(-0.72, 1.3, 0.12), Vector3(0.72, 1.62, 0.2), "teal")
		MoonKit.block(g, Vector3(-0.72, 0.28, 0.1), Vector3(0.72, 0.36, 0.2), "steel")
		for i: int in 3:
			MoonKit.cyl(g, Vector3(-0.38 + i * 0.38, 0.5, 0.06), 0.1, 0.3, "ice")
		preload("res://gravelight/world/transit_site.gd").solid(self, Vector3(0, 0.8, 0.12), Vector3(1.5, 1.6, 0.35), false)
	Props.bake(g)
	add_child(gun)
	var big: float = 1.0
	if look == "rock":   # point down in the stone, the grip up
		gun.basis = Basis.from_euler(Vector3(deg_to_rad(-62), deg_to_rad(90), 0))
		big = 1.35
	else:
		gun.basis = Basis(Vector3.UP, PI * 0.5)
	gun.scale = Vector3.ONE * big
	var box: AABB = gun.transform * WorldArt.local_aabb(gun)
	var want: Vector3 = Vector3(0, 1.0, 0) if look == "rock" else Vector3(0, 1.08, -0.06)
	gun.position += want - box.get_center()
	add_label(self, "%s  %d" % [_weapon_data().get("name", weapon_id), price()], Vector3(0, 1.46, 0.1) if look != "rock" else Vector3(0, 0.52, -0.78), 30 if look == "rock" else 34, Color(0.96, 0.96, 1.0))
	var l: OmniLight3D = MoonKit.lamp(self, "StandLamp", Vector3(0, 2.0, -0.9), col, 2.4, 4.5, &"C_YARD", 60.0)
	l.set_meta("no_dim", true)
	interact_offset = Vector3(0, 0.9, 0)
	if area != null:
		var cs: CollisionShape3D = area.get_child(0) as CollisionShape3D
		cs.position = interact_offset
		(cs.shape as BoxShape3D).size = Vector3(1.7, 1.9, 1.5)
