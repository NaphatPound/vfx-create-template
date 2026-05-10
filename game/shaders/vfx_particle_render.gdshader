shader_type spatial;
render_mode unshaded, blend_add, depth_draw_opaque, cull_disabled;

// Render shader for the per-particle quad. Reads the COLOR set by the particle
// process shader and applies a soft circular alpha so the quad reads as a glowy
// puff instead of a sharp square. emission_color is forwarded so we can tint
// the additive output.

uniform vec4 emission_color : source_color = vec4(1.0);

void fragment() {
	vec2 uv = UV - vec2(0.5);
	float r = length(uv) * 2.0;       // 0 at center, 1 at edge
	float soft = smoothstep(1.0, 0.0, r);
	vec3 tinted = COLOR.rgb * emission_color.rgb;
	ALBEDO = tinted * soft;
	ALPHA = COLOR.a * soft;
}
