extends SceneTree

# Headlessly run the *full* export flow through VFXFactory + VFXExporter for
# every preset, the same way the panel button does. This is the strictest
# reproduction we can do without a window.

func _initialize() -> void:
	for _i in 4:
		await process_frame
	var factory: Node = root.get_node_or_null("VFXFactory")
	if factory == null:
		print("FAIL: VFXFactory autoload missing")
		quit(1); return
	var fail := false
	for id in factory.call("get_preset_ids"):
		var sid := String(id)
		print("--- exporting %s ---" % sid)
		var result: Dictionary = VFXExporter.export_preset(sid, factory)
		print("    ok=%s files=%d errors=%s" % [
			result.get("ok"), result.get("files", []).size(), str(result.get("errors", []))
		])
		if not bool(result.get("ok", false)):
			fail = true
	if fail:
		print("FAIL test_export_all_via_factory")
		quit(1); return
	print("PASS test_export_all_via_factory")
	quit(0)
