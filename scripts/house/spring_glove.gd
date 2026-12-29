extends Node3D
## A boxing glove on a spring, straight out of a cartoon (shove.gd): punch()
## shoots it out along -z, it wobbles, comes back and hides. Only primitives
## and plain materials of the decor kit, shared meshes.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")

const RED := Color(0.86, 0.12, 0.17)
const CREAM := Color(0.93, 0.87, 0.74)
const STEEL := Color(0.62, 0.64, 0.68)
const COILS := 9

var _spring: Node3D
var _glove: Node3D
var _tween: Tween
var _length := 0.0


func _ready() -> void:
	name = "SpringGlove"
	_spring = Node3D.new()
	add_child(_spring)
	var rings: Array = []
	for i in COILS:
		rings.append([DecorKit.torus(0.04, 0.052, 18, 6), DecorKit.xf(Vector3(0.008 * (1 if i % 2 else -1), 0, -(i + 0.5) / COILS), Vector3(PI / 2.0 + 0.3, 0, 0))])
	DecorKit.merged(_spring, rings, DecorKit.plain(STEEL, 0.35, 0.7), "Coils")
	_glove = Node3D.new()
	add_child(_glove)
	DecorKit.merged(_glove, [
		[DecorKit.sphere(0.125, 14), DecorKit.xf(Vector3(0, 0.01, -0.13), Vector3.ZERO, Vector3(1.0, 0.95, 1.15))],
		[DecorKit.sphere(0.062, 10), DecorKit.xf(Vector3(-0.1, 0.045, -0.1), Vector3(0.3, 0.4, 0), Vector3(0.9, 0.9, 1.5))],
	], DecorKit.plain(RED, 0.35), "Fist")
	DecorKit.merged(_glove, [
		[DecorKit.cylinder(0.075, 0.085, 0.09, 14), DecorKit.xf(Vector3(0, 0, 0.0), Vector3(PI / 2.0, 0, 0))],
	], DecorKit.plain(CREAM, 0.7), "Cuff")
	_set_length(0.0)
	visible = false


## Out to `length` meters and back.
func punch(length: float) -> void:
	if _tween:
		_tween.kill()
	visible = true
	_set_length(0.05)
	_tween = create_tween()
	_tween.tween_method(_set_length, 0.05, length, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_length, length, length * 0.86, 0.16).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_length, length * 0.86, 0.05, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_callback(func(): visible = false)


func length() -> float:
	return _length


func _set_length(v: float) -> void:
	_length = v
	_spring.scale = Vector3(1, 1, maxf(v, 0.02))
	_glove.position = Vector3(sin(v * 9.0) * 0.02, sin(v * 13.0) * 0.015, -v)
	_glove.rotation.z = sin(v * 11.0) * 0.12
