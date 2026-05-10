shader_type particles;

// Particle process shader for the VFX factory. Uniforms expose the params the
// in-game panel edits live. Compatibility-renderer-safe (no Forward+-only
// features) because the web export uses gl_compatibility.

uniform vec4  emission_color : source_color = vec4(1.0);
uniform float lifetime_uni : hint_range(0.05, 5.0) = 1.0;
uniform float start_scale  : hint_range(0.0, 5.0) = 0.5;
uniform float end_scale    : hint_range(0.0, 5.0) = 0.05;
uniform vec3  gravity = vec3(0.0, 1.5, 0.0);
uniform float spread_radians : hint_range(0.0, 3.14159) = 0.5;
uniform float noise_strength : hint_range(0.0, 4.0) = 0.5;
// 0 = sphere volume, 1 = cone (upward), 2 = sphere surface (outward shells)
uniform int   emission_shape = 0;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

vec3 hash33(float p) {
	return vec3(hash11(p), hash11(p + 17.13), hash11(p + 53.71));
}

vec3 random_in_sphere(uint seed) {
	float a = hash11(float(seed)) * 6.28318;
	float b = hash11(float(seed) + 11.7) * 3.14159 - 1.57079;
	float r = pow(hash11(float(seed) + 23.5), 0.3333);
	return vec3(cos(a) * cos(b), sin(b), sin(a) * cos(b)) * r;
}

vec3 random_on_sphere(uint seed) {
	float a = hash11(float(seed)) * 6.28318;
	float b = hash11(float(seed) + 7.7) * 3.14159 - 1.57079;
	return vec3(cos(a) * cos(b), sin(b), sin(a) * cos(b));
}

vec3 random_cone(uint seed, float spread) {
	float a = hash11(float(seed)) * 6.28318;
	float r = sin(spread) * hash11(float(seed) + 31.0);
	float h = cos(spread);
	return normalize(vec3(cos(a) * r, h, sin(a) * r));
}

void start() {
	uint seed = RANDOM_SEED + INDEX;
	vec3 dir;
	vec3 pos;
	if (emission_shape == 1) {
		// upward cone
		dir = random_cone(seed, spread_radians);
		pos = vec3(0.0);
	} else if (emission_shape == 2) {
		// sphere surface, outward
		dir = random_on_sphere(seed);
		pos = dir * 0.05;
	} else {
		// sphere volume
		dir = random_in_sphere(seed);
		pos = vec3(0.0);
	}
	float speed = 1.5 + hash11(float(seed) + 91.0) * 1.0;
	TRANSFORM[3].xyz = pos;
	VELOCITY = dir * speed;
	COLOR = emission_color;
	CUSTOM = vec4(0.0, lifetime_uni, 0.0, 0.0);
}

void process() {
	float t = clamp(1.0 - LIFETIME, 0.0, 1.0);  // 0 at start -> 1 at end
	float s = mix(start_scale, end_scale, t);
	TRANSFORM[0].xyz = vec3(s, 0.0, 0.0);
	TRANSFORM[1].xyz = vec3(0.0, s, 0.0);
	TRANSFORM[2].xyz = vec3(0.0, 0.0, s);
	// gravity
	VELOCITY += gravity * DELTA;
	// noise wobble
	if (noise_strength > 0.0) {
		vec3 n = hash33(float(RANDOM_SEED + INDEX) + TIME * 0.7) - 0.5;
		VELOCITY += n * noise_strength * DELTA * 4.0;
	}
	// fade alpha along lifetime; preserve emission color hue
	float a = emission_color.a * (1.0 - t * t);
	COLOR = vec4(emission_color.rgb, a);
}
