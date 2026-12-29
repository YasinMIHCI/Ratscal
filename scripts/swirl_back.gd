extends ColorRect
## The paint slowly turning behind the scoreboard and the recap
## (assets/shaders/swirl.gdshader). `energy` 0..1: how excited the counting
## is — it turns faster and glows; it calms down by itself.
##
##     var back := SwirlBack.make(0.9); parent.add_child(back)
##     back.kick(0.4)        # a big number just landed

const SHADER := preload("res://assets/shaders/swirl.gdshader")
const CALM := 0.55  # energy lost per second

var energy := 0.0
var _phase := 0.0


static func make(alpha := 0.9) -> ColorRect:
	var back := ColorRect.new()
	back.name = "Swirl"
	back.set_script(load("res://scripts/swirl_back.gd"))  # before add_child (CLAUDE.md §5)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("alpha", alpha)
	back.material = mat
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return back


func _ready() -> void:
	_phase = randf_range(0.0, 60.0)


func kick(amount: float) -> void:
	energy = minf(energy + amount, 1.0)


func _process(delta: float) -> void:
	energy = maxf(energy - CALM * delta, 0.0)
	_phase += delta * (0.55 + 4.5 * energy)
	var mat: ShaderMaterial = material
	mat.set_shader_parameter("phase", _phase)
	mat.set_shader_parameter("glow", energy)
	mat.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
