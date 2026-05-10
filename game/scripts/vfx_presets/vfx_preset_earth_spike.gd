class_name VFXPresetEarthSpike
extends RefCounted

# Earth spike preset: 6 procedural rock spikes erupt from the ground in a
# forward line, low-to-tall progression, with small stone-debris particles
# bursting around each rock as it breaks the surface. A cracked-earth
# decal flashes under each rock if `cracked_earth_NN.png` textures exist.

static func defaults() -> Dictionary:
	return {
		"emission_color":   Color(0.42, 0.32, 0.22, 1.0),   # used by panel framework; not really emissive
		"rock_color":       Color(0.42, 0.32, 0.22, 1.0),
		"spike_count":      6,
		"spike_spacing":    1.6,
		"first_distance":   1.6,
		"height_min":       0.6,
		"height_max":       2.6,
		"size_min":         0.35,
		"size_max":         0.7,
		"rise_duration":    0.35,
		"stagger":          0.09,
		"hold_duration":    0.6,
		"fade_duration":    0.5,
		"debris_count":     18,
		"ground_y":         0.0,
		"damage":           35,
	}

static func build(uniforms: Dictionary) -> Node3D:
	var root := VFXEarthSpike.new()
	root.name = "VFX_EarthSpike"
	root.uniforms = uniforms.duplicate(true)
	return root
