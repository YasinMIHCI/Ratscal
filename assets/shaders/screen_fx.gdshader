// Full-screen film grain + vignette, drawn as a plain alpha-blended overlay
// (no screen texture read, so it costs almost nothing on weak GPUs).
shader_type canvas_item;

uniform float grain_amount = 0.07;
uniform float vignette_strength = 0.6;
uniform float vignette_inner = 0.3;
uniform float vignette_outer = 0.85;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	// Grain changes 24 times per second, like film.
	float n = hash(floor(FRAGCOORD.xy * 0.5) + fract(floor(TIME * 24.0) * 0.618) * vec2(311.7, 183.3)) - 0.5;
	float grain = abs(n) * grain_amount;
	vec2 c = (UV - 0.5) * vec2(1.25, 1.0);
	float vignette = smoothstep(vignette_inner, vignette_outer, length(c)) * vignette_strength;
	// Result = screen * (1 - a) + rgb * a: black for the vignette and dark
	// grain, white for light grain.
	float a = clamp(vignette + grain, 0.0, 1.0);
	float white = n > 0.0 ? grain / max(a, 0.0001) : 0.0;
	COLOR = vec4(vec3(white), a);
}
