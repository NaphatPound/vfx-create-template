class_name VFXThunderStrike
extends Node3D

# Caster node for the "thunder strike" preset. On _ready it:
#  - Moves the strike point a few meters ahead of the player and snaps to
#    ground level.
#  - Builds a procedural zigzag bolt mesh (two crossed ribbons in XY and YZ
#    planes so it reads as a 3D bolt from any camera angle) extending from
#    the ground up into the sky.
#  - Fires a one-shot ring of yellow ground sparks scattered in a disk around
#    the impact point.
#  - Drops an OmniLight3D for the bright instant-flash.
#  - Drops a cylindrical Area3D damage volume centred on the impact.
#  - Tweens emission + light color from `bright_color` (white) to
#    `emission_color` (yellow) over `fade_duration`, holds, then fades alpha
#    + light energy to 0.

var uniforms: Dictionary = {}

# Animation state. The bolt is composed of three layers:
#   1. _bolt_inst         — main central billboard, brightest, cycles full main frames
#   2. _side_bolts[]      — N skinny side-branches arranged in a ring around the
#                            main bolt, each cycling its own random main frame at
#                            its own intensity
#   3. _glow_inst         — wide, dim halo behind the main bolt (low frequency
#                            flicker, gives the "this strike is BIG" feel)
const FRAME_SWAP := 0.045   # ~22 fps — real lightning flickers in this range
var _bolt_inst: MeshInstance3D = null
var _bolt_mat: StandardMaterial3D = null
var _glow_inst: MeshInstance3D = null
var _glow_mat: StandardMaterial3D = null
var _side_bolts: Array[MeshInstance3D] = []
var _side_mats: Array[StandardMaterial3D] = []
var _frames: Array[Texture2D] = []
var _spark_frames: Array[Texture2D] = []
# Cached spark atlas (horizontal strip of all spark sprites). Built once
# per VFXThunderStrike instance from `_spark_frames`. Particles use this +
# `particles_anim_h_frames` so each *particle* cycles through all sprites
# during its lifetime — feedback was "spark ดูเหมือนกันเกินไป ไม่ใช่ภาพ
# เดียวนิ่งๆ อยากให้ขยับหลายๆเฟรมเหมือนสายฟ้าจริง".
var _spark_atlas: ImageTexture = null
var _spark_atlas_count: int = 0
# Ground-crackle texture frames (top-down circular lightning on the floor).
# Cycled in _process so the pattern animates instead of holding one shape.
var _ground_frames: Array[Texture2D] = []
var _ground_inst: MeshInstance3D = null
var _ground_mat: StandardMaterial3D = null
const GROUND_FRAME_SWAP := 0.08   # ~12 fps — slower than main bolt to feel like "flowing" rather than "flickering"
var _ground_acc: float = 0.0
var _frame_acc: float = 0.0
var _bolt_height_cached: float = 18.0
var _bolt_segments_cached: int = 14
var _bolt_width_cached: float = 0.06
var _animate: bool = true

