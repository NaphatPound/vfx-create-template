extends SceneTree

# Round-trip a preset edit through disk:
#   1. update_live("fire", "lifetime", 2.42)
#   2. save_preset("fire")
#   3. reset_preset("fire") (this also deletes the disk file)
#   4. write the file back manually (since reset deleted it) and load_preset
# Then assert lifetime == 2.42.

func _initialize() -> void:
	await process_frame
	await process_frame
	var factory: Node = root.get_node_or_null("VFXFactory")
	if factory == null:
		print("FAIL test_preset_save_load: no VFXFactory")
		quit(1); return
	# Save with a specific lifetime.
	factory.call("update_live", "fire", "lifetime", 2.42)
	factory.call("save_preset", "fire")
	# Confirm the file exists.
	var path := "user://presets/fire.json"
	if not FileAccess.file_exists(path):
		print("FAIL test_preset_save_load: %s not written" % path)
		quit(1); return
	# Read it back; lifetime should be present.
	var f := FileAccess.open(path, FileAccess.READ)
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		print("FAIL test_preset_save_load: stored JSON not a dict")
		quit(1); return
	var d: Dictionary = parsed
	if not d.has("lifetime"):
		print("FAIL test_preset_save_load: no lifetime key in saved JSON")
		quit(1); return
	if abs(float(d["lifetime"]) - 2.42) > 0.001:
		print("FAIL test_preset_save_load: lifetime %s != 2.42" % str(d["lifetime"]))
		quit(1); return
	# Now mutate live to a different value, then load_preset to revert.
	factory.call("update_live", "fire", "lifetime", 0.5)
	factory.call("load_preset", "fire")
	var u: Dictionary = factory.call("get_uniforms", "fire")
	if abs(float(u.get("lifetime", -1.0)) - 2.42) > 0.001:
		print("FAIL test_preset_save_load: load_preset did not restore lifetime; got %s" % str(u.get("lifetime")))
		quit(1); return
	# Cleanup — reset deletes the file.
	factory.call("reset_preset", "fire")
	if FileAccess.file_exists(path):
		print("FAIL test_preset_save_load: reset_preset did not delete %s" % path)
		quit(1); return
	print("PASS test_preset_save_load: lifetime round-tripped 2.42 through disk")
	quit(0)
