extends Control
## Genesis illustrations registered into verified original-PC instrument cells.
## No values, states or visibility are inferred from the remastered artwork.
# Plates are decoded from the player's verified GAME files (desktop builder or
# browser import), so pins cover decoded RGB8 pixels, not one PNG encoder.
const SOURCE_HASH = "cd54a3984a855a804a08a32833c2ca694e73f42bd643943d365ad5be710e66ed"
const EgaUpscaleShader = preload("res://scripts/pc_ega_upscale.gdshader")
const OrientationArt = preload("res://scripts/pc_orientation_art.gd")
# Source rectangles are PC coordinates. Donor rectangles are measured pixels
# in the Genesis-derived 1586x992 illustration, never guessed gameplay values.
const CELLS = [
	{"name":"heat_icon","source":Rect2i(240,141,23,12),"donor":Rect2(1182,652,126,44),
		"outline":[Vector2(0,0),Vector2(20,0),Vector2(20,3),Vector2(82,3),Vector2(82,7),Vector2(91,7),Vector2(118,17),Vector2(126,22),Vector2(118,28),Vector2(91,37),Vector2(82,37),Vector2(82,41),Vector2(20,41),Vector2(20,44),Vector2(0,44)]},
	{"name":"sabot_icon","source":Rect2i(240,154,23,11),"donor":Rect2(1182,736,116,40),
		"outline":[Vector2(0,0),Vector2(19,0),Vector2(19,3),Vector2(70,3),Vector2(70,6),Vector2(81,8),Vector2(116,20),Vector2(81,32),Vector2(70,34),Vector2(70,37),Vector2(19,37),Vector2(19,40),Vector2(0,40)]},
	{"name":"ax_icon","source":Rect2i(240,167,23,11),"donor":Rect2(1182,812,119,43),
		"outline":[Vector2(0,0),Vector2(20,0),Vector2(20,3),Vector2(81,3),Vector2(81,8),Vector2(90,8),Vector2(119,21),Vector2(90,35),Vector2(81,35),Vector2(81,40),Vector2(20,40),Vector2(20,43),Vector2(0,43)]},
	{"name":"coax_icon","source":Rect2i(240,180,23,11),"donor":Rect2(1182,893,124,48),
		"outline":[Vector2(0,48),Vector2(0,13),Vector2(6,1),Vector2(12,12),Vector2(19,1),Vector2(25,12),Vector2(32,1),Vector2(39,12),Vector2(45,1),Vector2(52,12),Vector2(59,1),Vector2(65,12),Vector2(72,1),Vector2(79,12),Vector2(85,1),Vector2(92,12),Vector2(99,1),Vector2(106,13),Vector2(109,4),Vector2(118,1),Vector2(124,8),Vector2(124,48)]},
	{"name":"smoke_icon","source":Rect2i(285,141,23,12),"donor":Rect2(1461,651,58,44)},
	{"name":"temperature_label","source":Rect2i(285,154,23,11),"donor":Rect2(1451,739,85,32)},
	{"name":"display_icon","source":Rect2i(285,167,23,11),"donor":Rect2(1440,817,102,38)},
	{"name":"target_icon","source":Rect2i(285,180,23,11),"donor":Rect2(1438,892,98,52)},
	{"name":"speed_scale","source":Rect2i(13,178,78,7),"donor":Rect2(76,868,357,29)},
]
# The miniature console is baked into TC.BIN, including its tiny pseudo-labels.
# Refresh only byte-identical static wells; source-drawn state pixels stay native.
const COMMANDER_CELLS = [
	{"name":"commander_speed_scale","source":Rect2i(16,179,77,5),"donor":Rect2(76,868,357,29),"gunner_donor":true},
	{"name":"miniature_stores","source":Rect2i(210,151,20,17),"donor":Rect2(1038,748,100,82)},
	{"name":"miniature_tank","source":Rect2i(239,151,45,17),"donor":Rect2(1183,748,225,79)},
	{"name":"miniature_labels_left","source":Rect2i(213,172,33,12),"donor":Rect2(1056,852,157,55)},
	{"name":"miniature_labels_right","source":Rect2i(251,172,31,12),"donor":Rect2(1238,852,151,54)}]
