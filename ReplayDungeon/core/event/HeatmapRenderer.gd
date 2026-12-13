extends RefCounted


const LOG_PATHS := preload("res://core/event/EventLogPaths.gd")
const CELL: int = 14
const MARGIN: int = 10
const LABEL_WIDTH: int = 190
const TITLE_HEIGHT: int = 50
const LEGEND_HEIGHT: int = 96
const TEXT_SCALE: int = 2
const FLOOR_Y: int = 0

const COLOR_PAGE: Color = Color("f4f2ee")
const COLOR_TEXT: Color = Color("1b1a24")
const COLOR_VOID: Color = Color("14121f")
const COLOR_FLOOR: Color = Color("8a8798")
const COLOR_FALLING: Color = Color("c9a46a")
const COLOR_CHEST: Color = Color("6b4a2b")
const COLOR_SECTION_LINE: Color = Color("4b4b6b")
const HEAT_RAMP: Array = [Color("ffe066"), Color("ff9f1c"), Color("e63946"), Color("7b0828")]

const MESH_FALLING: int = 0
const MESH_CHEST: int = 4

const OBJECT_MARKS: Array = [
	[[10], Color("ffffff"), "ESPINHO"],
	[[3], Color("8c8cff"), "TEIA"],
	[[6], Color("ff2d2d"), "SERRA"],
	[[7], Color("ff8c00"), "GIRADOR"],
	[[13, 14, 15], Color("2ecc71"), "INIMIGO"],
	[[16, 17], Color("ff00aa"), "FOGO"],
	[[20], Color("ffd32a"), "CAIXA"],
	[[8, 9, 12, 21, 22, 23], Color("4aa3ff"), "ATIRADOR"],
]

const FONT: Dictionary = {
	"0": ["111", "101", "101", "101", "111"], "1": ["010", "110", "010", "010", "111"],
	"2": ["111", "001", "111", "100", "111"], "3": ["111", "001", "111", "001", "111"],
	"4": ["101", "101", "111", "001", "001"], "5": ["111", "100", "111", "001", "111"],
	"6": ["111", "100", "111", "101", "111"], "7": ["111", "001", "001", "001", "001"],
	"8": ["111", "101", "111", "101", "111"], "9": ["111", "101", "111", "001", "111"],
	"A": ["010", "101", "111", "101", "101"], "B": ["110", "101", "110", "101", "110"],
	"C": ["011", "100", "100", "100", "011"], "D": ["110", "101", "101", "101", "110"],
	"E": ["111", "100", "110", "100", "111"], "F": ["111", "100", "110", "100", "100"],
	"G": ["011", "100", "101", "101", "011"], "H": ["101", "101", "111", "101", "101"],
	"I": ["111", "010", "010", "010", "111"], "J": ["001", "001", "001", "101", "010"],
	"K": ["101", "101", "110", "101", "101"], "L": ["100", "100", "100", "100", "111"],
	"M": ["101", "111", "111", "101", "101"], "N": ["110", "101", "101", "101", "101"],
	"O": ["010", "101", "101", "101", "010"], "P": ["110", "101", "110", "100", "100"],
	"Q": ["010", "101", "101", "110", "011"], "R": ["110", "101", "110", "101", "101"],
	"S": ["011", "100", "010", "001", "110"], "T": ["111", "010", "010", "010", "010"],
	"U": ["101", "101", "101", "101", "111"], "V": ["101", "101", "101", "101", "010"],
	"W": ["101", "101", "111", "111", "101"], "X": ["101", "101", "010", "101", "101"],
	"Y": ["101", "101", "010", "010", "010"], "Z": ["111", "001", "010", "100", "111"],
	":": ["000", "010", "000", "010", "000"], "-": ["000", "000", "111", "000", "000"],
	"_": ["000", "000", "000", "000", "111"], ".": ["000", "000", "000", "000", "010"],
	"(": ["010", "100", "100", "100", "010"], ")": ["010", "001", "001", "001", "010"],
	"+": ["000", "010", "111", "010", "000"], "/": ["001", "001", "010", "100", "100"],
	" ": ["000", "000", "000", "000", "000"],
}


