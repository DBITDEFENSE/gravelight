extends Node3D
## Run once with --before on the baseline, then again after the GLBs import.
const CACHE := "res://.smoke_logs/u48/"
const OUT := "res://morning/screenshots/u48_guns/"


func _ready() -> void:
	var before := OS.get_cmdline_user_args().has("--before")
	var target := CACHE if before else OUT
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target))
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	environment.environment = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("20252a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d3e5ff")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	add_child(environment)
	for angle in [Vector3(-45, 35, 0),Vector3(-25, 155, 0),Vector3(20,-55,0)]:
		var lamp := DirectionalLight3D.new()
		lamp.rotation_degrees = angle
		lamp.light_energy = 2.0 if angle.x < 0 else 0.55
		lamp.light_color = Color("ffebce") if angle.y < 60 else Color("a0cdff")
		add_child(lamp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position.z = 4
	add_child(cam)
	var label := Label.new()
	label.position = Vector2(28,18)
	label.add_theme_font_size_override("font_size",20)
	add_child(label)
	var measures := {}
	GLSettings.values.greybox_guns = false
	for id: String in GLData.table("weapons").weapons:
		if only != "" and only != id:
			continue
		var gun := WeaponModels.build(StringName(id))
		add_child(gun)
		var row := {}
		for key in ["SightPoint","FrontSight","Muzzle","LeftHand"]:
			var mark := gun.find_child(key,true,false) as Node3D
			if mark != null:
				var v := mark.global_position
				row[key] = [v.x,v.y,v.z]
		measures[id] = row
		label.text = "   %s     /     %s" % [id.to_upper().replace("_"," "), "BEFORE" if before else "UPDATE 48"]
		gun.rotation_degrees = Vector3(-10,-78,0)
		var bounds := AABB()
		for mi: MeshInstance3D in gun.find_children("*","MeshInstance3D",true,false):
			if mi.mesh != null and mi.is_visible_in_tree():
				var box := mi.global_transform * mi.get_aabb()
				bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
		gun.position = -bounds.get_center()
		var size := get_viewport().get_visible_rect().size
		cam.size = maxf(bounds.size.y*1.45,bounds.size.x*size.y/size.x*1.12)
		for frame in 4:
			await RenderingServer.frame_post_draw
		var pic := get_viewport().get_texture().get_image()
		pic.convert(Image.FORMAT_RGB8)
		if before:
			pic.save_png(target+id+".png")
		else:
			var old := Image.load_from_file(ProjectSettings.globalize_path(CACHE+id+".png"))
			if old == null or old.get_size() != pic.get_size():
				get_tree().quit(1)
				return
			var pair := Image.create_empty(pic.get_width()*2,pic.get_height(),false,pic.get_format())
			var rect := Rect2i(Vector2i.ZERO,pic.get_size())
			pair.blit_rect(old,rect,Vector2i.ZERO)
			pair.blit_rect(pic,rect,Vector2i(pic.get_width(),0))
			pair.save_png(target+id+".png")
		gun.free()
	var f := FileAccess.open(CACHE+only+("old.json" if before else "new.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(measures,"  "))
	f.close()
	print("U48 gallery ",measures.size())
	get_tree().quit()
