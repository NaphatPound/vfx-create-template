extends SceneTree

# Run with:
#   godot --path game --headless --script tests/test_vfx_factory.gd
# Asserts every starter preset registers and instantiates without error.

const EXPECTED_IDS := ["fire", "ice", "lightning", "poison", "smoke", "magic_burst", "laser_beam", "thunder_strike", "earth_spike"]

func _initialize() -> void:
	# Let autoload _ready run before we probe the registry.
	await process_frame
	await process_frame
	var fail := false
	if not root.has_node("VFXFactory"):
		print("FAIL test_vfx_factory: /root/VFXFactory autoload missing")
		quit(1); return
	var factory: Node = root.get_node("VFXFactory")
	if factory == null:
		print("FAIL test_vfx_factory: cannot resolve /root/VFXFactory")
		quit(1); return
	# 1. all expected ids present.
	var ids: Array = factory.call("get_preset_ids")
	for expected in EXPECTED_IDS:
		if not ids.has(expected):
			print("FAIL test_vfx_factory: missing preset id '%s' (have %s)" % [expected, str(ids)])
			fail = true
	# 2. spawn each preset; expect Node3D with at least one child.
	for id in EXPECTED_IDS:
		var node: Node = factory.call("spawn", id, Transform3D.IDENTITY, root, null)
		if node == null:
			print("FAIL test_vfx_factory: spawn('%s') returned null" % id)
			fail = true
			continue
		if not (node is Node3D):
			print("FAIL test_vfx_factory: spawn('%s') is not Node3D" % id)
			fail = true
		if node.get_child_count() == 0:
			print("FAIL test_vfx_factory: spawn('%s') has no children" % id)
			fail = true
		node.queue_free()
	if fail:
		quit(1); return
	print("PASS test_vfx_factory: %d presets registered and spawnable" % EXPECTED_IDS.size())
	quit(0)