static func render_all(dir: String) -> PackedStringArray:
	var generated: PackedStringArray = PackedStringArray()
	var csv_path: String = dir.path_join(LOG_PATHS.DEATHS_FILE)
	if not FileAccess.file_exists(csv_path):
		return generated
	var by_map: Dictionary = {}
	var file: FileAccess = FileAccess.open(csv_path, FileAccess.READ)
	var header: PackedStringArray = file.get_csv_line()
	while not file.eof_reached():
		var line: PackedStringArray = file.get_csv_line()
		if line.size() != header.size():
			continue
		var row: Dictionary = {}
		for i in header.size():
			row[header[i]] = line[i]
		if not by_map.has(row["mapa"]):
			by_map[row["mapa"]] = []
		by_map[row["mapa"]].append(row)
	file.close()
	var images_dir: String = dir.path_join(LOG_PATHS.HEATMAP_IMAGES_FOLDER)
	var summaries_dir: String = dir.path_join(LOG_PATHS.SUMMARIES_FOLDER)
	DirAccess.make_dir_recursive_absolute(images_dir)
	DirAccess.make_dir_recursive_absolute(summaries_dir)
	for key: String in by_map:
		var map_path: String = dir.path_join(LOG_PATHS.MAP_SHAPES_FOLDER).path_join(key + ".json")
		if not FileAccess.file_exists(map_path):
			push_warning("[mortes] sem geometria para o mapa %s" % key)
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(map_path))
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var sections: Array = parsed.get("secoes", [])
		var image: Image = render(key, sections, by_map[key])
		var png: String = images_dir.path_join(key + ".png")
		if image.save_png(png) == OK:
			generated.append(png)
		_write_summary(summaries_dir.path_join(key + ".csv"), sections, by_map[key])
	return generated