const DRIVER_FASTENERS = [
	{"name":"driver_console_left_screw","source":Rect2i(56,190,6,5),"screw":true},
	{"name":"driver_console_right_screw","source":Rect2i(258,190,6,5),"screw":true}]
var commander_donor: Texture2D
var source_plate: Image
var donor: Texture2D
var active: Array[Dictionary] = []
var pc_rounds_enabled := true
var pc_rounds: Dictionary = {}
var gauges: Array[Dictionary] = []
var plates: Dictionary = {}
var _plate_bytes: Dictionary = {}
var _plate_sources: Dictionary = {}
var _source_plate_ref: Image
var _source_plate_bytes := PackedByteArray()
static var _outside_cache: Dictionary = {}
# The previous call's complete inputs. Byte-identical inputs give byte-identical
# verdicts, so the whole proof is skipped only for an exact repeat.
var _memo_key: Array = []
var _has_plate_tags := PackedByteArray()
var _has_plate_cached: Dictionary = {}
var orientation = OrientationArt.new()
const PLATES = {
	1:["gps-bin","cd54a3984a855a804a08a32833c2ca694e73f42bd643943d365ad5be710e66ed"],
	2:["tc-bin","2bd471a10f3f4be5ed1e000c25fe6c9f3a49a03be56a1573042197b0473d1035"],
	4:["driver-bin","1820a92890db60d3cd4b091030d3e69e59b0285e244e30993810da295e9eb790"],
	5:["status-bin","834d450f9084b685f37c85d5d032299cf88ef6242eb8fa966e5ac0d4e41129ae"]}
# Six-row strips are proved by the original line rasterizer, not an inclusive
# interpretation of its (y,y+6) arguments. All rectangles are source pixels.
const BARS = [
	{"name":"gunner_speed","plate":1,"source":Rect2i(13,186,77,6),"guard":Rect2i(12,177,80,16),"count":39,"red":0},
	{"name":"commander_speed","plate":2,"source":Rect2i(16,186,77,6),"guard":Rect2i(14,176,80,18),"count":39,"red":0},
	{"name":"commander_fuel","plate":2,"source":Rect2i(103,186,55,6),"guard":Rect2i(101,176,61,18),"count":28,"red":4}]
const LAMPS = [
	{"name":"gunner_target_lock","plate":1,"source":Rect2i(271,180,13,11),"guard":Rect2i(269,179,16,13),"lock":true},
	{"name":"gunner_temperature","plate":1,"source":Rect2i(271,154,13,11),"guard":Rect2i(269,153,16,13)},
	{"name":"driver_temperature","plate":4,"source":Rect2i(233,190,19,7),"guard":Rect2i(233,187,20,1)}]
# SIM 6d18 and 6d8c: the same twelve source-selected system states in
# commander miniature and full STATUS placements. No blink/off state here.
const SYSTEM_NAMES = ["gps","smoke_dischargers","coax","main_gun","ballistic_computer","thermal_equipment",
	"radio","halon","turret_motors","left_tread","right_tread","engine"]
static var _cached_system_lamps: Array[Dictionary] = []

static func system_lamps() -> Array[Dictionary]:
	if _cached_system_lamps.is_empty():
		for station in [2,5]:
			for i in 12:
				var right := i>=6
				var row := i%6
				var box := Rect2i(284 if right else 208,172+row*2,3,1) if station==2 else Rect2i(301 if right else 11,109+row*13,10,6)
				_cached_system_lamps.append({"name":("commander_" if station==2 else "status_")+SYSTEM_NAMES[i],
					"plate":station,"source":box,"guard":box.grow(1),"system":i})
	return _cached_system_lamps

