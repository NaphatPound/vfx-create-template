extends CanvasLayer

# In-game param editor for VFX presets. Built fully procedurally from
# VFXFactory.get_uniforms(id) — works for any preset that registers as long as
# its uniform values are float/Vector3/Color (the three types the shader uses).

const UNIFORM_RANGES := {
	"lifetime":             Vector2(0.05, 5.0),
	"start_scale":          Vector2(0.0, 5.0),
	"end_scale":            Vector2(0.0, 5.0),
	"spread_radians":       Vector2(0.0, PI),
	"noise_strength":       Vector2(0.0, 4.0),
	"amount":               Vector2(20, 400),
	"damage":               Vector2(0, 200),
	"shard_count":          Vector2(1, 20),
	"shard_speed":          Vector2(2.0, 40.0),
	"shard_spread_radians": Vector2(0.0, PI),
	"shard_lifetime":       Vector2(0.2, 5.0),
	"shard_gravity":        Vector2(-5.0, 20.0),
	"shard_spin_speed":     Vector2(0.0, 30.0),
	"shard_size":           Vector2(0.05, 1.5),
	"beam_length":          Vector2(1.0, 30.0),
	"beam_radius":          Vector2(0.05, 2.0),
	"fade_duration":        Vector2(0.05, 3.0),
	"bolt_height":          Vector2(4.0, 40.0),
	"bolt_segments":        Vector2(4, 30),
	"bolt_width":           Vector2(0.05, 1.0),
	"strike_distance":      Vector2(0.0, 15.0),
	"ground_sparks_count":  Vector2(10, 400),
	"ground_sparks_radius": Vector2(0.5, 10.0),
	"ground_y":             Vector2(-5.0, 5.0),
	"side_branch_count":    Vector2(0, 12),
	"side_branch_radius":   Vector2(0.0, 3.0),
	"spike_count":          Vector2(1, 12),
	"spike_spacing":        Vector2(0.5, 4.0),
	"first_distance":       Vector2(0.5, 8.0),
	"height_min":           Vector2(0.2, 4.0),
	"height_max":           Vector2(0.5, 8.0),
	"size_min":             Vector2(0.1, 1.5),
	"size_max":             Vector2(0.2, 2.5),
	"rise_duration":        Vector2(0.05, 1.5),
	"stagger":              Vector2(0.0, 0.5),
	"hold_duration":        Vector2(0.05, 4.0),
	"debris_count":         Vector2(0, 80),
}

@onready var slot_row: HBoxContainer = $Margin/Root/SlotRow
@onready var name_label: Label = $Margin/Root/NameLabel
@onready var param_grid: GridContainer = $Margin/Root/ParamGrid
@onready var save_btn: Button = $Margin/Root/ButtonRow/SaveBtn
@onready var load_btn: Button = $Margin/Root/ButtonRow/LoadBtn
@onready var reset_btn: Button = $Margin/Root/ButtonRow/ResetBtn
@onready var test_btn: Button = $Margin/Root/ButtonRow/TestBtn
@onready var export_btn: Button = $Margin/Root/ButtonRow2/ExportBtn
@onready var export_all_btn: Button = $Margin/Root/ButtonRow2/ExportAllBtn
@onready var status_label: RichTextLabel = $Margin/Root/StatusLabel

var _current_id: String = "fire"
var _slot_buttons: Array[Button] = []

func _ready() -> void:
	visible = false
	_build_slot_buttons()
	if save_btn:        save_btn.pressed.connect(_on_save)
	if load_btn:        load_btn.pressed.connect(_on_load)
	if reset_btn:       reset_btn.pressed.connect(_on_reset)
	if test_btn:        test_btn.pressed.connect(_on_test)
	if export_btn:      export_btn.pressed.connect(_on_export)
	if export_all_btn:  export_all_btn.pressed.connect(_on_export_all)
	if VFXFactory:
		VFXFactory.uniforms_changed.connect(_on_uniforms_changed)
	_select_preset("fire")

func _build_slot_buttons() -> void:
	if VFXFactory == null:
		return
	for c in slot_row.get_children():
		c.queue_free()
	_slot_buttons.clear()
	var ids: Array = VFXFactory.get_preset_ids()
	for i in ids.size():
		var id: String = String(ids[i])
		var b := Button.new()
		b.text = "%d. %s" % [i + 1, id]
		b.toggle_mode = true
		b.pressed.connect(_select_preset.bind(id))
		slot_row.add_child(b)
		_slot_buttons.append(b)

