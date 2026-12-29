extends Node
## This round's surprise event (round_events.gd), applied on THIS peer: added
## by the player controller (player_look.gd) in every mini-game, gone with the
## scene. "double" has nothing to do here (the server multiplies the scores).

const RoundEvents := preload("res://scripts/round_events.gd")

const BLACKOUT_EXPOSURE := 0.34
const TORCH_ENERGY := 9.0

## Set before add_child().
var player: CharacterBody3D
var event := ""
var torch: SpotLight3D

var _dressed: Dictionary = {}  # rat instance id -> true
var _env: Environment
var _fills_off := false


static func attach(to_player: CharacterBody3D) -> void:
	var id: String = GameManager.state.get("event", "")
	if id == "" or GameManager.state["match_state"] != GameManager.MatchState.GAME_ROUND:
		return
	var node := Node.new()
	node.name = "EventFx"
	node.set_script(load("res://scripts/event_fx.gd"))  # before add_child (CLAUDE.md §5)
	node.player = to_player
	node.event = id
	to_player.add_child(node)


func _ready() -> void:
	match event:
		"helium":
			VoiceChannel.set_disguise(RoundEvents.HELIUM_PITCH)
		"monster":
			VoiceChannel.set_disguise(RoundEvents.MONSTER_PITCH)
		"coffee":
			player.move_speed *= RoundEvents.COFFEE_SPEED
		"moon":
			player.gravity_scale = RoundEvents.MOON_GRAVITY
		"free_calls":
			CallManager.set_call_limit(0.0)
		"blackout":
			_build_torch()


func _exit_tree() -> void:
	match event:
		"helium", "monster":
			VoiceChannel.set_disguise(1.0)
		"free_calls":
			CallManager.set_call_limit(CallManager.default_call_seconds())


func _build_torch() -> void:
	torch = SpotLight3D.new()
	torch.name = "Torch"
	torch.light_color = Color(1.0, 0.93, 0.78)
	torch.light_energy = TORCH_ENERGY
	torch.spot_range = 14.0
	torch.spot_angle = 27.0
	torch.spot_attenuation = 0.8
	torch.shadow_enabled = false
	torch.position = Vector3(0.18, -0.16, 0)
	player.get_node("Head/Camera3D").add_child(torch)


func _process(_delta: float) -> void:
	if event == "blackout" or event == "noir":
		_grade()
	if event == "big_heads" or event == "mini_rats":
		for rat in get_tree().get_nodes_in_group("rats"):
			if not _dressed.has(rat.get_instance_id()):
				_dressed[rat.get_instance_id()] = true
				rat.set_event_look(event)


## The picture of the whole scene, once its WorldEnvironment is there (the
## mini-game adds it before or after its player).
func _grade() -> void:
	if event == "blackout" and not _fills_off:
		# The house furnishes its rooms over the first second: until it's done.
		var house := get_tree().get_first_node_in_group("house")
		_fills_off = house == null or house.is_furnished()
		# One light more (the torch) must not push a wall over the 8 lights
		# the renderer allows: the lamps' pink fills go off.
		for fill in player.get_parent().find_children("LampFill", "Light3D", true, false):
			fill.visible = false
	var holder := get_tree().get_first_node_in_group("world_env") as WorldEnvironment
	if holder == null or holder.environment == _env:
		return
	_env = holder.environment
	if event == "noir":
		_env.adjustment_saturation = 0.0
		_env.adjustment_contrast = 1.32
	else:
		_env.tonemap_exposure *= BLACKOUT_EXPOSURE
		_env.ambient_light_energy *= 0.35
