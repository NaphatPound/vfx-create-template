extends SceneTree

# Verify VFXExporter writes a usable bundle for one preset.
# Run: godot --path game --headless --script tests/test_export.gd

func _initialize() -> void:
	await process_frame
	await process_frame
	var factory: Node = root.get_node_or_null("VFXFactory")
	if factory == null:
		print("FAIL test_export: VFXFactory autoload missing")
		quit(1); return
	# Wait for warmup to finish (or skip it if it never fires in headless).
	for _i in 6:
		await process_frame
	var result: Dictionary = VFXExporter.export_preset("ice", factory)
	if not bool(result.get("ok", false)):
		print("FAIL test_export: export_preset returned errors: %s" % str(result.get("errors", [])))
		quit(1); return
	var files: Array = result.get("files", [])
	if files.size() < 4:
		print("FAIL test_export: expected at least 4 files, got %d" % files.size())
		quit(1); return
	# Check the JSON is round-trippable.
	var json_path := "%s/%s.json" % [result.get("dir"), "ice"]
	if not FileAccess.file_exists(json_path):
		print("FAIL test_export: %s missing" % json_path)
		quit(1); return
	var f := FileAccess.open(json_path, FileAccess.READ)
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		print("FAIL test_export: JSON parse failed")
		quit(1); return
	var d: Dictionary = parsed
	if not d.has("id") or String(d["id"]) != "ice":
		print("FAIL test_export: JSON missing or wrong id")
		quit(1); return
	if not d.has("shard_count"):
		print("FAIL test_export: JSON missing shard_count (should be present for ice)")
		quit(1); return
	# Check the .tscn loads.
	var tscn_path := "%s/%s.tscn" % [result.get("dir"), "ice"]
	if not FileAccess.file_exists(tscn_path):
		print("FAIL test_export: %s missing" % tscn_path)
		quit(1); return
	# Try to load the tscn as a PackedScene (just verify the parser likes it).
	var packed: Variant = ResourceLoader.load(tscn_path)
	if not (packed is PackedScene):
		print("FAIL test_export: tscn did not load as PackedScene")
		quit(1); return
	# Check the README mentions the preset id.
	var readme_path := "%s/README.md" % result.get("dir")
	if not FileAccess.file_exists(readme_path):
		print("FAIL test_export: README.md missing")
		quit(1); return
	var rf := FileAccess.open(readme_path, FileAccess.READ)
	var readme := rf.get_as_text()
	rf.close()
	if readme.findn("ice") < 0:
		print("FAIL test_export: README does not mention 'ice'")
		quit(1); return
	# Check the zip was created and is non-empty.
	var zip_path := String(result.get("zip_path", ""))
	if zip_path == "":
		print("FAIL test_export: result missing zip_path")
		quit(1); return
	if not FileAccess.file_exists(zip_path):
		print("FAIL test_export: zip not written: %s" % zip_path)
		quit(1); return
	var zf := FileAccess.open(zip_path, FileAccess.READ)
	var zip_size := zf.get_length()
	zf.close()
	if zip_size < 1000:
		print("FAIL test_export: zip suspiciously small (%d bytes)" % zip_size)
		quit(1); return
	# Validate the zip can be opened and contains the expected entries.
	var reader := ZIPReader.new()
	var zerr := reader.open(zip_path)
	if zerr != OK:
		print("FAIL test_export: ZIPReader.open err=%s" % zerr)
		quit(1); return
	var entries: PackedStringArray = reader.get_files()
	reader.close()
	var expected := ["ice/ice.json", "ice/ice.tscn", "ice/README.md", "ice/scripts/vfx_factory.gd"]
	for want in expected:
		if not entries.has(want):
			print("FAIL test_export: zip missing entry %s (got %s)" % [want, str(entries)])
			quit(1); return
	print("PASS test_export: bundle written to %s with %d files; zip %d bytes containing %d entries" % [
		result.get("dir"), files.size(), zip_size, entries.size()
	])
	quit(0)