func _select_preset(id: String) -> void:
	_current_id = id
	name_label.text = "EDITING: %s" % id
	for i in _slot_buttons.size():
		var ids: Array = VFXFactory.get_preset_ids() if VFXFactory else []
		_slot_buttons[i].button_pressed = (i < ids.size() and String(ids[i]) == id)
	_rebuild_param_grid()
	if VFXFactory:
		VFXFactory.preset_changed.emit(id)

func _rebuild_param_grid() -> void:
	for c in param_grid.get_children():
		c.queue_free()
	if VFXFactory == null:
		return
	var u: Dictionary = VFXFactory.get_uniforms(_current_id)
	# Ordered keys (so the grid layout is stable across rebuilds).
	var keys: Array = u.keys()
	keys.sort()
	for k in keys:
		var key: String = String(k)
		if key.begins_with("_"):
			continue
		var v: Variant = u[key]
		var label := Label.new()
		label.text = key
		label.custom_minimum_size = Vector2(150, 0)
		param_grid.add_child(label)
		var editor := _make_editor_for(key, v)
		param_grid.add_child(editor)

func _make_editor_for(key: String, value: Variant) -> Control:
	match typeof(value):
		TYPE_BOOL:
			var cb := CheckButton.new()
			cb.button_pressed = bool(value)
			cb.toggled.connect(func(state: bool) -> void:
				VFXFactory.update_live(_current_id, key, state)
			)
			return cb
		TYPE_COLOR:
			var picker := ColorPickerButton.new()
			picker.color = value
			picker.custom_minimum_size = Vector2(120, 28)
			picker.color_changed.connect(func(c: Color) -> void:
				VFXFactory.update_live(_current_id, key, c)
			)
			return picker
		TYPE_VECTOR3:
			var box := HBoxContainer.new()
			var v: Vector3 = value
			for axis in ["x", "y", "z"]:
				var s := _make_float_slider("%s_%s" % [key, axis], -10.0, 10.0, v[axis], 0.05)
				s.value_changed.connect(func(val: float, ax: String = String(axis)) -> void:
					var cur: Vector3 = VFXFactory.get_uniforms(_current_id).get(key, Vector3.ZERO)
					cur[ax] = val
					VFXFactory.update_live(_current_id, key, cur)
				)
				box.add_child(s)
			return box
		TYPE_FLOAT, TYPE_INT:
			var range_v: Vector2 = UNIFORM_RANGES.get(key, Vector2(0.0, 4.0))
			var s := _make_float_slider(key, range_v.x, range_v.y, float(value), (range_v.y - range_v.x) / 200.0)
			s.value_changed.connect(func(val: float) -> void:
				if typeof(value) == TYPE_INT:
					VFXFactory.update_live(_current_id, key, int(val))
				else:
					VFXFactory.update_live(_current_id, key, val)
			)
			return s
	# Fallback: read-only label.
	var l := Label.new()
	l.text = "%s" % value
	return l