func _ready() -> void:
	var bolt_height: float     = float(uniforms.get("bolt_height", 18.0))
	var bolt_segments: int     = int(uniforms.get("bolt_segments", 14))
	var bolt_width: float      = float(uniforms.get("bolt_width", 0.18))
	var lifetime: float        = float(uniforms.get("lifetime", 1.2))
	var fade_duration: float   = clamp(float(uniforms.get("fade_duration", 0.4)), 0.05, lifetime - 0.05)
	var bright: Color          = uniforms.get("bright_color", Color(1, 1, 1, 1))
	var yellow: Color          = uniforms.get("emission_color", Color(1.0, 0.92, 0.3, 1.0))
	var damage: int            = int(uniforms.get("damage", 60))
	var strike_distance: float = float(uniforms.get("strike_distance", 4.0))
	var sparks_count: int      = int(uniforms.get("ground_sparks_count", 80))
	var sparks_radius: float   = float(uniforms.get("ground_sparks_radius", 3.0))
	var ground_y: float        = float(uniforms.get("ground_y", 0.0))
	_animate                   = bool(uniforms.get("bolt_animate", true))
	# Move strike point: ahead of the player, then snap to ground.
	var fwd: Vector3 = global_transform.basis.z.normalized()
	if fwd.length() < 0.01:
		fwd = Vector3(0, 0, 1)
	global_position += fwd * strike_distance
	global_position.y = ground_y
	# 1) Bolt visual: thin animated procedural ribbon, with optional textured
	#    overlay frames if codex-generated lightning_frame_01..N.png exist.
	#    The mesh re-jitters every FRAME_SWAP seconds so the bolt looks like
	#    real arcing lightning, not a frozen billboard.
	_bolt_height_cached = bolt_height
	_bolt_segments_cached = bolt_segments
	_bolt_width_cached = bolt_width
	# Try to load up to 8 frame textures; cycle them on the same quad for an
	# extra layer of "this lightning is alive" beyond the mesh re-jitter.
	for i in range(1, 9):
		var p := "res://assets/textures/lightning_frame_%02d.png" % i
		if ResourceLoader.exists(p):
			var tex: Texture2D = load(p)
			if tex != null:
				_frames.append(tex)
	# Single-frame fallback (the original codex texture from LOG-0020).
	if _frames.is_empty() and ResourceLoader.exists("res://assets/textures/lightning_bolt.png"):
		var single: Texture2D = load("res://assets/textures/lightning_bolt.png")
		if single != null:
			_frames.append(single)
	# Spark sprite frames for ground particles (replaces the soft-dot if any
	# exist). Loaded once here so the GroundSparks emitter can pick them up.
	for i in range(1, 9):
		var sp := "res://assets/textures/spark_%02d.png" % i
		if ResourceLoader.exists(sp):
			var stex: Texture2D = load(sp)
			if stex != null:
				_spark_frames.append(stex)
	# Build the horizontal-strip spark atlas if we have ≥2 frames.
	if _spark_frames.size() >= 2:
		_spark_atlas = _build_spark_atlas()
		_spark_atlas_count = _spark_frames.size()
	# Load ground-crackle frames (top-down round lightning on the floor).
	for i in range(1, 9):
		var gp := "res://assets/textures/ground_crackle_%02d.png" % i
		if ResourceLoader.exists(gp):
			var gtex: Texture2D = load(gp)
			if gtex != null:
				_ground_frames.append(gtex)
	_bolt_inst = MeshInstance3D.new()
	_bolt_inst.name = "Bolt"
	_bolt_mat = StandardMaterial3D.new()
	_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bolt_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_bolt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bolt_mat.albedo_color = Color(bright.r, bright.g, bright.b, 1.0)
	_bolt_mat.emission_enabled = true
	_bolt_mat.emission = bright
	_bolt_mat.emission_energy_multiplier = 7.0
	if not _frames.is_empty():
		# Textured billboard. The procedural mesh path is skipped here
		# because that mesh has no UVs — applying a texture to it samples
		# the corner pixel (which is transparent in the codex frames) and
		# makes the whole bolt invisible. Each frame is cycled in _process.
		var quad := QuadMesh.new()
		# Main bolt visible width — scale bolt_width up for the textured
		# silhouette. Default 0.06 → 2.4m wide.
		var visual_w: float = max(0.4, bolt_width * 40.0)
		quad.size = Vector2(visual_w, bolt_height)
		quad.center_offset = Vector3(0, bolt_height * 0.5, 0)
		_bolt_inst.mesh = quad
		_bolt_mat.albedo_texture = _frames[0]
		_bolt_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		_bolt_mat.billboard_keep_scale = true
		_bolt_mat.emission_energy_multiplier = 12.0   # boosted: 7 → 12
	else:
		_bolt_inst.mesh = _build_bolt_mesh(bolt_height, bolt_segments, bolt_width)
	_bolt_inst.material_override = _bolt_mat
	add_child(_bolt_inst)
	# 1b) Wide dim glow halo behind the main bolt — gives the strike weight.
	if not _frames.is_empty():
		var glow_w: float = max(2.0, bolt_width * 90.0)   # ~5.4m default
		_glow_inst = MeshInstance3D.new()
		_glow_inst.name = "Glow"
		var gquad := QuadMesh.new()
		gquad.size = Vector2(glow_w, bolt_height * 1.05)
		gquad.center_offset = Vector3(0, bolt_height * 0.5, 0)
		_glow_inst.mesh = gquad
		_glow_mat = StandardMaterial3D.new()
		_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glow_mat.albedo_color = Color(bright.r, bright.g, bright.b, 0.55)
		_glow_mat.emission_enabled = true
		_glow_mat.emission = bright
		_glow_mat.emission_energy_multiplier = 3.0
		_glow_mat.albedo_texture = _frames[0]
		_glow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		_glow_mat.billboard_keep_scale = true
		_glow_inst.material_override = _glow_mat
		# Place glow slightly behind/below so it never z-fights with main.
		_glow_inst.position = Vector3(0, 0, -0.05)
		add_child(_glow_inst)
	# 1c) Side-branch bolts: N thin billboards arranged at offsets around
	# the main strike. Each picks a random main frame and a random intensity
	# so the cluster reads as one chaotic flash, not 5 identical clones.
	var side_count: int = int(uniforms.get("side_branch_count", 5))
	var side_radius: float = float(uniforms.get("side_branch_radius", 0.55))
	var side_height_var: float = 0.45  # 1 - this = min height ratio of main
	if not _frames.is_empty() and side_count > 0:
		var visual_w_main: float = max(0.4, bolt_width * 40.0)
		for i in side_count:
			var angle: float = (float(i) / float(side_count)) * TAU + randf_range(-0.4, 0.4)
			var offset := Vector3(cos(angle) * side_radius, 0.0, sin(angle) * side_radius)
			var side := MeshInstance3D.new()
			side.name = "SideBranch%d" % i
			var sq := QuadMesh.new()
			var h_ratio: float = randf_range(1.0 - side_height_var, 1.0)
			sq.size = Vector2(visual_w_main * 0.45, bolt_height * h_ratio)
			sq.center_offset = Vector3(0, sq.size.y * 0.5, 0)
			side.mesh = sq
			var smat := StandardMaterial3D.new()
			smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			smat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			smat.cull_mode = BaseMaterial3D.CULL_DISABLED
			smat.albedo_color = Color(bright.r, bright.g, bright.b, randf_range(0.55, 0.85))
			smat.emission_enabled = true
			smat.emission = bright
			smat.emission_energy_multiplier = randf_range(3.0, 6.0)
			smat.albedo_texture = _frames[randi() % _frames.size()]
			smat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			smat.billboard_keep_scale = true
			side.material_override = smat
			side.position = offset
			add_child(side)
			_side_bolts.append(side)
			_side_mats.append(smat)
	# 2) Flash light at ground impact — boosted (was 6 → 10 energy).
	var light := OmniLight3D.new()
	light.name = "FlashLight"
	light.light_color = bright
	light.light_energy = 10.0
	light.omni_range = max(5.0, sparks_radius * 5.0)
	light.position = Vector3(0, 1.0, 0)
	add_child(light)
	# 2b) Ground impact — 3 concentric discs that expand outward like a
	# shockwave ripple. Inner ring is brightest+smallest, outer rings are
	# dimmer+larger. Each ring scales up over fade time and fades alpha to
	# 0, giving the "energy bleeds outward then dissipates" feel.
	var ring_specs := [
		# [size_factor, start_alpha, energy, scale_factor]
		[0.30, 0.65, 2.5, 1.20],   # inner core (brightest, barely grows)
		[0.55, 0.40, 1.4, 1.55],   # middle ring (moderate growth)
		[0.85, 0.22, 0.8, 1.95],   # outer ring (dimmest, biggest growth)
	]
	var disc_mats: Array[StandardMaterial3D] = []
	var disc_nodes: Array[MeshInstance3D] = []
	for spec in ring_specs:
		var size_f: float = float(spec[0])
		var start_a: float = float(spec[1])
		var energy: float = float(spec[2])
		var ring := MeshInstance3D.new()
		ring.name = "ImpactRing_%d" % disc_nodes.size()
		var ring_mesh := CylinderMesh.new()
		ring_mesh.top_radius = sparks_radius * size_f
		ring_mesh.bottom_radius = sparks_radius * size_f
		ring_mesh.height = 0.04
		ring.mesh = ring_mesh
		# Stack with tiny y-offset so bigger rings render under inner ones
		# (additive blend means stacking order matters less for color but
		# matters for any shadow/depth interactions later).
		ring.position = Vector3(0, 0.02 + float(disc_nodes.size()) * 0.005, 0)
		var rmat := StandardMaterial3D.new()
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		rmat.albedo_color = Color(bright.r, bright.g, bright.b, start_a)
		rmat.emission_enabled = true
		rmat.emission = bright
		rmat.emission_energy_multiplier = energy
		ring.material_override = rmat
		add_child(ring)
		disc_nodes.append(ring)
		disc_mats.append(rmat)
	# 2c) Ground crackle — round/circular lightning texture lying flat on
	# the ground, animated by cycling frames. Sits on top of the impact
	# rings so the lightning pattern appears to crawl across the scorch.
	if not _ground_frames.is_empty():
		var crackle_size: float = sparks_radius * 1.4   # medium per user request
		_ground_inst = MeshInstance3D.new()
		_ground_inst.name = "GroundCrackle"
		var gquad := QuadMesh.new()
		gquad.size = Vector2(crackle_size, crackle_size)
		_ground_inst.mesh = gquad
		# Lay flat: rotate -90° on X so the quad's natural +Z normal points up.
		_ground_inst.rotation = Vector3(deg_to_rad(-90.0), 0.0, 0.0)
		_ground_inst.position = Vector3(0, 0.08, 0)   # slightly above rings
		_ground_mat = StandardMaterial3D.new()
		_ground_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ground_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ground_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_ground_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_ground_mat.albedo_color = Color(bright.r, bright.g, bright.b, 1.0)
		_ground_mat.emission_enabled = true
		_ground_mat.emission = bright
		_ground_mat.emission_energy_multiplier = 4.0
		_ground_mat.albedo_texture = _ground_frames[0]
		_ground_inst.material_override = _ground_mat
		add_child(_ground_inst)
	# 3) Ground sparks — for each loaded spark sprite, spawn its own
	# GPUParticles3D emitter sharing the same ring + physics setup. Each
	# emitter gets `sparks_count / N` particles so the total particle
	# budget is preserved but the visible variety multiplies. Falls back
	# to a single emitter using the soft-dot if no spark sprites loaded.
	var n_emitters: int = max(1, _spark_frames.size())
	var per_emitter: int = max(8, sparks_count / n_emitters)
	for spark_idx in n_emitters:
		var sparks := GPUParticles3D.new()
		sparks.name = "GroundSparks_%d" % spark_idx
		sparks.lifetime = 0.6
		sparks.amount = per_emitter
		sparks.one_shot = true
		# Stagger explosiveness slightly per emitter so they don't all
		# fire on the exact same physics frame — gives the sparks a
		# subtle "rolling thunder" feel instead of a single pop.
		sparks.explosiveness = 0.6 + float(spark_idx) * 0.05
		sparks.emitting = false
		var spark_pm := ParticleProcessMaterial.new()
		spark_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		spark_pm.emission_ring_radius = sparks_radius
		spark_pm.emission_ring_inner_radius = 0.0
		spark_pm.emission_ring_height = 0.05
		spark_pm.emission_ring_axis = Vector3(0, 1, 0)
		spark_pm.direction = Vector3(0, 1, 0)
		spark_pm.spread = 35.0
		spark_pm.gravity = Vector3(0, -10, 0)
		# Slight per-emitter velocity variation so each sprite type has
		# its own "energy signature".
		spark_pm.initial_velocity_min = 2.0 + float(spark_idx) * 0.3
		spark_pm.initial_velocity_max = 5.5 + float(spark_idx) * 0.5
		# Per-particle animation_offset random — each spark instance
		# starts at a random rotation, multiplying visual variety even
		# within one emitter.
		spark_pm.angular_velocity_min = -180.0
		spark_pm.angular_velocity_max = 180.0
		if not _spark_frames.is_empty():
			spark_pm.scale_min = 0.5 + float(spark_idx) * 0.05
			spark_pm.scale_max = 1.3 + float(spark_idx) * 0.1
		else:
			spark_pm.scale_min = 0.08
			spark_pm.scale_max = 0.2
		# Per-particle frame animation: each particle starts at a random
		# frame in the atlas (anim_offset 0..1) and cycles through the
		# whole strip at a random speed. This is what makes each spark look
		# like *its own* tiny lightning rather than a frozen sprite.
		if _spark_atlas != null:
			spark_pm.anim_offset_min = 0.0
			spark_pm.anim_offset_max = 1.0
			spark_pm.anim_speed_min = 4.0
			spark_pm.anim_speed_max = 12.0
		spark_pm.color = yellow
		# White at birth → transparent yellow at end (per-particle alpha).
		var sgrad := Gradient.new()
		sgrad.set_color(0, Color(1, 1, 1, 1))
		sgrad.set_color(1, Color(yellow.r, yellow.g, yellow.b, 0))
		var sgtex := GradientTexture1D.new()
		sgtex.gradient = sgrad
		spark_pm.color_ramp = sgtex
		sparks.process_material = spark_pm
		var spark_quad := QuadMesh.new()
		spark_quad.size = Vector2(0.5, 0.5) if not _spark_frames.is_empty() else Vector2(0.18, 0.18)
		var spark_mat := StandardMaterial3D.new()
		spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		spark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		spark_mat.vertex_color_use_as_albedo = true
		spark_mat.albedo_color = yellow
		# Atlas-mode: every emitter shares the horizontal strip atlas, and
		# StandardMaterial3D's particles_anim_h_frames tells the particle
		# system how to slice the UVs. Combined with the per-particle
		# anim_offset+anim_speed above, each particle plays through all
		# sprites at its own pace — sparks look like real arcing lightning
		# instead of a frozen sprite. Single-sprite/no-sprite fallbacks
		# preserved.
		if _spark_atlas != null:
			spark_mat.albedo_texture = _spark_atlas
			spark_mat.particles_anim_h_frames = _spark_atlas_count
			spark_mat.particles_anim_v_frames = 1
			spark_mat.particles_anim_loop = true
		elif not _spark_frames.is_empty():
			spark_mat.albedo_texture = _spark_frames[spark_idx % _spark_frames.size()]
		else:
			spark_mat.albedo_texture = VFXPresetCommon.get_soft_dot_texture()
		spark_quad.material = spark_mat
		sparks.draw_pass_1 = spark_quad
		add_child(sparks)
		sparks.emitting = true
	# 4) Damage volume: short cylinder centred on impact.
	var area := Area3D.new()
	area.name = "DamageVolume"
	area.collision_layer = 1 << 5
	area.collision_mask = 1 << 4
	area.monitoring = true
	var shape := CollisionShape3D.new()
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = max(0.5, sparks_radius * 0.7)
	cyl_shape.height = 4.0
	shape.shape = cyl_shape
	shape.position = Vector3(0, 2.0, 0)
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(func(b: Node) -> void:
		if b.has_method("take_damage"):
			var b3 := b as Node3D
			var dir: Vector3 = Vector3(0, -1, 0)
			if b3 != null:
				dir = (b3.global_position - global_position).normalized()
				dir.y = -0.3   # bias slight downward "smash"
			b.call("take_damage", damage, dir)
	)
	area.area_entered.connect(func(a: Area3D) -> void:
		var parent_owner := a.get_parent()
		if parent_owner == null or not parent_owner.has_method("take_damage"):
			return
		var p3 := parent_owner as Node3D
		var dir: Vector3 = Vector3(0, -1, 0)
		if p3 != null:
			dir = (p3.global_position - global_position).normalized()
			dir.y = -0.3
		parent_owner.call("take_damage", damage, dir)
	)
	# 5) Animation phases — covers main bolt, glow, side branches, light,
	# and ground impact disc all in lockstep.
	# Each impact ring gets its own tween: white→yellow shift in 0.12s,
	# scales up by its `scale_factor` over the lifetime, alpha fades to 0
	# at the end. Inner rings barely grow; outer rings expand most.
	var disc_total: float = max(0.4, lifetime - 0.1)
	for i in disc_nodes.size():
		var ring_node: MeshInstance3D = disc_nodes[i]
		var rmat: StandardMaterial3D = disc_mats[i]
		var scale_factor: float = float(ring_specs[i][3])
		var rt := ring_node.create_tween()
		# Shift to yellow quickly so the disc doesn't sit pure-white.
		rt.tween_property(rmat, "albedo_color", Color(yellow.r, yellow.g, yellow.b, rmat.albedo_color.a), 0.12)
		rt.parallel().tween_property(rmat, "emission", yellow, 0.12)
		rt.parallel().tween_property(rmat, "emission_energy_multiplier", rmat.emission_energy_multiplier * 0.5, 0.12)
		# Scale-out + alpha fade from t=0 to disc_total in parallel.
		rt.parallel().tween_property(ring_node, "scale", Vector3(scale_factor, 1.0, scale_factor), disc_total)
		rt.parallel().tween_property(rmat, "albedo_color:a", 0.0, disc_total)
		rt.parallel().tween_property(rmat, "emission_energy_multiplier", 0.0, disc_total)
	# Ground crackle gets its own tween: white→yellow shift in fade_duration,
	# hold, then alpha+energy fade. Runs in parallel with rings.
	if _ground_mat != null:
		var gt := create_tween()
		gt.tween_property(_ground_mat, "albedo_color", Color(yellow.r, yellow.g, yellow.b, 1.0), fade_duration)
		gt.parallel().tween_property(_ground_mat, "emission", yellow, fade_duration)
		gt.parallel().tween_property(_ground_mat, "emission_energy_multiplier", 1.6, fade_duration)
		var ghold: float = max(0.05, lifetime - fade_duration - 0.3)
		gt.tween_interval(ghold)
		gt.tween_property(_ground_mat, "albedo_color:a", 0.0, 0.3)
		gt.parallel().tween_property(_ground_mat, "emission_energy_multiplier", 0.0, 0.3)
	var t := create_tween()
	# Phase 1: white → yellow on every bright material.
	t.tween_property(_bolt_mat, "albedo_color", Color(yellow.r, yellow.g, yellow.b, 1.0), fade_duration)
	t.parallel().tween_property(_bolt_mat, "emission", yellow, fade_duration)
	t.parallel().tween_property(_bolt_mat, "emission_energy_multiplier", 4.0, fade_duration)
	t.parallel().tween_property(light, "light_color", yellow, fade_duration)
	t.parallel().tween_property(light, "light_energy", 4.0, fade_duration)
	# Disc gets its OWN faster tween (below) so it doesn't sit white for the
	# whole fade_duration — feedback was "ขาวนานเกินไป".
	if _glow_mat != null:
		t.parallel().tween_property(_glow_mat, "albedo_color", Color(yellow.r, yellow.g, yellow.b, 0.55), fade_duration)
		t.parallel().tween_property(_glow_mat, "emission", yellow, fade_duration)
		t.parallel().tween_property(_glow_mat, "emission_energy_multiplier", 1.2, fade_duration)
	for sm in _side_mats:
		t.parallel().tween_property(sm, "albedo_color:r", yellow.r, fade_duration)
		t.parallel().tween_property(sm, "albedo_color:g", yellow.g, fade_duration)
		t.parallel().tween_property(sm, "albedo_color:b", yellow.b, fade_duration)
		t.parallel().tween_property(sm, "emission", yellow, fade_duration)
		t.parallel().tween_property(sm, "emission_energy_multiplier", 1.5, fade_duration)
	# Hold.
	var hold: float = max(0.05, lifetime - fade_duration - 0.3)
	t.tween_interval(hold)
	# Disable damage when entering fade.
	t.tween_callback(func() -> void:
		if is_instance_valid(area):
			area.monitoring = false
	)
	# Fade out: alpha + emission in parallel for every layer.
	t.tween_property(_bolt_mat, "albedo_color:a", 0.0, 0.3)
	t.parallel().tween_property(_bolt_mat, "emission_energy_multiplier", 0.0, 0.3)
	t.parallel().tween_property(light, "light_energy", 0.0, 0.3)
	# disc fade-out handled by its own tween below.
	if _glow_mat != null:
		t.parallel().tween_property(_glow_mat, "albedo_color:a", 0.0, 0.3)
		t.parallel().tween_property(_glow_mat, "emission_energy_multiplier", 0.0, 0.3)
	for sm in _side_mats:
		t.parallel().tween_property(sm, "albedo_color:a", 0.0, 0.3)
		t.parallel().tween_property(sm, "emission_energy_multiplier", 0.0, 0.3)
	t.tween_callback(queue_free)

