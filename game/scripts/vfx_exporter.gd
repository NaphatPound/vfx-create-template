class_name VFXExporter
extends RefCounted

# Exports a preset as a portable bundle that another Godot 4.3+ project can
# drop in. Bundle layout (under user://exports/<preset_id>/):
#
#   <id>.json           - parameters as plain JSON (loadable by anything)
#   <id>.tscn           - PackedScene of the built preset, drop-in
#   README.md           - install + usage instructions
#   scripts/            - the GDScript files the .tscn references
#       vfx_factory.gd
#       vfx_shard.gd
#       vfx_ice_caster.gd                     (only for ice)
#       vfx_presets/vfx_preset_common.gd
#       vfx_presets/vfx_preset_<id>.gd
#
# On desktop the bundle is written to disk and the folder opens in Explorer.
# On the Web build, the same files are emitted as browser downloads via the
# JavaScript Blob/anchor trick, since the user has no direct access to
# user:// in IndexedDB-land.

const EXPORT_ROOT := "user://exports"

const ALWAYS_INCLUDED_SCRIPTS: Array[String] = [
	"res://scripts/vfx_factory.gd",
	"res://scripts/vfx_shard.gd",
	"res://scripts/vfx_presets/vfx_preset_common.gd",
]

const PRESET_SCRIPTS: Dictionary = {
	"fire":         ["res://scripts/vfx_presets/vfx_preset_fire.gd"],
	"ice":          ["res://scripts/vfx_presets/vfx_preset_ice.gd",
	                 "res://scripts/vfx_ice_caster.gd"],
	"lightning":    ["res://scripts/vfx_presets/vfx_preset_lightning.gd"],
	"poison":       ["res://scripts/vfx_presets/vfx_preset_poison.gd"],
	"smoke":        ["res://scripts/vfx_presets/vfx_preset_smoke.gd"],
	"magic_burst":  ["res://scripts/vfx_presets/vfx_preset_magic_burst.gd"],
	"laser_beam":   ["res://scripts/vfx_presets/vfx_preset_laser_beam.gd",
	                 "res://scripts/vfx_laser_beam.gd"],
	"thunder_strike": ["res://scripts/vfx_presets/vfx_preset_thunder_strike.gd",
	                   "res://scripts/vfx_thunder_strike.gd"],
	"earth_spike":  ["res://scripts/vfx_presets/vfx_preset_earth_spike.gd",
	                 "res://scripts/vfx_earth_spike.gd"],
}

# Returns: { ok, dir, files: [String], errors: [String] }
static func export_preset(preset_id: String, factory: Node) -> Dictionary:
	var result := {
		"preset_id": preset_id,
		"ok": true,
		"dir": "",
		"globalized": "",
		"files": [],
		"errors": [],
	}
	if factory == null:
		result.ok = false
		result.errors.append("factory is null")
		return result
	var dir := "%s/%s" % [EXPORT_ROOT, preset_id]
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.make_dir_recursive_absolute("%s/scripts" % dir)
	DirAccess.make_dir_recursive_absolute("%s/scripts/vfx_presets" % dir)
	result.dir = dir
	result.globalized = ProjectSettings.globalize_path(dir)
	# 1. JSON params.
	var json_path := "%s/%s.json" % [dir, preset_id]
	var uniforms: Dictionary = factory.call("get_uniforms", preset_id)
	if _write_text(json_path, _stringify_json(preset_id, uniforms)):
		result.files.append(json_path)
	else:
		result.errors.append("failed to write %s" % json_path)
	# 2. PackedScene.
	var tscn_path := "%s/%s.tscn" % [dir, preset_id]
	if _write_packed_scene(tscn_path, preset_id, factory):
		result.files.append(tscn_path)
	else:
		result.errors.append("failed to write %s" % tscn_path)
	# 3. Scripts.
	var script_paths := ALWAYS_INCLUDED_SCRIPTS.duplicate()
	for s in PRESET_SCRIPTS.get(preset_id, []):
		script_paths.append(s)
	for src in script_paths:
		var rel: String = src.replace("res://", "")
		var dest := "%s/%s" % [dir, rel]
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		if _copy_file(src, dest):
			result.files.append(dest)
		else:
			result.errors.append("failed to copy %s" % src)
	# 4. README.
	var readme_path := "%s/README.md" % dir
	if _write_text(readme_path, _readme_for(preset_id)):
		result.files.append(readme_path)
	# 5. ZIP everything that was written.
	var zip_path := "%s.zip" % dir       # user://exports/ice.zip
	if _zip_directory(dir, zip_path, preset_id):
		result.files.append(zip_path)
		result["zip_path"] = zip_path
		result["zip_globalized"] = ProjectSettings.globalize_path(zip_path)
	else:
		result.errors.append("zip pack failed for %s" % dir)
	# 6. On web, push the zip as a single browser download (one download
	# beats eight). On desktop, the user gets the folder via shell_open.
	if OS.has_feature("web") and result.has("zip_path"):
		_web_download_file(String(result["zip_path"]), "%s.zip" % preset_id)
	result.ok = result.errors.is_empty()
	return result