const INACTIVE = Color8(85,85,85)
const GREEN = Color8(0,170,0)
const RED = Color8(170,0,0)
const YELLOW = Color8(255,255,85)
static var INACTIVE_RGBA: int = INACTIVE.to_rgba32()
static var GREEN_RGBA: int = GREEN.to_rgba32()
static var RED_RGBA: int = RED.to_rgba32()
static var YELLOW_RGBA: int = YELLOW.to_rgba32()
static var BLACK_RGBA: int = Color.BLACK.to_rgba32()
static var _fastener_circle_40: PackedVector2Array = PackedVector2Array()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	resized.connect(queue_redraw)
	resized.connect(_layout_orientation)
	resized.connect(_layout_pc_rounds)
	add_child(orientation)
	orientation.clear()

func load_sources(root: String, art: Image, commander: Image = null) -> bool:
	clear()
	source_plate = null
	_source_plate_ref = null
	_source_plate_bytes.clear()
	donor = null
	commander_donor = null
	plates.clear()
	_plate_bytes.clear()
	_plate_sources.clear()
	if art==null or art.get_size()!=Vector2i(1586,992): return false
	source_plate = load_plate(root.path_join("local-art/pc-ui-v2/gps-bin.png"),SOURCE_HASH)
	if source_plate==null: return false
	_load_pc_rounds()
	donor = ImageTexture.create_from_image(art)
	if commander!=null and commander.get_size()==Vector2i(1586,992):
		commander_donor=ImageTexture.create_from_image(commander)
	# A missing station source disables just its dynamic instruments.
	for id in PLATES:
		var entry: Array = PLATES[id]
		var plate := load_plate(root.path_join("local-art/pc-ui-v2/"+entry[0]+".png"),entry[1])
		if plate!=null: plates[id] = plate
	return true

static func load_plate(path: String, pixel_sha256: String) -> Image:
	if not FileAccess.file_exists(path): return null
	var image := Image.load_from_file(path)
	if image==null or image.get_size()!=Vector2i(320,200): return null
	image.convert(Image.FORMAT_RGB8)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(image.get_data())
	return image if digest.finish().hex_encode()==pixel_sha256 else null

func load_pc_sources(root: String) -> bool:
	# Tactical's geometry needs the original PC guards, never optional donor art.
	clear()
	donor = null
	commander_donor = null
	plates.clear()
	_plate_bytes.clear()
	_plate_sources.clear()
	source_plate=null
	_source_plate_ref=null
	_source_plate_bytes.clear()
	for id in PLATES:
		var entry: Array=PLATES[id]
		var plate:=load_plate(root.path_join("local-art/pc-ui-v2/"+entry[0]+".png"),entry[1])
		if plate!=null: plates[id]=plate
	source_plate=plates.get(1)
	if source_plate == null:
		plates.clear()
		return false
	return true

func clear() -> void:
	_memo_key=[]
	active.clear()
	gauges.clear()
	orientation.clear()
	for icon: TextureRect in pc_rounds.values(): icon.hide()
	queue_redraw()

func _load_pc_rounds() -> void:
	# Use the exact PC glyph, including its thin body, fins, tip and original
	# well colours. One shared edge-aware shader adds contour resolution only.
	for item in CELLS.slice(0,3):
		var icon: TextureRect=pc_rounds.get(item.name)
		if icon==null:
			icon=TextureRect.new()
			icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
			icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
			icon.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
			var effect:=ShaderMaterial.new()
			effect.shader=EgaUpscaleShader
			effect.set_shader_parameter("ega_upscaled",true)
			icon.material=effect
			add_child(icon)
			pc_rounds[item.name]=icon
		icon.texture=ImageTexture.create_from_image(source_plate.get_region(item.source))
		# The shared Scale3x shader reads its explicit sampler, not TEXTURE.
		# Bind every newly loaded crop, including reused icon controls.
		icon.material.set_shader_parameter("ega_source",icon.texture)
		icon.hide()
	_layout_pc_rounds()

func _layout_pc_rounds() -> void:
	for item in CELLS.slice(0,3):
		if not pc_rounds.has(item.name): continue
		var icon: TextureRect=pc_rounds[item.name]
		icon.position=Vector2(item.source.position)*size/Vector2(320,200)
		icon.size=Vector2(item.source.size)*size/Vector2(320,200)

