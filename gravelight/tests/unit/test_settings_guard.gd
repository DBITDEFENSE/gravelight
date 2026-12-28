extends GutTest
## An unattended (headless) run never starts on or writes the player's settings (user://gravelight_settings.cfg):
## GLSettings' twin of test_u28_profile_guard (T-389). Until this guard a full unit run rewrote that file: a test that
## changed a setting through a saving setter without first pointing GLSettings.path at a scratch file
## (test_u27_assist's MenuSettings.set_jet_level) saved whatever the suite had put into GLSettings.values.

var _path: String
var _values: Dictionary
var _overrides: Dictionary


func before_each() -> void:
	_path = GLSettings.path
	_values = GLSettings.values.duplicate(true)
	_overrides = GLSettings.overrides.duplicate(true)


func after_each() -> void:
	GLSettings.path = _path
	GLSettings.values = _values
	GLSettings.overrides = _overrides


## The real file as it stands: there or not, when it was written and what is in it.
func _real() -> Array:
	var real: String = GLSettings.PATH
	if not FileAccess.file_exists(real):
		return [false, -1, ""]
	return [true, FileAccess.get_modified_time(real), FileAccess.get_file_as_string(real).md5_text()]


func test_a_headless_run_does_not_start_on_the_real_settings() -> void:
	assert_true(GLSettings.is_headless_run(), "the unit suite runs without a window")
	assert_ne(_path, GLSettings.PATH, "the settings file of this run is not the player's (%s)" % _path)


func test_a_save_to_the_real_path_is_turned_away() -> void:
	var before: Array = _real()
	GLSettings.path = GLSettings.PATH   # what a careless test or tool does: put the real path "back"
	GLSettings.save_settings()
	assert_push_warning("a headless run tried to save the real settings")
	assert_eq(GLSettings.path, GLSettings.HEADLESS_PATH, "the save went to the headless file")
	assert_eq(_real(), before, "the player's file was not written")
	assert_true(FileAccess.file_exists(GLSettings.HEADLESS_PATH), "the headless file holds it")


func test_a_saving_setter_without_a_scratch_file_leaves_the_real_one_alone() -> void:
	var before: Array = _real()
	GLSettings.path = GLSettings.HEADLESS_PATH   # where a headless run starts; no scratch file of the test's own
	var other: String = "assisted" if str(GLSettings.values.get("jet_assist_level")) != "assisted" else "easy"
	MenuSettings.set_jet_level(StringName(other))   # the settings page's setter: it saves
	assert_eq(str(GLSettings.values["jet_assist_level"]), other, "the setting changed")
	assert_eq(_real(), before, "the player's file was not written")
	var cfg: ConfigFile = ConfigFile.new()
	assert_eq(cfg.load(GLSettings.HEADLESS_PATH), OK, "the save went to the headless file")
	assert_eq(str(cfg.get_value("settings", "jet_assist_level", "")), other)