static func render(key: String, sections: Array, deaths: Array) -> Image:
	var x_min: int = 1 << 30
	var x_max: int = -(1 << 30)
	var z_min: int = 1 << 30
	var z_max: int = -(1 << 30)
	for s: Dictionary in sections:
		for c: Array in s["cells"]:
			x_min = mini(x_min, int(c[0])); x_max = maxi(x_max, int(c[0]))
			z_min = mini(z_min, int(c[2])); z_max = maxi(z_max, int(c[2]))
	for d: Dictionary in deaths:
		x_min = mini(x_min, int(d["x"])); x_max = maxi(x_max, int(d["x"]))
		z_min = mini(z_min, int(d["z"])); z_max = maxi(z_max, int(d["z"]))
	x_min -= 1; x_max += 1; z_min -= 1; z_max += 1
	var cols: int = x_max - x_min + 1
	var rows: int = z_max - z_min + 1
	var width: int = maxi(MARGIN * 3 + cols * CELL + LABEL_WIDTH, 560)
	var height: int = TITLE_HEIGHT + rows * CELL + LEGEND_HEIGHT
	var image: Image = Image.create(width, height, false, Image.FORMAT_RGB8)
	image.fill(COLOR_PAGE)

	var origin: Vector2i = Vector2i(MARGIN, TITLE_HEIGHT)
	var cell_rect: Callable = func(x: int, z: int) -> Rect2i:
		return Rect2i(origin.x + (x - x_min) * CELL, origin.y + (z - z_min) * CELL, CELL, CELL)
	image.fill_rect(Rect2i(origin, Vector2i(cols * CELL, rows * CELL)), COLOR_VOID)

	var floor_kind: Dictionary = {}
	var objects: Dictionary = {}
	for s: Dictionary in sections:
		for c: Array in s["cells"]:
			var cell: Vector2i = Vector2i(int(c[0]), int(c[2]))
			var mesh: int = int(c[3])
			if int(c[1]) == FLOOR_Y:
				var kind: int = 2 if mesh == MESH_FALLING else (3 if mesh == MESH_CHEST else 1)
				floor_kind[cell] = maxi(floor_kind.get(cell, 0), kind)
			else:
				if not objects.has(cell):
					objects[cell] = []
				objects[cell].append(mesh)
	for cell: Vector2i in floor_kind:
		var color: Color = [COLOR_VOID, COLOR_FLOOR, COLOR_FALLING, COLOR_CHEST][floor_kind[cell]]
		image.fill_rect(cell_rect.call(cell.x, cell.y).grow(-1), color)

	var counts: Dictionary = {}
	var participants: Dictionary = {}
	for d: Dictionary in deaths:
		var cell: Vector2i = Vector2i(int(d["x"]), int(d["z"]))
		counts[cell] = counts.get(cell, 0) + 1
		if String(d.get("participante", "")) != "":
			participants[d["participante"]] = true
	var peak: int = 1
	for n: int in counts.values():
		peak = maxi(peak, n)

	for cell: Vector2i in objects:
		if counts.has(cell):
			continue
		var mark: Array = _mark_for(objects[cell])
		if not mark.is_empty():
			var r: Rect2i = cell_rect.call(cell.x, cell.y)
			image.fill_rect(Rect2i(r.position + Vector2i(4, 4), Vector2i(CELL - 8, CELL - 8)), mark[1])

	for cell: Vector2i in counts:
		var r: Rect2i = cell_rect.call(cell.x, cell.y)
		var heat: Color = _heat(counts[cell], peak)
		image.fill_rect(r, heat.darkened(0.45))
		image.fill_rect(r.grow(-1), heat)
		var label: String = str(counts[cell]) if counts[cell] < 100 else "99"
		var text_color: Color = COLOR_TEXT if heat.get_luminance() > 0.45 else Color.WHITE
		var text_w: int = _text_width(label, 2)
		_draw_text(image, label, r.position + Vector2i((CELL - text_w) / 2, (CELL - 10) / 2), text_color, 2)

	var label_x: int = origin.x + cols * CELL + MARGIN
	for i in sections.size():
		var s: Dictionary = sections[i]
		var top: int = origin.y + (int(s["z_min"]) - z_min) * CELL
		var bottom: int = origin.y + (int(s["z_max"]) - z_min + 1) * CELL
		image.fill_rect(Rect2i(origin.x, bottom - 1, cols * CELL + MARGIN / 2, 1), COLOR_SECTION_LINE)
		var name: String = String(s["name"]).replace("ProceduralSection_", "")
		var parts: PackedStringArray = name.split("_")
		if parts.size() >= 2 and parts[0].is_valid_int():
			name = " ".join(parts.slice(1))
		_draw_text(image, "%d %s" % [i, name], Vector2i(label_x, (top + bottom) / 2 - 5), COLOR_TEXT, TEXT_SCALE)

	_draw_text(image, "MAPA: " + key, Vector2i(MARGIN, 8), COLOR_TEXT, TEXT_SCALE)
	var subtitle: String = "%d MORTES" % deaths.size()
	if not participants.is_empty():
		subtitle += "  %d PARTICIPANTES" % participants.size()
	_draw_text(image, subtitle, Vector2i(MARGIN, 26), COLOR_TEXT, TEXT_SCALE)

	_draw_legend(image, Vector2i(MARGIN, TITLE_HEIGHT + rows * CELL + 12), width, peak)
	return image