func _source_plate_rgb() -> PackedByteArray:
	if source_plate == null or source_plate.get_format() != Image.FORMAT_RGB8:
		return PackedByteArray()
	if _source_plate_ref != source_plate or _source_plate_bytes.size() != 192000:
		_source_plate_ref = source_plate
		_source_plate_bytes = source_plate.get_data()
	return _source_plate_bytes

func _plate_rgb(id: int) -> PackedByteArray:
	var plate: Image = plates.get(id)
	if plate == null or plate.get_format() != Image.FORMAT_RGB8:
		return PackedByteArray()
	if _plate_sources.get(id) != plate or not _plate_bytes.has(id):
		_plate_sources[id] = plate
		_plate_bytes[id] = plate.get_data()
	return _plate_bytes[id]

static func _outside_cached(guard: Rect2i, inner: Rect2i) -> Array[Rect2i]:
	var key := [guard, inner]
	if _outside_cache.has(key):
		return _outside_cache[key]
	var regions := _outside(guard, inner)
	_outside_cache[key] = regions
	return regions

static func _owned_region_fast(ui: Image, tags: Image, ui_bytes: PackedByteArray, tag_bytes: PackedByteArray, box: Rect2i, plate: int) -> bool:
	var first := box.position.y * 320 + box.position.x
	if ui_bytes[first] != 255 or tag_bytes[first] != plate:
		return false
	var count := box.size.x * box.size.y
	return ui.get_region(box).get_data().count(255) == count and tags.get_region(box).get_data().count(plate) == count

static func _same_region_fast(source: Image, original: Image, source_rgb: PackedByteArray, orig_rgb: PackedByteArray, box: Rect2i) -> bool:
	var first3 := (box.position.y * 320 + box.position.x) * 3
	if source_rgb[first3] != orig_rgb[first3] or source_rgb[first3 + 1] != orig_rgb[first3 + 1] or source_rgb[first3 + 2] != orig_rgb[first3 + 2]:
		return false
	return source.get_region(box).get_data() == original.get_region(box).get_data()

func _guard_matches_fast(spec: Dictionary, source: Image, ui: Image, tags: Image, source_rgb: PackedByteArray, ui_bytes: PackedByteArray, tag_bytes: PackedByteArray) -> bool:
	var orig_rgb := _plate_rgb(spec.plate)
	if orig_rgb.is_empty(): return false
	var original: Image = plates[spec.plate]
	for box in _outside_cached(spec.guard, spec.source):
		if not _owned_region_fast(ui, tags, ui_bytes, tag_bytes, box, spec.plate) or not _same_region_fast(source, original, source_rgb, orig_rgb, box):
			return false
	return true

