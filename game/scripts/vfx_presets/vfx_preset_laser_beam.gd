class_name VFXPresetLaserBeam
extends RefCounted

# Laser beam preset: a single procedural cylinder mesh that extends forward
# along the player's +Z, with emission animating from `bright_color` (white
# default) to `emission_color` (purple default) over `fade_duration`, holds,
# then fades out. The damage volume is a capsule along the same axis.

static func defaults() -> Dictionary:
	return {
		"emission_color":  Color(0.72, 0.32, 1.0, 1.0),  # purple end
		"bright_color":    Color(1.0, 1.0, 1.0, 1.0),    # white start
		"beam_length":     12.0,
		"beam_radius":     0.18,
		"lifetime":        1.0,
		"fade_duration":   0.45,
		"damage":          45,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXLaserBeam.new()
	root.name = "VFX_LaserBeam"
	root.uniforms = uniforms.duplicate(true)
	return root
