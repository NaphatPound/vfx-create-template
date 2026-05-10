class_name VFXPresetThunderStrike
extends RefCounted

# Thunder strike preset: a vertical lightning bolt slams down from the sky
# in front of the player, with a yellow ring of ground sparks scattering
# randomly around the impact point. Bolt + sparks + flash light all start
# bright white and tween to yellow over `fade_duration`, hold, then fade.

static func defaults() -> Dictionary:
	return {
		"emission_color":        Color(1.0, 0.92, 0.3, 1.0),   # yellow end
		"bright_color":          Color(1.0, 1.0, 1.0, 1.0),    # white start
		"bolt_height":           18.0,
		"bolt_segments":         18,
		"bolt_width":            0.06,
		"bolt_animate":          true,
		"strike_distance":       4.0,
		"ground_sparks_count":   180,
		"ground_sparks_radius":  3.5,
		"side_branch_count":     5,
		"side_branch_radius":    0.55,
		"ground_y":              0.0,
		"lifetime":              1.2,
		"fade_duration":         0.4,
		"damage":                60,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXThunderStrike.new()
	root.name = "VFX_ThunderStrike"
	root.uniforms = uniforms.duplicate(true)
	return root