static func export_all_presets(factory: Node) -> Array:
	var results: Array = []
	if factory == null:
		return results
	var ids: Array = factory.call("get_preset_ids")
	for id in ids:
		results.append(export_preset(String(id), factory))
	return results

static func open_export_folder(dir: String) -> void:
	if dir == "":
		return
	if OS.has_feature("web"):
		# No filesystem on web — downloads were already triggered.
		return
	var globalized := ProjectSettings.globalize_path(dir)
	OS.shell_open(globalized)

# ---------- internals ----------

static func _stringify_json(preset_id: String, uniforms: Dictionary) -> String:
	var serial: Dictionary = _serialize_uniforms(uniforms)
	serial["id"] = preset_id
	serial["exported_at"] = Time.get_datetime_string_from_system(true)
	serial["format_version"] = "1.0"
	serial["source"] = "VFXCreateTemplate"
	return JSON.stringify(serial, "  ")

static func _serialize_uniforms(uniforms: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in uniforms.keys():
		var v: Variant = uniforms[k]
		match typeof(v):
			TYPE_COLOR:
				var c: Color = v
				out[k] = [c.r, c.g, c.b, c.a]
			TYPE_VECTOR3:
				var vv: Vector3 = v
				out[k] = [vv.x, vv.y, vv.z]
			TYPE_VECTOR2:
				var v2: Vector2 = v
				out[k] = [v2.x, v2.y]
			_:
				out[k] = v
	return out

static func _write_text(path: String, content: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(content)
	f.close()
	return true

static func _copy_file(src: String, dest: String) -> bool:
	if not FileAccess.file_exists(src):
		push_warning("VFXExporter: source missing (script_export_mode may have stripped it): %s" % src)
		return false
	var rf := FileAccess.open(src, FileAccess.READ)
	if rf == null:
		push_warning("VFXExporter: open() failed for %s (err=%s)" % [src, FileAccess.get_open_error()])
		return false
	var content := rf.get_as_text()
	rf.close()
	return _write_text(dest, content)

static func _write_packed_scene(path: String, preset_id: String, factory: Node) -> bool:
	# Build off-tree (factory.build, NOT factory.spawn) so VFXIceCaster._ready
	# doesn't fire during export and dump shards into the live scene. Mute
	# emitters, localise resources, set owners, pack, save.
	var node: Node3D = factory.call("build", preset_id)
	if node == null:
		push_warning("VFXExporter: factory.build(%s) returned null" % preset_id)
		return false
	_set_emitting_recursive(node, false)
	_localize_resources(node)
	_set_owner_recursive(node, node)
	var packed := PackedScene.new()
	var err := packed.pack(node)
	node.queue_free()
	if err != OK:
		push_warning("VFXExporter: pack(%s) failed err=%s" % [preset_id, err])
		return false
	err = ResourceSaver.save(packed, path)
	if err != OK:
		push_warning("VFXExporter: save(%s) failed err=%s" % [path, err])
		return false
	return true

static func _set_emitting_recursive(node: Node, val: bool) -> void:
	if node is GPUParticles3D:
		(node as GPUParticles3D).emitting = val
	for c in node.get_children():
		_set_emitting_recursive(c, val)

static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for c in node.get_children():
		if c != owner_root:
			c.owner = owner_root
		_set_owner_recursive(c, owner_root)

static func _localize_resources(node: Node) -> void:
	# Duplicate every Resource referenced by the tree and clear its
	# resource_path so it gets serialised inline in the .tscn instead of as
	# an ext_resource pointing to a project-internal cached path that won't
	# exist in the target project.
	if node is GPUParticles3D:
		var p := node as GPUParticles3D
		if p.process_material != null:
			var pm := p.process_material.duplicate(true)
			pm.resource_path = ""
			p.process_material = pm
		if p.draw_pass_1 != null:
			var dp := p.draw_pass_1.duplicate(true)
			dp.resource_path = ""
			p.draw_pass_1 = dp
			if p.draw_pass_1 is QuadMesh:
				var q := p.draw_pass_1 as QuadMesh
				if q.material != null:
					var qm := q.material.duplicate(true)
					qm.resource_path = ""
					q.material = qm
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var m := mi.mesh.duplicate(true)
			m.resource_path = ""
			mi.mesh = m
		if mi.material_override != null:
			var mo := mi.material_override.duplicate(true)
			mo.resource_path = ""
			mi.material_override = mo
	for c in node.get_children():
		_localize_resources(c)

static func _readme_for(preset_id: String) -> String:
	var template := """# VFX Preset: {ID}

Exported from **VFXCreateTemplate** (Godot 4.3+).

## What's in this folder

| File | Purpose |
|------|---------|
| `{ID}.json`   | Preset parameters (interoperable; any tool can read this) |
| `{ID}.tscn`   | Pre-built PackedScene — drop into a Godot 4.3+ project, instantiate, fire |
| `scripts/`    | GDScript files the `.tscn` references (mirror of `res://scripts/` in source project) |
| `README.md`   | This file |

## Quick-drop usage (PackedScene only)

If you just want to play this VFX without the live-edit framework:

1. Copy the entire contents of this folder into the **root** of your Godot 4.3+ project.
   The result should be: `res://{ID}.tscn`, `res://scripts/vfx_factory.gd`, `res://scripts/vfx_shard.gd`, `res://scripts/vfx_presets/...`, etc.
2. (Required) Add `VFXFactory` as an autoload:
   `Project Settings → Autoload → Path: res://scripts/vfx_factory.gd, Name: VFXFactory, Enable: ON`
3. From any script:

```gdscript
var vfx: Node3D = load("res://{ID}.tscn").instantiate()
add_child(vfx)
vfx.global_transform = Transform3D(Basis(), my_position)
var emitter := vfx.find_child("Particles", true, false)
if emitter is GPUParticles3D:
    (emitter as GPUParticles3D).emitting = true
# vfx.queue_free() once the burst is over (the existing damage tween already
# disables monitoring after its lifetime).
```

## Full framework usage (JSON + scripts)

If you want this preset live-tunable in your project:

1. Copy `scripts/` contents into your project at the same paths.
2. Add the autoload as above.
3. Drop `{ID}.json` into your project's `user://presets/` directory (or anywhere; just point your loader at it).
4. Use `VFXFactory.spawn(\"{ID}\", my_transform, parent)` to spawn it.

## Live-edit roundtrip

To bring this preset back into the source `VFXCreateTemplate` project for tuning:

1. Copy `{ID}.json` to the source project's `user://presets/{ID}.json` location.
   (Find it with `OS.get_user_data_dir()` or click the export button there once to create the folder.)
2. Open the F1 panel in-game; the loader will pick up the JSON automatically.

## Format / version

Format version: **1.0**. The JSON schema is forwards-compatible — extra keys are ignored, missing keys fall back to factory defaults.
"""
	return template.replace("{ID}", preset_id)

static func _zip_directory(src_dir: String, zip_path: String, preset_id: String) -> bool:
	# Pack every file under src_dir into zip_path. Entry paths inside the zip
	# are prefixed with `<preset_id>/` so unzipping into another project's
	# res:// produces a single tidy folder rather than scattering scripts at
	# the root.
	var zp := ZIPPacker.new()
	var err := zp.open(zip_path)
	if err != OK:
		push_warning("VFXExporter: ZIPPacker.open(%s) err=%s" % [zip_path, err])
		return false
	var queue: Array[String] = [src_dir]
	while not queue.is_empty():
		var current: String = queue.pop_back()
		var d := DirAccess.open(current)
		if d == null:
			continue
		d.list_dir_begin()
		var entry := d.get_next()
		while entry != "":
			if entry == "." or entry == "..":
				entry = d.get_next()
				continue
			var full := "%s/%s" % [current, entry]
			if d.current_is_dir():
				queue.append(full)
			else:
				var rel: String = full.replace(src_dir + "/", "")
				var entry_path := "%s/%s" % [preset_id, rel]
				var f := FileAccess.open(full, FileAccess.READ)
				if f != null:
					var bytes := f.get_buffer(f.get_length())
					f.close()
					zp.start_file(entry_path)
					zp.write_file(bytes)
					zp.close_file()
			entry = d.get_next()
		d.list_dir_end()
	zp.close()
	return FileAccess.file_exists(zip_path)

static func _web_download_file(path: String, download_name: String) -> void:
	# Push the binary contents of `path` as a browser download named
	# `download_name`. Used for the single-zip-download path on web.
	if not OS.has_feature("web"):
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		push_warning("VFXExporter: JavaScriptBridge singleton missing on web")
		return
	var js_bridge: Object = Engine.get_singleton("JavaScriptBridge")
	if js_bridge == null:
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("VFXExporter: cannot read for download: %s" % path)
		return
	var bytes := f.get_buffer(f.get_length())
	f.close()
	var b64 := Marshalls.raw_to_base64(bytes)
	var js := """
(function() {
	try {
		const b64 = "%s";
		const bin = atob(b64);
		const bytes = new Uint8Array(bin.length);
		for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
		const blob = new Blob([bytes], {type: 'application/zip'});
		const url = URL.createObjectURL(blob);
		const a = document.createElement('a');
		a.href = url;
		a.download = "%s";
		document.body.appendChild(a);
		a.click();
		document.body.removeChild(a);
		setTimeout(function() { URL.revokeObjectURL(url); }, 1500);
	} catch (e) {
		console.error('VFXExporter zip download failed:', e);
	}
})();
""" % [b64, download_name]
	js_bridge.call("eval", js, true)

static func _web_download_text(js_bridge: Object, filename: String, content: String) -> void:
	if js_bridge == null:
		return
	var b64: String = Marshalls.utf8_to_base64(content)
	var js := """
(function() {
	try {
		const b64 = "%s";
		const bin = atob(b64);
		const bytes = new Uint8Array(bin.length);
		for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
		const blob = new Blob([bytes], {type: 'application/octet-stream'});
		const url = URL.createObjectURL(blob);
		const a = document.createElement('a');
		a.href = url;
		a.download = "%s";
		document.body.appendChild(a);
		a.click();
		document.body.removeChild(a);
		setTimeout(function() { URL.revokeObjectURL(url); }, 1000);
	} catch (e) {
		console.error('VFXExporter download failed:', e);
	}
})();
""" % [b64, filename]
	js_bridge.call("eval", js, true)