func set_frame(source: Image, ui: Image, tags: Image, diagram: Dictionary = {}, ui_bytes_in: PackedByteArray = PackedByteArray(), tag_bytes_in: PackedByteArray = PackedByteArray(), source_rgb_in: PackedByteArray = PackedByteArray()) -> void:
	var memo_key: Array = [source_rgb_in, ui_bytes_in, tag_bytes_in, diagram, pc_rounds_enabled, source_plate] if source_rgb_in.size()==192000 and ui_bytes_in.size()==64000 and tag_bytes_in.size()==64000 else []
	if not memo_key.is_empty() and memo_key==_memo_key: return
	clear()
	if source_plate==null: return
	for image in [source,ui,tags]:
		if image==null or image.get_size()!=Vector2i(320,200): return
	var l8_masks := ui.get_format() == Image.FORMAT_L8 and tags.get_format() == Image.FORMAT_L8
	var ui_bytes := ui_bytes_in if (l8_masks and ui_bytes_in.size() == 64000) else (ui.get_data() if l8_masks else PackedByteArray())
	var tag_bytes := tag_bytes_in if (l8_masks and tag_bytes_in.size() == 64000) else (tags.get_data() if l8_masks else PackedByteArray())
	var fast_rgb := l8_masks and source.get_format() == Image.FORMAT_RGB8
	var source_rgb := source_rgb_in if (fast_rgb and source_rgb_in.size() == 192000) else (source.get_data() if fast_rgb else PackedByteArray())
	var has_plate: Dictionary
	if not l8_masks:
		has_plate = {1: true, 2: true, 4: true, 5: true}
	elif tag_bytes == _has_plate_tags and not _has_plate_cached.is_empty():
		has_plate = _has_plate_cached
	else:
		has_plate = {
			1: tag_bytes.find(1) >= 0,
			2: tag_bytes.find(2) >= 0,
			4: tag_bytes.find(4) >= 0,
			5: tag_bytes.find(5) >= 0,
		}
		_has_plate_tags = tag_bytes
		_has_plate_cached = has_plate
	orientation.set_frame(source,ui,tags,plates,diagram)
	_layout_orientation()
	if has_plate[1]:
		var sp_rgb := _source_plate_rgb() if fast_rgb else PackedByteArray()
		for item in CELLS:
			var box: Rect2i = item.source
			var ok: bool = (_owned_region_fast(ui,tags,ui_bytes,tag_bytes,box,1) and _same_region_fast(source,source_plate,source_rgb,sp_rgb,box)) if (fast_rgb and not sp_rgb.is_empty()) else (_owned_region(ui,tags,box,1) and _same_region(source,source_plate,box))
			if ok:
				active.append(item)
				if pc_rounds_enabled and pc_rounds.has(item.name): pc_rounds[item.name].show()
	if commander_donor!=null and plates.has(2) and has_plate[2]:
		var p2_rgb := _plate_rgb(2) if fast_rgb else PackedByteArray()
		for item in COMMANDER_CELLS:
			var ok: bool = (_owned_region_fast(ui,tags,ui_bytes,tag_bytes,item.source,2) and _same_region_fast(source,plates[2],source_rgb,p2_rgb,item.source)) if (fast_rgb and not p2_rgb.is_empty()) else (_owned_region(ui,tags,item.source,2) and _same_region(source,plates[2],item.source))
			if ok: active.append(item)
	if plates.has(4) and has_plate[4]:
		var p4_rgb := _plate_rgb(4) if fast_rgb else PackedByteArray()
		for item in DRIVER_FASTENERS:
			var ok: bool = (_owned_region_fast(ui,tags,ui_bytes,tag_bytes,item.source,4) and _same_region_fast(source,plates[4],source_rgb,p4_rgb,item.source)) if (fast_rgb and not p4_rgb.is_empty()) else (_owned_region(ui,tags,item.source,4) and _same_region(source,plates[4],item.source))
			if ok: active.append(item)
	for spec in BARS:
		var plate_id: int = int(spec.plate)
		if not has_plate[plate_id]: continue
		var guard_ok: bool = _guard_matches_fast(spec,source,ui,tags,source_rgb,ui_bytes,tag_bytes) if (fast_rgb and not _plate_rgb(plate_id).is_empty()) else _guard_matches(spec,source,ui,tags)
		if not guard_ok: continue
		var colors: Array[Color] = []
		var valid := true
		var inactive := false
		var lit := 0
		var count: int = int(spec.count)
		var red_count: int = int(spec.red)
		var x_start: int = spec.source.position.x
		for i in count:
			var x: int = x_start+i*2
			var color: Color
			if fast_rgb:
				var top3 := (186 * 320 + x) * 3
				var cr := source_rgb[top3]
				var cg := source_rgb[top3 + 1]
				var cb := source_rgb[top3 + 2]
				if cr == 85 and cg == 85 and cb == 85:
					inactive = true
					color = INACTIVE
				elif inactive:
					valid = false
					break
				elif i < red_count:
					if cr != 170 or cg != 0 or cb != 0:
						valid = false
						break
					lit += 1
					color = RED
				else:
					if cr != 0 or cg != 170 or cb != 0:
						valid = false
						break
					lit += 1
					color = GREEN
				for y in range(186,192):
					var idx := y*320+x
					var p3 := idx*3
					if ui_bytes[idx]!=255 or tag_bytes[idx]!=0 or source_rgb[p3]!=cr or source_rgb[p3+1]!=cg or source_rgb[p3+2]!=cb:
						valid = false
						break
					if i<count-1:
						if ui_bytes[idx+1]!=255 or tag_bytes[idx+1]!=plate_id or source_rgb[p3+3]!=0 or source_rgb[p3+4]!=0 or source_rgb[p3+5]!=0:
							valid = false
							break
			else:
				color = source.get_pixel(x,186)
				var color_rgba := color.to_rgba32()
				var expected_rgba: int = RED_RGBA if i<red_count else GREEN_RGBA
				if color_rgba==INACTIVE_RGBA: inactive = true
				elif inactive or color_rgba!=expected_rgba:
					valid = false
					break
				else: lit += 1
				# Every strip must come from a subsequent original draw. Gaps must
				# remain the source plate's black, with no text/overlay corruption.
				for y in range(186,192):
					if l8_masks:
						var idx := y*320+x
						if ui_bytes[idx]!=255 or tag_bytes[idx]!=0 or source.get_pixel(x,y).to_rgba32()!=color_rgba:
							valid = false
							break
						if i<count-1:
							if ui_bytes[idx+1]!=255 or tag_bytes[idx+1]!=plate_id or source.get_pixel(x+1,y).to_rgba32()!=BLACK_RGBA:
								valid = false
								break
					else:
						if not _dynamic_pixel(source,ui,tags,Vector2i(x,y),color):
							valid = false
							break
						if i<count-1:
							if source.get_pixel(x+1,y).to_rgba32()!=BLACK_RGBA or ui.get_pixel(x+1,y).r!=1.0 or roundi(tags.get_pixel(x+1,y).r*255)!=plate_id:
								valid = false
								break
			if not valid: break
			colors.append(color)
		if valid: gauges.append(spec.merged({"kind":"bar","colors":colors,"lit":lit}))
	for spec in LAMPS+system_lamps():
		var plate_id: int = int(spec.plate)
		if not has_plate[plate_id]: continue
		var guard_ok: bool = _guard_matches_fast(spec,source,ui,tags,source_rgb,ui_bytes,tag_bytes) if (fast_rgb and not _plate_rgb(plate_id).is_empty()) else _guard_matches(spec,source,ui,tags)
		if not guard_ok: continue
		var pos: Vector2i = spec.source.position
		var color: Color
		if fast_rgb:
			var p3 := (pos.y * 320 + pos.x) * 3
			color = Color8(source_rgb[p3], source_rgb[p3 + 1], source_rgb[p3 + 2])
		else:
			color = source.get_pixelv(pos)
		var color_rgba := color.to_rgba32()
		var allowed := [GREEN_RGBA,RED_RGBA,YELLOW_RGBA]
		if not spec.has("system"): allowed.append(BLACK_RGBA)
		if spec.has("lock"): allowed = [RED_RGBA,BLACK_RGBA]
		if color_rgba not in allowed: continue
		var valid := _dynamic_region(source,ui,tags,spec.source,color)
		if valid and plate_id==4:
			# The driver readout frame is drawn after DRIVER.BIN. Its exact
			# blue top, bottom and right edges are context, never repainted.
			for border in _outside_cached(Rect2i(233,189,20,9),spec.source):
				if not _dynamic_region(source,ui,tags,border,Color8(85,85,255)):
					valid = false
					break
		if valid: gauges.append(spec.merged({"kind":"lamp","color":color}))
	_memo_key = [memo_key[0], memo_key[1], memo_key[2], diagram.duplicate(true), pc_rounds_enabled, source_plate] if not memo_key.is_empty() else []
	queue_redraw()

