extends Node3D
## Floating score bubble for mini-games: every player's match total (live,
## including this mini-game so far) plus what they gained in the LAST manche,
## e.g. "Moi — 42 (+3)", or "(-10)" for a loss (owner's spec, 2026-10-12), sorted best first. A 3D object in the middle of the room — always faces
## the camera and bobs gently, but doesn't follow the view, so it never
## covers what the player is aiming at (owner's choice, 2026-10-12).
##
## Reusable by any mini-game:
##     var bubble := Node3D.new()
##     bubble.set_script(load("res://scripts/score_bubble.gd"))
##     bubble.position = Vector3(0, 2.0, 0)
##     add_child(bubble)
##     ...
##     bubble.set_points(points_this_minigame, gained_last_manche)  # on every state update
##
## Totals = GameManager.state["scores"] (the match before this mini-game) +
## points_this_minigame, so they update live as the mini-game's own state
## syncs — no extra networking. Both dicts are peer_id(int) -> points.
## A mini-game without manches can pass the same points for both.
##
## Or free text instead of the scores (a rule, a countdown...):
##     bubble.set_lines(["PAIR OU IMPAIR ?", "..."])   # [] = back to the scores

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const UiStyle := preload("res://scripts/ui_style.gd")

## A comic-book speech bubble (lo-fi style, 2026-10): cream paper, thick
## dark outline, a tail pointing down, VT323 ink text. Unshaded so it stays
## readable in the dark room; the cream is kept below the glow threshold.
const FONT_SIZE := 34
const PIXEL_SIZE := 0.0032
const LINE_HEIGHT := 1.05  # VT323's line height, in font sizes
const WIDTH_M := 1.4
const PADDING_M := 0.07
const BOB_HEIGHT_M := 0.05
const BOB_SPEED := 1.6
const COL_BUBBLE := Color(0.82, 0.77, 0.68, 1.0)  # opaque: the dark outline quad sits right behind it
const COL_TEXT := UiStyle.INK
const COL_BORDER := Color(0.05, 0.03, 0.04, 1.0)
const BORDER_M := 0.02
const TAIL_M := Vector2(0.16, 0.16)  # width, length

## First line of the bubble; a mini-game without manches says what the
## "(+n)" is instead (set before add_child()).
var title := "SCORES  (+ dernière manche)"
## Bubble width; set before add_child() for longer lines (~25 characters
## per 1.4 m at FONT_SIZE).
var width_m := WIDTH_M
var _lines: Array = []  # set_lines(): shown instead of the scores
var _round_points: Dictionary = {}  # peer_id(int) -> points in this mini-game
var _last_gains: Dictionary = {}  # peer_id(int) -> points gained in the last manche
var _label: Label3D
var _background: MeshInstance3D
var _quad: QuadMesh
var _border_quad: QuadMesh
var _tail: MeshInstance3D
var _tail_border: MeshInstance3D
var _base_y := 0.0
var _time := 0.0


func _ready() -> void:
	_base_y = position.y

	# Outline = a slightly bigger dark quad (and tail) drawn first, then the
	# cream bubble on top of it, then the text (render_priority -1 / 0 / 1).
	_border_quad = QuadMesh.new()
	add_child(_make_billboard_quad(_border_quad, COL_BORDER, -1))
	_tail_border = _make_billboard_quad(ArrayMesh.new(), COL_BORDER, -1)
	add_child(_tail_border)
	_quad = QuadMesh.new()
	_background = _make_billboard_quad(_quad, COL_BUBBLE, 0)
	add_child(_background)
	_tail = _make_billboard_quad(ArrayMesh.new(), COL_BUBBLE, 0)
	add_child(_tail)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font = DecorKit.font("ui")
	_label.font_size = FONT_SIZE
	_label.pixel_size = PIXEL_SIZE
	_label.modulate = COL_TEXT
	_label.outline_size = 0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.render_priority = 1  # drawn over the bubble background
	add_child(_label)

	GameManager.state_changed.connect(_redraw)
	NetworkManager.player_list_changed.connect(_redraw)
	_redraw()


func _make_billboard_quad(quad: Mesh, color: Color, priority: int) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = color
	mat.render_priority = priority
	mesh.material_override = mat
	return mesh


func set_points(round_points: Dictionary, last_gains: Dictionary) -> void:
	_round_points = round_points
	_last_gains = last_gains
	_redraw()


func set_lines(lines: Array) -> void:
	_lines = lines.duplicate()
	_redraw()


func _process(delta: float) -> void:
	_time += delta
	position.y = _base_y + sin(_time * BOB_SPEED) * BOB_HEIGHT_M


func _redraw() -> void:
	if not _lines.is_empty():
		_layout(_lines)
		return
	var rows: Array = []
	for peer_id in NetworkManager.players.keys():
		var before := int(GameManager.state["scores"].get(str(peer_id), 0))
		var total := before + GameManager.shown(int(_round_points.get(peer_id, 0)))
		rows.append({"peer_id": peer_id, "total": total, "gained": GameManager.shown(int(_last_gains.get(peer_id, 0)))})
	rows.sort_custom(func(a, b): return a["total"] > b["total"])

	var lines: Array[String] = [title]
	for row in rows:
		var info: Dictionary = NetworkManager.players.get(row["peer_id"], {})
		var player_name: String = info.get("name", "Joueur %d" % row["peer_id"])
		var me := "> " if row["peer_id"] == multiplayer.get_unique_id() else ""
		lines.append("%s%s — %d (%+d)" % [me, player_name, row["total"], row["gained"]])
	_layout(lines)


## A line wider than the bubble, cut at the spaces (8 long names, the clown's
## three differences...).
static func fit_line(line: String, width: float) -> Array:
	var font := DecorKit.font("ui")
	var room := (width - PADDING_M) / PIXEL_SIZE
	var out := []
	while font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x > room:
		var cut := line.length()
		while cut > 0 and font.get_string_size(line.left(cut), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x > room:
			cut = line.rfind(" ", cut - 1)
		if cut <= 0:
			break  # one endless word: as it is
		out.append(line.left(cut))
		line = line.substr(cut + 1)
	out.append(line)
	return out


func _layout(raw: Array) -> void:
	var lines := []
	for line in raw:
		lines.append_array(fit_line(str(line), width_m))
	_label.text = "\n".join(lines)

	var line_height := FONT_SIZE * PIXEL_SIZE * LINE_HEIGHT
	_quad.size = Vector2(width_m, lines.size() * line_height + PADDING_M * 2.0)
	_border_quad.size = _quad.size + Vector2.ONE * BORDER_M * 2.0
	# Tail under the bubble, a bit left of center; the outline's tail is the
	# same triangle grown by the border width.
	var bottom := -_quad.size.y / 2.0
	_set_triangle(_tail, Vector3(-0.3, bottom + 0.01, 0), TAIL_M)
	_set_triangle(_tail_border, Vector3(-0.3, bottom + 0.01 + BORDER_M * 0.5, 0), TAIL_M + Vector2(BORDER_M * 2.5, BORDER_M * 2.0))


## A downward triangle (tip slanted left) whose top edge is centered on `top`.
## Vertices are in the billboard's camera-facing plane.
func _set_triangle(mesh_instance: MeshInstance3D, top: Vector3, size: Vector2) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		top + Vector3(-size.x / 2.0, 0, 0),
		top + Vector3(size.x / 2.0, 0, 0),
		top + Vector3(-size.x * 0.7, -size.y, 0),
	])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_instance.mesh = mesh
