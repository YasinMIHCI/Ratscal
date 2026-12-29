extends CanvasLayer
## The easter egg's upside-down screen (easter_egg.gd): the 3D world, as
## drawn so far, turned 180°. Layer 0 like the grain / vignette
## (DecorKit.add_screen_fx): every HUD and window sits above it and stays
## the right way up, so menus are still clickable — only the world is
## upside down (and the mouse feels backwards, which is the joke).

const SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

void fragment() {
	COLOR = vec4(texture(screen_tex, vec2(1.0) - SCREEN_UV).rgb, 1.0);
}
"""


func _ready() -> void:
	layer = 0
	var rect := ColorRect.new()
	rect.name = "Flip"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	rect.material = material
	add_child(rect)