func _guard_matches(spec: Dictionary, source: Image, ui: Image, tags: Image) -> bool:
	if not plates.has(spec.plate): return false
	for box in _outside(spec.guard,spec.source):
		if not _owned_region(ui,tags,box,spec.plate) or not _same_region(source,plates[spec.plate],box): return false
	return true

# Compare every current pixel, without a cached validity decision. PNG's RGB8
# and RGBA8 formats have exactly the same byte semantics as to_rgba32(). Other
# formats retain the original per-pixel predicate, including mask red-channel
# semantics (converting coloured masks to luminance would change ownership).
static func _same_region(source: Image, original: Image, box: Rect2i) -> bool:
	if source.get_format() in [Image.FORMAT_RGB8,Image.FORMAT_RGBA8] and original.get_format() in [Image.FORMAT_RGB8,Image.FORMAT_RGBA8]:
		var a := source.get_region(box)
		var b := original.get_region(box)
		if a.get_format()!=b.get_format():
			a.convert(Image.FORMAT_RGBA8)
			b.convert(Image.FORMAT_RGBA8)
		return a.get_data()==b.get_data()
	for y in range(box.position.y,box.end.y):
		for x in range(box.position.x,box.end.x):
			if source.get_pixel(x,y).to_rgba32()!=original.get_pixel(x,y).to_rgba32(): return false
	return true

