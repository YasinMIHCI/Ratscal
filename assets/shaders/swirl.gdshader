shader_type canvas_item;
// The paint turning slowly behind the scores (scripts/swirl_back.gd), in the
// game's colors: a rotation that depends on the distance to the middle, then
// a few rounds of bent coordinates, drawn on big pixels. `phase` is fed by
// the script (its speed changes with the excitement without any jump).

uniform float phase = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 0.9;
uniform float glow : hint_range(0.0, 1.0) = 0.0;
uniform vec3 dark : source_color = vec3(0.05, 0.03, 0.04);
uniform vec3 one : source_color = vec3(0.45, 0.06, 0.15);
uniform vec3 two : source_color = vec3(0.06, 0.26, 0.28);
uniform float aspect = 1.78;
uniform float pixels = 210.0;

void fragment() {
	vec2 p = floor(UV * vec2(aspect, 1.0) * pixels) / pixels - vec2(aspect * 0.5, 0.5);
	float d = length(p);
	float turn = 2.6 * exp(-d * 1.7) + phase * 0.22;
	p = mat2(vec2(cos(turn), -sin(turn)), vec2(sin(turn), cos(turn))) * p * 5.2;
	for (int i = 1; i < 5; i++) {
		float k = float(i);
		p += vec2(sin(p.y * 1.25 / k + phase * 0.6 + k * 1.7), cos(p.x * 1.1 / k - phase * 0.45 + k * 2.3)) * 0.85;
	}
	float a = 0.5 + 0.5 * sin(p.x * 0.9 + p.y * 0.6);
	float b = 0.5 + 0.5 * sin(length(p) * 0.8 - phase * 0.5);
	float wa = smoothstep(0.42, 0.62, a);
	float wb = smoothstep(0.5, 0.74, b) * (1.0 - wa * 0.55);
	vec3 c = mix(dark, one * (1.0 + glow * 0.9), wa);
	c = mix(c, two * (1.0 + glow * 0.7), wb);
	c *= 1.0 - 0.55 * smoothstep(0.35, 1.05, d);
	COLOR = vec4(c, alpha);
}
