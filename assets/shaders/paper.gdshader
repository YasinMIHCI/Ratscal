// Old paper pinned to a wall: ragged torn edges (discarded pixels), fibers,
// water stains, yellowed borders. design = 1 adds a faded "lost cat" poster
// print (red header band + halftone cat silhouette); its text is a Label3D
// on top, see decor_props.gd. Lit, so the room's red light falls on it.
shader_type spatial;
render_mode cull_back;

uniform vec3 paper_color : source_color = vec3(0.86, 0.82, 0.72);
uniform float age : hint_range(0.0, 1.0) = 0.6;
uniform float tear : hint_range(0.0, 0.15) = 0.05;
uniform float seed = 0.0;
uniform int design = 0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// Signed distance to a sitting cat seen from the front (UV space, y down).
float cat_sdf(vec2 p) {
	float body = length((p - vec2(0.5, 0.58)) / vec2(0.17, 0.15)) - 1.0;
	body *= 0.15;
	float head = length(p - vec2(0.5, 0.37)) - 0.095;
	// Ears: two small triangles approximated by rotated squares clipped by y.
	vec2 e1 = p - vec2(0.435, 0.29);
	vec2 e2 = p - vec2(0.565, 0.29);
	float ear1 = max(abs(e1.x) + abs(e1.y) * 0.6 - 0.04, p.y - 0.31);
	float ear2 = max(abs(e2.x) + abs(e2.y) * 0.6 - 0.04, p.y - 0.31);
	// Tail: a ring segment curling up on the right.
	vec2 t = p - vec2(0.66, 0.6);
	float tail = abs(length(t) - 0.09) - 0.018;
	tail = max(tail, -t.x);
	float d = min(min(body, head), min(min(ear1, ear2), tail));
	return d;
}

void fragment() {
	vec2 uv = UV;
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	float rag = (vnoise(uv * 38.0 + seed) * 0.7 + vnoise(uv * 9.0 + seed * 3.1) * 0.3) * tear;
	if (edge < rag) {
		discard;
	}

	vec3 col = paper_color;
	col *= 0.93 + 0.07 * vnoise(vec2(uv.x * 320.0, uv.y * 45.0) + seed);
	float stain = fbm(uv * 3.2 + seed * 1.7);
	col *= mix(1.0, 0.72, smoothstep(0.55, 0.78, stain) * age);
	col *= mix(0.78, 1.0, smoothstep(0.0, 0.1, edge - rag));

	if (design == 1) {
		// Faded red header band.
		float band = step(0.05, uv.y) * step(uv.y, 0.19) * step(0.07, uv.x) * step(uv.x, 0.93);
		col = mix(col, col * vec3(0.95, 0.35, 0.33), band * 0.75);
		// Halftone cat.
		float d = cat_sdf(uv);
		vec2 cell = fract(uv * 70.0) - 0.5;
		float dots = step(length(cell), 0.42);
		float inside = 1.0 - smoothstep(0.0, 0.006, d);
		col = mix(col, col * 0.22, inside * mix(0.75, 1.0, dots) * 0.85);
	}

	if (design == 2) {
		// Old sepia photo inside a white border: a figure in a dark room, its
		// face scratched out. Use with tear = 0 (framed / clean edges).
		vec2 p = (uv - vec2(0.08)) / 0.84;
		if (p.x > 0.0 && p.x < 1.0 && p.y > 0.0 && p.y < 1.0) {
			vec3 sepia = vec3(0.62, 0.5, 0.36);
			vec3 photo = sepia * (0.35 + 0.55 * smoothstep(1.1, 0.0, length(p - vec2(0.5, 0.35))));
			photo *= 0.85 + 0.3 * fbm(p * 6.0 + seed);
			float head = length((p - vec2(0.5, 0.36)) / vec2(0.12, 0.15)) - 1.0;
			float body = length((p - vec2(0.5, 0.98)) / vec2(0.34, 0.42)) - 1.0;
			float person = min(head, body);
			photo = mix(photo * 0.22, photo, smoothstep(0.0, 0.06, person));
			// Scratches over the face.
			float scratch = 0.0;
			for (int i = 0; i < 6; i++) {
				float fi = float(i);
				vec2 q = p - vec2(0.5 + (hash(vec2(fi, seed)) - 0.5) * 0.18, 0.36);
				float ang = hash(vec2(seed, fi)) * 3.14159;
				float dl = abs(q.x * sin(ang) - q.y * cos(ang));
				scratch = max(scratch, (1.0 - smoothstep(0.0, 0.004, dl)) * step(length(q), 0.13));
			}
			photo = mix(photo, vec3(0.9, 0.86, 0.78), scratch);
			// Film vignette + faded corner.
			photo *= 1.0 - smoothstep(0.35, 0.75, length(p - 0.5)) * 0.6;
			col = mix(col, photo, 0.92);
		}
	}

	ALBEDO = col;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