static func _owned_region(ui: Image, tags: Image, box: Rect2i, plate: int) -> bool:
	if ui.get_format()==Image.FORMAT_L8 and tags.get_format()==Image.FORMAT_L8:
		var count := box.size.x*box.size.y
		return ui.get_region(box).get_data().count(255)==count and tags.get_region(box).get_data().count(plate)==count
	for y in range(box.position.y,box.end.y):
		for x in range(box.position.x,box.end.x):
			if ui.get_pixel(x,y).r!=1.0 or roundi(tags.get_pixel(x,y).r*255)!=plate: return false
	return true

static func _outside(guard: Rect2i, inner: Rect2i) -> Array[Rect2i]:
	if not guard.intersects(inner): return [guard]
	var cut := guard.intersection(inner)
	var regions: Array[Rect2i] = [
		Rect2i(guard.position,Vector2i(guard.size.x,cut.position.y-guard.position.y)),
		Rect2i(guard.position.x,cut.end.y,guard.size.x,guard.end.y-cut.end.y),
		Rect2i(guard.position.x,cut.position.y,cut.position.x-guard.position.x,cut.size.y),
		Rect2i(cut.end.x,cut.position.y,guard.end.x-cut.end.x,cut.size.y)]
	return regions.filter(func(box): return box.has_area())

func _dynamic_pixel(source: Image, ui: Image, tags: Image, p: Vector2i, color: Color) -> bool:
	return ui.get_pixelv(p).r==1.0 and tags.get_pixelv(p).r==0.0 and source.get_pixelv(p).to_rgba32()==color.to_rgba32()

func _dynamic_region(source: Image, ui: Image, tags: Image, box: Rect2i, color: Color) -> bool:
	if not _owned_region(ui,tags,box,0): return false
	if source.get_format() in [Image.FORMAT_RGB8,Image.FORMAT_RGBA8]:
		var crop := source.get_region(box)
		if crop.get_format() != Image.FORMAT_RGBA8:
			crop.convert(Image.FORMAT_RGBA8)
		var rgba := color.to_rgba32()
		var word := PackedByteArray([(rgba>>24)&255,(rgba>>16)&255,(rgba>>8)&255,rgba&255]).to_int32_array()[0]
		return crop.get_data().to_int32_array().count(word) == box.get_area()
	for y in range(box.position.y,box.end.y):
		for x in range(box.position.x,box.end.x):
			if source.get_pixel(x,y).to_rgba32()!=color.to_rgba32(): return false
	return true

func _beveled_cell(box: Rect2, color: Color, bevel: float) -> void:
	# Same flat colour field and clipped, machined edges as the Genesis donor.
	# No glow outside the proven rectangle, interpolation or hidden values.
	draw_rect(box,Color.BLACK)
	if color.to_rgba32()==Color.BLACK.to_rgba32(): return
	var a := box.position
	var b := box.end
	draw_colored_polygon(PackedVector2Array([a+Vector2(bevel,0),Vector2(b.x-bevel,a.y),
		Vector2(b.x,a.y+bevel),b-Vector2(0,bevel),b-Vector2(bevel,0),
		Vector2(a.x+bevel,b.y),Vector2(a.x,b.y-bevel),a+Vector2(0,bevel)]),color)
	draw_colored_polygon(PackedVector2Array([a+Vector2(bevel,0),Vector2(b.x-bevel,a.y),
		Vector2(b.x-bevel,a.y+bevel),a+Vector2(bevel,bevel)]),color.lightened(0.16))
	draw_rect(Rect2(Vector2(a.x+bevel,b.y-bevel),Vector2(box.size.x-2*bevel,bevel)),color.darkened(0.24))

