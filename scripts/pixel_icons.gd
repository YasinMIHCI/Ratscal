extends RefCounted
## Little pixel-art icons for the UI, drawn from text (2026-12-29): VT323
## has no arrow, crown or star, and a system font's would look out of place.
##
##     var icon := PixelIcons.rect("crown", 3, UiStyle.GOLD)   # a TextureRect
##
## '#' = `color`, '+' = the same, darker, '.' = nothing. Textures are cached.

const ART := {
	"crown": [
		"#....#....#",
		"##..###..##",
		"#.##.#.##.#",
		"#..#.#.#..#",
		"#...###...#",
		"###########",
		"+++++++++++",
	],
	"up": [
		"...#...",
		"..###..",
		".#####.",
		"#######",
		"..+++..",
		"..+++..",
	],
	"down": [
		"..+++..",
		"..+++..",
		"#######",
		".#####.",
		"..###..",
		"...#...",
	],
	"star": [
		"....#....",
		"....#....",
		"...###...",
		"#########",
		".#######.",
		"..#####..",
		"..##.##..",
		".##...##.",
		".+.....+.",
	],
	"check": [
		".......##",
		"......##.",
		"#....##..",
		"##..##...",
		".####....",
		"..##.....",
	],
	"lock": [
		"..####..",
		".##..##.",
		".#....#.",
		"########",
		"###++###",
		"###++###",
		"########",
	],
	"chip": [
		"..#+##..",
		".######.",
		"+##++##+",
		"##+..+##",
		"##+..+##",
		"+##++##+",
		".######.",
		"..##+#..",
	],
	"mic_off": [
		"#...##....",
		".#.####...",
		"..#####...",
		"...####...",
		".#.#####..",
		".#..##.#..",
		"..####..#.",
		"....#....#",
		"...###....",
	],
}

static var _cache := {}


static func texture(id: String, color: Color) -> ImageTexture:
	var key := id + color.to_html()
	if _cache.has(key):
		return _cache[key]
	var art: Array = ART.get(id, ["#"])
	var img := Image.create(String(art[0]).length(), art.size(), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in art.size():
		var line: String = art[y]
		for x in line.length():
			if line[x] == "#":
				img.set_pixel(x, y, color)
			elif line[x] == "+":
				img.set_pixel(x, y, color.darkened(0.35))
	_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


## Ready to add to a container; `pixel` = the size of one drawn pixel.
static func rect(id: String, pixel := 3, color := Color.WHITE) -> TextureRect:
	var r := TextureRect.new()
	r.texture = texture(id, color)
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(r.texture.get_size()) * pixel
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