func _make_float_slider(_label: String, low: float, high: float, value: float, step: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(180, 24)
	return s

func _on_uniforms_changed(id: String) -> void:
	if id != _current_id:
		return
	# Don't rebuild while the user is dragging — only rebuild on preset_changed.

func _on_save() -> void:
	if VFXFactory:
		VFXFactory.save_preset(_current_id)

func _on_load() -> void:
	if VFXFactory:
		VFXFactory.load_preset(_current_id)
		_rebuild_param_grid()

func _on_reset() -> void:
	if VFXFactory:
		VFXFactory.reset_preset(_current_id)
		_rebuild_param_grid()

func _on_export() -> void:
	if VFXFactory == null:
		_set_status("Export failed: VFXFactory autoload missing", false)
		_dump_debug_log({"stage": "pre", "error": "VFXFactory null", "current_id": _current_id})
		return
	print("[Panel] Export starting: id=%s" % _current_id)
	_dump_debug_log({"stage": "start", "id": _current_id, "platform": OS.get_name(),
		"is_web": OS.has_feature("web"),
		"user_dir": OS.get_user_data_dir()})
	VFXFactory.save_preset(_current_id)
	var result: Dictionary = VFXExporter.export_preset(_current_id, VFXFactory)
	print("[Panel] Export result: ok=%s files=%d errors=%s dir=%s" % [
		result.get("ok"), result.get("files", []).size(),
		str(result.get("errors", [])), str(result.get("dir", ""))
	])
	_dump_debug_log({"stage": "result", "result": result})
	_show_export_result(result)

func _dump_debug_log(data: Dictionary) -> void:
	# Append a JSON line to user://export_debug.log so I can read what
	# happened from disk if the on-screen error scrolls / can't be copied.
	var path := "user://export_debug.log"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		f = FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return
	f.seek_end()
	data["ts"] = Time.get_datetime_string_from_system(true)
	f.store_line(JSON.stringify(data))
	f.close()

func _on_export_all() -> void:
	if VFXFactory == null:
		_set_status("Export failed: VFXFactory autoload missing", false)
		return
	for id in VFXFactory.get_preset_ids():
		VFXFactory.save_preset(String(id))
	print("[Panel] Export ALL starting")
	var results: Array = VFXExporter.export_all_presets(VFXFactory)
	# Show a summary using the first ok result's parent dir.
	var any_ok: bool = false
	var combined_dir: String = ""
	var combined_files: Array = []
	for r in results:
		if r is Dictionary and r.get("ok", false):
			any_ok = true
			combined_dir = String(r.get("globalized", ""))
			combined_files.append_array(r.get("files", []))
	var summary := {
		"preset_id": "ALL",
		"ok": any_ok,
		"dir": "user://exports",
		"globalized": combined_dir.get_base_dir() if combined_dir != "" else "",
		"files": combined_files,
		"errors": [],
	}
	_show_export_result(summary)

func _show_export_result(result: Dictionary) -> void:
	var ok: bool = bool(result.get("ok", false))
	var files: Array = result.get("files", [])
	var dir: String = String(result.get("globalized", result.get("dir", "")))
	if ok:
		var msg := "[color=#a8f0a8]Exported '%s' (%d files bundled)[/color]" % [String(result.get("preset_id", "?")), files.size()]
		var zip_globalized := String(result.get("zip_globalized", ""))
		if OS.has_feature("web"):
			msg += "\nDownloading zip via browser..."
		else:
			msg += "\nfolder → %s" % dir
			if zip_globalized != "":
				msg += "\nzip   → %s" % zip_globalized
		_set_status(msg, true)
		VFXExporter.open_export_folder(String(result.get("dir", "")))
	else:
		# Build a verbose, *selectable* error report so the user can drag-select
		# the text and Ctrl+C even though we can't always trigger a browser
		# clipboard write programmatically.
		var lines: Array[String] = []
		lines.append("[color=#ff8888][b]Export failed[/b][/color]")
		lines.append("preset_id: %s" % str(result.get("preset_id", "?")))
		lines.append("dir: %s" % str(result.get("dir", "")))
		lines.append("files written: %d" % files.size())
		lines.append("errors:")
		var errs: Array = result.get("errors", [])
		if errs.is_empty():
			lines.append("  (none captured — check 'export_debug.log' or browser console)")
		else:
			for e in errs:
				lines.append("  - %s" % str(e))
		lines.append("platform: %s  is_web=%s" % [OS.get_name(), str(OS.has_feature("web"))])
		lines.append("user_dir: %s" % OS.get_user_data_dir())
		_set_status("\n".join(lines), false)

func _set_status(text: String, ok: bool) -> void:
	# `text` may include bbcode tags. RichTextLabel will parse them.
	# Always print to stdout so the message is also visible in the browser
	# devtools console (web) or terminal (desktop).
	print("[VFXParamPanel] status (ok=%s): %s" % [ok, text])
	if status_label == null:
		return
	status_label.clear()
	status_label.append_text(text)
	status_label.modulate = Color(0.7, 1, 0.8, 1) if ok else Color(1, 0.75, 0.75, 1)
	status_label.visible = true
	# Errors stay on-screen for 30 s (so the user can read+copy them); successes
	# fade after 5 s.
	var lifetime := 5.0 if ok else 30.0
	var t := create_tween()
	t.tween_interval(lifetime)
	t.tween_property(status_label, "modulate:a", 0.0, 0.6)
	t.tween_callback(func() -> void:
		if is_instance_valid(status_label):
			status_label.visible = false
			status_label.modulate.a = 1.0
	)

func _on_test() -> void:
	if VFXFactory == null:
		return
	# Fire a test cast 3 m in front of the camera.
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var origin := cam.global_transform.origin
	var fwd := -cam.global_transform.basis.z
	var xform := Transform3D(Basis(), origin + fwd * 3.0)
	VFXFactory.spawn(_current_id, xform, get_tree().current_scene)

func toggle() -> void:
	visible = not visible
	if visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
