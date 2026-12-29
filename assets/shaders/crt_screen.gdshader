// Old CRT TV screen showing SMPTE-style color bars, with scanlines, a slow
// rolling band, a bit of noise and darkened rounded corners. Unshaded: the
// screen is its own light source (and feeds the glow).
shader_type spatial;
render_mode unshaded, cull_back;

uniform float brightness = 1.25;
uniform float noise_amount = 0.06;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 bars(vec2 uv) {
	// Top 67 %: seven bars. Then a thin reversed strip, then the bottom row.
	float x = uv.x;
	int i = int(floor(x * 7.0));
	if (uv.y < 0.67) {
		if (i == 0) return vec3(0.75);
		if (i == 1) return vec3(0.75, 0.75, 0.0);
		if (i == 2) return vec3(0.0, 0.75, 0.75);
		if (i == 3) return vec3(0.0, 0.75, 0.0);
		if (i == 4) return vec3(0.75, 0.0, 0.75);
		if (i == 5) return vec3(0.75, 0.0, 0.0);
		return vec3(0.0, 0.0, 0.75);
	}
	if (uv.y < 0.75) {
		if (i == 0) return vec3(0.0, 0.0, 0.75);
		if (i == 2) return vec3(0.75, 0.0, 0.75);
		if (i == 4) return vec3(0.0, 0.75, 0.75);
		if (i == 6) return vec3(0.75);
		return vec3(0.07);
	}
	float k = x * 6.0;
	if (k < 1.0) return vec3(0.0, 0.13, 0.3);
	if (k < 2.0) return vec3(1.0);
	if (k < 3.0) return vec3(0.2, 0.0, 0.42);
	if (k < 5.0) return vec3(0.07);
	return vec3(0.12);
}

void fragment() {
	vec2 uv = UV;
	// Slight horizontal wobble.
	uv.x += sin(uv.y * 40.0 + TIME * 3.0) * 0.0015;
	vec3 col = bars(uv);
	// Scanlines + rolling bright band.
	col *= 0.82 + 0.18 * sin(uv.y * 420.0);
	col *= 0.92 + 0.12 * smoothstep(0.0, 0.08, 0.08 - abs(fract(uv.y - TIME * 0.12) - 0.5));
	// Per-frame noise (24 fps, like grainy video).
	float n = hash(floor(uv * vec2(160.0, 120.0)) + floor(TIME * 24.0) * 1.7);
	col += (n - 0.5) * noise_amount;
	// Rounded, darkened corners of the tube.
	vec2 d = abs(uv - 0.5) * 2.0;
	float corner = length(max(d - vec2(0.82, 0.78), vec2(0.0))) * 5.0;
	col *= 1.0 - smoothstep(0.0, 1.0, corner);
	col *= 1.0 - 0.35 * dot(d, d) * 0.5;
	ALBEDO = max(col, vec3(0.0)) * brightness;
}
