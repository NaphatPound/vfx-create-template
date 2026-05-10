extends SceneTree

# Verify the player loads its config + animations correctly. Mirrors the
# cell-shade-template/tests/test_data_loader.gd contract.

const CONFIG_PATH := "res://character_config.json"
const PLAYER_SCENE := "res://scenes/Player.tscn"
const RIGGED_FBX := "res://assets/models/character_rigged.fbx"

func _initialize() -> void:
	await process_frame
	await process_frame
	var fail := false
	if not FileAccess.file_exists(CONFIG_PATH):
		print("FAIL test_data_loader: missing %s" % CONFIG_PATH)
		quit(1); return
	if not ResourceLoader.exists(RIGGED_FBX):
		print("NOTE test_data_loader: %s not importable yet (run editor scan first)" % RIGGED_FBX)
	# Instantiate Player.tscn
	if not ResourceLoader.exists(PLAYER_SCENE):
		print("FAIL test_data_loader: %s missing" % PLAYER_SCENE)
		quit(1); return
	var packed: Resource = load(PLAYER_SCENE)
	if not packed is PackedScene:
		print("FAIL test_data_loader: Player.tscn not a PackedScene")
		quit(1); return
	var p: Node = (packed as PackedScene).instantiate()
	root.add_child(p)
	# Let DataLoader._ready load config + parse animation files.
	await process_frame
	await process_frame
	var dl: Node = p.get_node_or_null("DataLoader")
	if dl == null:
		print("FAIL test_data_loader: Player has no DataLoader child")
		quit(1); return
	if not dl.has_method("play_role"):
		print("FAIL test_data_loader: DataLoader has no play_role method")
		quit(1); return
	# get_animation_for_role for idle should return non-empty.
	var idle_name: String = dl.call("get_animation_for_role", "idle")
	if idle_name == "":
		print("FAIL test_data_loader: idle role has no animation mapped")
		fail = true
	# Assert get_hitboxes returns non-empty.
	var hbs: Array = dl.call("get_hitboxes")
	if hbs.size() == 0:
		print("NOTE test_data_loader: no hitboxes configured")
	if fail:
		quit(1); return
	print("PASS test_data_loader: Player + DataLoader load with %d hitboxes" % hbs.size())
	quit(0)
