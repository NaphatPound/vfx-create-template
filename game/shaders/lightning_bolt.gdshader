shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_opaque;

// Procedural lightning bolt — additive ribbon along +Z. The CPU script tweens
// `alpha` from 1 -> 0 over the bolt lifetime so it pops on then fades out.

uniform vec4 bolt_color : source_color = vec4(0.7, 0.9, 1.0, 1.0);
uniform float alpha = 1.0;

void fragment() {
	// Subtle horizontal striping along the bolt for jitter texture.
	float band = abs(sin(VERTEX.z * 17.0 + TIME * 35.0));
	float core = pow(1.0 - abs(UV.x - 0.5) * 2.0, 2.0);  // brighter at center
	vec3 c = bolt_color.rgb * (0.6 + 0.4 * band) * (0.5 + 0.5 * core);
	ALBEDO = c;
	ALPHA = alpha * core;
}