static func _draw_legend(image: Image, at: Vector2i, width: int, peak: int) -> void:
	var entries: Array = [[COLOR_FLOOR, "CHAO"], [COLOR_FALLING, "PLATAFORMA"], [COLOR_CHEST, "BAU"], [COLOR_VOID, "VAZIO"]]
	for m: Array in OBJECT_MARKS:
		entries.append([m[1], m[2]])
	var pos: Vector2i = at
	for e: Array in entries:
		var w: int = 14 + 6 + _text_width(e[1], TEXT_SCALE) + 14
		if pos.x + w > width - MARGIN:
			pos = Vector2i(at.x, pos.y + 22)
		image.fill_rect(Rect2i(pos, Vector2i(14, 14)), COLOR_TEXT)
		image.fill_rect(Rect2i(pos + Vector2i(1, 1), Vector2i(12, 12)), e[0])
		_draw_text(image, e[1], pos + Vector2i(20, 2), COLOR_TEXT, TEXT_SCALE)
		pos.x += w
	pos = Vector2i(at.x, pos.y + 26)
	_draw_text(image, "MORTES NA CELULA: 1", pos + Vector2i(0, 2), COLOR_TEXT, TEXT_SCALE)
	var bar_x: int = pos.x + _text_width("MORTES NA CELULA: 1", TEXT_SCALE) + 8
	for i in 120:
		var n: float = 1.0 + (peak - 1) * i / 119.0
		image.fill_rect(Rect2i(bar_x + i, pos.y, 1, 14), _heat(n, peak))
	_draw_text(image, str(peak), Vector2i(bar_x + 128, pos.y + 2), COLOR_TEXT, TEXT_SCALE)


static func _mark_for(meshes: Array) -> Array:
	for m: Array in OBJECT_MARKS:
		for id: int in m[0]:
			if meshes.has(id) or meshes.has(float(id)):
				return m
	return []


static func _heat(n: float, peak: int) -> Color:
	var t: float = 0.0 if peak <= 1 else clampf((n - 1.0) / float(peak - 1), 0.0, 1.0)
	var scaled: float = t * (HEAT_RAMP.size() - 1)
	var i: int = mini(int(scaled), HEAT_RAMP.size() - 2)
	return (HEAT_RAMP[i] as Color).lerp(HEAT_RAMP[i + 1], scaled - i)


static func _text_width(text: String, scale: int) -> int:
	return maxi(text.length() * 4 * scale - scale, 0)


static func _draw_text(image: Image, text: String, at: Vector2i, color: Color, scale: int) -> void:
	var x: int = at.x
	for ch in _plain(text):
		var glyph: Array = FONT.get(ch, FONT[" "])
		for row in 5:
			for colm in 3:
				if glyph[row][colm] == "1":
					var px: Rect2i = Rect2i(x + colm * scale, at.y + row * scale, scale, scale)
					if px.end.x <= image.get_width() and px.end.y <= image.get_height():
						image.fill_rect(px, color)
		x += 4 * scale


static func _plain(text: String) -> String:
	var out: String = text.to_upper()
	var accents: Dictionary = {"Á": "A", "À": "A", "Â": "A", "Ã": "A", "É": "E", "Ê": "E",
		"Í": "I", "Ó": "O", "Ô": "O", "Õ": "O", "Ú": "U", "Ç": "C"}
	for a: String in accents:
		out = out.replace(a, accents[a])
	return out


static func _write_summary(path: String, sections: Array, deaths: Array) -> void:
	var per_section: Dictionary = {}
	var causes: Array = []
	for d: Dictionary in deaths:
		var idx: int = int(d["secao_indice"])
		if not per_section.has(idx):
			per_section[idx] = {}
		per_section[idx][d["causa"]] = per_section[idx].get(d["causa"], 0) + 1
		if not causes.has(d["causa"]):
			causes.append(d["causa"])
	causes.sort()
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	var header: PackedStringArray = PackedStringArray(["secao_indice", "secao_nome", "mortes"])
	for c: String in causes:
		header.append(c)
	file.store_csv_line(header)
	var keys: Array = per_section.keys()
	keys.sort()
	for idx: int in keys:
		var name: String = String(sections[idx]["name"]) if idx >= 0 and idx < sections.size() else ""
		var total: int = 0
		for c: String in causes:
			total += int(per_section[idx].get(c, 0))
		var line: PackedStringArray = PackedStringArray([str(idx), name, str(total)])
		for c: String in causes:
			line.append(str(per_section[idx].get(c, 0)))
		file.store_csv_line(line)
	file.close()
