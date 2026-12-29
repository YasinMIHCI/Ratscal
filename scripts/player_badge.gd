extends RefCounted
## A player's badge: their initial on a square of their color
## (player_colors.gd), the same on every screen — lobby, scoreboard, recap,
## podium — so an eye finds a player before reading a name.

const UiStyle := preload("res://scripts/ui_style.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")


static func make(peer_id: int, player_name: String, size := 44) -> PanelContainer:
	var color := PlayerColors.of(peer_id)
	var box := PanelContainer.new()
	box.name = "Badge"
	box.custom_minimum_size = Vector2(size, size)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = color.darkened(0.45)
	style.border_width_bottom = maxi(size / 10, 2)
	style.border_width_right = maxi(size / 10, 2)
	box.add_theme_stylebox_override("panel", style)
	var letter := UiStyle.title(player_name.left(1).to_upper(), UiStyle.BG, roundi(size * 0.82))
	letter.add_theme_constant_override("shadow_offset_x", 0)
	letter.add_theme_constant_override("shadow_offset_y", 0)
	letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(letter)
	return box


## The player's name as everyone knows it here (gone players included).
static func name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	var names: Dictionary = GameManager.state.get("names", {})
	return str(info.get("name", names.get(str(peer_id), "Joueur %d" % peer_id)))


static func hat_of(peer_id: int) -> String:
	var left: Dictionary = GameManager.state.get("looks", {}).get(str(peer_id), {})
	return str(NetworkManager.players.get(peer_id, left).get("hat", ""))