func _process(delta: float) -> void:
	if not _animate:
		return
	# Ground crackle has its own slower frame swap (12 fps) — feels more
	# like "lightning crawling along the ground" than fast bolt flicker.
	if _ground_mat != null and _ground_frames.size() > 1:
		_ground_acc += delta
		if _ground_acc >= GROUND_FRAME_SWAP:
			_ground_acc = 0.0
			_ground_mat.albedo_texture = _ground_frames[randi() % _ground_frames.size()]
	if not is_instance_valid(_bolt_inst):
		return
	_frame_acc += delta
	if _frame_acc < FRAME_SWAP:
		return
	_frame_acc = 0.0
	if _frames.size() > 1 and _bolt_mat != null:
		# Main: random frame each tick.
		_bolt_mat.albedo_texture = _frames[randi() % _frames.size()]
		# Glow: lower-frequency swap (1-in-3) so it visually "lags" the main
		# and the strike doesn't read as one cohesive object.
		if _glow_mat != null and randf() < 0.33:
			_glow_mat.albedo_texture = _frames[randi() % _frames.size()]
		# Side branches: each swap independently with 60% chance per tick so
		# the cluster has staggered flickers instead of one synced strobe.
		for i in _side_mats.size():
			if randf() < 0.6:
				_side_mats[i].albedo_texture = _frames[randi() % _frames.size()]
				# Re-randomise intensity per tick for that "arc twitching"
				# vibe.
				_side_mats[i].emission_energy_multiplier = randf_range(2.5, 5.5)
	elif _frames.is_empty() and _bolt_inst.mesh is ArrayMesh:
		_bolt_inst.mesh = _build_bolt_mesh(_bolt_height_cached, _bolt_segments_cached, _bolt_width_cached)

