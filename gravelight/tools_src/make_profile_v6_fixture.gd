extends Node
## Generate from the checked-in v3 fixture only. Never read a player's profile.

func _ready() -> void:
	var p: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://gravelight/tests/fixtures/profile_v3.json"))
	p = ProfileSave._migrate_to_6(ProfileSave._migrate_to_5(ProfileSave._migrate_to_4(p)))
	p.playtime_seconds = 7200
	p.friends.settings.online = false
	p.friends.cache.friends = [{"code":"fixture","name":"Test crew"}]
	p.store.wallet = 240
	p.store.earned = 240
	p.store.grant_done = true
	p.medals = {"headshot":3}
	p.weapon_xp = {"m1911":640}
	p.challenge_board.career = {"kills":42}
	p.best_round.map00_crossroads = 28
	var file := FileAccess.open("res://gravelight/tests/fixtures/profile_v6.json", FileAccess.WRITE)
	file.store_line(JSON.stringify(p, "  "))
	file.close()
	get_tree().quit()
