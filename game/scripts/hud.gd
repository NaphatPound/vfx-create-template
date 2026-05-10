extends CanvasLayer

@onready var hp_bar: ProgressBar = $Margin/V/HP
@onready var preset_label: Label = $Margin/V/Preset
@onready var frame_label: Label = $Margin/V/FrameTime
@onready var hint_label: Label = $Margin/V/Hint

var _frame_acc: float = 0.0
var _frame_count: int = 0

func _ready() -> void:
	hint_label.text = "1-6 cast    F1 panel    LMB attack    WASD/Space move"
	if VFXFactory:
		VFXFactory.preset_changed.connect(_on_preset_changed)

func _on_preset_changed(id: String) -> void:
	preset_label.text = "PRESET: %s" % id

func _process(delta: float) -> void:
	_frame_acc += delta
	_frame_count += 1
	if _frame_acc >= 0.5:
		var avg_ms := (_frame_acc / float(_frame_count)) * 1000.0
		var fps := int(round(1000.0 / avg_ms))
		frame_label.text = "%.1f ms / %d FPS" % [avg_ms, fps]
		_frame_acc = 0.0
		_frame_count = 0

func set_hp(value: float, max_value: float) -> void:
	hp_bar.max_value = max_value
	hp_bar.value = value

func set_preset(id: String) -> void:
	preset_label.text = "PRESET: %s" % id