func _draw() -> void:
	if donor==null: return
	draw_set_transform(Vector2.ZERO,0,size/Vector2(320,200))
	for item in active:
		if pc_rounds_enabled and pc_rounds.has(item.name): continue
		if item.get("screw",false):
			_driver_fastener(Rect2(item.source))
			continue
		if item in COMMANDER_CELLS:
			draw_texture_rect_region(donor if item.get("gunner_donor",false) else commander_donor,Rect2(item.source),item.donor)
			continue
		if item.name=="speed_scale":
			draw_texture_rect_region(donor,Rect2(item.source),item.donor)
			continue
		# The illustration contains blank space for a count to its left. That
		# space is NOT part of the icon. Fit the tight artwork crop uniformly,
		# centred in the proven cell, over the original well's flat background.
		var box := fitted_icon_rect(item)
		draw_rect(Rect2(item.source),source_plate.get_pixelv(item.source.position))
		if item.has("outline"):
			var points := PackedVector2Array()
			var uv := PackedVector2Array()
			for point: Vector2 in item.outline:
				points.append(box.position+point*box.size/item.donor.size)
				uv.append((item.donor.position+point)/Vector2(donor.get_size()))
			# Textured silhouettes avoid importing the generated well colours.
			draw_polygon(points,PackedColorArray([Color.WHITE]),uv,donor)
		else: draw_texture_rect_region(donor,box,item.donor)
	for gauge in gauges:
		if gauge.kind=="lamp": _beveled_cell(Rect2(gauge.source),gauge.color,minf(0.4,float(gauge.source.size.y)*0.18))
		else:
			for i in gauge.count:
				_beveled_cell(Rect2(gauge.source.position+Vector2i(i*2,0),Vector2(1,6)),gauge.colors[i],0.18)

static func fitted_icon_rect(item: Dictionary) -> Rect2:
	var cell := Rect2(item.source).grow(-1.0)
	var factor: float = minf(cell.size.x/item.donor.size.x,cell.size.y/item.donor.size.y)
	var extent: Vector2 = item.donor.size*factor
	return Rect2(cell.get_center()-extent/2.0,extent)

func _layout_orientation() -> void:
	if orientation.source_rect.size==Vector2i.ZERO: return
	var factor := size/Vector2(320,200)
	orientation.position = Vector2(orientation.source_rect.position)*factor
	orientation.size = Vector2(orientation.source_rect.size)*factor

func _driver_fastener(box:Rect2)->void:
	# Tiny original instrument-pod heads: output-space circles, no live ink.
	draw_rect(box,Color8(85,85,85))
	if size.x<=0.0 or size.y<=0.0: return
	if _fastener_circle_40.is_empty():
		for i in 40:
			var angle:=TAU*i/40.0
			_fastener_circle_40.append(Vector2(cos(angle),sin(angle)))
	var scale_xy:=size/Vector2(320,200)
	var radius:=2.2*minf(scale_xy.x,scale_xy.y)
	var center:=box.get_center()
	for ring in [[1.0,Color("191d1c")],[0.81,Color("b9bdb9")],[0.63,Color("686e68")]]:
		var points:=PackedVector2Array()
		var ring_scale: Vector2 = Vector2.ONE*(radius*float(ring[0]))/scale_xy
		for unit in _fastener_circle_40:
			points.append(center+unit*ring_scale)
		draw_colored_polygon(points,ring[1])
		points.append(points[0]);draw_polyline(points,ring[1],0.1,true)
	var dx:=Vector2(radius*0.52/scale_xy.x,0)
	var dy:=Vector2(0,radius*0.52/scale_xy.y)
	draw_line(center-dx,center+dx,Color("191d1c"),0.36,true)
	draw_line(center-dy,center+dy,Color("191d1c"),0.36,true)
