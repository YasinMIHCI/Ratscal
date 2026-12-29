// Cobweb stretched across a ceiling corner: spokes fanning down from the
// top-center of the quad, sagging rings between them, holes and broken
// threads. Pixels that aren't thread are discarded (no transparency
// sorting). Lit, two-sided.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 thread_color : source_color = vec3(0.72, 0.7, 0.68);
uniform float aspect = 2.0;  // quad width / height
uniform float spokes = 9.0;
uniform float rings = 8.0;
uniform float seed = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	// Units: quad height = 1, width = aspect; web anchored at the top-center.
	vec2 p = (UV - vec2(0.5, 0.0)) * vec2(aspect, 1.0);
	float radius = min(aspect * 0.5, 1.0);
	float len = length(p);
	float r = len / radius;
	if (r > 1.0) {
		discard;
	}
	float a = atan(p.x, p.y);  // -PI/2 .. PI/2, 0 straight down
	float t = (a / 3.14159 + 0.5) * spokes;  // spoke index space
	float spoke_i = floor(t + 0.5);
	float spoke_d = abs(t - spoke_i) * 3.14159 / spokes * len;
	// Rings sag between spokes.
	float rr = (r + 0.05 * sin(fract(t) * 3.14159)) * rings;
	float ring_i = floor(rr + 0.5);
	float ring_d = abs(rr - ring_i) / rings * radius;
	// At least ~1 pixel wide, so threads don't vanish at a distance.
	float w = max(0.004, fwidth(len) * 0.9);
	float on_spoke = step(spoke_d, w);
	float on_ring = step(ring_d, w) * step(0.08, r);
	// Missing pieces: some ring segments and the tips of a few spokes.
	on_ring *= step(0.22, hash(vec2(ring_i, floor(t)) + seed));
	on_spoke *= step(r, 0.65 + 0.35 * hash(vec2(spoke_i, seed)));
	if (on_spoke + on_ring < 0.5) {
		discard;
	}
	ALBEDO = thread_color;
	ROUGHNESS = 0.6;
}
