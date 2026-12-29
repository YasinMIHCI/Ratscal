// The rat's skin with a denim jacket "painted" on it (rat_outfit.gd):
// vertex COLOR is a mask computed from the skin weights — r = jacket
// (torso, shoulders, arms), g = collar (light sherpa), b = rolled cuffs.
// Being on the skinned mesh itself, the jacket bends with the body.
shader_type spatial;

uniform sampler2D fur_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 fur_tint : source_color = vec4(1.0);
uniform vec3 denim : source_color = vec3(0.2, 0.3, 0.47);
uniform vec3 denim_light : source_color = vec3(0.42, 0.52, 0.66);
uniform vec3 sherpa : source_color = vec3(0.78, 0.72, 0.6);
uniform vec3 seam : source_color = vec3(0.75, 0.5, 0.22);

void fragment() {
	vec3 fur = texture(fur_texture, UV).rgb * fur_tint.rgb;
	float jacket = smoothstep(0.42, 0.58, COLOR.r);
	float collar = smoothstep(0.42, 0.58, COLOR.g);
	float cuff = smoothstep(0.42, 0.58, COLOR.b);
	// Twill: fine diagonal ribs; the fur's own light/dark gives faded wear.
	float twill = 0.88 + 0.12 * sin((UV.x + UV.y) * 1400.0);
	float wear = clamp(dot(fur, vec3(0.33)) * 1.4, 0.0, 1.0);
	vec3 jean = mix(denim, denim_light, 0.35 * wear) * twill;
	jean = mix(jean, denim_light, cuff);
	// Orange stitching along the jacket's edges (where the mask fades).
	float edge = 1.0 - abs(COLOR.r * 2.0 - 1.0);
	jean = mix(jean, seam, smoothstep(0.82, 0.95, edge) * 0.8);
	vec3 col = mix(fur, jean, jacket);
	col = mix(col, sherpa * (0.8 + 0.2 * wear), collar);
	ALBEDO = col;
	ROUGHNESS = mix(0.75, 0.95, max(jacket, collar));
}
