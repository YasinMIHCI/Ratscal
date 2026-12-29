shader_type canvas_item;
// The fire behind a number that got big (scripts/score_fx.gd): blocky
// flames, like everything drawn on the game's pixel grid. `power` 0..1 =
// how high they burn. Warmed up by scripts/shader_warmup.gd.

uniform float power : hint_range(0.0, 1.5) = 0.0;
uniform vec3 core : source_color = vec3(1.0, 0.74, 0.26);
uniform vec3 mid : source_color = vec3(0.98, 0.42, 0.1);
uniform vec3 edge : source_color = vec3(0.78, 0.08, 0.2);
uniform vec2 cells = vec2(56.0, 40.0);
uniform float seed = 0.0;

float hash(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 uv = (floor(UV * cells) + 0.5) / cells;
	float up = 1.0 - uv.y;
	float t = TIME * 1.9 + seed;
	float n = noise(vec2(uv.x * 7.0 + seed, uv.y * 4.5 + t * 1.6)) * 0.62
		+ noise(vec2(uv.x * 15.0 - seed, uv.y * 9.0 + t * 2.7)) * 0.38;
	// Lower on both sides, licking higher in the middle.
	float shape = 1.0 - pow(abs(uv.x - 0.5) * 2.0, 2.4);
	// Tongues: the noise counts more and more going up.
	float heat = power * shape * 0.92 - up + (n - 0.5) * 1.5 * sqrt(up) * clamp(power * 1.6, 0.0, 1.0);
	float a = step(0.0, heat) * step(0.02, power) * step(up, 0.98);
	vec3 c = mix(edge, mid, step(0.16, heat));
	c = mix(c, core, step(0.5, heat));
	COLOR = vec4(c, a * 0.92);
}