func _build_spark_atlas() -> ImageTexture:
	# Build a horizontal strip from every loaded spark sprite. All sprites
	# are normalised to the largest input dimensions so cells line up.
	# Returns null if anything goes wrong; callers fall back gracefully.
	if _spark_frames.size() < 2:
		return null
	var images: Array[Image] = []
	var max_w: int = 0
	var max_h: int = 0
	for tex in _spark_frames:
		var img: Image = tex.get_image()
		if img == null:
			continue
		images.append(img)
		max_w = max(max_w, img.get_width())
		max_h = max(max_h, img.get_height())
	if images.is_empty() or max_w == 0 or max_h == 0:
		return null
	var n: int = images.size()
	var atlas := Image.create(max_w * n, max_h, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	for i in n:
		var src: Image = images[i]
		# Operate on a copy so we don't mutate the cached resource Image.
		var work: Image = src.duplicate() as Image
		if work.get_format() != Image.FORMAT_RGBA8:
			work.convert(Image.FORMAT_RGBA8)
		if work.get_width() != max_w or work.get_height() != max_h:
			work.resize(max_w, max_h, Image.INTERPOLATE_LANCZOS)
		atlas.blit_rect(work, Rect2i(0, 0, max_w, max_h), Vector2i(i * max_w, 0))
	return ImageTexture.create_from_image(atlas)

static func _build_bolt_mesh(height: float, segments: int, width: float) -> ArrayMesh:
	# Two crossed ribbons (XY and YZ planes) so the bolt reads as a 3D shape
	# regardless of camera angle. Each ribbon is a triangle list (not strip)
	# because each segment uses different jitter and we don't want the strip
	# topology to bridge weirdly.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var jitter_x: Array[float] = []
	var jitter_z: Array[float] = []
	for i in range(segments + 1):
		if i == 0 or i == segments:
			jitter_x.append(0.0)
			jitter_z.append(0.0)
		else:
			jitter_x.append((randf() - 0.5) * 0.7)
			jitter_z.append((randf() - 0.5) * 0.7)
	# Ribbon 1: XY plane.
	for i in range(segments):
		var y0: float = float(i) / float(segments) * height
		var y1: float = float(i + 1) / float(segments) * height
		var x0: float = jitter_x[i]
		var x1: float = jitter_x[i + 1]
		st.add_vertex(Vector3(x0 - width, y0, 0))
		st.add_vertex(Vector3(x0 + width, y0, 0))
		st.add_vertex(Vector3(x1 + width, y1, 0))
		st.add_vertex(Vector3(x0 - width, y0, 0))
		st.add_vertex(Vector3(x1 + width, y1, 0))
		st.add_vertex(Vector3(x1 - width, y1, 0))
	# Ribbon 2: YZ plane.
	for i in range(segments):
		var y0: float = float(i) / float(segments) * height
		var y1: float = float(i + 1) / float(segments) * height
		var z0: float = jitter_z[i]
		var z1: float = jitter_z[i + 1]
		st.add_vertex(Vector3(0, y0, z0 - width))
		st.add_vertex(Vector3(0, y0, z0 + width))
		st.add_vertex(Vector3(0, y1, z1 + width))
		st.add_vertex(Vector3(0, y0, z0 - width))
		st.add_vertex(Vector3(0, y1, z1 + width))
		st.add_vertex(Vector3(0, y1, z1 - width))
	return st.commit()
